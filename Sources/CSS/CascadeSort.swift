// The cascade sort (Cascade 5 §6.4): ordering the declarations that apply to
// an element by origin and importance, context, the style attribute, layers,
// specificity, and order of appearance. The sort is a pure function over a
// list of CascadeInputDeclaration — it reads no DOM and no stylesheet model,
// so a caller supplies the origin, layer, specificity, and order of each
// declaration and takes the last element as the winner.
//
// The sort key is the cascade-sorting order of Cascade 5 §6.4, encoded as a
// tuple compared in the order the spec lists the criteria. Two rules from the
// spec and the WPT css-cascade fixtures shape the encoding:
//
// - Importance crosses origins: an !important declaration beats a normal one
//   from a lower origin, and the important declarations sort after the normal
//   ones. The WPT important-vs-inline cases pin that an author !important
//   declaration beats an inline-style normal one.
// - Layer order depends on importance (WPT layer-basic and layer-important):
//   for NORMAL declarations the unlayered bucket is last (an unlayered
//   declaration beats any layered one), while for !important declarations the
//   layer order is REVERSED (a later-declared layer beats an earlier one, and
//   the unlayered bucket is first).

import Foundation

/// The cascade origins, ordered from the lowest-priority origin to the
/// highest (Cascade 5 §6.4). The `transition` and `animation` origins sit
/// above everything (they override the author origin) but below the cascade's
/// !important declarations of the same origin; they are listed here in their
/// cascade position.
public enum CascadeOrigin: Int, Sendable, Comparable {
    /// The user-agent origin: the browser's default stylesheet.
    case userAgent
    /// The user origin: the user's stylesheet.
    case user
    /// The author origin: the page's stylesheet.
    case author
    /// The animation origin: declarations from CSS animations.
    case animation
    /// The transition origin: declarations from CSS transitions.
    case transition
    /// The style-attribute origin: the element's `style` attribute.
    case style
    /// The UA !important origin: a user-agent !important declaration.
    case userAgentImportant
    /// The user !important origin: a user !important declaration.
    case userImportant
    /// The author !important origin: an author !important declaration.
    case authorImportant
    /// The animation !important origin: an animation !important declaration.
    case animationImportant
    /// The transition !important origin: a transition !important declaration.
    case transitionImportant
    /// The style-attribute !important origin: an inline !important declaration.
    case styleImportant

    public static func < (lhs: CascadeOrigin, rhs: CascadeOrigin) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// The origin of a declaration with the given importance, given its base
    /// origin (the origin before importance is applied). !important
    /// declarations map to the matching !important origin.
    static func origin(_ base: CascadeOrigin, important: Bool) -> CascadeOrigin {
        guard important else { return base }
        switch base {
        case .userAgent: return .userAgentImportant
        case .user: return .userImportant
        case .author: return .authorImportant
        case .animation: return .animationImportant
        case .transition: return .transitionImportant
        case .style: return .styleImportant
        case .userAgentImportant, .userImportant, .authorImportant,
             .animationImportant, .transitionImportant, .styleImportant:
            return base
        }
    }
}

/// A layer's place in the cascade layer tree (Cascade 5 §6.4). A layer is
/// identified by its path of names from the root (an empty path is the
/// unlayered bucket), its depth (the number of names), and its first-appearance
/// order (the order the layer was first declared in).
///
/// The layer order depends on importance (Cascade 5 §6.4, and the WPT
/// layer-basic and layer-important fixtures):
///
/// - NORMAL declarations: a parent layer's declarations beat its nested
///   child's (layer-basic B5: `@layer A { green; @layer A { red; } }` — green
///   in the parent A wins over red in the child A.A), and among equal-depth
///   (sibling) layers a LATER-declared layer wins (layer-basic B4: `@layer A`
///   red then `@layer B` green — green wins). The unlayered bucket is last.
/// - !important declarations: the order is REVERSED — a nested child beats its
///   parent, an earlier-declared sibling beats a later one, and the unlayered
///   bucket is first (layer-important).
///
/// The sort compares layers by (depth, firstOrder): depth dominates (a
/// shallower/parent layer wins for normal), then firstOrder (a later-declared
/// sibling wins for normal), reversed for important.
public struct CascadeLayer: Sendable, Equatable, Hashable {
    /// The layer's path of names from the root. Empty for the unlayered bucket.
    public var names: [String]
    /// The layer's depth (the number of names in its path).
    public var depth: Int
    /// The layer's first-appearance order (the order it was first declared in).
    public var firstOrder: Int

