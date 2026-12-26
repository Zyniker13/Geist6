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

/// One declaration's place in the cascade: the declaration itself plus the
/// context the sort needs (its origin, the layer it came from, the specificity
/// of the rule that carried it, and its order of appearance). A `nil` layer is
/// the unlayered (anonymous top-level) bucket; a `nil` specificity is the
/// lowest (an element's own declarations, e.g. from the style attribute, have
/// no selector specificity).
public struct CascadeInputDeclaration: Sendable {
    public var declaration: Declaration
    /// The declaration's base origin, before importance is applied.
    public var origin: CascadeOrigin
    /// The name of the layer the declaration came from, or nil for the
    /// unlayered bucket.
    public var layer: String?
    /// The specificity of the rule that carried the declaration, or nil when
    /// the declaration has no selector (e.g. the style attribute).
    public var specificity: Specificity?
    /// The declaration's order of appearance (its position in the source the
    /// caller walked).
    public var order: Int

    public init(declaration: Declaration, origin: CascadeOrigin,
                layer: String?, specificity: Specificity?, order: Int) {
        self.declaration = declaration
        self.origin = origin
        self.layer = layer
        self.specificity = specificity
        self.order = order
    }
}

/// The layer-order key for one declaration within its importance class. The
/// layer order depends on importance (Cascade 5 §6.4, and the WPT layer-basic
/// and layer-important fixtures):
///
/// - NORMAL declarations: an unlayered declaration beats any layered one, and
///   a LATER-declared layer beats an earlier one (layer-basic B4: `@layer A`
///   red then `@layer B` green — green wins; D1: `@layer A` red then an
///   anonymous layer green — green wins). So the unlayered bucket is last and
///   a larger first-appearance index sorts later.
/// - !important declarations: the order is REVERSED — an unlayered declaration
///   loses to any layered one, and an EARLIER-declared layer beats a later one
///   (layer-important: unlayered `green !important` first, then `@layer` red
///   !important — the layered one wins). So the unlayered bucket is first and
///   a smaller first-appearance index sorts later.
///
/// `layerFirstOrder` maps each layer name to its first-appearance index (the
/// caller supplies it; a layer it does not contain ranks as if declared last).
func cascadeLayerRank(layer: String?, important: Bool,
                      layerFirstOrder: [String: Int]) -> Int {
    guard let layer = layer else {
        // The unlayered bucket: last for normal, first for important.
        return important ? 0 : Int.max
    }
    let firstOrder = layerFirstOrder[layer] ?? Int.max
    if important {
        // Reversed: an earlier-declared layer wins, so a smaller
        // first-appearance index sorts later (negated).
        return -firstOrder
    }
    // Normal: a later-declared layer wins, so a larger first-appearance index
    // sorts later.
    return firstOrder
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
/// - layerRank: the layer order within the importance class (above).
/// - specificity: the rule's specificity; nil (no selector) sorts lowest.
/// - order: the order of appearance, the final tie-break.
func cascadeKey(_ input: CascadeInputDeclaration,
                layerFirstOrder: [String: Int]) -> (Int, CascadeOrigin, Int, Specificity?, Int) {
    let importanceClass = input.declaration.important ? 1 : 0
    let origin = CascadeOrigin.origin(input.origin,
                                      important: input.declaration.important)
    let layerRank = cascadeLayerRank(layer: input.layer,
                                     important: input.declaration.important,
                                     layerFirstOrder: layerFirstOrder)
    return (importanceClass, origin, layerRank, input.specificity, input.order)
}

private func < (lhs: (Int, CascadeOrigin, Int, Specificity?, Int),
               rhs: (Int, CascadeOrigin, Int, Specificity?, Int)) -> Bool {
    if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
    if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
    if lhs.2 != rhs.2 { return lhs.2 < rhs.2 }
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
