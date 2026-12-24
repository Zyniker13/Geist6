// Symbolic alpha values in alpha() (Color 5 §12.4): a var() substitution, a
// layout function (sibling-index(), sibling-count()), or a math function
// containing one. They resolve at substitution/layout time, so they parse and
// are kept unresolved in the computed value, serialized as written in the
// alpha position. The controls mirror the WPT's alpha-color-parsing-invalid
// cases: component keywords and non-numeric junk are not alphas.

import XCTest
@testable import CSS

final class AlphaFunctionTests: XCTestCase {
    func testSymbolicAlphaParsesAndSerializesAsWritten() throws {
        // The WPT alpha-color-parsing-valid cases: a bare layout function,
        // and a calc() that cannot resolve because of one. (CSS green is
        // #008000, so its computed green channel is 128/255.)
        let index = try XCTUnwrap(
            parseColor("alpha(from green / sibling-index())"))
        XCTAssertNil(index.alpha)
        XCTAssertEqual(serialize(color: index),
                       "color(srgb 0 0.5019607843137255 0 / sibling-index())")
        let count = try XCTUnwrap(
            parseColor("alpha(from green / sibling-count())"))
        XCTAssertNil(count.alpha)
        XCTAssertEqual(serialize(color: count),
                       "color(srgb 0 0.5019607843137255 0 / sibling-count())")
        let calc = try XCTUnwrap(
            parseColor("alpha(from green / calc(sibling-index() * 0.2))"))
        XCTAssertNil(calc.alpha)
        XCTAssertEqual(serialize(color: calc),
                       "color(srgb 0 0.5019607843137255 0 / calc(sibling-index() * 0.2))")
        let variable = try XCTUnwrap(
            parseColor("alpha(from red / var(--alpha))"))
        XCTAssertNil(variable.alpha)
        XCTAssertEqual(serialize(color: variable),
                       "color(srgb 1 0 0 / var(--alpha))")
    }

    func testSymbolicAlphaVariants() throws {
        // A var() with a fallback list is still a substitution.
        let fallback = try XCTUnwrap(
            parseColor("alpha(from red / var(--alpha, 0.5))"))
        XCTAssertEqual(serialize(color: fallback),
                       "color(srgb 1 0 0 / var(--alpha, 0.5))")
        // A math function over an unresolved operand stays unresolved.
        let clamped = try XCTUnwrap(
            parseColor("alpha(from red / clamp(0, sibling-index(), 1))"))
        XCTAssertNil(clamped.alpha)
        XCTAssertEqual(serialize(color: clamped),
                       "color(srgb 1 0 0 / clamp(0, sibling-index(), 1))")
        // The alpha keyword inside an unresolvable calc keeps the source's
        // alpha substituted, but the layout function still blocks resolution.
        let mixed = try XCTUnwrap(
            parseColor("alpha(from red / calc(alpha * sibling-index()))"))
        XCTAssertNil(mixed.alpha)
        XCTAssertEqual(serialize(color: mixed),
                       "color(srgb 1 0 0 / calc(alpha * sibling-index()))")
    }

    func testNonSymbolicAlphaJunkStillRejects() {
        // The WPT alpha-color-parsing-invalid controls: component keywords
        // and non-numeric junk are not alphas, a call with arguments is not
        // the zero-argument layout function, an unbalanced var() is not a
        // substitution, and a calc() without an unresolved operand must
        // evaluate (or reject) rather than pass through.
        for input in ["alpha(from red / r)", "alpha(from red / l)",
                      "alpha(from red / red)", "alpha(from red / 5px)",
                      "alpha(from red / foo)",
                      "alpha(from red / calc(r * 0.5))",
                      "alpha(from red / sibling-index(1))",
                      "alpha(from red / var())",
                      "alpha(from red / var(--alpha)",
                      "alpha(from red / alpha alpha)",
                      "alpha(from red / min(1px, 2px))"] {
            XCTAssertNil(parseColor(input), input)
        }
    }
}