    public init(names: [String], depth: Int, firstOrder: Int) {
        self.names = names
        self.depth = depth
        self.firstOrder = firstOrder
    }

    /// The unlayered bucket: an empty path at depth 0.
    public static var unlayered: CascadeLayer {
        CascadeLayer(names: [], depth: 0, firstOrder: 0)
    }
}

/// A single layer name constructs a top-level layer (depth 1) with the given
/// first-appearance order supplied by the caller's `layerFirstOrder` map. This
/// keeps the existing `layer: "name"` call sites working; the sort looks the
/// name's firstOrder up in the map.
extension CascadeLayer: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) {
        // A bare name is a top-level layer; its firstOrder is resolved by the
        // sort from the layerFirstOrder map (a name not in the map ranks as if
        // declared last).
        self.names = [value]
        self.depth = 1
        self.firstOrder = -1  // sentinel: resolved from the map by name
    }
}

public struct CascadeInputDeclaration: Sendable {
    public var declaration: Declaration
    /// The declaration's base origin, before importance is applied.
    public var origin: CascadeOrigin
    /// The layer the declaration came from, or nil for the unlayered bucket.
    public var layer: CascadeLayer?
    /// The specificity of the rule that carried the declaration, or nil when
    /// the declaration has no selector (e.g. the style attribute).
    public var specificity: Specificity?
    /// The declaration's order of appearance (its position in the source the
    /// caller walked).
    public var order: Int
    /// The selector of the rule that carried the declaration, or nil when the
    /// declaration has no selector (e.g. the style attribute or a bare
    /// declaration list). Element-level cascade resolution matches this
    /// selector against the element (Selectors 4 §3); the pure sort does not
    /// need it, so it is optional and defaults to nil.
    public var selector: Selector?
    /// The identity of the rule that carried the declaration, so the cascade
    /// can group the declarations of one rule together for the `revert-rule`
    /// rollback (Cascade 5 §6.4): declarations from the same qualified rule
    /// share a rule id, and a `revert-rule` declaration rolls back the
    /// declarations before it in the same rule. nil when the declaration has
    /// no rule (the style attribute or a bare declaration list).
    public var ruleID: Int?
    /// The scope-start selector of the innermost `@scope (...)` block that
    /// encloses the declaration (CSS Scoping 1 §scope-at-rule), or nil when
    /// no @scope encloses it. The element-level cascade matches `:scope`
    /// against the element the scope-start selector matches, and the
    /// declaration applies only within the scope (between the scope-start
    /// and the scope-end elements).
    public var scopeStart: String?
    /// The scope-end selector of the same @scope block, or nil when the block
    /// has no `to <scope-end>` part. The declaration applies only to elements
    /// inside the scope root (the element the scope-start matches), and does
    /// not apply past the scope-end element (the element the scope-end
    /// matches).
    public var scopeEnd: String?
    /// The full chain of enclosing `@scope (...)` blocks, outermost first
    /// (CSS Scoping 1 §scope-at-rule). A declaration inside nested @scope
    /// blocks applies only within EVERY enclosing scope: the element must be
    /// inside the innermost scope root AND every outer scope root. nil or an
    /// empty chain means no @scope encloses the declaration. `scopeStart` /
    /// `scopeEnd` carry the innermost block for `:scope` matching; this chain
    /// carries the rest for containment.
    public var scopeChain: [(scopeStart: String, scopeEnd: String?)]

    public init(declaration: Declaration, origin: CascadeOrigin,
                layer: CascadeLayer?, specificity: Specificity?, order: Int,
                selector: Selector? = nil, ruleID: Int? = nil,
                scopeStart: String? = nil, scopeEnd: String? = nil,
                scopeChain: [(scopeStart: String, scopeEnd: String?)] = []) {
        self.declaration = declaration
        self.origin = origin
        self.layer = layer
        self.specificity = specificity
        self.order = order
        self.selector = selector
        self.ruleID = ruleID
        self.scopeStart = scopeStart
        self.scopeEnd = scopeEnd
        self.scopeChain = scopeChain
    }
}

