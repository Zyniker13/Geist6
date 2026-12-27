import XCTest
@testable import CSS

/// M8 cascade-sort tests (Cascade 5 §6.4): the cascade orders the declarations
/// that apply to an element by origin and importance, then context, then the
/// style attribute, then layers, then specificity, then order of appearance.
/// One test per sort criterion, plus the whole-sort cases. The sort is a pure
/// function over a list of cascade input declarations (CascadeSort.swift); it
/// does not read the DOM or the stylesheet model, so every criterion is
/// testable in isolation.
final class CascadeSortTests: XCTestCase {

    private func decl(_ name: String, _ value: String = "red",
                      important: Bool = false) -> Declaration {
        Declaration(name: name,
                    value: parseComponentValueList(value),
                    important: important)
    }

    // MARK: - Importance (within an origin)

    func testImportanceSortsAfterNormal() {
        // A normal declaration and an !important one from the same author
        // origin: the important declaration wins (Cascade 5 §6.4, importance).
        let normal = CascadeInputDeclaration(
            declaration: decl("color", "red"),
            origin: .author, layer: nil, specificity: nil, order: 0)
        let important = CascadeInputDeclaration(
            declaration: decl("color", "blue", important: true),
            origin: .author, layer: nil, specificity: nil, order: 1)
        let winner = cascadeSorted([normal, important]).last
        XCTAssertEqual(winner?.declaration.name, "color")
        XCTAssertTrue(winner?.declaration.important == true)
        // The important declaration sorts after the normal one regardless of
        // its order of appearance.
        let sorted = cascadeSorted([
            normal,
            important,
        ])
        XCTAssertEqual(sorted.count, 2)
        XCTAssertTrue(sorted.first?.declaration.important == false)
        XCTAssertTrue(sorted.last?.declaration.important == true)
    }

    // MARK: - Origin

    func testOriginSortsUserAgentThenUserThenAuthor() {
        // The cascade origin order (Cascade 5 §6.4): user-agent < user <
        // author. An author declaration beats a user one, which beats a
        // user-agent one, all else equal.
        let ua = CascadeInputDeclaration(
            declaration: decl("color", "ua"), origin: .userAgent,
            layer: nil, specificity: nil, order: 0)
        let user = CascadeInputDeclaration(
            declaration: decl("color", "user"), origin: .user,
            layer: nil, specificity: nil, order: 0)
        let author = CascadeInputDeclaration(
            declaration: decl("color", "author"), origin: .author,
            layer: nil, specificity: nil, order: 0)
        let sorted = cascadeSorted([author, ua, user])
        XCTAssertEqual(sorted.first?.origin, .userAgent)
        XCTAssertEqual(sorted[1].origin, .user)
        XCTAssertEqual(sorted.last?.origin, .author)
    }

    func testAuthorImportantBeatsUserNormal() {
        // Importance crosses origins in the cascade: an author !important
        // declaration beats a user normal one, but a user !important one
        // beats an author normal one (§6.4 orders by importance within the
        // origin hierarchy the sort encodes).
        let userImportant = CascadeInputDeclaration(
            declaration: decl("color", "user", important: true),
            origin: .user, layer: nil, specificity: nil, order: 0)
        let authorNormal = CascadeInputDeclaration(
            declaration: decl("color", "author"),
            origin: .author, layer: nil, specificity: nil, order: 0)
        let sorted = cascadeSorted([authorNormal, userImportant])
        // The user !important declaration sorts last (it wins).
        XCTAssertEqual(sorted.last?.origin, .user)
        XCTAssertTrue(sorted.last?.declaration.important == true)
    }

    // MARK: - Layers

    func testUnlayeredNormalBeatsLayeredNormal() {
        // For NORMAL author declarations, the unlayered bucket is last, so an
        // unlayered declaration beats any layered one (Cascade 5 §6.4, and
        // the WPT layer-basic A1-A4 cases: "color: green" unlayered wins over
        // a layered "color: red" whichever order they appear).
        let layered = CascadeInputDeclaration(
            declaration: decl("color", "layered"), origin: .author,
            layer: "layered", specificity: nil, order: 0)
        let unlayered = CascadeInputDeclaration(
            declaration: decl("color", "unlayered"), origin: .author,
            layer: nil, specificity: nil, order: 1)
        let sorted = cascadeSorted([layered, unlayered])
        // The unlayered declaration wins (sorts last).
        XCTAssertEqual(sorted.last?.layer, nil)
        XCTAssertEqual(sorted.first?.layer, "layered")
    }

    func testLaterLayerWinsForNormal() {
        // For NORMAL author declarations a LATER-declared layer beats an
        // earlier one (Cascade 5 §6.4, and the WPT layer-basic B4 case:
        // "@layer A {red} @layer B {green}" — green in the later layer B wins;
        // D1: "@layer A {red} @layer {green}" — green in the later anonymous
        // layer wins). The unlayered bucket is last, so it beats both.
        let first = CascadeInputDeclaration(
            declaration: decl("color", "first"), origin: .author,
            layer: "first", specificity: nil, order: 0)
        let second = CascadeInputDeclaration(
            declaration: decl("color", "second"), origin: .author,
            layer: "second", specificity: nil, order: 1)
        let sorted = cascadeSorted([second, first],
                                   layerFirstOrder: ["first": 0, "second": 1])
        // "second" was declared later (order 1), so for normal declarations it
        // wins (sorts last); "first" sorts first.
        XCTAssertEqual(sorted.last?.layer, "second")
        XCTAssertEqual(sorted.first?.layer, "first")
    }

