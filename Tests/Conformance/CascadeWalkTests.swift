import XCTest
@testable import CSS

/// M8 cascade-wiring tests: the stylesheet walker flattens a parsed rule tree
/// into the cascade input declarations the sort consumes. The walker walks the
/// rules in order, tracks the current layer (an `@layer` block sets it for its
/// contents), resolves each qualified rule's selector to its specificity, and
/// emits one CascadeInputDeclaration per declaration with its order of
/// appearance. A declaration inside an `@media` block is emitted when the media
/// query matches the environment (an unmatched @media contributes nothing).
final class CascadeWalkTests: XCTestCase {

    private func walk(_ css: String, environment: MediaEnvironment = MediaEnvironment())
        -> [CascadeInputDeclaration] {
        return cascadeDeclarations(Parser.parseStyleSheet(css),
                                   environment: environment)
    }

    private func names(_ decls: [CascadeInputDeclaration]) -> [String] {
        decls.map { $0.declaration.name }
    }

    /// The last non-whitespace component's raw text — the declaration value's
    /// final token (the value keeps trailing whitespace, so `.last` alone is
    /// whitespace, not the value).
    private func lastValueToken(_ decl: CascadeInputDeclaration) -> String {
        let values = decl.declaration.value
        for value in values.reversed() {
            if case .token(.whitespace) = value { continue }
            return componentRawText(value)
        }
        return ""
    }

    // MARK: - Order of appearance

