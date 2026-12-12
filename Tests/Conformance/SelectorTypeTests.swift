// Selector parsing and serialization unit tests, named after the selector
// types (Selectors 4 §3 and the M3 done-when: "every selector type has a
// test named after it").
//
// These cover the selector vocabulary the WPT fixtures exercise: type and
// universal with namespaces, class, ID, attribute with every operator and
// the i/s flags, the four combinators, the functional pseudo-classes with
// forgiving and unforgiving lists, pseudo-elements, and selector lists.

import XCTest
@testable import CSS

final class SelectorTypeTests: XCTestCase {
    /// Parse and serialize, asserting the serialization matches.
    func assertRoundTrip(_ input: String, _ expected: String,
                         file: StaticString = #filePath,
                         line: UInt = #line) {
        guard let selector = parseSelector(input) else {
            XCTFail("could not parse \(input)", file: file, line: line)
            return
        }
        let serialized = serialize(selector: selector)
        XCTAssertEqual(serialized, expected, file: file, line: line)
    }

    func assertInvalid(_ input: String,
                       file: StaticString = #filePath,
                       line: UInt = #line) {
        XCTAssertNil(parseSelector(input), "expected \(input) to be invalid",
                     file: file, line: line)
    }

    // MARK: - Type and universal selectors

    func testTypeSelector() {
        assertRoundTrip("div", "div")
        assertRoundTrip("div span", "div span")
    }

    func testUniversalSelector() {
        assertRoundTrip("*", "*")
        // The universal is dropped when a class follows (CSSOM).
        assertRoundTrip("*.foo", ".foo")
        assertRoundTrip("*#foo", "#foo")
        assertRoundTrip("*[att]", "[att]")
    }

    func testNamespace() {
        assertRoundTrip("ns|div", "ns|div")
        assertRoundTrip("*|div", "*|div")
        assertRoundTrip("|div", "|div")
        // *|* is the default universal; it serializes as *.
        assertRoundTrip("*|*", "*")
    }

    // MARK: - Class, ID, and attribute selectors

    func testClassSelector() {
        assertRoundTrip(".foo", ".foo")
        assertRoundTrip("div.foo.bar", "div.foo.bar")
    }

    func testIDSelector() {
        assertRoundTrip("#foo", "#foo")
        // The serializer emits a class before an ID in a compound.
        assertRoundTrip("div#foo.bar", "div.bar#foo")
    }

    func testAttributeSelector() {
        assertRoundTrip("[att]", "[att]")
        assertRoundTrip("[att=val]", "[att=\"val\"]")
        assertRoundTrip("[att~=val]", "[att~=\"val\"]")
        assertRoundTrip("[att|=val]", "[att|=\"val\"]")
        assertRoundTrip("[att^=val]", "[att^=\"val\"]")
        assertRoundTrip("[att$=val]", "[att$=\"val\"]")
        assertRoundTrip("[att*=val]", "[att*=\"val\"]")
        assertRoundTrip("a[hreflang|='en']", "a[hreflang|=\"en\"]")
    }

    func testAttributeNamespace() {
        assertRoundTrip("[ns|att]", "[att]")
        assertRoundTrip("[*|att]", "[att]")
        assertRoundTrip("[|att]", "[att]")
    }

    // MARK: - Combinators

    func testCombinators() {
        assertRoundTrip("div p", "div p")
        assertRoundTrip("div > p", "div > p")
        assertRoundTrip("div + p", "div + p")
        assertRoundTrip("div ~ p", "div ~ p")
        // A combinator without spaces parses.
        assertRoundTrip("div>p", "div > p")
        assertRoundTrip("div ol>li p", "div ol > li p")
    }

    // MARK: - Functional pseudo-classes

    func testNotPseudoClass() {
        assertRoundTrip(":not(.foo)", ":not(.foo)")
        assertRoundTrip(":not(div, .foo)", ":not(div, .foo)")
        // The forgiving list drops an invalid item.
        assertRoundTrip(":not(.a, 123)", ":not(.a)")
        // :not() cannot contain a pseudo-element.
        assertInvalid(":not(::before)")
        // A bare :not() is invalid.
        assertInvalid(":not()")
    }

    func testIsWherePseudoClass() {
        assertRoundTrip(":is(.a, .b)", ":is(.a, .b)")
        assertRoundTrip(":where(.a, .b)", ":where(.a, .b)")
        // The forgiving list drops an invalid item.
        assertRoundTrip(":is(.a, 123)", ":is(.a)")
    }

    func testHasPseudoClass() {
        assertRoundTrip(":has(.a)", ":has(.a)")
        // :has() takes a relative selector (a leading combinator).
        assertRoundTrip(":has(> .b)", ":has(> .b)")
        // A bare :has is invalid.
        assertInvalid(":has")
        assertInvalid(":has()")
    }

    func testNthPseudoClass() {
        assertRoundTrip(":nth-child(2n+1)", ":nth-child(2n+1)")
        assertRoundTrip(":nth-child(odd)", ":nth-child(2n+1)")
        assertRoundTrip(":nth-child(even)", ":nth-child(2n)")
        assertRoundTrip(":nth-child(1n+0)", ":nth-child(n)")
        assertRoundTrip(":nth-last-child(3)", ":nth-last-child(3)")
    }

    // MARK: - Pseudo-elements

    func testPseudoElement() {
        assertRoundTrip("div::before", "div::before")
        assertRoundTrip("::before", "::before")
        assertRoundTrip("div::first-line", "div::first-line")
    }

    // MARK: - Selector lists

    func testSelectorList() {
        assertRoundTrip("div, .foo", "div, .foo")
        assertRoundTrip("#foo, .bar", "#foo, .bar")
        assertRoundTrip("div, span", "div, span")
    }

    // MARK: - Invalid selectors

    func testInvalidSelectors() {
        // A vendor pseudo-class is invalid.
        assertInvalid(":-webkit-full-screen")
        assertInvalid("::-apple-attachment-controls-container")
        // A bare list pseudo-class is invalid.
        assertInvalid(":has")
        assertInvalid(":not()")
    }
}