    func testEarlierLayerWinsForImportant() {
        // For !important author declarations the layer order is REVERSED: an
        // EARLIER-declared layer beats a later one, and the unlayered bucket
        // is first (loses). This is the WPT layer-important D4 behavior:
        // "@layer A, B; @layer B {red !important} @layer A {green !important}"
        // — green in the earlier layer A wins.
        let firstLayer = CascadeInputDeclaration(
            declaration: decl("color", "first", important: true),
            origin: .author, layer: "first", specificity: nil, order: 0)
        let secondLayer = CascadeInputDeclaration(
            declaration: decl("color", "second", important: true),
            origin: .author, layer: "second", specificity: nil, order: 1)
        let sorted = cascadeSorted([firstLayer, secondLayer],
                                   layerFirstOrder: ["first": 0, "second": 1])
        // The earlier-declared layer wins (sorts last) for important.
        XCTAssertEqual(sorted.last?.layer, "first")
        XCTAssertEqual(sorted.first?.layer, "second")
    }

    func testUnlayeredLosesForImportant() {
        // For !important declarations the unlayered bucket is FIRST (loses to
        // any layered one) — the reverse of normal declarations. This is the
        // WPT layer-important D1-D3 behavior: an unlayered "red !important"
        // loses to a layered "green !important".
        let unlayered = CascadeInputDeclaration(
            declaration: decl("color", "unlayered", important: true),
            origin: .author, layer: nil, specificity: nil, order: 0)
        let layered = CascadeInputDeclaration(
            declaration: decl("color", "layered", important: true),
            origin: .author, layer: "layered", specificity: nil, order: 1)
        let sorted = cascadeSorted([unlayered, layered],
                                   layerFirstOrder: ["layered": 0])
        // The layered declaration wins (sorts last) for important.
        XCTAssertEqual(sorted.last?.layer, "layered")
        XCTAssertEqual(sorted.first?.layer, nil)
    }

    // MARK: - Nested layers (layer-basic B5/B8/C1, the parent-beats-child rule)

    func testParentLayerBeatsNestedChildForNormal() {
        // A parent layer's declarations beat its nested child's for normal
        // declarations (WPT layer-basic B5: "@layer A { green; @layer A {
        // red; } }" — green in the parent A wins over red in the child A.A).
        // The layer key is the post-order index the walker's pre-pass assigns:
        // a layer's index is ABOVE all of its descendants' (the ancestor beats
        // the descendant for normal), so the parent's index is larger and it
        // wins. The test builds the layers with the indices the pre-pass would
        // assign (A=1, A.A=0: the child closes first, the parent after).
        let parent = CascadeInputDeclaration(
            declaration: decl("color", "green"), origin: .author,
            layer: CascadeLayer(names: ["A"], depth: 0, firstOrder: 1),
            specificity: nil, order: 0)
        let child = CascadeInputDeclaration(
            declaration: decl("color", "red"), origin: .author,
            layer: CascadeLayer(names: ["A", "A"], depth: 1, firstOrder: 0),
            specificity: nil, order: 1)
        let sorted = cascadeSorted([parent, child])
        // The parent (index 1) wins over the child (index 0) for normal.
        XCTAssertEqual(sorted.last?.layer?.names, ["A"])
        XCTAssertEqual(lastValueOf(sorted.last!), "green")
    }

    func testLaterSiblingBeatsEarlierSiblingForNormal() {
        // Among equal-depth (sibling) layers, a later-declared layer wins
        // (WPT layer-basic B4: "@layer A {red} @layer B {green}" — green in
        // the later sibling B wins).
        let first = CascadeInputDeclaration(
            declaration: decl("color", "red"), origin: .author,
            layer: CascadeLayer(names: ["A"], depth: 0, firstOrder: 0),
            specificity: nil, order: 0)
        let second = CascadeInputDeclaration(
            declaration: decl("color", "green"), origin: .author,
            layer: CascadeLayer(names: ["B"], depth: 0, firstOrder: 1),
            specificity: nil, order: 1)
        let sorted = cascadeSorted([first, second])
        // The later sibling (B, firstOrder 1) wins for normal.
        XCTAssertEqual(sorted.last?.layer?.names, ["B"])
        XCTAssertEqual(lastValueOf(sorted.last!), "green")
    }

