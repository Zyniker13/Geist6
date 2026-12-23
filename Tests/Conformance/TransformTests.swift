import XCTest
@testable import CSS

/// Unit tests for scale() (CSS Transforms 1) evaluated as a computed matrix:
/// the WPT's transform computed cases pin scale(x) and scale(x, y) to
/// matrix(x, 0, 0, y, 0, 0), with NaN factors computing to 0.
final class TransformTests: XCTestCase {

    private func computed(_ input: String) -> String? {
        guard let value = parseValue(input) else { return nil }
        return evaluateValue(value)
    }

    func testScaleSerializesAsMatrix() {
        XCTAssertEqual(computed("scale(0.5)"), "matrix(0.5, 0, 0, 0.5, 0, 0)")
        XCTAssertEqual(computed("scale(1)"), "matrix(1, 0, 0, 1, 0, 0)")
        // Two arguments: the second is the y factor.
        XCTAssertEqual(computed("scale(2, 3)"), "matrix(2, 0, 0, 3, 0, 0)")
    }

    func testScaleEvaluatesNestedFunctions() {
        // The argument forms the WPT's transform cases use: min()/max(),
        // progress(), calc() over them, and the math functions.
        XCTAssertEqual(computed("scale(min(.1))"), "matrix(0.1, 0, 0, 0.1, 0, 0)")
        XCTAssertEqual(computed("scale(max(.1, .2, .3))"), "matrix(0.3, 0, 0, 0.3, 0, 0)")
        XCTAssertEqual(computed("scale(progress(100px, 0px, 100px))"),
                       "matrix(1, 0, 0, 1, 0, 0)")
        XCTAssertEqual(computed("scale(calc(0.5 * progress(-100px, 0px, 100px)))"),
                       "matrix(0, 0, 0, 0, 0, 0)")
        XCTAssertEqual(computed("scale(round(1.1,1))"), "matrix(1, 0, 0, 1, 0, 0)")
        XCTAssertEqual(computed("scale(mod(1,1))"), "matrix(0, 0, 0, 0, 0, 0)")
        XCTAssertEqual(computed("scale(rem(1,1))"), "matrix(0, 0, 0, 0, 0, 0)")
    }

    func testScaleNaNFactorsComputeToZero() {
        // round(1,0), mod(1,0), and rem(1,0) are NaN; a NaN scale factor
        // computes to 0 in the matrix (the WPT pins matrix(0, 0, 0, 0, 0, 0)).
        XCTAssertEqual(computed("scale(calc(round(1,0)))"),
                       "matrix(0, 0, 0, 0, 0, 0)")
        XCTAssertEqual(computed("scale(calc(mod(1,0)))"),
                       "matrix(0, 0, 0, 0, 0, 0)")
        XCTAssertEqual(computed("scale(calc(rem(1,0)))"),
                       "matrix(0, 0, 0, 0, 0, 0)")
    }

    func testScaleRejectsInvalidArguments() {
        // No arguments, three arguments, and a dimensioned factor are not a
        // computable scale(): they stay unhandled instead of serializing a
        // wrong matrix.
        XCTAssertNil(computed("scale()"))
        XCTAssertNil(computed("scale(1, 2, 3)"))
        XCTAssertNil(computed("scale(10px)"))
    }
}