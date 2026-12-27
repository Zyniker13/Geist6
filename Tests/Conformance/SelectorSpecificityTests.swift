// Specificity (Selectors 4 §17): the (a, b, c) tuple of a selector.
//
// a counts ID selectors, b counts class, attribute, and pseudo-class
// selectors, and c counts type and pseudo-element selectors. The universal
// selector and combinators contribute nothing. A selector list's
// specificity is the max of its selectors'.

import XCTest
@testable import CSS

final class SelectorSpecificityTests: XCTestCase {
    func testUniversalAndCombinators() {
        // * and combinators contribute nothing.
        XCTAssertEqual(specificity("*"), Specificity(a: 0, b: 0, c: 0))
        XCTAssertEqual(specificity("div p"), Specificity(a: 0, b: 0, c: 2))
        XCTAssertEqual(specificity("div > p"), Specificity(a: 0, b: 0, c: 2))
        XCTAssertEqual(specificity("div + p"), Specificity(a: 0, b: 0, c: 2))
        XCTAssertEqual(specificity("div ~ p"), Specificity(a: 0, b: 0, c: 2))
    }

    func testTypeSelector() {
        XCTAssertEqual(specificity("div"), Specificity(a: 0, b: 0, c: 1))
        XCTAssertEqual(specificity("div span"), Specificity(a: 0, b: 0, c: 2))
    }

    func testClassSelector() {
        XCTAssertEqual(specificity(".foo"), Specificity(a: 0, b: 1, c: 0))
        XCTAssertEqual(specificity("div.foo"), Specificity(a: 0, b: 1, c: 1))
        XCTAssertEqual(specificity(".foo.bar"), Specificity(a: 0, b: 2, c: 0))
        // A class prefix counts as one class (Selectors 5 draft
        // #class-prefix: .foo-* has the specificity of .foo).
        XCTAssertEqual(specificity(".foo-*"), Specificity(a: 0, b: 1, c: 0))
        XCTAssertEqual(specificity("div.foo-*"), Specificity(a: 0, b: 1, c: 1))
        XCTAssertEqual(specificity(".foo-*.bar-*"),
                       Specificity(a: 0, b: 2, c: 0))
    }

    func testIDSelector() {
        XCTAssertEqual(specificity("#foo"), Specificity(a: 1, b: 0, c: 0))
        XCTAssertEqual(specificity("div#foo"), Specificity(a: 1, b: 0, c: 1))
        XCTAssertEqual(specificity("#foo.bar"), Specificity(a: 1, b: 1, c: 0))
    }

    func testAttributeSelector() {
        XCTAssertEqual(specificity("[foo]"), Specificity(a: 0, b: 1, c: 0))
        XCTAssertEqual(specificity("div[foo]"), Specificity(a: 0, b: 1, c: 1))
        XCTAssertEqual(specificity("[foo][bar]"), Specificity(a: 0, b: 2, c: 0))
    }

    func testPseudoClass() {
        XCTAssertEqual(specificity(":hover"), Specificity(a: 0, b: 1, c: 0))
        XCTAssertEqual(specificity("div:hover"), Specificity(a: 0, b: 1, c: 1))
    }

    func testFunctionalPseudoClassTakesHighestArgumentSpecificity() {
        // A functional pseudo-class that takes a selector list — :is(), :not(),
        // :has(), :matches() — contributes the FULL specificity of its
        // highest-specificity argument (Selectors 4 §17), not one class;
        // :where() contributes nothing.
        // :is(#id) counts the id (a=1), not one class.
        XCTAssertEqual(specificity(":is(#id)"), Specificity(a: 1, b: 0, c: 0))
        // :is(.a .b) counts the descendant's two classes (b=2).
        XCTAssertEqual(specificity(":is(.a .b)"), Specificity(a: 0, b: 2, c: 0))
        // :not(#id) counts the id.
        XCTAssertEqual(specificity(":not(#id)"), Specificity(a: 1, b: 0, c: 0))
        // :has(.a) counts the class.
        XCTAssertEqual(specificity(":has(.a)"), Specificity(a: 0, b: 1, c: 0))
        // :where() contributes nothing.
        XCTAssertEqual(specificity(":where(.a)"), Specificity(a: 0, b: 0, c: 0))
        XCTAssertEqual(specificity(":where(#id)"), Specificity(a: 0, b: 0, c: 0))
        // The highest-specificity argument wins: :is(.foo, .bar) is one class,
        // :is(.foo, #id) is the id.
        XCTAssertEqual(specificity(":is(.foo, .bar)"),
                       Specificity(a: 0, b: 1, c: 0))
        XCTAssertEqual(specificity(":is(.foo, #id)"),
                       Specificity(a: 1, b: 0, c: 0))
        // :host() takes its highest argument's specificity too (Selectors 4
        // §17, CSS Shadow): :host(#id) is the id, :host(.foo) is one class.
        XCTAssertEqual(specificity(":host(#id)"),
                       Specificity(a: 1, b: 0, c: 0))
        XCTAssertEqual(specificity(":host(.foo)"),
                       Specificity(a: 0, b: 1, c: 0))
    }

    func testPseudoElement() {
        XCTAssertEqual(specificity("div::before"),
                       Specificity(a: 0, b: 0, c: 2))
        XCTAssertEqual(specificity("::before"), Specificity(a: 0, b: 0, c: 1))
    }

    func testSelectorListTakesMax() {
        // A selector list's specificity is the lexicographic max of its
        // selectors': (0,0,1) vs (0,1,0) is (0,1,0); (1,0,0) vs (0,1,0) is
        // (1,0,0); (0,0,1) vs (0,0,1) is (0,0,1).
        XCTAssertEqual(specificity("div, .foo"), Specificity(a: 0, b: 1, c: 0))
        XCTAssertEqual(specificity("#foo, .bar"), Specificity(a: 1, b: 0, c: 0))
        XCTAssertEqual(specificity("div, span"), Specificity(a: 0, b: 0, c: 1))
    }

    func testComparison() {
        XCTAssertTrue(Specificity(a: 0, b: 0, c: 1) < Specificity(a: 0, b: 1, c: 0))
        XCTAssertTrue(Specificity(a: 0, b: 1, c: 0) < Specificity(a: 1, b: 0, c: 0))
        XCTAssertFalse(Specificity(a: 1, b: 0, c: 0) < Specificity(a: 0, b: 1, c: 0))
    }

    /// Parse a selector and return its specificity, failing the test when
    /// the selector does not parse.
    func specificity(_ input: String) -> Specificity {
        guard let selector = parseSelector(input) else {
            XCTFail("could not parse \(input)")
            return Specificity(a: 0, b: 0, c: 0)
        }
        return Specificity.of(selector)
    }
}
