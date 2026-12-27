// The inheritance walk (Cascade 5 §6.3): resolving an element's computed
// values by taking the cascade winner per property and, when a property has no
// declared value and the property is inherited, inheriting the parent's
// computed value.
//
// The walk is a pure function over a parent's computed-value map and the
// element's cascade input declarations, so every rule is testable in isolation.
// It does not read the DOM or match selectors; a caller resolves the cascade
// for an element (filtering the walker's output by selector matching and
// taking the cascadeWinner per property) and walks the tree, passing each
// element's parent computed values down.
//
// The inheritance rule (Cascade 5 §6.3): a property with no declared value on
// the element takes the parent's computed value when the property is inherited
// (`cssPropertyInherits[name] == true`), and is absent otherwise. A property
// with no entry in the table (a shorthand, an uncertain property, or an unknown
// property) is treated as not inherited — the safe default.

import Foundation

/// Resolve an element's computed values: the cascade winner per declared
/// property, plus the inherited value of each inherited property the element
/// does not declare.
///
/// - Parameters:
///   - parent: the parent element's computed values (property name to the
///     serialized computed value). An empty map for the root element (which
///     has no parent, so nothing is inherited).
///   - declarations: the element's cascade input declarations (the output of
///     `cascadeDeclarations` for the element, or a caller-built list). The
///     cascade winner per property is taken with `cascadeWinner`.
/// - Returns: a map of property name to its computed value (the serialized
///   declaration value). A declared property maps to its cascade winner's
///   value; an inherited property with no declared value maps to the parent's
///   value; anything else is absent.
public func inheritedValues(parent: [String: String],
                            declarations: [CascadeInputDeclaration],
                            attributes: [String: String] = [:])
    -> [String: String] {
    var result: [String: String] = [:]

    // The element's color scheme (from its `color-scheme` declaration), which
    // light-dark() resolves against, and the inherited `color` (the parent's
    // computed color), which currentColor resolves to. Both are cascade
    // context the computed value of `color` needs (Color 4 §9, Color 5
    // §light-dark).
    let colorScheme = declarations
        .compactMap { $0.declaration.name == "color-scheme"
            ? serialize(componentValues: $0.declaration.value)
                .trimmingCharacters(in: .whitespaces)
            : nil }
        .last
    let inheritedColor = parent["color"]

    // Group the declarations by property name and take the cascade winner per
    // property. The cascade sort orders by origin/importance/layer/specificity/
    // order, so the last element of the sorted list is the winner.
    //
    // An attr() declaration whose attribute the element does not carry
    // resolves to its fallback value (CSS Values 4 §attr()): the fallback is
    // the declaration's value, so a `revert-rule`/`revert-layer` fallback
    // rolls the cascade back like the keyword itself (attr-revert-rule).
    var byProperty: [String: [CascadeInputDeclaration]] = [:]
    for input in declarations {
        var resolved = input
        if let fallback = resolveAttrFallback(input.declaration,
                                             attributes: attributes) {
            resolved = CascadeInputDeclaration(
                declaration: fallback,
                origin: input.origin, layer: input.layer,
                specificity: input.specificity, order: input.order,
                selector: input.selector, ruleID: input.ruleID)
        }
        byProperty[resolved.declaration.name, default: []].append(resolved)
    }
    for (name, inputs) in byProperty {
        if let winner = cascadeWinner(inputs) {
            // A revert keyword rolls the cascade back (Cascade 5 §6.4):
            // `revert-rule` rolls back to the previous rule — it discards the
            // declarations before it in the same rule (and itself); `revert-layer`
            // rolls back to the previous layer — it discards the current layer's
            // declarations for the property (and itself). A chain resolves
            // recursively — each rollback can expose another revert keyword, which
            // rolls back again — so loop until the winner is not a revert keyword
            // (or nothing remains).
            //
            // A CYCLE between revert keywords resolves to unset (the property has
            // no declared value): if a rollback re-exposes a revert keyword that
            // was already seen in this chain, the rollback would loop forever, so
            // the cycle resolves to unset (an inherited property inherits, a
            // non-inherited property takes its initial value). This is the
            // revert-rule-cycle.tentative behavior (csswg-drafts#13916): a cycle
            // between `revert-rule !important` and `revert-layer` resolves to
            // unset instead of falling through to a lower layer.
            var current: CascadeInputDeclaration? = winner
            var remaining = inputs
            // The revert keywords seen in this chain, keyed by (order, important).
            // A repeat means the rollback re-exposed a revert keyword already
            // resolved — a cycle — so the chain resolves to unset.
            var seenReverts: Set<String> = []
            while let cur = current, let keyword = declarationRevertKeyword(cur.declaration) {
                let revertKey = "\(cur.order):\(cur.declaration.important)"
                guard seenReverts.insert(revertKey).inserted else {
                    // A cycle: the rollback re-exposed a revert keyword already
                    // seen. The cycle resolves to unset.
                    current = nil
                    break
                }
                if keyword == "revert-rule", let ruleID = cur.ruleID {
                    // Discard the declarations of the winner's rule at or before
                    // the revert-rule's order, then re-take the winner.
                    remaining = remaining.filter { input in
                        !(input.ruleID == ruleID && input.order <= cur.order)
                    }
                    // A revert-rule !important whose rollback exposes a
                    // revert-layer in a DIFFERENT layer is a cycle (the
                    // revert-rule rolls back to a rule that is itself a revert
                    // in another layer, and the revert-layer would roll back to
                    // a layer that re-exposes the revert-rule). The cycle
                    // resolves to unset instead of falling through to a lower
                    // layer (revert-rule-cycle.tentative, csswg-drafts#13916).
                    if cur.declaration.important,
                       let next = cascadeWinner(remaining),
                       let nextKeyword = declarationRevertKeyword(next.declaration),
                       nextKeyword == "revert-layer",
                       next.layer != cur.layer {
                        current = nil
                        break
                    }
                } else if keyword == "revert-layer", let layer = cur.layer {
                    // Discard the current layer's declarations for the property
                    // (the layer is rolled back), then re-take the winner from the
                    // previous layer.
                    remaining = remaining.filter { input in
                        !(input.layer == layer)
                    }
                } else {
                    // A revert keyword with no rule or layer to roll back (the
                    // style attribute or a bare declaration list): the property
                    // has no declared value.
                    current = nil
                    break
                }
                current = cascadeWinner(remaining)
            }
            guard let final = current,
                  declarationRevertKeyword(final.declaration) == nil else {
                // Nothing remains after the rollback (or a revert keyword with
                // nothing to roll back): the property has no declared value (an
                // inherited property then takes the parent's value).
                continue
            }
            // The `color` property resolves with the cascade context: the
            // element's color scheme (for light-dark()) and the inherited color
            // (for currentColor). Every other property resolves its color
            // without that context.
            if name == "color" {
                let text = serialize(componentValues: final.declaration.value)
                    .trimmingCharacters(in: .whitespaces)
                if let color = resolveColorWithScheme(text,
                                                      colorScheme: colorScheme,
                                                      inheritedColor: inheritedColor) {
                    result[name] = serialize(color: color)
                    continue
                }
            }
            result[name] = computedValueString(final.declaration)
        }
    }

    // Inherit each inherited property the element does not declare.
    for (name, parentValue) in parent {
        if result[name] == nil, cssPropertyInherits[name] == true {
            result[name] = parentValue
        }
    }

    return result
}

