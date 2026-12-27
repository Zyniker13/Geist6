// The cascade wiring (Cascade 5 §6): walking a parsed stylesheet into the
// cascade input declarations the sort consumes. The walker flattens the rule
// tree (qualified rules, @layer blocks, @media blocks, nested rules) into one
// list of CascadeInputDeclaration, tracking the current layer, resolving each
// qualified rule's selector to its specificity, and emitting one declaration
// per declaration with its order of appearance. A declaration inside an
// @media block is emitted only when the media query matches the environment;
// an unmatched @media contributes nothing.
//
// The walker is the bridge between the parsed rule tree (Parser.parseStyleSheet)
// and the pure cascade sort (CascadeSort.swift). It does not read the DOM or
// match selectors against elements; it only resolves specificity and tracks
// layer/media context. A caller that wants to resolve the cascade for a
// specific element filters the result by selector matching (SelectorMatcher)
// and then takes the cascadeWinner.

import Foundation

/// Walk a parsed stylesheet into cascade input declarations. The walker
/// tracks the current layer (an @layer block sets it for its contents),
/// resolves each qualified rule's selector to its specificity, and emits one
/// CascadeInputDeclaration per declaration with its order of appearance. A
/// declaration inside an @media block is emitted only when the media query
/// matches the environment; an unmatched @media contributes nothing.
///
/// The `environment` is the media environment against which @media queries are
/// evaluated. A caller that does not care about media queries passes the
/// default environment (1024x768, screen, no-preference).
///
/// The walker does not match selectors against elements; it only resolves
/// specificity and tracks layer/media context. A caller that wants to resolve
/// the cascade for a specific element filters the result by selector matching
/// (SelectorMatcher) and then takes the cascadeWinner.
public func cascadeDeclarations(_ rules: [Rule],
                                environment: MediaEnvironment = MediaEnvironment())
    -> [CascadeInputDeclaration] {
    var walker = CascadeWalker(environment: environment)
    return walker.walk(rules)
}

/// The internal walker state: the current layer stack, the media-query gate,
/// the order counter, and the layer first-appearance map.
struct CascadeWalker {
    var environment: MediaEnvironment
    /// The current layer PATH stack. Each entry is the layer name at that
    /// depth, or nil for an anonymous layer at that depth. The stack starts
    /// with one nil (the unlayered bucket); entering an @layer block pushes the
    /// block's name (or a unique anonymous marker for an anonymous block), so
    /// the stack depth is the current layer's depth and the stack contents are
    /// its path.
    ///
    /// An anonymous `@layer { }` block is a DISTINCT layer each time it is
    /// declared (Cascade 5 §6.4): `@layer { } @layer { }` creates two separate
    /// anonymous layers, ordered by declaration. To keep them distinct in the
    /// layer first-appearance map (which is keyed by the joined path), an
    /// anonymous block pushes a unique marker (`#anon<counter>`) rather than
    /// nil, so two anonymous blocks at the same depth never collide. The marker
    /// is excluded from the layer's name list (an anonymous layer has no name).
    var layerPath: [String?] = [nil]
    /// The counter that gives each anonymous `@layer { }` block a unique marker.
    var anonLayerCounter = 0
    /// The counter that gives each qualified rule a unique rule id, so the
    /// cascade can group the declarations of one rule together for the
    /// `revert-rule` rollback (Cascade 5 §6.4).
    var ruleCounter = 0
    /// The current media-query gate: nil means no gate (always contribute),
    /// non-nil means the declarations are inside an @media block and must
    /// match the environment. The gate is the query TEXT (the matcher parses
    /// it); an empty text means the @media prelude was empty and matches
    /// nothing.
    var mediaGate: String? = nil
    /// The order counter: each declaration gets the current value, then
    /// increments.
    var order = 0
    /// The layer first-appearance map (layer PATH -> first order). The path is
    /// the joined name components (an anonymous component is ""), so two
    /// distinct layers never collide.
    var layerFirstOrder: [String: Int] = [:]

    init(environment: MediaEnvironment) {
        self.environment = environment
    }

    /// Walk the rules and return the cascade input declarations.
    mutating func walk(_ rules: [Rule]) -> [CascadeInputDeclaration] {
        var result: [CascadeInputDeclaration] = []
        for rule in rules {
            result.append(contentsOf: walkRule(rule))
        }
        return result
    }

