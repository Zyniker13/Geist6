// Selector matching unit tests (M4): the SelectorElement protocol and the
// right-to-left matcher, exercised against a small in-memory tree.

import XCTest
@testable import CSS

/// A minimal DOM-like element for the matcher tests.
final class TestElement: SelectorElement {
    var typeName: String?
    var classNames: [String]
    var identifier: String?
    var attributes: [String: String]
    weak var parent: TestElement?
    var childElements: [TestElement] = []

    init(typeName: String? = nil, classes: [String] = [],
         identifier: String? = nil, attributes: [String: String] = [:]) {
        self.typeName = typeName
        self.classNames = classes
        self.identifier = identifier
        self.attributes = attributes
    }

    func add(_ child: TestElement) {
        child.parent = self
        childElements.append(child)
    }

    var children: [SelectorElement] { childElements }

    var parentElement: SelectorElement? { parent }

    var previousElementSibling: SelectorElement? {
        guard let parent,
              let index = parent.childElements.firstIndex(where: { $0 === self }),
              index > 0 else { return nil }
        return parent.childElements[index - 1]
    }

    var nextElementSibling: SelectorElement? {
        guard let parent,
              let index = parent.childElements.firstIndex(where: { $0 === self }),
              index + 1 < parent.childElements.count else { return nil }
        return parent.childElements[index + 1]
    }

    func matchesPseudoClass(_ name: String) -> Bool { false }
}

final class SelectorMatcherTests: XCTestCase {
    /// Build the tree:
    ///   root
    ///   ├── div#a.x
    ///   │   ├── span.b "one"
    ///   │   └── span "two"
    ///   ├── p
    ///   └── div#c.y
    func makeTree() -> (root: TestElement, a: TestElement, one: TestElement,
                        two: TestElement, p: TestElement, c: TestElement) {
        let root = TestElement()
        let a = TestElement(typeName: "div", classes: ["x"], identifier: "a")
        let one = TestElement(typeName: "span", classes: ["b"])
        let two = TestElement(typeName: "span")
        let p = TestElement(typeName: "p")
        let c = TestElement(typeName: "div", classes: ["y"], identifier: "c")
        root.add(a); root.add(p); root.add(c)
        a.add(one); a.add(two)
        return (root, a, one, two, p, c)
    }

    func testTypeSelector() {
        let t = makeTree()
        XCTAssertTrue(matches(parseSelector("div")!, t.a))
        XCTAssertTrue(matches(parseSelector("div")!, t.c))
        XCTAssertFalse(matches(parseSelector("div")!, t.p))
        XCTAssertFalse(matches(parseSelector("div")!, t.one))
    }

    func testClassAndID() {
        let t = makeTree()
        XCTAssertTrue(matches(parseSelector(".x")!, t.a))
        XCTAssertFalse(matches(parseSelector(".x")!, t.p))
        XCTAssertTrue(matches(parseSelector("#a")!, t.a))
        XCTAssertFalse(matches(parseSelector("#a")!, t.c))
    }

    func testAttributeSelector() {
        let t = makeTree()
        t.a.attributes["data-x"] = "1"
        XCTAssertTrue(matches(parseSelector("[data-x]")!, t.a))
        XCTAssertFalse(matches(parseSelector("[data-x]")!, t.p))
        t.a.attributes["data-x"] = "hello"
        XCTAssertTrue(matches(parseSelector("[data-x~=hello]")!, t.a))
        XCTAssertTrue(matches(parseSelector("[data-x^=hel]")!, t.a))
        XCTAssertTrue(matches(parseSelector("[data-x$=lo]")!, t.a))
        XCTAssertTrue(matches(parseSelector("[data-x*=ell]")!, t.a))
    }

    func testCombinators() {
        let t = makeTree()
        // Descendant.
        XCTAssertTrue(matches(parseSelector("div span")!, t.one))
        XCTAssertFalse(matches(parseSelector("p span")!, t.one))
        // Child.
        XCTAssertTrue(matches(parseSelector("div > span")!, t.one))
        XCTAssertFalse(matches(parseSelector("div > p")!, t.one))
        // Next sibling.
        XCTAssertTrue(matches(parseSelector("span + span")!, t.two))
        XCTAssertFalse(matches(parseSelector("span + span")!, t.one))
        // Subsequent sibling.
        XCTAssertTrue(matches(parseSelector("div ~ div")!, t.c))
        XCTAssertFalse(matches(parseSelector("p ~ div")!, t.a))
    }

