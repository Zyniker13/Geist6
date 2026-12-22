import XCTest
@testable import CSS

/// Unit tests for progress() (CSS Values 5): the progress of a value across a
/// range, (value - start) / (end - start), clamped to [0, 1] unless the
/// optional no-clamp keyword is given. The three arguments must share one type
/// family: a number, an angle (deg, grad, rad, turn), or a length
/// (percentages and lengths are interchangeable, and em/rem resolve to px).
final class ProgressTests: XCTestCase {
    /// parseValue then evaluateValue, the shape the WPT harness uses.
    private func topLevel(_ input: String) -> String? {
        guard let value = parseValue(input) else { return nil }
        return evaluateValue(value)
    }

    // MARK: - The progress formula

    func testProgressFormula() {
        XCTAssertEqual(topLevel("progress(100px, 0px, 100px)"), "1")
        XCTAssertEqual(topLevel("progress(50, 0, 100)"), "0.5")
        XCTAssertEqual(topLevel("progress(90deg, 0deg, 180deg)"), "0.5")
        // A descending range runs backwards: 150 is 1/4 of the way from 200
        // down to 0.
        XCTAssertEqual(topLevel("progress(150, 200, 0)"), "0.25")
        // Mixed units within one family resolve first: 10em = 10rem = 160px.
        XCTAssertEqual(topLevel("progress(10em, 0px, 10em)"), "1")
        XCTAssertEqual(topLevel("progress(10em, 0px, 10rem)"), "1")
        // A percentage is a length for this purpose.
        XCTAssertEqual(topLevel("progress(1%, (10% - 10%), 100%)"), "0.01")
    }

    // MARK: - Clamping

    func testClamping() {
        // Values beyond the range clamp to the ends.
        XCTAssertEqual(topLevel("progress(200px, 0px, 100px)"), "1")
        XCTAssertEqual(topLevel("progress(-100px, 0px, 100px)"), "0")
        // no-clamp lets them through.
        XCTAssertEqual(topLevel("progress(no-clamp 200px, 0px, 100px)"), "2")
        XCTAssertEqual(topLevel("progress(no-clamp -100px, 0px, 100px)"), "-1")
    }

    func testZeroLengthRange() {
        // start == end: the value at the start is 0, and anything else is an
        // unclamped infinity (clamped, it stays 0).
        XCTAssertEqual(topLevel("progress(0, 0, 0)"), "0")
        XCTAssertEqual(topLevel("progress(1, 0, 0)"), "0")
        guard let serialized = topLevel("progress(no-clamp 1, 0, 0)") else {
            return XCTFail("progress(no-clamp 1, 0, 0) did not evaluate")
        }
        XCTAssertEqual(Double(serialized), .infinity)
        guard let negative = topLevel("progress(no-clamp -1, 0, 0)") else {
            return XCTFail("progress(no-clamp -1, 0, 0) did not evaluate")
        }
        XCTAssertEqual(Double(negative), -.infinity)
    }

    // MARK: - Validation

    func testInvalidProgress() {
        // Exactly three arguments, optionally preceded by no-clamp.
        XCTAssertNil(parseValue("progress()"))
        XCTAssertNil(parseValue("progress(1)"))
        XCTAssertNil(parseValue("progress(1, 2)"))
        XCTAssertNil(parseValue("progress(1, 2, 3, 4)"))
        XCTAssertNil(parseValue("progress(no-clamp)"))
        XCTAssertNil(parseValue("progress(no-clamp 1)"))
        // The keyword must lead the first argument.
        XCTAssertNil(parseValue("progress(1 no-clamp, 0, 1)"))
        // All three arguments must share one type family.
        XCTAssertNil(parseValue("progress(5%, 0deg, 8deg)"))
        XCTAssertNil(parseValue("progress(1, 0px, 100)"))
        XCTAssertNil(parseValue("progress(10px * 10px, 10px, 10px)"))
        // A non-numeric argument is invalid.
        XCTAssertNil(parseValue("progress(none, none, none)"))
    }

    func testValidProgress() {
        // The no-clamp keyword, nesting inside calc(), and nesting inside an
        // unknown function all parse.
        XCTAssertNotNil(parseValue("progress(no-clamp 1, 0, 100)"))
        XCTAssertNotNil(parseValue("calc(1px * progress(10deg, 0deg, 10deg))"))
        XCTAssertNotNil(parseValue("scale(progress(100px, 0px, 100px))"))
        XCTAssertNotNil(parseValue("progress(1%, (10% - 10%), 100%)"))
    }

    // MARK: - progress() inside calc()

    func testProgressInsideCalc() {
        // calc() parses progress() into its own parser, so the same formula
        // applies inside an expression.
        XCTAssertEqual(topLevel("calc(0.5 * progress(100px, 0px, 100px))"), "0.5")
        XCTAssertEqual(topLevel("calc(0.5 * progress(200px, 0px, 100px))"), "0.5")
        XCTAssertEqual(topLevel("calc(0.5 * progress(-100px, 0px, 100px))"), "0")
        // A length times a number keeps the length unit.
        XCTAssertEqual(topLevel("calc(50px * progress(100px, 0px, 100px))"), "50px")
        XCTAssertEqual(
            topLevel("calc(1px * progress(abs(10%), (10% - 10%), 100% / 10))"),
            "1px")
    }
}