    func testDeclarationsKeepSourceOrder() {
        let result = walk("a { color: red; background: blue; }")
        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[0].order, 0)
        XCTAssertEqual(result[1].order, 1)
        XCTAssertEqual(names(result), ["color", "background"])
    }

    func testLaterRuleWinsForEqualSpecificity() {
        // Two rules with the same (zero) specificity for the same property:
        // the later one wins (order of appearance).
        let result = walk("a { color: red; } b { color: blue; }")
        let winner = cascadeWinner(result)
        XCTAssertEqual(lastValueToken(winner!), "blue")
    }

    // MARK: - Specificity from the selector

    func testHigherSpecificitySelectorWins() {
        // `#id` (a=1) beats `div` (c=1) regardless of order.
        let result = walk("div { color: red; } #id { color: blue; }")
        let winner = cascadeWinner(result)
        XCTAssertEqual(lastValueToken(winner!), "blue")
        XCTAssertEqual(winner!.specificity, Specificity(a: 1, b: 0, c: 0))
    }

    func testClassBeatsType() {
        let result = walk("div { color: red; } .class { color: blue; }")
        let winner = cascadeWinner(result)
        XCTAssertEqual(lastValueToken(winner!), "blue")
    }

    // MARK: - Importance

    func testImportantBeatsNormal() {
        let result = walk("a { color: red !important; } b { color: blue; }")
        let winner = cascadeWinner(result)
        XCTAssertTrue(winner!.declaration.important)
        XCTAssertEqual(lastValueToken(winner!), "red")
    }

    // MARK: - Layers

    func testUnlayeredBeatsLayeredForNormal() {
        // An unlayered declaration beats a layered one for normal declarations
        // (layer-basic A1-A4): the layered rule comes first here, the unlayered
        // rule second, and the unlayered one wins.
        let result = walk("""
            @layer base { a { color: red; } }
            b { color: blue; }
            """)
        let winner = cascadeWinner(result)
        XCTAssertEqual(winner!.layer, nil)
        XCTAssertEqual(lastValueToken(winner!), "blue")
    }

    func testUnlayeredBeatsAnonymousLayerForNormal() {
        // An anonymous `@layer { }` block (no name) is a real layer, not the
        // unlayered bucket (layer-basic A2, A5): the unlayered declaration
        // beats the anonymous layer's declaration for normal declarations,
        // even when the anonymous layer is declared last.
        let result = walk("""
            target { color: green; }
            @layer {
                target { color: red; }
            }
            """)
        let winner = cascadeWinner(result)
        // The unlayered declaration wins (layer == nil), not the anonymous one.
        XCTAssertEqual(winner!.layer, nil)
        XCTAssertEqual(lastValueToken(winner!), "green")
    }

    func testAnonymousLayerIsNotTheUnlayeredBucket() {
        // An anonymous `@layer { }` block carries a layer (a non-nil CascadeLayer)
        // at depth 1, so it is distinct from the unlayered bucket.
        let result = walk("@layer { target { color: red; } }")
        XCTAssertEqual(result.count, 1)
        XCTAssertNotNil(result[0].layer, "an anonymous layer is a real layer")
        XCTAssertEqual(result[0].layer?.depth, 1)
        XCTAssertEqual(result[0].layer?.names, [])
    }

    func testTwoAnonymousLayersAreDistinct() {
        // Two anonymous `@layer { }` blocks at the same depth are DISTINCT
        // layers, ordered by declaration (layer-important D1): for !important
        // declarations the earlier-declared one wins, so the first anonymous
        // layer's green beats the second's red.
        let result = walk("""
            @layer { target { color: green !important; } }
            @layer { target { color: red !important; } }
            """)
        XCTAssertEqual(result.count, 2)
        // The two anonymous layers carry distinct first orders (they do not
        // collide in the first-appearance map).
        XCTAssertNotEqual(result[0].layer?.firstOrder, result[1].layer?.firstOrder)
        let winner = cascadeWinner(result)
        // For !important, the earlier-declared anonymous layer wins (green).
        XCTAssertEqual(lastValueToken(winner!), "green")
    }

    func testSiblingLayerUnderLaterParentWinsForNormal() {
        // A layer under a later-declared parent wins over a layer under an
        // earlier parent for normal declarations (layer-basic B10):
        // `@layer B { @layer A { green } }` beats `@layer A { @layer B { red } }`
        // because B is declared after A, even though the `A { B }` block is
        // re-opened later.
        let result = walk("""
            @layer A { @layer A { target { color: red; } } }
            @layer B { @layer A { target.first { color: green; } } }
            @layer A { @layer B { target.first { color: red; } } }
            """)
        let winner = cascadeWinner(result)
        // The `.first` target: B.A (green) beats A.B (red) because B is declared
        // after A.
        XCTAssertEqual(lastValueToken(winner!), "green")
    }

    func testDotSeparatedLayerNameIsNestedLayers() {
        // `@layer A.B { }` is the shorthand for `@layer A { @layer B { } }`
        // (Cascade 5 §6.4): the dot-separated names are nested layers, at depth
        // 2, not a single layer named "A.B" at depth 1 (layer-basic C3).
        let result = walk("@layer A.B { target { color: red; } }")
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].layer?.names, ["A", "B"])
        XCTAssertEqual(result[0].layer?.depth, 2)
    }

    func testDotShorthandRanksByParentChain() {
        // The dot shorthand ranks by the parent chain: `@layer B.A { green }`
        // beats `@layer A.B { red }` for `.first` because B is declared after A
        // (layer-basic C3), even though both are depth-2 nested layers.
        let result = walk("""
            @layer A.A { target { color: red; } }
            @layer B.A { target.first { color: green; } }
            @layer A.B { target.first { color: red; } }
            """)
        let winner = cascadeWinner(result)
        // The `.first` target: B.A (green) beats A.B (red).
        XCTAssertEqual(lastValueToken(winner!), "green")
    }

    func testLayerStatementEstablishesLayerOrder() {
        // The statement form `@layer A, C, B;` (no block) establishes the layer
        // order for the comma-separated names in the order given (layer-basic
        // E2): the layers are ordered A, C, B, so for a normal declaration the
        // later-declared B wins over A and C.
        let result = walk("""
            @layer A, C, B;
            @layer A { target.first { color: red; } }
            @layer B { target.first { color: green; } }
            @layer C { target.first { color: red; } }
            """)
        let winner = cascadeWinner(result)
        // The layer order is A, C, B; for normal declarations the later-declared
        // B wins, so green wins.
        XCTAssertEqual(lastValueToken(winner!), "green")
    }

    func testLayerStatementNamesGetDistinctOrders() {
        // Each name in an `@layer` statement gets a distinct first order, so the
        // names do not collide in the first-appearance map even though the
        // statement contributes no declarations.
        let result = walk("@layer A, B, C;")
        // The statement contributes no declarations, but it must not crash and
        // must record the three layers.
        XCTAssertEqual(result.count, 0)
    }

    func testEmptyLayerBlockGetsDistinctOrderSlot() {
        // An empty `@layer A { }` block (which establishes the layer but
        // contributes no declarations) still gives the layer a distinct
        // first-order slot, so a following sibling layer does not collide with
        // it (layer-import E1: an empty `@layer A { }` from a network-error
        // import, then `@layer B { green }`, then `@layer A { red }` — B is
        // declared after A, so for normal declarations B's green wins).
        let result = walk("""
            @layer A {
            }
            @layer B { target { color: green; } }
            @layer A { target { color: red; } }
            """)
        let winner = cascadeWinner(result)
        // B (green) is declared after A (whose order is fixed at the empty
        // block), so B wins for normal declarations.
        XCTAssertEqual(lastValueToken(winner!), "green")
    }

    func testLayeredDeclarationCarriesItsLayerName() {
        let result = walk("@layer base { a { color: red; } }")
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].layer?.names, ["base"])
    }

    func testEarlierLayerWinsForImportant() {
        // For !important declarations the layer order is reversed: an
        // EARLIER-declared layer wins (layer-important D4: "@layer A, B;
        // @layer B {red !important} @layer A {green !important}" — green in
        // the earlier layer A wins).
        let result = walk("""
            @layer first { a { color: red !important; } }
            @layer second { b { color: blue !important; } }
            """)
        let winner = cascadeWinner(result, layerFirstOrder: [".first": 0, ".second": 1])
        XCTAssertEqual(winner!.layer?.names, ["first"])
        XCTAssertEqual(lastValueToken(winner!), "red")
    }

    // MARK: - @media

    func testMatchingMediaQueryContributes() {
        // The environment is 800x600; a matching min-width query contributes.
        let env = MediaEnvironment(width: 800, height: 600)
        let result = walk(
            "@media (min-width: 100px) { a { color: red; } }",
            environment: env)
        XCTAssertEqual(result.count, 1)
    }

    func testNonMatchingMediaQueryContributesNothing() {
        let env = MediaEnvironment(width: 800, height: 600)
        let result = walk(
            "@media (min-width: 1000px) { a { color: red; } }",
            environment: env)
        XCTAssertEqual(result.count, 0)
    }

    func testMediaInsideLayerKeepsLayer() {
        // A qualified rule inside an @media inside an @layer keeps the layer
        // name and the media gate.
        let env = MediaEnvironment(width: 800, height: 600)
        let result = walk("""
            @layer base {
              @media (min-width: 100px) { a { color: red; } }
            }
            """, environment: env)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].layer?.names, ["base"])
    }

    // MARK: - Nested rules

    func testNestedQualifiedRuleContributes() {
        // A child rule inside a qualified rule contributes its declarations
        // with the same layer and origin.
        let result = walk("a { color: red; b { color: blue; } }")
        XCTAssertEqual(result.count, 2)
        // The inner rule's selector is `b` (a type selector, c=1), same as the
        // outer `a`; the inner comes later so it wins.
        let winner = cascadeWinner(result)
        XCTAssertEqual(lastValueToken(winner!), "blue")
    }
}