    func testStructuralPseudoClasses() {
        let t = makeTree()
        XCTAssertTrue(matches(parseSelector(":first-child")!, t.a))
        XCTAssertFalse(matches(parseSelector(":first-child")!, t.p))
        XCTAssertTrue(matches(parseSelector(":last-child")!, t.c))
        XCTAssertTrue(matches(parseSelector(":only-child")!, t.one) == false)
        XCTAssertTrue(matches(parseSelector(":first-of-type")!, t.a))
        XCTAssertTrue(matches(parseSelector(":last-of-type")!, t.c))
        XCTAssertTrue(matches(parseSelector(":nth-child(2)")!, t.p))
        XCTAssertFalse(matches(parseSelector(":nth-child(2)")!, t.a))
        XCTAssertTrue(matches(parseSelector(":nth-child(odd)")!, t.a))
        XCTAssertTrue(matches(parseSelector(":nth-last-child(2)")!, t.p))
    }

    func testNotAndIs() {
        let t = makeTree()
        XCTAssertTrue(matches(parseSelector(":not(p)")!, t.a))
        XCTAssertFalse(matches(parseSelector(":not(p)")!, t.p))
        XCTAssertTrue(matches(parseSelector(":is(div, p)")!, t.p))
        XCTAssertTrue(matches(parseSelector(":where(.x, .y)")!, t.c))
    }

    func testHasPseudoClass() {
        let t = makeTree()
        // :has(span) — the element has a span descendant.
        XCTAssertTrue(matches(parseSelector(":has(span)")!, t.a))
        XCTAssertFalse(matches(parseSelector(":has(span)")!, t.p))
        // :has(> span) — a direct child span.
        XCTAssertTrue(matches(parseSelector(":has(> span)")!, t.a))
        // :has(+ p) — a next-sibling p.
        XCTAssertTrue(matches(parseSelector(":has(+ p)")!, t.a))
    }

    func testSelectorList() {
        let t = makeTree()
        XCTAssertTrue(matches(parseSelector("p, .x")!, t.a))
        XCTAssertTrue(matches(parseSelector("p, .x")!, t.p))
        XCTAssertFalse(matches(parseSelector("p, .y, #nope")!, t.one))
    }

    func testPseudoElementNeverMatches() {
        let t = makeTree()
        XCTAssertFalse(matches(parseSelector("div::before")!, t.a))
    }

    func testQuerySelectorAll() {
        let t = makeTree()
        // All divs, in document order.
        let divs = querySelectorAll(parseSelector("div")!, from: t.root)
        XCTAssertEqual(divs.count, 2)
        XCTAssertTrue(divs[0] === t.a)
        XCTAssertTrue(divs[1] === t.c)
        // All spans.
        let spans = querySelectorAll(parseSelector("span")!, from: t.root)
        XCTAssertEqual(spans.count, 2)
        // A selector that matches nothing.
        let none = querySelectorAll(parseSelector("p > span")!, from: t.root)
        XCTAssertTrue(none.isEmpty)
    }

    func testQuerySelector() {
        let t = makeTree()
        let first = querySelector(parseSelector(".x")!, from: t.root)
        XCTAssertTrue(first === t.a)
        let none = querySelector(parseSelector("#nope")!, from: t.root)
        XCTAssertNil(none)
    }

    func testScopePseudoClass() {
        let t = makeTree()
        // :scope matches the root of the query. With querySelectorAll from
        // t.root, :scope should match t.root. The matcher's :scope needs the
        // query root; for a direct matches() call, :scope matches an element
        // with no parent (the root).
        XCTAssertTrue(matches(parseSelector(":scope")!, t.root))
        XCTAssertFalse(matches(parseSelector(":scope")!, t.a))
    }
}