    /// Walk one rule. A qualified rule emits its declarations (with the
    /// current layer and media gate) and recurses into its child rules. An
    /// at-rule handles @layer (push/pop the layer stack), @media (set/clear
    /// the media gate), and other at-rules (recurse into their block if any).
    mutating func walkRule(_ rule: Rule) -> [CascadeInputDeclaration] {
        switch rule {
        case .qualified(let q):
            return walkQualifiedRule(q)
        case .at(let a):
            return walkAtRule(a)
        }
    }

    /// Walk a qualified rule: emit its declarations with the current layer and
    /// media gate, then recurse into its child rules.
    mutating func walkQualifiedRule(_ q: QualifiedRule) -> [CascadeInputDeclaration] {
        var result: [CascadeInputDeclaration] = []
        // Resolve the selector to its specificity and the selector itself (the
        // element-level cascade resolution matches the selector against the
        // element; the pure sort does not need it).
        let specificity = selectorSpecificity(q.prelude)
        let selector = parseSelector(serialize(componentValues: q.prelude))
        // Each qualified rule gets a unique rule id, so the cascade can group
        // the declarations of one rule together for the `revert-rule` rollback.
        ruleCounter += 1
        let ruleID = ruleCounter
        // Emit each declaration.
        for decl in q.declarations {
            if mediaGateMatches() {
                result.append(CascadeInputDeclaration(
                    declaration: decl,
                    origin: .author,
                    layer: currentLayer(),
                    specificity: specificity,
                    order: order,
                    selector: selector,
                    ruleID: ruleID
                ))
                order += 1
            }
        }
        // Recurse into child rules.
        for child in q.childRules {
            result.append(contentsOf: walkRule(child))
        }
        return result
    }

    /// Walk an at-rule: handle @layer (push/pop the layer stack), @media
    /// (set/clear the media gate), and other at-rules (recurse into their
    /// block if any).
    mutating func walkAtRule(_ a: AtRule) -> [CascadeInputDeclaration] {
        switch a.name.lowercased() {
        case "layer":
            return walkLayerRule(a)
        case "media":
            return walkMediaRule(a)
        default:
            // Other at-rules (@supports, @container, @font-face, @keyframes,
            // etc.): recurse into their block if any, keeping the current
            // layer and media gate.
            if let block = a.block {
                return walkBlockContents(block)
            }
            return []
        }
    }

    /// Walk an @layer rule: push the layer name onto the path stack, walk the
    /// block, then pop the stack. The layer's first appearance is recorded
    /// against its full path.
    ///
    /// The recorded first order is a composite that ranks a layer by its
    /// PARENT chain's first-declaration order, so that two layers at the same
    /// depth are ordered by the order of the layers above them (Cascade 5
    /// §6.4): a layer re-opened under an already-declared parent keeps that
    /// parent's order, so a sibling layer under a later-declared parent wins
    /// (layer-basic B10: `@layer B { @layer A { green } }` beats
    /// `@layer A { @layer B { red } }` because B is declared after A, even
    /// though the `A { B }` block is re-opened later). The high bits carry the
    /// parent's first order and the low bits the layer's own encounter order
    /// within its parent, so siblings under the same parent keep source order.
    mutating func walkLayerRule(_ a: AtRule) -> [CascadeInputDeclaration] {
        // The statement form `@layer A, C, B;` (no block) establishes the layer
        // order for the comma-separated names in the order given (Cascade 5
        // §6.4): each name is a sibling layer at the current depth, declared in
        // order, so record each one's first appearance in that order. The block
        // form `@layer A { }` (or the dot shorthand `@layer A.B { }`) pushes the
        // name(s) and walks the block.
        if a.block == nil {
            return walkLayerStatement(a)
        }
        let layerName = layerNameFromPrelude(a.prelude)
        // `@layer A.B.C { }` is the shorthand for `@layer A { @layer B {
        // @layer C { } } }` (Cascade 5 §6.4): the dot-separated names are
        // nested layers, pushed one at a time so each is recorded in the
        // first-appearance map at its own depth. An anonymous block (`@layer {
        // }`) is a distinct layer each time it is declared, so it pushes a
        // unique marker rather than nil (two anonymous blocks at the same depth
        // must not collide in the first-appearance map).
        var pushed = 0
        if layerName == nil {
            anonLayerCounter += 1
            layerPath.append("#anon\(anonLayerCounter)")
            pushed = 1
            recordLayerFirstOrder()
            // Each layer consumes an order slot, so an empty block (`@layer A {
            // }`, which establishes the layer but contributes no declarations)
            // still gives the layer a distinct first-order slot; without this,
            // a following sibling layer would read the same order and collide
            // with it in the first-appearance map (layer-import E1: an empty
            // `@layer A { }` from a network-error import, then `@layer B { … }`).
            order += 1
        } else {
            for component in layerName!.split(separator: ".", omittingEmptySubsequences: false) {
                layerPath.append(String(component))
                pushed += 1
                recordLayerFirstOrder()
                order += 1
            }
        }
        var result: [CascadeInputDeclaration] = []
        if let block = a.block {
            result.append(contentsOf: walkBlockContents(block))
        }
        layerPath.removeLast(pushed)
        return result
    }

