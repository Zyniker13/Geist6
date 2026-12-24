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

    func assertValid(_ input: String,
                     file: StaticString = #filePath,
                     line: UInt = #line) {
        XCTAssertNotNil(parseSelector(input), "expected \(input) to parse",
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
        // A trailing hyphen is part of the class name.
        assertRoundTrip(".foo-", ".foo-")
    }

    // MARK: - Class prefix selectors (Selectors 5 draft #class-prefix)

    func testClassPrefixSelector() {
        assertRoundTrip(".foo-*", ".foo-*")
        assertRoundTrip("div.foo-*", "div.foo-*")
        assertRoundTrip("p.foo-*.bar-*", "p.foo-*.bar-*")
        // The universal selector is dropped when a class prefix follows
        // (a class prefix implies a type, like a class).
        assertRoundTrip("*.foo-*", ".foo-*")
        // A bare `*` after a class is not a class prefix: `.foo*` is
        // invalid (the parse-class-prefix fixture).
        assertInvalid(".foo*")
        assertInvalid("div.foo*")
        // Whitespace before the `*` makes it a descendant combinator,
        // not a class prefix.
        assertRoundTrip(".foo- *", ".foo- *")
        // A class prefix inside :has().
        assertRoundTrip(":has(.foo-*)", ":has(.foo-*)")
        assertRoundTrip(":has(.foo-*, .bar-*)", ":has(.foo-*, .bar-*)")
        // Two class prefixes in one compound.
        assertValid(".foo-*.bar-")
    }

    // MARK: - :has() nesting and :host()

    func testHasNesting() {
        // :has() cannot contain another :has() at the top level of its
        // relative selector list (Selectors 4 #has-pseudo; the
        // parse-has-disallow-nesting-has-inside-has fixture).
        assertInvalid(".a:has(.b:has(.c))")
        // A :has() wrapped in :is() or :where() is not a top-level
        // nesting violation; the selector parses but never matches.
        assertValid(":has(:is(:has(*)))")
        // :has() is unforgiving: a syntax error inside invalidates the
        // whole selector.
        assertInvalid(":has(.foo*)")
        assertInvalid("div:has(.foo*, .bar)")
    }

    func testHostPseudoClass() {
        assertRoundTrip(":host", ":host")
        assertRoundTrip(":host(.foo)", ":host(.foo)")
        assertRoundTrip(":host(:is(div))", ":host(:is(div))")
        assertRoundTrip(":host(:where(div))", ":host(:where(div))")
        // Trailing whitespace inside the argument is normalized away.
        assertRoundTrip(":host(:is(div ))", ":host(:is(div))")
        assertRoundTrip(":host(:where(div ))", ":host(:where(div))")
        // :host() takes a compound selector: a combinator between
        // compounds at any depth is invalid (css-scoping; the parse-not
        // fixture marks :host(:not(.a .b)) invalid).
        assertInvalid(":host(:not(.a .b))")
        assertInvalid(":host(.a .b)")
        assertInvalid(":host(:is(div .foo))")
        assertInvalid(":host(> .foo)")
        assertInvalid(":host(,,,)")
        assertInvalid(":host()")
    }

    // MARK: - ::part() and ::slotted() arguments

    func testPartAndSlottedArguments() {
        // ::part() and ::slotted() keep their argument so the selector
        // serializes back with it (the parse-part and parse-is-where
        // fixtures: ::part(foo):is(:hover) round-trips).
        assertRoundTrip("::part(foo)", "::part(foo)")
        assertRoundTrip("::part(foo bar)", "::part(foo bar)")
        assertRoundTrip("::part(--foo)", "::part(--foo)")
        assertRoundTrip("::slotted(div)", "::slotted(div)")
        assertRoundTrip("::part(foo):is(:hover)", "::part(foo):is(:hover)")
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

    /// Pseudo-element ordering (Selectors 4 #pseudo-element-states,
    /// CSS Shadow 1, and the parse-part/parse-slotted/parse-state
    /// fixtures): what may follow a pseudo-element in the same compound.
    func testPseudoElementOrdering() {
        // After a standard pseudo-element, the user action pseudo-classes
        // may follow (Selectors 4 allows any combination of them).
        assertValid("div::before:hover")
        assertValid("::before:focus")
        assertValid("::first-line:hover:focus")
        // The logical combinations may follow any pseudo-element.
        assertValid("::before:is(.foo)")
        assertValid("::slotted(foo):is(.foo)")
        // ::part() may be followed by any pseudo-element but ::part()
        // and by any pseudo-class but the tree-structural ones.
        assertValid("::part(foo)::before")
        assertValid("::part(foo):focus")
        assertValid("::part(foo):lang(en)")
        assertValid("::part(foo):state(bar)")
        assertValid("div::part(foo):hover")
        // ::slotted() may be followed by tree-abiding pseudo-elements
        // (CSS Shadow 1) but no pseudo-class.
        assertValid("::slotted(foo)::before")
        // Nothing may follow a standard pseudo-element with another
        // pseudo-element, a class, an ID, or an attribute.
        assertInvalid("::before::after")
        assertInvalid("::before.foo")
        assertInvalid("div::before.foo")
        assertInvalid("div::before#foo")
        assertInvalid("div::before[foo]")
        // A :has() never follows a pseudo-element.
        assertInvalid("::part(foo):has(li)")
        assertInvalid("::before:has(li)")
        // Tree-structural pseudo-classes do not follow ::part().
        assertInvalid("::part(foo):first-child")
        // ::slotted() takes no pseudo-class, not even a user action one.
        assertInvalid("::slotted(foo):hover")
        assertInvalid("::slotted(foo):first-child")
        assertInvalid("::slotted(foo):lang(en)")
        // :state() follows the same rules as the other pseudo-classes
        // (the parse-state fixture).
        assertInvalid("my-input::after:state(foo)")
        assertInvalid("::before:state(foo)")
        assertValid("::part(inner):state(bar)::before")
        // A pseudo-class that precedes the pseudo-element in the same
        // simple selector is not validated against it (the parse-state
        // fixture: my-input[type="foo"]:state(--0)::before is valid, and
        // the dashed ident --0 is one ident argument).
        assertValid("my-input[type=\"foo\"]:state(--0)::before")
        assertValid(":state(foo)::before")
        // At most one ::part() (and one part-family pseudo-element) per
        // selector (the parse-part fixture).
        assertInvalid("::part(foo)::part(bar)")
        assertInvalid("::part(foo) + ::part(bar)")
        // A simple selector carries at most one pseudo-element; the
        // equivalent form without a type selector is the valid one.
        assertInvalid("div::part(foo)::before")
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