/// The revert keyword a declaration's value is, or nil when the value is not
/// exactly `revert-rule` or `revert-layer` (Cascade 5 §6.4). A declaration
/// whose value is one of these keywords rolls the cascade back: `revert-rule`
/// rolls back to the previous rule (discarding the declarations before it in
/// the same rule), and `revert-layer` rolls back to the previous layer. The
/// value must be exactly the keyword — a value that contains it (e.g.
/// `calc(revert-rule)`) is not a revert declaration.
public func declarationRevertKeyword(_ declaration: Declaration) -> String? {
    // A declaration's value keeps its leading and trailing whitespace, so skip
    // the whitespace tokens and look at the single significant component.
    let significant = declaration.value.filter { component in
        if case .token(let token) = component, case .whitespace = token {
            return false
        }
        return true
    }
    // A revert declaration's value is a single ident token; anything else (a
    // function, a list, a dimension) is not a revert keyword.
    guard significant.count == 1, case .token(let token) = significant[0],
          case .ident(let name) = token else { return nil }
    let lower = name.lowercased()
    return (lower == "revert-rule" || lower == "revert-layer") ? lower : nil
}

/// The CSS-wide keyword a declaration's value is, or nil when the value is
/// not exactly one of `initial`, `inherit`, `unset`, `revert`, `revert-layer`,
/// or `revert-rule` (Cascade 5 §6.2). The value must be exactly the keyword —
/// a value that contains it (e.g. `calc(inherit)`) is not a CSS-wide keyword
/// declaration.
public func declarationCSSWideKeyword(_ declaration: Declaration) -> String? {
    let significant = declaration.value.filter { component in
        if case .token(let token) = component, case .whitespace = token {
            return false
        }
        return true
    }
    guard significant.count == 1, case .token(let token) = significant[0],
          case .ident(let name) = token else { return nil }
    let lower = name.lowercased()
    let keywords: Set<String> = ["initial", "inherit", "unset", "revert",
                                 "revert-layer", "revert-rule"]
    return keywords.contains(lower) ? lower : nil
}

/// The layer-order key for one declaration within its importance class. The
/// layer order depends on importance (Cascade 5 §6.4, and the WPT layer-basic
/// and layer-important fixtures):
///
/// - NORMAL declarations: a parent layer's declarations beat its nested
///   child's (layer-basic B5: `@layer A { green; @layer A { red; } }` — green
///   in the parent A wins over red in the child A.A), and among equal-depth
///   (sibling) layers a LATER-declared layer wins (layer-basic B4: `@layer A`
///   red then `@layer B` green — green wins). The unlayered bucket is last.
/// - !important declarations: the order is REVERSED — a nested child beats its
///   parent, an earlier-declared sibling beats a later one, and the unlayered
///   bucket is first (layer-important).
///
/// The sort compares layers by (depth, firstOrder): depth dominates (a
/// shallower/parent layer wins for normal), then firstOrder (a later-declared
/// sibling wins for normal), reversed for important. A `nil` layer is the
/// unlayered bucket. The `layerFirstOrder` map resolves a bare-name layer's
/// firstOrder (a `CascadeLayer` built from a string literal carries the
/// sentinel -1 and looks its name up here); a `CascadeLayer` built with an
/// explicit firstOrder is used as-is.
func cascadeLayerRank(layer: CascadeLayer?, important: Bool,
                      layerFirstOrder: [String: Int]) -> (Int, Int) {
    guard let layer = layer else {
        // The unlayered bucket: last for normal, first for important. For
        // important its rank is below every layered layer's (a layered layer's
        // rank is -firstOrder, and firstOrder >= 0, so -firstOrder <= 0; the
        // unlayered bucket's rank is Int.min, below all of them).
        return important ? (Int.min, 0) : (Int.max, Int.max)
    }
    // Resolve a bare-name layer's firstOrder from the map; an explicit
    // firstOrder (not the sentinel) is used as-is.
    let firstOrder: Int
    if layer.firstOrder == -1, let name = layer.names.last {
        firstOrder = layerFirstOrder[name] ?? Int.max
    } else {
        firstOrder = layer.firstOrder
    }
    if important {
        // Reversed: a deeper (nested) layer wins and an earlier-declared
        // sibling wins. The post-order index already encodes the tree
        // structure (a layer's index is above its descendants'), so the
        // reversed order is simply the negated index: an earlier index sorts
        // later (wins) for important. The unlayered bucket is FIRST (loses):
        // its rank is below every layered layer's, so it sorts first.
        return (-firstOrder, 0)
    }
    // Normal: a layer's post-order index is its rank — a layer's index is
    // above all of its descendants' (the ancestor beats the descendant) and
    // among unrelated layers it follows declaration order (a later-declared
    // cousin wins). A larger index sorts later (wins).
    return (firstOrder, 0)
}

