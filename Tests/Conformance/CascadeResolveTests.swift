import XCTest
@testable import CSS

/// M8 element-level cascade resolution: `cascadeForElement` filters a parsed
/// stylesheet's cascade input declarations to the ones whose selector matches
/// an element, takes the cascade winner per property, and resolves the
/// element's computed values with the inheritance walk. This is the piece that
/// turns the pure sort, the walker, the property table, and the inheritance
/// walk into a per-element computed-value map.
final class CascadeResolveTests: XCTestCase {

    /// A minimal DOM-like element for the resolution tests.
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
        var previousElementSibling: SelectorElement? { nil }
        var nextElementSibling: SelectorElement? { nil }
        func matchesPseudoClass(_ name: String) -> Bool { false }
    }

    // MARK: - Selector matching filters the declarations

    func testMatchingSelectorContributes() {
        // Only the rule whose selector matches the element contributes.
        let element = TestElement(typeName: "div", classes: ["target"])
        let rules = Parser.parseStyleSheet("""
            div { color: red; }
            .target { color: blue; }
            """)
        let result = cascadeForElement(rules, element: element)
        // `.target` (a=0,b=1,c=0) beats `div` (a=0,b=0,c=1), so blue wins.
        XCTAssertEqual(result["color"], "rgb(0, 0, 255)")
    }

    func testNonMatchingSelectorDoesNotContribute() {
        // A rule whose selector does not match the element does not contribute.
        let element = TestElement(typeName: "span")
        let rules = Parser.parseStyleSheet("div { color: red; }")
        let result = cascadeForElement(rules, element: element)
        XCTAssertNil(result["color"])
    }

    func testHigherSpecificityMatchingSelectorWins() {
        // Among matching selectors, the higher specificity wins.
        let element = TestElement(typeName: "div", identifier: "x")
        let rules = Parser.parseStyleSheet("""
            div { color: red; }
            #x { color: blue; }
            """)
        let result = cascadeForElement(rules, element: element)
        XCTAssertEqual(result["color"], "rgb(0, 0, 255)")
    }

    // MARK: - Inheritance through the tree

    func testInheritedPropertyInheritsFromParentElement() {
        // `color` is inherited: a child element that does not declare it
        // inherits the parent's computed value.
        let parent = TestElement(typeName: "div")
        let child = TestElement(typeName: "span")
        parent.add(child)
        let rules = Parser.parseStyleSheet("div { color: red; }")
        // The parent's computed values.
        let parentValues = cascadeForElement(rules, element: parent)
        XCTAssertEqual(parentValues["color"], "rgb(255, 0, 0)")
        // The child inherits `color` from the parent (it declares nothing).
        let childValues = cascadeForElement(rules, element: child,
                                            parent: parentValues)
        XCTAssertEqual(childValues["color"], "rgb(255, 0, 0)")
    }

    func testNonInheritedPropertyDoesNotInheritFromParentElement() {
        // `margin` is not inherited: a child element does not inherit the
        // parent's value.
        let parent = TestElement(typeName: "div")
        let child = TestElement(typeName: "span")
        parent.add(child)
        let rules = Parser.parseStyleSheet("div { margin: 10px; }")
        let parentValues = cascadeForElement(rules, element: parent)
        XCTAssertEqual(parentValues["margin"], "10px")
        let childValues = cascadeForElement(rules, element: child,
                                            parent: parentValues)
        XCTAssertNil(childValues["margin"])
    }

    // MARK: - Important wins across matching selectors

    func testImportantMatchingSelectorWins() {
        // An !important matching declaration beats a normal one of higher
        // specificity (importance crosses specificity in the cascade).
        let element = TestElement(typeName: "div")
        let rules = Parser.parseStyleSheet("""
            div { color: red; }
            div { color: blue !important; }
            """)
        let result = cascadeForElement(rules, element: element)
        XCTAssertEqual(result["color"], "rgb(0, 0, 255)")
    }
}