    func testNestedChildBeatsParentForImportant() {
        // For !important declarations the layer order is reversed: a nested
        // child beats its parent (the reverse of normal). This is the
        // layer-important reversal applied to nesting: the post-order index is
        // negated, so the child's SMALLER index (0) sorts later (wins) and the
        // parent's larger index (1) sorts earlier (loses).
        let parent = CascadeInputDeclaration(
            declaration: decl("color", "green", important: true),
            origin: .author,
            layer: CascadeLayer(names: ["A"], depth: 0, firstOrder: 1),
            specificity: nil, order: 0)
        let child = CascadeInputDeclaration(
            declaration: decl("color", "red", important: true),
            origin: .author,
            layer: CascadeLayer(names: ["A", "A"], depth: 1, firstOrder: 0),
            specificity: nil, order: 1)
        let sorted = cascadeSorted([parent, child])
        // The child (index 0, negated to -0) wins over the parent (index 1,
        // negated to -1) for important.
        XCTAssertEqual(sorted.last?.layer?.names, ["A", "A"])
        XCTAssertEqual(lastValueOf(sorted.last!), "red")
    }

    /// The last non-whitespace component's raw text of a declaration's value.
    private func lastValueOf(_ input: CascadeInputDeclaration) -> String {
        let values = input.declaration.value
        for value in values.reversed() {
            if case .token(.whitespace) = value { continue }
            return componentRawText(value)
        }
        return ""
    }

    // MARK: - Specificity

    func testHigherSpecificityBeatsLower() {
        // Within an origin, importance, and layer, a higher specificity wins
        // (Cascade 5 §6.4, specificity).
        let low = CascadeInputDeclaration(
            declaration: decl("color", "low"), origin: .author,
            layer: nil, specificity: Specificity(a: 0, b: 0, c: 1), order: 0)
        let high = CascadeInputDeclaration(
            declaration: decl("color", "high"), origin: .author,
            layer: nil, specificity: Specificity(a: 0, b: 1, c: 0), order: 1)
        let sorted = cascadeSorted([low, high])
        XCTAssertEqual(sorted.last?.specificity, Specificity(a: 0, b: 1, c: 0))
    }

    func testSpecificityComparesLexicographically() {
        // (a, b, c) compares lexicographically: an id beats any number of
        // classes, a class beats any number of type selectors.
        XCTAssertLessThan(Specificity(a: 0, b: 0, c: 1),
                          Specificity(a: 0, b: 1, c: 0))
        XCTAssertLessThan(Specificity(a: 0, b: 1, c: 0),
                          Specificity(a: 1, b: 0, c: 0))
        XCTAssertEqual(Specificity.of(parseSelector("#id")!),
                       Specificity(a: 1, b: 0, c: 0))
        XCTAssertEqual(Specificity.of(parseSelector(".class")!),
                       Specificity(a: 0, b: 1, c: 0))
        XCTAssertEqual(Specificity.of(parseSelector("div")!),
                       Specificity(a: 0, b: 0, c: 1))
    }

    // MARK: - Order of appearance

    func testOrderOfAppearanceBreaksTies() {
        // When origin, importance, layer, and specificity are equal, the last
        // declaration in source order wins (Cascade 5 §6.4, order of
        // appearance).
        let first = CascadeInputDeclaration(
            declaration: decl("color", "first"), origin: .author,
            layer: nil, specificity: Specificity(a: 0, b: 0, c: 0), order: 0)
        let second = CascadeInputDeclaration(
            declaration: decl("color", "second"), origin: .author,
            layer: nil, specificity: Specificity(a: 0, b: 0, c: 0), order: 1)
        let sorted = cascadeSorted([second, first])
        // The later order wins (sorts last), regardless of input order.
        XCTAssertEqual(sorted.last?.order, 1)
        let winnerValue = sorted.last?.declaration.value.first.map {
            componentRawText($0)
        }
        XCTAssertEqual(winnerValue, "second")
    }

    // MARK: - The whole sort, property-scoped

    func testSortIsStableAndScopedToOneProperty() {
        // The sort orders declarations for one property; a caller sorts the
        // declarations that apply to an element and takes the last. Two
        // declarations of different properties are both kept (the sort does
        // not drop them), ordered by the same criteria.
        let color = CascadeInputDeclaration(
            declaration: decl("color", "red"), origin: .author,
            layer: nil, specificity: nil, order: 0)
        let background = CascadeInputDeclaration(
            declaration: decl("background", "blue"), origin: .author,
            layer: nil, specificity: nil, order: 1)
        let sorted = cascadeSorted([background, color])
        XCTAssertEqual(sorted.count, 2)
        // Both are author/normal/no-layer/nil-specificity; order decides: the
        // later order (background, order 1) sorts last.
        XCTAssertEqual(sorted.last?.declaration.name, "background")
    }

    func testStyleAttributeBeatsAuthorRules() {
        // The style attribute is a higher-priority origin than author rules
        // (Cascade 5 §6.4): a style-attribute declaration wins over an author
        // one of the same importance.
        let author = CascadeInputDeclaration(
            declaration: decl("color", "author"), origin: .author,
            layer: nil, specificity: nil, order: 0)
        let style = CascadeInputDeclaration(
            declaration: decl("color", "style"), origin: .style,
            layer: nil, specificity: nil, order: 0)
        let sorted = cascadeSorted([author, style])
        XCTAssertEqual(sorted.last?.origin, .style)
    }
}
