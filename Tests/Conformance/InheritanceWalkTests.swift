import XCTest
@testable import CSS

/// M8 inheritance-walk tests: `inheritedValues` resolves an element's computed
/// values by taking the cascade winner per property and, when a property has
/// no declared value and `cssPropertyInherits[name]` is true, inheriting the
/// parent's computed value (Cascade 5 §6.3). The walk is a pure function over
/// a parent's computed-value map and the element's cascade input declarations,
/// so every rule is testable in isolation.
final class InheritanceWalkTests: XCTestCase {

    private func decl(_ name: String, _ value: String,
                      important: Bool = false) -> CascadeInputDeclaration {
        CascadeInputDeclaration(
            declaration: Declaration(name: name,
                                     value: parseComponentValueList(value),
                                     important: important),
            origin: .author, layer: nil, specificity: nil, order: 0)
    }

    /// The serialized value of a declaration (the computed-value form the walk
    /// stores and inherits).
    private func valueString(_ input: CascadeInputDeclaration) -> String {
        serialize(declaration: input.declaration)
            .replacingOccurrences(of: input.declaration.name + ":", with: "")
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ";", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Declared values win

    func testDeclaredValueIsKept() {
        // A property the element declares keeps its own declared value, even
        // when the property is inherited and the parent has a different value.
        // The computed value of a color is its computed form (Color 4 §8.9), so
        // the named color `blue` computes to `rgb(0, 0, 255)`.
        let parent = ["color": "red"]
        let child = [decl("color", "blue")]
        let result = inheritedValues(parent: parent, declarations: child)
        XCTAssertEqual(result["color"], "rgb(0, 0, 255)")
    }

    func testColorResolvesToComputedForm() {
        // The computed value of a `<color>` is the color serialized in its
        // computed notation (Color 4 §8.9): a named color, a hex color, and a
        // color function all compute to their `rgb()`/`rgba()` form. This is
        // the fix for the named-color serialization failures: `green` computes
        // to `rgb(0, 128, 0)`, not `green`.
        let cases: [(String, String)] = [
            ("green", "rgb(0, 128, 0)"),
            ("red", "rgb(255, 0, 0)"),
            ("#fff", "rgb(255, 255, 255)"),
            ("hsl(0, 100%, 50%)", "rgb(255, 0, 0)"),
            ("rgb(1, 2, 3)", "rgb(1, 2, 3)"),
        ]
        for (input, expected) in cases {
            let result = inheritedValues(parent: [:],
                                         declarations: [decl("color", input)])
            XCTAssertEqual(result["color"], expected,
                           "color: \(input) should compute to \(expected)")
        }
    }

    func testNonColorValueIsNotResolved() {
        // A value that does not parse as a color serializes unchanged: the
        // computed-value resolution applies only to colors.
        let result = inheritedValues(parent: [:],
                                     declarations: [decl("width", "10px")])
        XCTAssertEqual(result["width"], "10px")
    }

    // MARK: - Absolute lengths resolve to px (CSS Values 3 §4.3)

    func testAbsoluteLengthsResolveToPixels() {
        // The computed value of an absolute length resolves to px at 96dpi
        // (CSS Values 3 §4.3: the CSS inch is 96px, a pc is 1/6 in, a pt is
        // 1/72 in, a cm is 1/2.54 in, a mm is 1/25.4 in, a q is 1/4 mm). The
        // WPT's absolute-length-units-001 pins these: 96px == 2.54cm ==
        // 25.4mm == 101.6q == 1in == 6pc == 72pt, so every one of these
        // computes to the same px value.
        let cases: [(String, String)] = [
            ("96px", "96px"),
            ("2.54cm", "96px"),
            ("25.4mm", "96px"),
            ("101.6q", "96px"),
            ("1in", "96px"),
            ("6pc", "96px"),
            ("72pt", "96px"),
            ("1px", "1px"),
            ("0.5in", "48px"),
            ("12pt", "16px"),
        ]
        for (input, expected) in cases {
            let result = inheritedValues(parent: [:],
                                         declarations: [decl("width", input)])
            XCTAssertEqual(result["width"], expected,
                           "width: \(input) should compute to \(expected)")
        }
    }

    func testAbsoluteLengthInsideCalcResolvesToPixels() {
        // An absolute length inside a calc() also resolves: the computed
        // value of calc(1in + 1px) is 97px.
        let result = inheritedValues(parent: [:],
                                     declarations: [decl("width", "calc(1in + 1px)")])
        XCTAssertEqual(result["width"], "97px")
    }

    func testRelativeLengthsAreNotConvertedByThisRule() {
        // em/rem stay relative (resolved elsewhere against the font size);
        // a percentage stays a percentage (needs the container, which is a
        // layout read). This rule converts only the absolute units.
        let em = inheritedValues(parent: [:],
                                 declarations: [decl("width", "2em")])
        XCTAssertEqual(em["width"], "2em")
        let pct = inheritedValues(parent: [:],
                                  declarations: [decl("width", "50%")])
        XCTAssertEqual(pct["width"], "50%")
    }

    // MARK: - Inherited properties inherit

    func testInheritedPropertyInheritsFromParent() {
        // `color` is an inherited property (cssPropertyInherits["color"] ==
        // true), so an element that does not declare it inherits the parent's
        // computed value (Cascade 5 §6.3).
        XCTAssertTrue(cssPropertyInherits["color"] == true)
        let parent = ["color": "red"]
        let child: [CascadeInputDeclaration] = []  // declares nothing
        let result = inheritedValues(parent: parent, declarations: child)
        XCTAssertEqual(result["color"], "red")
    }

    func testInheritedPropertyInheritsAcrossSeveralProperties() {
        // `font-size` and `visibility` are also inherited.
        XCTAssertTrue(cssPropertyInherits["font-size"] == true)
        XCTAssertTrue(cssPropertyInherits["visibility"] == true)
        let parent = ["color": "red", "font-size": "16px", "visibility": "visible"]
        let child: [CascadeInputDeclaration] = []
        let result = inheritedValues(parent: parent, declarations: child)
        XCTAssertEqual(result["color"], "red")
        XCTAssertEqual(result["font-size"], "16px")
        XCTAssertEqual(result["visibility"], "visible")
    }

    // MARK: - Non-inherited properties do not inherit

    func testNonInheritedPropertyDoesNotInherit() {
        // `margin` is NOT an inherited property (cssPropertyInherits["margin"]
        // == false), so an element that does not declare it does not inherit
        // the parent's value.
        XCTAssertTrue(cssPropertyInherits["margin"] == false)
        let parent = ["margin": "10px"]
        let child: [CascadeInputDeclaration] = []
        let result = inheritedValues(parent: parent, declarations: child)
        XCTAssertNil(result["margin"])
    }

    func testNonInheritedPropertyNotInheritedEvenWhenParentHasIt() {
        // `background-color` is not inherited; the parent's value is absent
        // from the child's computed values.
        XCTAssertTrue(cssPropertyInherits["background-color"] == false)
        let parent = ["background-color": "blue", "color": "red"]
        let child: [CascadeInputDeclaration] = []
        let result = inheritedValues(parent: parent, declarations: child)
        XCTAssertNil(result["background-color"])
        XCTAssertEqual(result["color"], "red")
    }

    // MARK: - Cascade winner per property

    func testCascadeWinnerPerProperty() {
        // When the element declares a property more than once, the cascade
        // winner's value is the computed value (the !important one wins). The
        // computed value of a color is its computed form, so `blue` computes
        // to `rgb(0, 0, 255)`.
        let parent: [String: String] = [:]
        let normal = decl("color", "red")
        let important = decl("color", "blue", important: true)
        let result = inheritedValues(parent: parent,
                                     declarations: [normal, important])
        XCTAssertEqual(result["color"], "rgb(0, 0, 255)")
    }

    // MARK: - The background shorthand

    func testFontSizeResolvesEmInOtherDeclarations() {
        // The em dimension of a declaration resolves against the element's own
        // font size (CSS Values 4 §em): `line-height: 2em` at an 18px font
        // computes to 36px (important-vs-inline-002).
        let result = inheritedValues(
            parent: [:],
            declarations: [decl("font-size", "18px"),
                           decl("line-height", "2em")])
        XCTAssertEqual(result["line-height"], "36px")
        XCTAssertEqual(result["font-size"], "18px")
    }

    func testBackgroundShorthandSetsBackgroundColor() {
        // The `background` shorthand (CSS Backgrounds 3 §background) sets
        // every background longhand, including `background-color`; a
        // computed-style assertion reads the longhand, so the walk expands
        // the shorthand's color onto it (css3-modsel-14d: `p { background:
        // green; }` computes background-color to green).
        let result = inheritedValues(parent: [:],
                                     declarations: [decl("background", "green")])
        XCTAssertEqual(result["background-color"], "rgb(0, 128, 0)")
        // The shorthand itself still resolves under its own name, in its
        // computed color form.
        XCTAssertEqual(result["background"], "rgb(0, 128, 0)")
    }

    func testBackgroundShorthandWithOtherTermsDoesNotExpand() {
        // A shorthand value with other background terms (an image, a
        // position) is not a plain color, so it does not expand.
        let result = inheritedValues(
            parent: [:],
            declarations: [decl("background", "url(a.png) green")])
        XCTAssertNil(result["background-color"])
    }

    // MARK: - Unknown property

    func testUnknownPropertyIsNotInherited() {
        // An unknown property has no entry in cssPropertyInherits, so it is
        // treated as not inherited (the safe default): the parent's value is
        // absent from the child's computed values.
        XCTAssertNil(cssPropertyInherits["not-a-real-property"])
        let parent = ["not-a-real-property": "x"]
        let child: [CascadeInputDeclaration] = []
        let result = inheritedValues(parent: parent, declarations: child)
        XCTAssertNil(result["not-a-real-property"])
    }

    // MARK: - Shorthand is not inherited

    func testShorthandIsNotInherited() {
        // A shorthand (`border`, "see individual properties") is not in the
        // table, so it is not inherited.
        XCTAssertNil(cssPropertyInherits["border"])
        let parent = ["border": "1px solid"]
        let child: [CascadeInputDeclaration] = []
        let result = inheritedValues(parent: parent, declarations: child)
        XCTAssertNil(result["border"])
    }

    // MARK: - The inherit keyword

    func testInheritCopiesTheParentValueOfANonInheritedProperty() {
        // `inherit` (Cascade 5 §6.2) copies the parent's computed value for
        // ANY property, whether or not it inherits: a non-inherited property
        // (background-color) with `inherit` takes the parent's value, and an
        // inherited property (color) with `inherit` takes the parent's value
        // too. (nested-color-mix-with-currentcolor.)
        let parent = ["background-color": "lch(0 0 none)",
                      "color": "rgb(255, 0, 0)"]
        let decls = [
            decl("background-color", "inherit"),
            decl("color", "inherit"),
        ]
        let result = inheritedValues(parent: parent, declarations: decls)
        XCTAssertEqual(result["background-color"], "lch(0 0 none)")
        XCTAssertEqual(result["color"], "rgb(255, 0, 0)")
    }

    func testInheritOfAnUndeclaredParentPropertyTakesTheInitialValue() {
        // A property the parent does not declare: the root element's parent
        // is the initial value (Cascade 5 §6.3), so an `inherit` with no
        // parent value resolves to the property's initial value when it is
        // known (inherit-initial.html: the root's background-color: inherit
        // computes to transparent).
        let decls = [decl("background-color", "inherit")]
        let result = inheritedValues(parent: [:], declarations: decls)
        XCTAssertEqual(result["background-color"], "rgba(0, 0, 0, 0)")
    }
}
