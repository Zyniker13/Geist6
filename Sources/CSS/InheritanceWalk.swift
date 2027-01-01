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

/// Whether a color value keeps the currentcolor keyword as its computed
/// value (Color 5 §contrast-color): the value contains a currentcolor that is
/// NOT inside a light-dark() — a currentcolor inside light-dark() resolves to
/// the inherited color and the choice is made by the element's color scheme,
/// so the computed value is the chosen color, never the keyword form.
func keepsCurrentColorKeyword(_ value: String) -> Bool {
    let lower = value.lowercased()
    guard lower.range(of: "currentcolor") != nil else { return false }
    // A bare currentcolor (the whole value is the keyword) resolves to the
    // inherited color: its computed value is the resolved color, not the
    // keyword. Only a currentcolor INSIDE a color function (a
    // contrast-color(currentcolor) argument) keeps the keyword form so a
    // child re-resolves it against its own color.
    if lower.trimmingCharacters(in: .whitespaces) == "currentcolor" {
        return false
    }
    // Scan for currentcolor occurrences outside light-dark(...).
    var index = lower.startIndex
    while let range = lower.range(of: "currentcolor", range: index..<lower.endIndex) {
        // Check whether the occurrence is inside a light-dark(...) call: walk
        // back to the nearest unclosed "(" and check the function name.
        var depth = 0
        var pos = range.lowerBound
        var insideLightDark = false
        while pos > lower.startIndex {
            pos = lower.index(before: pos)
            let c = lower[pos]
            if c == ")" { depth += 1 }
            else if c == "(" {
                if depth == 0 {
                    // Check the function name before "(".
                    let nameEnd = pos
                    var nameStart = pos
                    while nameStart > lower.startIndex {
                        let prev = lower[lower.index(before: nameStart)]
                        if prev.isLetter || prev == "-" || prev.isNumber {
                            nameStart = lower.index(before: nameStart)
                        } else {
                            break
                        }
                    }
                    let name = String(lower[nameStart..<nameEnd])
                    if name == "light-dark" { insideLightDark = true }
                    break
                }
                depth -= 1
            }
        }
        if !insideLightDark { return true }
        index = range.upperBound
    }
    return false
}

/// The properties whose initial value the walk fills when an element neither
/// declares nor inherits them (the properties the computed-style fixtures
/// read). A property outside this set stays absent when unstyled.
let propertyInitialValuesTracked: Set<String> = [
    "background-color", "border-top-color", "border-right-color",
    "border-bottom-color", "border-left-color", "border-color",
    "outline-color", "color", "border-top-style", "border-right-style",
    "border-bottom-style", "border-left-style", "border-style",
    "outline-style",
]

/// The initial value of a property (Cascade 5 §6.1), for the properties the
/// computed-style fixtures read. Returns nil for a property with no known
/// initial value (the walk leaves it absent, and the inheritance walk fills
/// an inherited property from the parent).
func propertyInitialValue(_ name: String) -> String? {
    switch name {
    case "background-color", "border-color", "border-top-color",
         "border-right-color", "border-bottom-color", "border-left-color",
         "outline-color":
        // The initial background-color and border/outline colors are
        // currentcolor, which resolves to the initial color: black. The
        // computed value of background-color: initial is transparent
        // (rgba(0, 0, 0, 0)); the border/outline colors compute to
        // currentcolor (black).
        return name == "background-color"
            ? "rgba(0, 0, 0, 0)" : "rgb(0, 0, 0)"
    case "color":
        // The initial color is canvastext, which in the normal color scheme
        // is black (Color 4 §8.1).
        return "rgb(0, 0, 0)"
    case "border-top-style", "border-right-style", "border-bottom-style",
         "border-left-style", "border-style", "outline-style":
        return "none"
    case "z-index":
        // The initial z-index is auto (CSS Position 3 §z-index).
        return "auto"
    case "overflow", "overflow-x", "overflow-y":
        // The initial overflow is visible (CSS Overflow 3 §overflow).
        return "visible"
    case "position":
        // The initial position is static (CSS Position 3 §position).
        return "static"
    default:
        return nil
    }
}

