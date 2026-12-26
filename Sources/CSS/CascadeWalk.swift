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
    /// The current layer stack (nil = unlayered). A non-empty stack means the
    /// current declarations are inside one or more @layer blocks.
    var layerStack: [String?] = [nil]
    /// The current media-query gate: nil means no gate (always contribute),
    /// non-nil means the declarations are inside an @media block and must
    /// match the environment. The gate is the query TEXT (the matcher parses
    /// it); an empty text means the @media prelude was empty and matches
    /// nothing.
    var mediaGate: String? = nil
    /// The order counter: each declaration gets the current value, then
    /// increments.
    var order = 0
    /// The layer first-appearance map (layer name -> first order).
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
        // Resolve the selector to its specificity.
        let specificity = selectorSpecificity(q.prelude)
        // Emit each declaration.
        for decl in q.declarations {
            if mediaGateMatches() {
                result.append(CascadeInputDeclaration(
                    declaration: decl,
                    origin: .author,
                    layer: currentLayer(),
                    specificity: specificity,
                    order: order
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

    /// Walk an @layer rule: push the layer name onto the stack, walk the
    /// block, then pop the stack.
    mutating func walkLayerRule(_ a: AtRule) -> [CascadeInputDeclaration] {
        let layerName = layerNameFromPrelude(a.prelude)
        layerStack.append(layerName)
        // Record the layer's first appearance.
        if let name = layerName, layerFirstOrder[name] == nil {
            layerFirstOrder[name] = order
        }
        var result: [CascadeInputDeclaration] = []
        if let block = a.block {
            result.append(contentsOf: walkBlockContents(block))
        }
        layerStack.removeLast()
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

    /// The current layer: the top of the layer stack, or nil if the stack is
    /// empty or the top is nil.
    func currentLayer() -> String? {
        return layerStack.last ?? nil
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