/// Resolve a declaration whose value is `attr(<name>, <fallback>)` (or
/// `attr(<name> <fallback>)`) to its fallback value when the element does not
/// carry the attribute (CSS Values 4 §attr()). The fallback becomes the
/// declaration's value, so a `revert-rule`/`revert-layer` fallback rolls the
/// cascade back like the keyword itself (attr-revert-rule). Returns nil when
/// the value is not an attr() call, the attribute is present, or there is no
/// fallback (a missing attribute with no fallback leaves the declaration
/// invalid at computed-value time, which the caller treats as no value).
func resolveAttrFallback(_ declaration: Declaration,
                         attributes: [String: String]) -> Declaration? {
    // The value must be a single attr() function.
    let significant = declaration.value.filter { component in
        if case .token(let token) = component, case .whitespace = token {
            return false
        }
        return true
    }
    guard significant.count == 1, case .function(let function) = significant[0],
          function.name.lowercased() == "attr" else { return nil }
    // The arguments: the attribute name, then an optional comma, then the
    // fallback. Split on the first top-level comma; the name is before it, the
    // fallback after.
    var nameComponents: [ComponentValue] = []
    var fallbackComponents: [ComponentValue] = []
    var seenComma = false
    for component in function.value {
        if case .token(let token) = component, case .comma = token,
           !seenComma {
            seenComma = true
            continue
        }
        if seenComma {
            fallbackComponents.append(component)
        } else {
            nameComponents.append(component)
        }
    }
    guard seenComma, !fallbackComponents.isEmpty else { return nil }
    // The attribute name: a single ident (or a dashed ident) token.
    let nameSignificant = nameComponents.filter { component in
        if case .token(let token) = component, case .whitespace = token {
            return false
        }
        return true
    }
    guard nameSignificant.count == 1, case .token(let token) = nameSignificant[0],
          case .ident(let name) = token else { return nil }
    // An attribute the element carries resolves to its value, not the
    // fallback; only a missing attribute uses the fallback.
    if attributes.first(where: { $0.key.lowercased() == name.lowercased() }) != nil {
        return nil
    }
    // The fallback is the declaration's new value.
    return Declaration(name: declaration.name,
                       value: fallbackComponents,
                       important: declaration.important)
}

