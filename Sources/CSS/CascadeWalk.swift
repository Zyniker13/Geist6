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
    /// block's name (or nil for an anonymous block), so the stack depth is the
    /// current layer's depth and the stack contents are its path.
    var layerPath: [String?] = [nil]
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
        // Emit each declaration.
        for decl in q.declarations {
            if mediaGateMatches() {
                result.append(CascadeInputDeclaration(
                    declaration: decl,
                    origin: .author,
                    layer: currentLayer(),
                    specificity: specificity,
                    order: order,
                    selector: selector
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
    mutating func walkLayerRule(_ a: AtRule) -> [CascadeInputDeclaration] {
        let layerName = layerNameFromPrelude(a.prelude)
        layerPath.append(layerName)
        // Record the layer's first appearance against its full path.
        let pathKey = layerPathKey()
        if layerFirstOrder[pathKey] == nil {
            layerFirstOrder[pathKey] = order
        }
        var result: [CascadeInputDeclaration] = []
        if let block = a.block {
            result.append(contentsOf: walkBlockContents(block))
        }
        layerPath.removeLast()
        return result
    }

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
        let names = layerPath.compactMap { $0 }
        let depth = layerPath.count - 1  // the initial nil is the root
        let firstOrder = layerFirstOrder[layerPathKey()] ?? order
        return CascadeLayer(names: names, depth: depth, firstOrder: firstOrder)
    }

    /// The current layer path as a joined key (an anonymous component is ""),
    /// so two distinct layers never collide.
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
