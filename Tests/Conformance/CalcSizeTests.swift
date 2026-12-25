import XCTest
@testable import CSS

/// Unit tests for calc-size() parsing (css-sizing-4 §calc-size). calc-size()
/// takes a basis — a size keyword, `any`, a nested calc-size(), or a calc-sum —
/// and a calc-sum in which the `size` keyword is a valid operand (it refers to
/// the resolved basis). The `size` operand is scoped to calc-size()'s calc-sum:
/// it is not an operand of calc() or of a bare math function.
final class CalcSizeTests: XCTestCase {

    // MARK: - The `size` operand inside a calc-sum

    func testCalcSizeSignOfSize() {
        // The WPT calc-size-parsing case that motivated the fix: sign(size) is
        // a math function whose operand is the `size` keyword. Before the fix
        // the sign() argument validation rejected `size`, so the whole value
        // failed to parse.
        XCTAssertNotNil(parseValue("calc-size(10px, sign(size) * size)"))
    }

    func testCalcSizeValidValues() {
        // Every value_valid input from the calc-size-parsing fixture must parse.
        XCTAssertNotNil(parseValue("calc-size(auto, size)"))
        XCTAssertNotNil(parseValue("calc-size(max-content, size)"))
        XCTAssertNotNil(parseValue("calc-size(fit-content, size)"))
        XCTAssertNotNil(parseValue("calc-size(min-content, size * 2)"))
        XCTAssertNotNil(parseValue("calc-size(max-content, size / 2)"))
        XCTAssertNotNil(parseValue("calc-size(fit-content, 30px + size / 2)"))
        XCTAssertNotNil(parseValue("calc-size(fit-content, 50% + size / 2)"))
        XCTAssertNotNil(parseValue("calc-size(any, 25em)"))
        XCTAssertNotNil(parseValue("calc-size(any, 40%)"))
        XCTAssertNotNil(parseValue("calc-size(any, 50px + 30%)"))
        XCTAssertNotNil(parseValue("calc-size(any, 50px)"))
        XCTAssertNotNil(parseValue("calc-size(30px, 25em)"))
        XCTAssertNotNil(parseValue("calc-size(0px, 0px)"))
        XCTAssertNotNil(parseValue("calc-size(content, size)"))
    }

    func testCalcSizeNestedBasis() {
        // A nested calc-size() is a valid basis.
        XCTAssertNotNil(parseValue("calc-size(calc-size(any, 30px), size)"))
        XCTAssertNotNil(parseValue("calc-size(calc-size(any, 30px), 25em)"))
        XCTAssertNotNil(parseValue("calc-size(calc-size(2in, 30px), 25em)"))
        XCTAssertNotNil(parseValue("calc-size(calc-size(min-content, 30px), 25em)"))
        XCTAssertNotNil(parseValue("calc-size(calc-size(min-content, size), size)"))
    }

    // MARK: - Arity and basis

    func testCalcSizeRequiresTwoArguments() {
        // calc-size() takes exactly two arguments; a missing one is invalid.
        XCTAssertNil(parseValue("calc-size()"))
        XCTAssertNil(parseValue("calc-size(30px)"))
        XCTAssertNil(parseValue("calc-size(size)"))
    }

    func testCalcSizeBasisMustBeASizeKeywordOrExpression() {
        // An unknown ident is not a valid basis.
        XCTAssertNil(parseValue("calc-size(banana, 10px)"))
        // `none` is not usable inside calc-size() (css-sizing-4).
        XCTAssertNil(parseValue("calc-size(none, size)"))
    }

    // MARK: - `size` stays scoped to calc-size()

    func testSizeIsNotAnOperandOutsideCalcSize() {
        // `size` is only an operand inside calc-size()'s calc-sum. In a bare
        // math function it is not a valid operand, so sign(size) does not
        // parse. This guards against a fix that made `size` a global operand.
        XCTAssertNil(parseValue("sign(size)"))
    }
}