    /// Walk an `@layer` statement (`@layer A, C, B;`, no block): record the
    /// first appearance of each comma-separated layer name at the current depth,
    /// in the order given, so the statement establishes the layer order without
    /// contributing declarations (Cascade 5 §6.4). A name that is already
    /// recorded keeps its first order (re-declaring a layer does not move it).
    ///
    /// Each name consumes an order slot (the order counter advances), so the
    /// names get distinct first orders even though the statement contributes no
    /// declarations; the declaration orders after the statement stay in source
    /// order relative to each other.
    mutating func walkLayerStatement(_ a: AtRule) -> [CascadeInputDeclaration] {
        let text = preludeText(a.prelude)
            .trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return [] }
        // Split on commas; each part is a layer name, which may be a dot
        // shorthand (`A.B`, the shorthand for `@layer A { @layer B { } }`).
        // Record each name's first appearance at the current depth, splitting a
        // dot shorthand into its nested components and pushing them one at a time
        // (so the statement establishes the same layers the block form would),
        // in order, advancing the order counter so the names get distinct first
        // orders.
        for part in text.split(separator: ",") {
            let name = part.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            var pushed = 0
            for component in name.split(separator: ".", omittingEmptySubsequences: false) {
                layerPath.append(String(component))
                pushed += 1
                recordLayerFirstOrder()
                order += 1
            }
            layerPath.removeLast(pushed)
        }
        return []
    }

    /// Record the current layer path's first appearance in the first-appearance
    /// map, if it is not already there. The composite first order ranks by the
    /// parent chain: the parent path's recorded first order (0 for a top-level
    /// layer, whose parent is the unlayered root) in the high bits and this
    /// layer's own encounter order in the low bits, so siblings under the same
    /// parent keep source order and a layer under a later-declared parent
    /// outranks one under an earlier parent.
    mutating func recordLayerFirstOrder() {
        let pathKey = layerPathKey()
        guard layerFirstOrder[pathKey] == nil else { return }
        let parentKey = layerPath.dropLast().map { $0 ?? "" }.joined(separator: ".")
        // The parent's recorded first order. A top-level layer (its path is
        // the root nil plus this one component) has the unlayered root as its
        // parent, whose first order is 0; a layer re-opened under an
        // already-declared parent reads that parent's recorded order, so the
        // composite ranks a layer by its parent chain's declaration order: a
        // sibling layer under a later-declared parent wins. The root is never
        // recorded in the map, so a top-level layer's parent order is 0, not
        // the `order` fallback (which would rank a top-level layer by the
        // declaration counter instead of treating it as the outermost chain).
        let parentOrder = layerPath.count == 2
            ? 0
            : (layerFirstOrder[parentKey] ?? order)
        // The composite: the parent's first order in the high bits and this
        // layer's own encounter order in the low bits, so siblings under the
        // same parent keep source order and a layer under a later-declared
        // parent outranks one under an earlier parent.
        layerFirstOrder[pathKey] = parentOrder * Self.orderStride + order
    }

    /// The stride of the composite first order: the low `orderStride` bits are
    /// a layer's own encounter order within its parent, and the high bits are
    /// the parent chain's first-declaration order. A stylesheet with more than
    /// `orderStride` declarations in one layer would overflow the low bits; the
    /// WPT fixtures are far smaller, and a caller that needs more raises the
    /// stride. 1_000_000 is far above any fixture's declaration count.
    static let orderStride = 1_000_000

    /// Walk an @media rule: set the gate to the query text, walk the block,
    /// then clear the gate. A query list is comma-separated; any match
    /// contributes, and the matcher parses the text.
    mutating func walkMediaRule(_ a: AtRule) -> [CascadeInputDeclaration] {
        let queryText = preludeText(a.prelude)
        let oldGate = mediaGate
        mediaGate = queryText
        var result: [CascadeInputDeclaration] = []
        if let block = a.block {
            result.append(contentsOf: walkBlockContents(block))
        }
        mediaGate = oldGate
        return result
    }

    /// Walk a block's contents (a list of rules or declaration lists).
    mutating func walkBlockContents(_ block: [BlockContent]) -> [CascadeInputDeclaration] {
        var result: [CascadeInputDeclaration] = []
        for content in block {
            switch content {
            case .rule(let r):
                result.append(contentsOf: walkRule(r))
            case .declarations(let decls):
                // A bare declaration list (not inside a qualified rule): emit
                // each declaration with the current layer and media gate.
                for decl in decls {
                    if mediaGateMatches() {
                        result.append(CascadeInputDeclaration(
                            declaration: decl,
                            origin: .author,
                            layer: currentLayer(),
                            specificity: nil,  // No selector.
                            order: order
                        ))
                        order += 1
                    }
                }
            }
        }
        return result
    }

    /// The current layer: a `CascadeLayer` built from the path stack, or nil
    /// for the unlayered bucket (the stack holds only the initial nil).
    func currentLayer() -> CascadeLayer? {
        // The stack always has at least the initial nil (the unlayered
        // bucket). A stack of length 1 (only the root nil) is the unlayered
        // bucket; any deeper stack is a layered path, even when its components
        // are anonymous (an `@layer { }` block with no name is a real layer,
        // not the unlayered bucket — Cascade 5 §6.4).
        guard layerPath.count > 1 else { return nil }
        // The layer's name list excludes the anonymous markers (an anonymous
        // layer has no name); the initial root nil is not a name either.
        let names = layerPath.dropFirst().compactMap { component -> String? in
            guard let component else { return nil }
            return component.hasPrefix("#anon") ? nil : component
        }
        let depth = layerPath.count - 1  // the initial nil is the root
        let firstOrder = layerFirstOrder[layerPathKey()] ?? order
        return CascadeLayer(names: names, depth: depth, firstOrder: firstOrder)
    }

    /// The current layer path as a joined key. An anonymous component carries
    /// its unique marker (`#anon<counter>`), so two anonymous layers at the same
    /// depth never collide; a real name is used as-is.
    func layerPathKey() -> String {
        return layerPath.map { $0 ?? "" }.joined(separator: ".")
    }

    /// Whether the current media gate matches the environment. A nil gate
    /// always matches (no @media context).
    func mediaGateMatches() -> Bool {
        guard let gate = mediaGate else { return true }
        return mediaQueryMatches(gate, environment: environment)
    }

    /// The layer name from an @layer prelude. An empty prelude (anonymous)
    /// returns nil; a single name returns that name; a comma-separated list
    /// returns the first name (the block form takes at most one name).
    func layerNameFromPrelude(_ prelude: [ComponentValue]) -> String? {
        let text = prelude.map { componentRawText($0) }.joined(separator: "")
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }
        // The block form takes at most one name; if there's a comma, it's the
        // statement form (which we don't handle here, so take the first name).
        if let commaIndex = trimmed.firstIndex(of: ",") {
            return String(trimmed[trimmed.startIndex..<commaIndex])
                .trimmingCharacters(in: .whitespaces)
        }
        return trimmed
    }

    /// The prelude text, reconstructed from its components.
    func preludeText(_ prelude: [ComponentValue]) -> String {
        return prelude.map { componentRawText($0) }.joined(separator: "")
    }

    /// The specificity of a qualified rule's prelude (selector). Resolves the
    /// selector and returns its specificity, or nil if the selector cannot be
    /// parsed. The prelude is serialized with the full serializer (which
    /// escapes an id hash's `#`, an url's `url(...)`, and so on), not with
    /// `componentRawText` (which drops the `#` from a hash token).
    func selectorSpecificity(_ prelude: [ComponentValue]) -> Specificity? {
        let selectorText = serialize(componentValues: prelude)
        guard let selector = parseSelector(selectorText) else { return nil }
        return Specificity.of(selector)
    }
}