/// The color-bearing properties whose values may contain currentcolor or
/// light-dark() and so resolve with the cascade context (the element's color
/// scheme and the inherited color) like `color` does (Color 5 §contrast-color,
/// §color-mix, §light-dark).
let colorFunctionsNeedingSchemeContext: Set<String> = [
    "background-color", "border-color", "outline-color", "color",
    "caret-color", "fill", "stroke", "text-decoration-color",
    "text-emphasis-color", "column-rule-color", "scrollbar-color",
    "accent-color",
]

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
    // The element's OWN computed color: its `color` declaration resolved
    // against the inherited color and color scheme. A color property whose
    // value contains currentcolor/light-dark() re-resolves against THIS
    // element's computed color (Color 5 §contrast-color: the inherited value
    // re-resolves currentcolor against each element's color), so resolve the
    // element's color before the per-property loop.
    let ownColor: String? = {
        if let colorDecl = declarations.first(where: {
            $0.declaration.name == "color"
        }), declarationRevertKeyword(colorDecl.declaration) == nil {
            let text = serialize(componentValues: colorDecl.declaration.value)
                .trimmingCharacters(in: .whitespaces)
            if let color = resolveColorWithScheme(text,
                                                  colorScheme: colorScheme,
                                                  inheritedColor: inheritedColor) {
                return serialize(color: color)
            }
        }
        return inheritedColor
    }()
    // The element's font size, which the em/rem dimensions of the element's
    // declarations resolve against (CSS Values 4 §em). For a `font-size`
    // declaration the em resolves against the PARENT's font size (the
    // inherited value — an em in a font-size does not feed back into itself);
    // for every other property the em resolves against the element's own
    // computed font size. The parent's font size is the inherited value the
    // walk passes down; the element's own is its `font-size` declaration when
    // that is a plain px length.
    let parentFontSize: Double? = {
        guard let text = parent["font-size"], text.hasSuffix("px"),
              let value = Double(text.dropLast(2)), value.isFinite else {
            return nil
        }
        return value
    }()
    let elementFontSize: Double? = {
        for input in declarations where input.declaration.name == "font-size" {
            guard let winner = cascadeWinner([input]) else { continue }
            let text = serialize(componentValues: winner.declaration.value)
                .trimmingCharacters(in: .whitespaces)
            if text.hasSuffix("px"),
               let value = Double(text.dropLast(2)), value.isFinite {
                return value
            }
        }
        return nil
    }()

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
        // The `background` shorthand (CSS Backgrounds 3 §background) sets
        // every background longhand, including `background-color`. The
        // cascade resolves the shorthand itself, but a computed-style
        // assertion reads the longhand, so the shorthand's value also lands
        // on the longhands it sets when those have no declaration of their
        // own (the shorthand's own cascade winner is resolved below under
        // the shorthand name).
        // The `border` shorthand (CSS Borders 3 §border) sets border-color,
        // border-style, and border-width on every side. A computed-style
        // assertion reads the longhands (border-left-color,
        // border-left-style), so the shorthand's color and style also land
        // on the per-side longhands when those have no declaration of their
        // own.
        if resolved.declaration.name == "border" {
            let (color, style) = borderShorthandColorStyle(resolved.declaration)
            if color != nil || style != nil {
            if let color {
                for side in ["", "-top", "-right", "-bottom", "-left"] {
                    let longhand = CascadeInputDeclaration(
                        declaration: Declaration(
                            name: "border\(side)-color", value: color,
                            important: resolved.declaration.important),
                        origin: resolved.origin, layer: resolved.layer,
                        specificity: resolved.specificity,
                        order: resolved.order, selector: resolved.selector,
                        ruleID: resolved.ruleID)
                    byProperty["border\(side)-color", default: []].append(longhand)
                }
                let generic = CascadeInputDeclaration(
                    declaration: Declaration(name: "border-color", value: color,
                                             important: resolved.declaration.important),
                    origin: resolved.origin, layer: resolved.layer,
                    specificity: resolved.specificity, order: resolved.order,
                    selector: resolved.selector, ruleID: resolved.ruleID)
                byProperty["border-color", default: []].append(generic)
            }
            if let style {
                for side in ["", "-top", "-right", "-bottom", "-left"] {
                    let longhand = CascadeInputDeclaration(
                        declaration: Declaration(
                            name: "border\(side)-style", value: style,
                            important: resolved.declaration.important),
                        origin: resolved.origin, layer: resolved.layer,
                        specificity: resolved.specificity,
                        order: resolved.order, selector: resolved.selector,
                        ruleID: resolved.ruleID)
                    byProperty["border\(side)-style", default: []].append(longhand)
                }
                let generic = CascadeInputDeclaration(
                    declaration: Declaration(name: "border-style", value: style,
                                             important: resolved.declaration.important),
                    origin: resolved.origin, layer: resolved.layer,
                    specificity: resolved.specificity, order: resolved.order,
                    selector: resolved.selector, ruleID: resolved.ruleID)
                byProperty["border-style", default: []].append(generic)
            }
            }
        }
        if resolved.declaration.name == "background",
           let color = backgroundShorthandColor(resolved.declaration) {
            let longhand = CascadeInputDeclaration(
                declaration: Declaration(name: "background-color",
                                         value: color,
                                         important: resolved.declaration.important),
                origin: resolved.origin, layer: resolved.layer,
                specificity: resolved.specificity, order: resolved.order,
                selector: resolved.selector, ruleID: resolved.ruleID)
            byProperty["background-color", default: []].append(longhand)
        }
        byProperty[resolved.declaration.name, default: []].append(resolved)
    }
    // The custom properties resolve first (CSS Values 5 §if(), §custom-
    // properties): they are plain declarations the cascade resolves, and an
    // `if()` condition (`style(--x: 1000)`) reads their COMPUTED values while
    // the cascade resolves the property that carries the `if()`. So take the
    // cascade winner of each custom property here — before the per-property
    // resolution below — and substitute the `if()` branches against them.
    let customPropertyValues: [String: String] = {
        var values: [String: String] = [:]
        for (name, inputs) in byProperty where name.hasPrefix("--") {
            if let winner = cascadeWinner(inputs),
               declarationRevertKeyword(winner.declaration) == nil {
                values[name] = computedValueString(winner.declaration,
                                                   isCustomProperty: true)
            }
        }
        return values
    }()
    for (name, inputs) in byProperty {
        if let winner = cascadeWinner(inputs) {
            // Resolve an `if()` declaration against the computed custom
            // properties BEFORE the revert loop (CSS Values 5 §if()): the
            // chosen branch may itself be a revert keyword, which then rolls
            // the cascade back like the keyword itself.
            var current: CascadeInputDeclaration? = winner
            // var() substitution at computed-value time (CSS Values 5
            // §using-css-variables): a var(--x) reference in the declaration's
            // value resolves to the computed value of the custom property
            // --x before the value is resolved. A reference to an undefined
            // property uses its fallback; a reference with no fallback and no
            // definition makes the declaration invalid at computed-value time
            // (the property has no computed value and inherits).
            if let substituted = substituteVarsInDeclaration(
                winner.declaration, customProperties: customPropertyValues) {
                current = substituted
            } else if serialize(componentValues: winner.declaration.value)
                .contains("var(") {
                // A var() reference with no definition and no fallback: the
                // declaration is invalid at computed-value time.
                continue
            }
            if declarationContainsIf(winner.declaration) {
                guard let branch = ifBranchSelected(winner.declaration,
                                                    customProperties: customPropertyValues) else {
                    // No branch matches and there is no else: the declaration
                    // is invalid at computed-value time, so the property has
                    // no declared value (an inherited property inherits).
                    continue
                }
                current = CascadeInputDeclaration(
                    declaration: Declaration(
                        name: winner.declaration.name, value: branch,
                        important: winner.declaration.important),
                    origin: winner.origin, layer: winner.layer,
                    specificity: winner.specificity, order: winner.order,
                    selector: winner.selector, ruleID: winner.ruleID)
            }
            var remaining = inputs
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
            // The `inherit` keyword (Cascade 5 §6.2): the computed value is
            // the parent element's computed value for the property — for ANY
            // property, whether or not it inherits. The inheritance walk
            // below only copies the parent's value for inherited properties,
            // so an `inherit` declaration on a non-inherited property is
            // resolved here, directly from the parent's computed value.
            // The `initial` keyword (Cascade 5 §6.1): the computed value is
            // the property's initial value. `unset` computes to the initial
            // value for a non-inherited property and to `inherit` for an
            // inherited one (Cascade 5 §6.1). The walk resolves the initial
            // values of the properties the computed-style fixtures read; a
            // property with no known initial value is left absent (the safe
            // default, which the inheritance walk then fills).
            let cssWide = declarationCSSWideKeyword(final.declaration)
            if cssWide == "initial" || cssWide == "unset" {
                let inherits = cssPropertyInherits[name] == true
                if cssWide == "initial" || !inherits {
                    if let initial = propertyInitialValue(name) {
                        result[name] = initial
                        continue
                    }
                }
                // `unset` on an inherited property (or an `initial` with no
                // known initial value) falls through to the inherit path
                // below, which copies the parent's value or leaves the
                // property absent.
            }
            if declarationCSSWideKeyword(final.declaration) == "inherit"
                || (cssWide == "unset" && cssPropertyInherits[name] == true) {
                if let parentValue = parent[name] {
                    // An inherited color value that resolves against the
                    // element's color (it contains currentcolor or
                    // light-dark()) re-resolves against THIS element's
                    // inherited color (Color 5 §contrast-color: "inherited
                    // contrast-color() re-resolving currentcolor"). The
                    // parent's computed value keeps the keyword form, so the
                    // child resolves it against its own color.
                    if colorFunctionsNeedingSchemeContext.contains(name),
                       parentValue.range(of: "currentcolor",
                                         options: .caseInsensitive) != nil
                        || parentValue.range(of: "light-dark",
                                             options: .caseInsensitive) != nil {
                        if let color = resolveColorWithScheme(
                            parentValue, colorScheme: colorScheme,
                            inheritedColor: ownColor) {
                            result[name] = serialize(color: color)
                            continue
                        }
                    }
                    result[name] = parentValue
                } else {
                    // A property the parent does not declare: the root
                    // element's parent is the initial value (Cascade 5
                    // §6.3), so an `inherit` with no parent value resolves
                    // to the property's initial value when it is known
                    // (z-index: auto, overflow: visible on the root). An
                    // `inherit` on a non-root element whose parent does not
                    // declare the property also reads the parent's computed
                    // value, which is the initial value.
                    if let initial = propertyInitialValue(name) {
                        result[name] = initial
                    }
                }
                continue
            }
            // The `color` property resolves with the cascade context: the
            // element's color scheme (for light-dark()) and the inherited color
            // (for currentColor). A color property whose value contains
            // currentcolor or light-dark() (contrast-color(currentcolor),
            // color-mix(in srgb, currentcolor 50%, white)) resolves the same
            // way (Color 5 §contrast-color, §color-mix): currentColor inside
            // the function computes to the inherited color before the outer
            // function resolves.
            if name == "color"
                || colorFunctionsNeedingSchemeContext.contains(name) {
                let text = serialize(componentValues: final.declaration.value)
                    .trimmingCharacters(in: .whitespaces)
                if let color = resolveColorWithScheme(text,
                                                      colorScheme: colorScheme,
                                                      inheritedColor: inheritedColor) {
                    // A color value that contains a currentcolor OUTSIDE
                    // light-dark() keeps the keyword form as its computed
                    // value (Color 5 §contrast-color: the inherited value
                    // re-resolves currentcolor against each element's color),
                    // so a child that inherits it resolves it against its own
                    // color. light-dark() resolves fully against the element's
                    // own color scheme and the inherited color (Color 5
                    // §light-dark), so its computed value is the chosen color,
                    // never the unresolved form — a currentcolor INSIDE
                    // light-dark() resolves to the inherited color and does
                    // not keep the keyword.
                    if keepsCurrentColorKeyword(text) {
                        result[name] = text
                    } else {
                        result[name] = serialize(color: color)
                    }
                    continue
                }
            }
            // A `font-size` declaration's em resolves against the parent's
            // font size (the inherited value); every other property's em
            // resolves against the element's own computed font size.
            let fontSizeForProperty = name == "font-size"
                ? parentFontSize : elementFontSize
            result[name] = computedValueString(
                final.declaration, fontSize: fontSizeForProperty,
                isCustomProperty: name.hasPrefix("--"),
                parentValues: parent)
        }
    }

    // Inherit each inherited property the element does not declare. A custom
    // property always inherits (CSS Values 5 §custom-properties), even when its
    // cascade winner resolved to nothing (a revert-rule cycle resolves to unset,
    // which for a custom property inherits from the parent).
    for (name, parentValue) in parent {
        if result[name] == nil,
           name.hasPrefix("--") || cssPropertyInherits[name] == true {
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
    // The attribute name: the first ident (or dashed ident) token. A trailing
    // type(<type>) argument (attr(data-x type(*), fallback)) is the type; the
    // WPT's attr-null-namespace cases pin attr(data-x type(*), fallback)
    // resolving to the attribute's value, so the type is accepted and the name
    // is the leading ident.
    var attrName: String? = nil
    for component in nameComponents {
        if case .token(let token) = component, case .whitespace = token { continue }
        if case .token(let token) = component, case .ident(let identName) = token {
            attrName = identName
            break
        }
        // A non-ident, non-whitespace component before the name: not an attr()
        // this resolver handles.
        break
    }
    guard let name = attrName else { return nil }
    // An attribute the element carries resolves to its value, not the
    // fallback; only a missing attribute uses the fallback.
    if let match = attributes.first(where: { $0.key.lowercased() == name.lowercased() }) {
        // The attribute is present: the declaration's value becomes the
        // attribute's value (CSS Values 4 §attr()). A type(<type>) argument
        // type-checks the value; the WPT's attr-null-namespace cases pin
        // attr(data-x type(*), fallback) resolving to the attribute's value.
        return Declaration(name: declaration.name,
                           value: [.token(.ident(match.value))],
                           important: declaration.important)
    }
    // The fallback is the declaration's new value.
    return Declaration(name: declaration.name,
                       value: fallbackComponents,
                       important: declaration.important)
}

/// Substitute the var(…) references in a declaration's value against the
/// computed custom properties (CSS Values 5 §using-css-variables): a
/// var(--x) reference resolves to the computed value of --x, and the
/// substitution repeats so a value that itself contains var(…) resolves too.
/// A reference to an undefined property uses its fallback; a reference with
/// no fallback and no definition makes the declaration invalid at
/// computed-value time, so the function returns nil (the property has no
/// computed value and inherits).
func substituteVarsInDeclaration(_ declaration: Declaration,
                                 customProperties: [String: String])
    -> CascadeInputDeclaration? {
    let text = serialize(componentValues: declaration.value)
        .trimmingCharacters(in: .whitespaces)
    guard text.contains("var(") else { return nil }
    var current = text
    var passes = 0
    while passes < 64 {
        passes += 1
        let next = substituteVarsInText(current, customProperties: customProperties)
        switch next {
        case .invalid:
            return nil
        case .resolved(let value):
            if value == current { return nil }  // no change; stop
            current = value
        }
    }
    return nil
}

/// One pass of var() substitution over a text value. Returns .invalid when a
/// var() reference has no definition and no fallback, or .resolved with the
/// substituted text.
enum VarSubstitutionResult {
    case invalid
    case resolved(String)
}

func substituteVarsInText(_ input: String,
                          customProperties: [String: String])
    -> VarSubstitutionResult {
    var result = ""
    var index = input.startIndex
    while index < input.endIndex {
        // Find a var( function.
        guard let open = input[index...].range(of: "var(") else {
            result += input[index...]
            break
        }
        result += input[index..<open.lowerBound]
        // Find the matching close paren.
        var depth = 1
        var pos = open.upperBound
        while pos < input.endIndex, depth > 0 {
            let c = input[pos]
            if c == "(" { depth += 1 }
            else if c == ")" { depth -= 1 }
            if depth == 0 { break }
            pos = input.index(after: pos)
        }
        guard pos < input.endIndex else {
            // Unbalanced: leave the rest as-is.
            result += input[open.lowerBound...]
            break
        }
        let args = String(input[open.upperBound..<pos])
        // Split on the first top-level comma: the name, then the fallback.
        let (name, fallback) = splitVarArgs(args)
        if let value = customProperties[name] {
            result += value
        } else if let fallback, !fallback.isEmpty {
            result += fallback
        } else {
            return .invalid
        }
        index = input.index(after: pos)
    }
    return .resolved(result)
}

/// Split a var() argument list on the first top-level comma: the custom
/// property name, then the fallback (nil when there is no comma).
func splitVarArgs(_ args: String) -> (String, String?) {
    var depth = 0
    var commaIndex: String.Index?
    var i = args.startIndex
    while i < args.endIndex {
        let c = args[i]
        if c == "(" { depth += 1 }
        else if c == ")" { depth -= 1 }
        else if c == ",", depth == 0 {
            commaIndex = i
            break
        }
        i = args.index(after: i)
    }
    guard let comma = commaIndex else {
        return (args.trimmingCharacters(in: .whitespaces), nil)
    }
    let name = String(args[args.startIndex..<comma])
        .trimmingCharacters(in: .whitespaces)
    let fallback = String(args[args.index(after: comma)...])
        .trimmingCharacters(in: .whitespaces)
    return (name, fallback.isEmpty ? nil : fallback)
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
func computedValueString(_ declaration: Declaration,
                         fontSize: Double? = nil,
                         isCustomProperty: Bool = false,
                         parentValues: [String: String] = [:]) -> String {
    var value = serialize(componentValues: declaration.value)
        .trimmingCharacters(in: .whitespaces)
    // Resolve a color to its computed form. The declaration's value is a
    // single color component (an ident, a hash, or a color function); when it
    // parses as a color, serialize the resolved color. A custom property keeps
    // its token sequence (CSS Values 5 §custom-properties: the computed value
    // of a custom property is its token sequence after substitution), so a
    // custom property whose value parses as a color keeps the token form.
    if !isCustomProperty, let color = parseColor(value) {
        value = serialize(color: color)
    }
    // Resolve the em/rem dimensions to px at the element's font size (CSS
    // Values 4 §em): an em is the element's own font size, so `2em` at an
    // 18px font computes to `36px`. Only whole dimensions at identifier
    // boundaries change; a dimension inside a string or a name stays as it is.
    if let fontSize, value.range(of: "em", options: .caseInsensitive) != nil {
        value = resolveFontRelativeUnits(value, pxPerEm: fontSize)
    }
    // Resolve the absolute length units to px at 96dpi (CSS Values 3 §4.3):
    // the computed value of an absolute length is its px value, so `2.54cm`
    // computes to `96px`. This is pure arithmetic (no layout), so a width or
    // height sized in absolute units needs no layout to compute.
    if value.range(of: #"[-+]?\d(?:\.\d+)?(?:cm|mm|q|in|pc|pt)\b"#,
                   options: .regularExpression) != nil {
        value = resolveAbsoluteUnits(value)
    }
    // Evaluate a math function to its computed value (CSS Values 4
    // §math-functions: a math function computes to its resolved value at
    // computed-value time). acos(1) computes to 0deg; calc(asin(sin(pi/2)))
    // to 90deg. A value the evaluator cannot resolve (an unresolvable
    // argument, a percentage in a context that needs a box size) keeps its
    // written form.
    if containsMathFunction(value) {
        if let parsed = parseValue(value),
           let evaluated = evaluateValue(parsed) {
            value = evaluated
        }
    }
    // Resolve inherit(<custom-property>) to the inherited value of that custom
    // property (CSS Values 5 §inherit: inherit(<custom-property>) computes to
    // the inherited value of the named custom property). The inherited value
    // is the parent's computed value of the custom property.
    if value.lowercased().hasPrefix("inherit("), value.hasSuffix(")"),
       let openParen = value.firstIndex(of: "(") {
        let innerStart = value.index(after: openParen)
        let innerEnd = value.index(before: value.endIndex)
        let inner = String(value[innerStart..<innerEnd])
            .trimmingCharacters(in: .whitespaces)
        if let inherited = parentValues[inner] {
            value = inherited
        }
    }
    // A declaration's value keeps its leading whitespace; trim it so the
    // computed value is the bare value.
    return value
}

/// The math functions whose computed value the walk resolves (CSS Values 4
/// §math-functions). A value containing one of these (followed by an open
/// paren) computes to the function's resolved value.
func containsMathFunction(_ value: String) -> Bool {
    let lowered = value.lowercased()
    for name in ["acos", "asin", "atan2", "atan", "cos", "sin", "tan",
                 "sqrt", "pow", "log", "exp", "mod", "rem", "abs", "sign",
                 "round", "floor", "ceil", "hypot", "calc", "calc-mix",
                 "min", "max", "clamp", "progress"] {
        if let range = lowered.range(of: name + "(") {
            // The name must start at an identifier boundary (not part of a
            // longer name like my-abs()).
            let before = lowered.index(range.lowerBound, offsetBy: -1,
                                       limitedBy: lowered.startIndex)
            if before == nil
                || !(lowered[before!].isLetter || lowered[before!].isNumber
                     || lowered[before!] == "-" || lowered[before!] == "_") {
                return true
            }
        }
    }
    return false
}

/// The color component of a `background` shorthand declaration (CSS
/// Backgrounds 3 §background), as the components of a `background-color`
/// declaration, or nil when the shorthand's value is not a plain color. The
/// shorthand sets every background longhand; a computed-style assertion reads
/// `background-color`, so the walk expands the shorthand's color onto the
/// longhand. Only a value that is exactly one color (an ident, a hex, or a
/// color function) expands — a value with other background terms (an image,
/// a position) is left alone, since splitting the full shorthand grammar is
/// beyond what the conformance fixtures need.
/// The color and line-style of a `border` shorthand (CSS Borders 3 §border):
/// the value is a sequence of <line-width> | <line-style> | <color> terms in
/// any order. The color is the term that parses as a color; the style is the
/// term that is a line-style keyword. Returns (nil, nil) when the value is
/// not a border shorthand (too few terms, or no color and no style).
func borderShorthandColorStyle(_ declaration: Declaration)
    -> ([ComponentValue]?, [ComponentValue]?) {
    let significant = declaration.value.filter { component in
        if case .token(let token) = component, case .whitespace = token {
            return false
        }
        return true
    }
    guard significant.count >= 2 else { return (nil, nil) }
    let lineStyles: Set<String> = [
        "none", "hidden", "dotted", "dashed", "solid", "double", "groove",
        "ridge", "inset", "outset",
    ]
    var color: [ComponentValue]?
    var style: [ComponentValue]?
    for component in significant {
        let text = serialize(componentValues: [component])
            .trimmingCharacters(in: .whitespaces)
        if parseColor(text) != nil {
            color = [component]
        } else if lineStyles.contains(text.lowercased()) {
            style = [component]
        }
    }
    guard color != nil || style != nil else { return (nil, nil) }
    return (color, style)
}

func backgroundShorthandColor(_ declaration: Declaration) -> [ComponentValue]? {
    let significant = declaration.value.filter { component in
        if case .token(let token) = component, case .whitespace = token {
            return false
        }
        return true
    }
    guard significant.count == 1 else { return nil }
    // A single component that parses as a color: the shorthand's color.
    let text = serialize(componentValues: significant)
        .trimmingCharacters(in: .whitespaces)
    guard parseColor(text) != nil else { return nil }
    return significant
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
                              environment: MediaEnvironment = MediaEnvironment(),
                              mode: DocumentMode = .html,
                              scopeRoot: SelectorElement? = nil)
    -> [String: String] {
    // Flatten the stylesheet into cascade input declarations, keeping the
    // media gate and layer context.
    let all = cascadeDeclarations(rules, environment: environment)
    // The stylesheet's @namespace declarations (Selectors 4 §4): a selector's
    // namespace prefix resolves through them when the element's own namespace
    // declarations do not bind it.
    let namespaces = stylesheetNamespaceDeclarations(rules)
    // Filter to the declarations whose selector matches the element. A
    // declaration with no selector (the style attribute or a bare declaration
    // list) does not match an element by selector, so it is excluded here; a
    // caller that needs the style attribute resolves it separately.
    //
    // A declaration inside an @scope block carries its scope-start selector
    // (CSS Scoping 1 §scope-at-rule). Its `:scope` matches the element the
    // scope-start selector matches — the scope root. The caller that knows the
    // document tree (the WPT harness) resolves each declaration's scope-start
    // against the tree and passes the scope root in `scopeStart`; without it,
    // `:scope` falls back to matching a parentless element.
    let matching = all.filter { input in
        // A bare declaration (no selector) directly inside an @scope block
        // applies to the scope root's subtree (CSS Scoping 1 §scope-at-rule).
        // Handle it before the selector guard, which would reject it.
        if input.selector == nil {
            if let scopeStartText = input.scopeStart {
                // An explicit @scope (<selector>): the scope root is the element
                // the selector matches; the declaration applies to it and its
                // descendants.
                let root = scopeRoot ?? resolveScopeRoot(scopeStartText, element)
                guard let root else { return false }
                if element !== root && !isDescendant(of: root, element) {
                    return false
                }
                if let scopeEndText = input.scopeEnd, !scopeEndText.isEmpty,
                   let scopeEnd = parseSelector(scopeEndText),
                   crossesScopeEnd(scopeEnd, from: element, to: root) {
                    return false
                }
                return true
            }
            // An implicit @scope (empty scope-start): the scope root is the
            // parent of the @scope's location in the tree, which the harness
            // resolves (the <style>'s parent) and passes in `scopeRoot`. The
            // declaration applies to the scope root and its descendants.
            if let root = scopeRoot {
                return element === root || isDescendant(of: root, element)
            }
            return false
        }
        guard let selector = input.selector else { return false }
        // @scope containment (CSS Scoping 1 §scope-at-rule): a declaration
        // inside an @scope block applies only within the scope — the element
        // must be the scope root or a descendant of it, and no scope-end
        // element may sit between the scope root and the element. When the
        // scope-start resolves to nothing (no element in the element's
        // ancestor chain matches it), the scope is empty and the declaration
        // applies to nothing.
        if let scopeStartText = input.scopeStart, !scopeStartText.isEmpty {
            // A single @scope rule whose scope-start matches several elements
            // creates a scope per match (CSS Scoping 1 §scope-at-rule;
            // scope-evaluation: "Multiple scopes from same @scope-rule, only
            // one limited"): the declaration applies if the element is inside
            // ANY of those scopes. A harness-passed scopeRoot (an implicit
            // @scope's root) is the single scope to check.
            // A nested @scope whose from-selector uses :scope binds :scope to
            // the ENCLOSING scope's root (CSS Scoping 1 §scope-at-rule;
            // scope-evaluation: "Inner @scope with :scope in from-selector"):
            // the inner scope-start selector is resolved with the outer root
            // threaded in, so `:scope > .b` matches a .b that is a DIRECT
            // CHILD of the outer root. An element that is an ANCESTOR of the
            // outer root (not a descendant) does not match, so a nested scope
            // rooted above the outer scope stays out of it ("Nested scopes,
            // inner scoping root must be in the outer scope").
            let enclosingScopeRoot: SelectorElement? = {
                for outer in input.scopeChain.dropLast().reversed() {
                    if let root = resolveScopeRoot(outer.scopeStart, element) {
                        return root
                    }
                }
                return nil
            }()
            let candidates: [SelectorElement] = scopeRoot != nil
                ? [scopeRoot!]
                : resolveAllScopeRoots(scopeStartText, element,
                                       scopeRoot: enclosingScopeRoot)
            guard !candidates.isEmpty else { return false }
            // Nested scopes (CSS Scoping 1 §scope-at-rule; scope-evaluation:
            // "Nested scopes"): a declaration inside nested @scope blocks
            // applies only within EVERY enclosing scope. Each OUTER scope in
            // the chain must contain the element (the element is the outer
            // scope root or a descendant of it, with no outer scope-end
            // between).
            for outer in input.scopeChain.dropLast() {
                guard let outerRoot = resolveScopeRoot(outer.scopeStart,
                                                       element) else {
                    return false
                }
                if element !== outerRoot
                    && !isDescendant(of: outerRoot, element) {
                    return false
                }
                if let outerEndText = outer.scopeEnd,
                   !outerEndText.isEmpty,
                   let outerEnd = parseSelector(outerEndText),
                   crossesScopeEnd(outerEnd, from: element, to: outerRoot) {
                    return false
                }
            }
            // The element is in scope if ANY candidate scope root contains it:
            // the element is the root or a descendant of it, the root is
            // matched by the selector only when the selector's subject uses
            // :scope (CSS Scoping 1 §scope-at-rule; scope-evaluation: "Scope
            // can not match its own root without :scope"), no scope-end element
            // sits between the root and the element, and the selector matches
            // the element with :scope bound to that root.
            for root in candidates {
                if element !== root && !isDescendant(of: root, element) {
                    continue
                }
                // The inner scope root must be INSIDE the enclosing scope
                // (CSS Scoping 1 §scope-at-rule; scope-evaluation: "Nested
                // scopes, inner scoping root must be in the outer scope"): a
                // nested @scope rooted at an ANCESTOR of the outer scope root
                // (or outside it) is not in the outer scope, so its
                // declarations do not apply within the outer scope.
                if let outerRoot = enclosingScopeRoot,
                   root !== outerRoot,
                   !isDescendant(of: outerRoot, root) {
                    continue
                }
                if element === root && !selectorSubjectUsesScope(selector) {
                    continue
                }
                if let scopeEndText = input.scopeEnd,
                   !scopeEndText.isEmpty,
                   let scopeEnd = parseSelector(scopeEndText),
                   crossesScopeEnd(scopeEnd, from: element, to: root) {
                    continue
                }
                // A relative selector (a leading combinator) inside @scope is
                // relative to the scope root: the element matches the
                // selector's subject compound, and the leading combinator
                // relates the element to the scope root (`> span` a direct
                // child, ` span` a descendant, `+`/`~` a following sibling).
                if selectorHasLeadingCombinator(selector),
                   case .sequence(let compounds, let combinators) = selector {
                    let leading = combinators[0]
                    guard matchesCompound(
                        compounds[compounds.count - 1], element,
                        scopeRoot: root, namespaces: namespaces) else {
                        continue
                    }
                    switch leading {
                    case .child:
                        if element.parentElement === root { return true }
                    case .descendant:
                        if isDescendant(of: root, element) { return true }
                    case .nextSibling:
                        if element.previousElementSibling === root {
                            return true
                        }
                    case .subsequentSibling:
                        var sibling = root.nextElementSibling
                        while let s = sibling {
                            if s === element { return true }
                            sibling = s.nextElementSibling
                        }
                    }
                    continue
                }
                if matches(selector, element, mode: mode, scopeRoot: root,
                           namespaces: namespaces) {
                    return true
                }
            }
            return false
        }
        return matches(selector, element, mode: mode, scopeRoot: scopeRoot,
                       namespaces: namespaces)
    }
    // Resolve the computed values with the inheritance walk. The element's
    // attributes drive attr() resolution (a declaration whose attribute the
    // element does not carry resolves to its fallback value).
    return inheritedValues(parent: parent, declarations: matching,
                           attributes: element.attributes)
}

/// Resolve ALL scope-start roots: every element matching the scope-start
/// selector that is the cascade element itself or an ancestor of it, nearest
/// first. A single @scope rule whose scope-start matches several elements
/// creates a scope per match (CSS Scoping 1 §scope-at-rule; scope-evaluation:
/// "Multiple scopes from same @scope-rule, only one limited"); an element is
/// in scope if it is inside ANY of them.
func resolveAllScopeRoots(_ scopeStartText: String,
                          _ element: SelectorElement,
                          scopeRoot: SelectorElement? = nil) -> [SelectorElement] {
    // A nested @scope whose from-selector uses :scope binds :scope to the
    // enclosing scope's root: the inner scope-start selector is resolved with
    // the outer root threaded in, so `:scope > .b` matches a .b that is a
    // child of the outer root (and an ancestor of the outer root does not
    // match, keeping a scope rooted above the outer scope out of it).
    guard let selector = parseSelector(scopeStartText) else { return [] }
    var roots: [SelectorElement] = []
    if matches(selector, element, scopeRoot: scopeRoot) {
        roots.append(element)
    }
    var ancestor = element.parentElement
    while let current = ancestor {
        if matches(selector, current, scopeRoot: scopeRoot) {
            roots.append(current)
        }
        ancestor = current.parentElement
    }
    return roots
}

/// Resolve a scope-start selector's root: the element matching the
/// scope-start selector text, or nil when it parses to nothing or matches
/// nothing. The scope-start text comes from the @scope prelude (a selector
/// or selector list); matching it against the element itself finds the scope
/// root when the element is the scope start, and the walk up the parent chain
/// finds an enclosing scope root.
func resolveScopeRoot(_ scopeStartText: String,
                      _ element: SelectorElement) -> SelectorElement? {
    guard let selector = parseSelector(scopeStartText) else { return nil }
    // The scope root is the element the scope-start selector matches. The
    // element the cascade resolves may itself be the scope root (a direct
    // match) or live inside the scope (an ancestor matches).
    if matches(selector, element) { return element }
    var ancestor = element.parentElement
    while let current = ancestor {
        if matches(selector, current) { return current }
        ancestor = current.parentElement
    }
    return nil
}

/// Whether `element` is a descendant of `root` (not the root itself).
func isDescendant(of root: SelectorElement, _ element: SelectorElement) -> Bool {
    var ancestor = element.parentElement
    while let current = ancestor {
        if current === root { return true }
        ancestor = current.parentElement
    }
    return false
}

/// Whether a selector's subject uses `:scope`. The subject is the leftmost
/// compound of a selector sequence (the compound that names the element the
/// selector matches); for a selector list, it is true when any item's subject
/// uses `:scope`. A scope rule matches the scope root itself only when its
/// subject uses `:scope` (CSS Scoping 1 §scope-at-rule).
func selectorSubjectUsesScope(_ selector: Selector) -> Bool {
    switch selector {
    case .sequence(let compounds, _):
        guard let subject = compounds.first else { return false }
        return subject.simples.contains { simple in
            simple.pseudoClasses.contains { $0.name.lowercased() == "scope" }
        }
    case .list(let items):
        return items.contains { selectorSubjectUsesScope($0) }
    }
}

/// Whether a selector is a relative selector with a leading combinator (a
/// sequence whose compound count equals its combinator count: the leading
/// combinator has no compound before it). A selector inside an @scope block
/// written with a leading combinator (`> span`) is relative to the scope root
/// (CSS Scoping 1 §scope-at-rule).
func selectorHasLeadingCombinator(_ selector: Selector) -> Bool {
    switch selector {
    case .sequence(let compounds, let combinators):
        return !combinators.isEmpty && compounds.count == combinators.count
    case .list(let items):
        return items.contains { selectorHasLeadingCombinator($0) }
    }
}

/// Whether a scope-end element sits on the path from `element` up to (and
/// including) the scope `root`: the scope ends at the scope-end element, so
/// the declaration does not apply to the element or anything below a
/// scope-end match inside the scope. The scope root is threaded as the match's
/// `scopeRoot`, so a `:scope` scope-end matches the scope root itself (CSS
/// Scoping 1 §scope-at-rule; scope-evaluation: "Scope with no elements").
func crossesScopeEnd(_ scopeEnd: Selector, from element: SelectorElement,
                     to root: SelectorElement) -> Bool {
    var current: SelectorElement? = element
    while let node = current {
        if matches(scopeEnd, node, scopeRoot: root) { return true }
        if node === root { return false }
        current = node.parentElement
    }
    return false
}

// MARK: - The if() function (CSS Values 5 §if())

/// Whether a declaration's value contains an `if(` function component.
func declarationContainsIf(_ declaration: Declaration) -> Bool {
    declaration.value.contains { component in
        if case .function(let function) = component,
           function.name.lowercased() == "if" {
            return true
        }
        return false
    }
}

/// The components of a declaration's value with the whitespace between
/// components dropped (a serialized value has no semantic whitespace).
func significantComponents(_ values: [ComponentValue]) -> [ComponentValue] {
    values.filter { component in
        if case .token(let token) = component, case .whitespace = token {
            return false
        }
        return true
    }
}

/// Resolve a declaration that contains an `if()` function (CSS Values 5 §if())
/// against the element's computed custom properties, returning the value
/// components of the branch the condition selects, or nil when the
/// declaration is invalid at computed-value time (no branch matches and there
/// is no `else`).
///
/// The `if()` grammar handled here is the one the conformance fixtures use:
/// `if(<condition>: <branch>; else: <branch>)`, where the condition is a
/// `style(--x: <value>)` query and `<value>` is a number, dimension, or ident
/// compared against the element's computed `--x` (a custom property's
/// computed value is its specified value with whitespace trimmed). Only a
/// single top-level `if()` per declaration is resolved; the branch components
/// are returned as the declaration's new value.
func ifBranchSelected(_ declaration: Declaration,
                      customProperties: [String: String])
    -> [ComponentValue]? {
    guard let ifFunction = declaration.value.compactMap({ component in
        if case .function(let function) = component,
           function.name.lowercased() == "if" {
            return function
        }
        return nil
    }).first else { return nil }
    // Split the function's arguments on the top-level semicolon(s): the
    // condition branch comes first, an optional `else: <branch>` after.
    var branches: [[ComponentValue]] = [[]]
    for component in ifFunction.value {
        if case .token(let token) = component, case .semicolon = token {
            branches.append([])
            continue
        }
        branches[branches.count - 1].append(component)
    }
    // The first branch is the condition's branch: `style(--x: 1000): red`.
    // The branch is everything after the condition's colon; the condition is
    // the `style(...)` function before it.
    guard let first = branches.first else { return nil }
    var conditionComponents: [ComponentValue] = []
    var branchComponents: [ComponentValue] = []
    var seenColon = false
    for component in first {
        if case .token(let token) = component, case .colon = token,
           !seenColon {
            seenColon = true
            continue
        }
        if seenColon {
            branchComponents.append(component)
        } else {
            conditionComponents.append(component)
        }
    }
    guard seenColon else { return nil }
    // Evaluate the condition: a `style(--x: <value>)` query. The condition is
    // true when the element's computed `--x` equals the query value.
    guard let styleFunction = conditionComponents.compactMap({ component in
        if case .function(let function) = component,
           function.name.lowercased() == "style" {
            return function
        }
        return nil
    }).first else { return nil }
    // The style() arguments: `--x: <value>` — a custom property name, a
    // colon, then the value.
    var propertyName: String?
    var valueComponents: [ComponentValue] = []
    var seenStyleColon = false
    for component in significantComponents(styleFunction.value) {
        if case .token(let token) = component, case .colon = token,
           !seenStyleColon {
            seenStyleColon = true
            continue
        }
        if seenStyleColon {
            valueComponents.append(component)
        } else if case .token(let token) = component,
                  case .ident(let name) = token, name.hasPrefix("--") {
            propertyName = name
        }
    }
    guard let name = propertyName,
          let computed = customProperties[name] else {
        // A query for a property the element does not declare: the condition
        // is false (the query value does not match the empty computed value).
        return selectElseBranch(branches: branches, first: first)
    }
    let queryText = serialize(componentValues: valueComponents)
        .trimmingCharacters(in: .whitespaces)
    if queryText == computed.trimmingCharacters(in: .whitespaces) {
        // The condition passes: the first branch is the value.
        return branchComponents
    }
    return selectElseBranch(branches: branches, first: first)
}

/// The else branch of an `if()`: the branch after the `else:` prefix, or nil
/// when there is no else (the declaration is invalid at computed-value time).
func selectElseBranch(branches: [[ComponentValue]], first: [ComponentValue])
    -> [ComponentValue]? {
    // A branch after the first is `else: <branch>`; take its components after
    // the `else:` colon.
    for branch in branches.dropFirst() {
        let components = significantComponents(branch)
        // The `else` ident and the colon, then the branch value.
        var index = 0
        if index < components.count,
           case .token(let token) = components[index],
           case .ident(let name) = token, name.lowercased() == "else" {
            index += 1
        }
        if index < components.count,
           case .token(let token) = components[index],
           case .colon = token {
            index += 1
        }
        return Array(components[index...])
    }
    return nil
}

/// Resolve the em/rem dimensions in `text` to px at the element's font size
/// (CSS Values 4 §em): an em is the element's own font size, so `2em` at an
/// 18px font computes to `36px`. Only whole dimensions at identifier
/// boundaries change — a dimension inside a string is content, and text that
/// only looks like a dimension (test-1em) stays as it is. A rem resolves the
/// same way here (the root font size is the element's font size in the
/// cascade's single-element resolution); the harness resolves rem against the
/// document's root size for the value cases.
func resolveFontRelativeUnits(_ text: String, pxPerEm: Double) -> String {
    let chars = Array(text)
    func partOfName(_ c: Character?) -> Bool {
        guard let c, c.isASCII else { return false }
        return c.isLetter || c.isNumber || c == "_" || c == "-"
    }
    var out: [Character] = []
    out.reserveCapacity(chars.count)
    var i = 0
    while i < chars.count {
        let c = chars[i]
        if c == "\"" || c == "'" {
            // A string: copy it verbatim.
            let quote = c
            out.append(c)
            i += 1
            while i < chars.count {
                out.append(chars[i])
                if chars[i] == "\\" && i + 1 < chars.count {
                    out.append(chars[i + 1])
                    i += 2
                    continue
                }
                if chars[i] == quote { i += 1; break }
                i += 1
            }
            continue
        }
        // A dimension: a number followed by `em` or `rem` at a word boundary.
        if c.isNumber || c == "." || ((c == "+" || c == "-")
            && i + 1 < chars.count && chars[i + 1].isNumber) {
            let start = i
            i += 1
            while i < chars.count, chars[i].isNumber || chars[i] == "." {
                i += 1
            }
            // A trailing `rem` or `em`? The boundary is the character before
            // the NUMBER's start (not before the unit): `2em` is a dimension,
            // but `test-1em` (the `1` part of a name) is not.
            if i + 2 < chars.count, chars[i] == "r", chars[i + 1] == "e",
               chars[i + 2] == "m",
               !partOfName(start > 0 ? chars[start - 1] : nil),
               (i + 3 >= chars.count || !partOfName(chars[i + 3])) {
                if let number = Double(String(chars[start..<i])),
                   number.isFinite {
                    let px = number * pxPerEm
                    out.append(contentsOf: formatComputedPx(px))
                    i += 3
                    continue
                }
            }
            if i + 1 < chars.count, chars[i] == "e", chars[i + 1] == "m",
               !partOfName(start > 0 ? chars[start - 1] : nil),
               (i + 2 >= chars.count || !partOfName(chars[i + 2])) {
                if let number = Double(String(chars[start..<i])),
                   number.isFinite {
                    let px = number * pxPerEm
                    out.append(contentsOf: formatComputedPx(px))
                    i += 2
                    continue
                }
            }
            // Not a font-relative dimension: copy the number verbatim.
            out.append(contentsOf: chars[start..<i])
            continue
        }
        out.append(c)
        i += 1
    }
    return String(out)
}

/// The px value of a resolved font-relative dimension: an integer when the
/// value is whole (`36px`), otherwise the shortest decimal that round-trips.
func formatComputedPx(_ value: Double) -> [Character] {
    if value == value.rounded(), abs(value) < 1e15 {
        return Array("\(Int(value))px")
    }
    // Shortest decimal that round-trips.
    for digits in 1...6 {
        let text = String(format: "%.\(digits)g", value)
        if let parsed = Double(text), parsed == value {
            return Array(text + "px")
        }
    }
    return Array(String(value) + "px")
}

/// The absolute length units whose computed value resolves to px at 96dpi
/// (CSS Values 3 §4.3). The keys are the unit spellings; `mediaUnitToPixels`
/// holds the conversion (a q is a quarter of a millimetre).
let absoluteLengthUnits: [String] = ["cm", "mm", "q", "in", "pc", "pt"]

/// Resolve the absolute length units (cm, mm, q, in, pc, pt) in a computed
/// value to px at 96dpi (CSS Values 3 §4.3). A dimension is a number followed
/// by one of these units at a word boundary; the boundary is the character
/// before the NUMBER's start, so `2in` converts but `test-1in` (the `1` part
/// of a name) does not. A dimension inside a string stays verbatim. The
/// relative units (em, rem) and percentages are left untouched — em/rem
/// resolve against the font size elsewhere, and a percentage needs the
/// container (a layout read).
func resolveAbsoluteUnits(_ text: String) -> String {
    let chars = Array(text)
    func partOfName(_ c: Character?) -> Bool {
        guard let c, c.isASCII else { return false }
        return c.isLetter || c.isNumber || c == "_" || c == "-"
    }
    var out: [Character] = []
    out.reserveCapacity(chars.count)
    var i = 0
    while i < chars.count {
        let c = chars[i]
        if c == "\"" || c == "'" {
            // A string: copy it verbatim.
            let quote = c
            out.append(c)
            i += 1
            while i < chars.count {
                out.append(chars[i])
                if chars[i] == "\\" && i + 1 < chars.count {
                    out.append(chars[i + 1])
                    i += 2
                    continue
                }
                if chars[i] == quote { i += 1; break }
                i += 1
            }
            continue
        }
        // A dimension: a number followed by an absolute unit at a word
        // boundary.
        if c.isNumber || c == "." || ((c == "+" || c == "-")
            && i + 1 < chars.count && chars[i + 1].isNumber) {
            let start = i
            i += 1
            while i < chars.count, chars[i].isNumber || chars[i] == "." {
                i += 1
            }
            // Try each absolute unit at this position. The boundary is the
            // character before the NUMBER's start, and the character after
            // the unit must not continue a name.
            var matched = false
            if !partOfName(start > 0 ? chars[start - 1] : nil) {
                for unit in absoluteLengthUnits {
                    let unitChars = Array(unit)
                    if i + unitChars.count <= chars.count,
                       Array(chars[i..<(i + unitChars.count)]) == unitChars,
                       (i + unitChars.count >= chars.count
                           || !partOfName(chars[i + unitChars.count])) {
                        if let number = Double(String(chars[start..<i])),
                           number.isFinite {
                            let px = number * mediaUnitToPixels(unit)
                            out.append(contentsOf: formatComputedPx(px))
                            i += unitChars.count
                            matched = true
                        }
                        break
                    }
                }
            }
            if matched { continue }
            // Not an absolute dimension: copy the number verbatim.
            out.append(contentsOf: chars[start..<i])
            continue
        }
        out.append(c)
        i += 1
    }
    return String(out)
}