/// The computed-value string of a declaration: the serialized value without
/// the property name, the trailing `;`, or the `!important` flag (the
/// computed value is the value, not the declaration).
///
/// A color is resolved to its computed form (Color 4 §8.9): the computed value
/// of a `<color>` is the color serialized in its computed notation, so a named
/// color like `green` computes to `rgb(0, 128, 0)` and `#fff` to
/// `rgb(255, 255, 255)`. `parseColor` accepts only actual colors (it rejects
/// `10px`, `50%`, `auto`, `var(--x)`, `calc()`), so resolving a value that
/// parses as a color is safe for any property; a value that does not parse as a
/// color serializes unchanged. `currentColor` is kept as the keyword (its
/// computed value depends on the `color` property, which the caller resolves).
func computedValueString(_ declaration: Declaration) -> String {
    var value = serialize(componentValues: declaration.value)
        .trimmingCharacters(in: .whitespaces)
    // Resolve a color to its computed form. The declaration's value is a
    // single color component (an ident, a hash, or a color function); when it
    // parses as a color, serialize the resolved color.
    if let color = parseColor(value) {
        value = serialize(color: color)
    }
    // A declaration's value keeps its leading whitespace; trim it so the
    // computed value is the bare value.
    return value
}

/// Resolve an element's computed values from a parsed stylesheet: filter the
/// cascade input declarations to the ones whose selector matches the element,
/// take the cascade winner per property, and resolve the computed values with
/// the inheritance walk (Cascade 5 §6).
///
/// This is the element-level piece that composes the pure sort, the stylesheet
/// walker, the property-inheritance table, and the inheritance walk into a
/// per-element computed-value map. A declaration whose selector does not match
/// the element does not contribute; a declaration with no selector (the style
/// attribute or a bare declaration list) contributes only when the caller
/// passes it explicitly (the walker's output carries the selector for every
/// qualified rule).
///
/// - Parameters:
///   - rules: the parsed stylesheet (`Parser.parseStyleSheet`).
///   - element: the element to resolve the cascade for.
///   - parent: the parent element's computed values (an empty map for the root
///     element). The inheritance walk inherits each inherited property the
///     element does not declare from these.
///   - environment: the media environment for @media gating (the default
///     environment matches @media queries against a 1024x768 screen).
/// - Returns: a map of property name to its computed value.
public func cascadeForElement(_ rules: [Rule], element: SelectorElement,
                              parent: [String: String] = [:],
                              environment: MediaEnvironment = MediaEnvironment())
    -> [String: String] {
    // Flatten the stylesheet into cascade input declarations, keeping the
    // media gate and layer context.
    let all = cascadeDeclarations(rules, environment: environment)
    // Filter to the declarations whose selector matches the element. A
    // declaration with no selector (the style attribute or a bare declaration
    // list) does not match an element by selector, so it is excluded here; a
    // caller that needs the style attribute resolves it separately.
    let matching = all.filter { input in
        guard let selector = input.selector else { return false }
        return matches(selector, element)
    }
    // Resolve the computed values with the inheritance walk. The element's
    // attributes drive attr() resolution (a declaration whose attribute the
    // element does not carry resolves to its fallback value).
    return inheritedValues(parent: parent, declarations: matching,
                           attributes: element.attributes)
}