/// The cascade-sort key of one declaration, compared in the order Cascade 5
/// §6.4 lists the criteria. The last element of `cascadeSorted` is the winner.
///
/// The key is (importanceClass, origin, layerRank, specificity, order):
/// - importanceClass: 0 for normal, 1 for !important, so important declarations
///   sort after normal ones and cross origins.
/// - origin: the cascade origin (with importance folded in by the caller via
///   `CascadeOrigin.origin(_:important:)` is NOT applied here — the key uses
///   the base origin plus the importance class, which is equivalent and keeps
///   the origin comparison independent of the importance class).
/// - layerRank: the layer order within the importance class (above), a
///   (depthRank, firstOrder) pair.
/// - specificity: the rule's specificity; nil (no selector) sorts lowest.
/// - order: the order of appearance, the final tie-break.
func cascadeKey(_ input: CascadeInputDeclaration,
                layerFirstOrder: [String: Int]) -> (Int, CascadeOrigin, (Int, Int), Specificity?, Int) {
    let importanceClass = input.declaration.important ? 1 : 0
    let origin = CascadeOrigin.origin(input.origin,
                                      important: input.declaration.important)
    let layerRank = cascadeLayerRank(layer: input.layer,
                                     important: input.declaration.important,
                                     layerFirstOrder: layerFirstOrder)
    return (importanceClass, origin, layerRank, input.specificity, input.order)
}

private func < (lhs: (Int, CascadeOrigin, (Int, Int), Specificity?, Int),
               rhs: (Int, CascadeOrigin, (Int, Int), Specificity?, Int)) -> Bool {
    if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
    if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
    // The layer rank is a (depthRank, firstOrder) pair: depth dominates, then
    // firstOrder.
    if lhs.2.0 != rhs.2.0 { return lhs.2.0 < rhs.2.0 }
    if lhs.2.1 != rhs.2.1 { return lhs.2.1 < rhs.2.1 }
    // A nil specificity (no selector) sorts below any specificity.
    switch (lhs.3, rhs.3) {
    case (nil, nil): break
    case (nil, .some): return true
    case (.some, nil): return false
    case (.some(let l), .some(let r)):
        if l != r { return l < r }
    }
    return lhs.4 < rhs.4
}

/// Sort the declarations into cascade order: the last element is the winning
/// declaration for the property (or, when the list mixes properties, the
/// highest-priority declaration of each). `layerFirstOrder` maps each layer
/// name to its first-appearance order; a caller that does not track layers
/// passes an empty dictionary (every layer then ranks equally).
///
/// The sort is stable in the sense that equal keys keep their relative order;
/// the `order` field is the authoritative tie-break, so the result does not
/// depend on the input order except through `order`.
public func cascadeSorted(_ inputs: [CascadeInputDeclaration],
                          layerFirstOrder: [String: Int] = [:])
    -> [CascadeInputDeclaration] {
    return inputs.sorted {
        cascadeKey($0, layerFirstOrder: layerFirstOrder)
            < cascadeKey($1, layerFirstOrder: layerFirstOrder)
    }
}

/// The winning declaration of a cascade-sorted list, or nil when the list is
/// empty. A caller sorts the declarations that apply to one element and one
/// property, then takes the last.
public func cascadeWinner(_ inputs: [CascadeInputDeclaration],
                          layerFirstOrder: [String: Int] = [:])
    -> CascadeInputDeclaration? {
    cascadeSorted(inputs, layerFirstOrder: layerFirstOrder).last
}
