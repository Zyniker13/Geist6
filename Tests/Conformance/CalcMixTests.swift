import XCTest
@testable import CSS

/// Unit tests for calc-mix() (CSS Values 5): weighted mixing of same-unit
/// items. Each item is a value expression optionally followed by a
/// percentage weight; the result is Σ(value × weight) / max(1, Σweight),
/// and omitted weights share the leftover percentage equally.
final class CalcMixTests: XCTestCase {
    /// parseValue then evaluateValue, the shape the WPT harness uses.
    private func topLevel(_ input: String) -> String? {
        guard let value = parseValue(input) else { return nil }
        return evaluateValue(value)
    }

    // MARK: - Weighted mixing

    func testWeightedMix() {
        // Explicit weights: (10 × 0.25 + 20 × 0.75) / 1 = 17.5px.
        XCTAssertEqual(topLevel("calc-mix(10px 25%, 20px 75%)"), "17.5px")
        // Omitted weights share the leftover (100%) equally, so the sum
        // normalizes: (10 × 0.5 + 20 × 0.5) / 1 = 15%.
        XCTAssertEqual(topLevel("calc-mix(10%, 20%)"), "15%")
    }

    func testMixedExplicitAndOmittedWeights() {
        // The leftover after the explicit weights goes to the omitted ones:
        // (1 × 0.5 + 3 × 0.5) / 1 = 2.
        XCTAssertEqual(topLevel("calc-mix(1 50%, 3)"), "2")
        // (1 × 0.25 + 3 × 0.25 + 5 × 0.5) / 1 = 3.5.
        XCTAssertEqual(topLevel("calc-mix(1, 3, 5 50%)"), "3.5")
        // Explicit weights already exceed 100%: the omitted ones get 0, and
        // the sum still normalizes: (0.75 + 2.25) / 1.5 = 2.
        XCTAssertEqual(topLevel("calc-mix(1 75%, 3 75%, 5, 7)"), "2")
    }

    func testCalcWrappedWeights() {
        // A weight may be a calc() block wrapping a percentage. 150% clamps
        // to 100%: (1 × 1 + 3 × 1) / 2 = 2. This is the regression case for
        // the weight-block extraction: the value parser joins component raw
        // texts with spaces, so an item's tokens can carry whitespace after
        // the block's close paren, and the block must be found by walking to
        // its matching paren, not by assuming it ends the item.
        XCTAssertEqual(topLevel("calc-mix(1 calc(150%), 3 100%)"), "2")
        // A negative calc() weight clamps to 0%, so its item drops out:
        // 3 × 1 / 1 = 3.
        XCTAssertEqual(topLevel("calc-mix(1 calc(-50%), 3 100%)"), "3")
    }

    func testZeroWeights() {
        // A 0% weight drops its item out of the sum.
        XCTAssertEqual(topLevel("calc-mix(10px 0%, 20px 100%)"), "20px")
        // Every weight 0%: the result is 0 in the first item's unit.
        XCTAssertEqual(topLevel("calc-mix(10px 0%, 20px 0%)"), "0px")
    }

    func testWeightClamping() {
        // Weights clamp to [0%, 100%]: 200% contributes as 100%.
        XCTAssertEqual(topLevel("calc-mix(10px 200%, 20px 0%)"), "10px")
    }

    // MARK: - Invalid mixes

    func testInvalidMixes() {
        // Every contributing item must have the same unit.
        XCTAssertNil(topLevel("calc-mix(1px, 2%)"))
        // A weight must be a percentage (unitless numbers are invalid).
        XCTAssertNil(topLevel("calc-mix(1 50, 3)"))
    }

    // MARK: - Unresolved mixed length+percentage calc sums

    func testUnresolvedMixedLengthPercentageCalc() {
        // A length and a percentage cannot be combined into one number
        // (Values 4 §10.2 defines no conversion between them), so the sum
        // stays unresolved: calc() serializes it with a percentage term
        // first and a length term after. The zero handling is asymmetric —
        // a zero LENGTH term drops out of the sum (a zero length is
        // "nothing"), while a zero PERCENTAGE term is kept (0% is
        // meaningful relative to the container). These are the WPT
        // calc-mix-serialize text-indent cases and the
        // getComputedStyle-calc-mixed-units fixtures.
        XCTAssertEqual(topLevel("calc(10px + calc-mix(1% 0%, 3px 0%))"),
                       "calc(0% + 10px)")
        XCTAssertEqual(topLevel("calc(10% + calc-mix(1px 0%, 3% 0%))"), "10%")
        XCTAssertEqual(topLevel("calc(10px + calc-mix(10% 50%, 30% 50%))"),
                       "calc(20% + 10px)")
        XCTAssertEqual(topLevel("calc(10px + calc-mix(10% * 1 50%, 30% 50%))"),
                       "calc(20% + 10px)")
        // A zero length drops, leaving the percentage to resolve; a zero
        // percentage is kept, so the sum stays unresolved.
        XCTAssertEqual(topLevel("calc(10% + 0px)"), "10%")
        XCTAssertEqual(topLevel("calc(10px + 0%)"), "calc(0% + 10px)")
        // calc(100% - 100% + 1px): the percentages combine to 0%, which is
        // kept (a zero percentage), so the sum stays unresolved.
        XCTAssertEqual(topLevel("calc(100% - 100% + 1px)"), "calc(0% + 1px)")
        // Percentages combine among themselves and lengths among themselves
        // (em -> px); the mixed sum stays unresolved, percentages first.
        XCTAssertEqual(topLevel("calc(67% - 54% + 4em)"), "calc(13% + 64px)")
        XCTAssertEqual(topLevel("calc(10px + 20%)"), "calc(20% + 10px)")
        XCTAssertEqual(topLevel("calc(10% + 20px)"), "calc(10% + 20px)")
        // Same-category and same-unit sums still resolve (no regression).
        XCTAssertEqual(topLevel("calc(20cqw - 10px)"), "10cqw")
        XCTAssertEqual(topLevel("calc(10px + 5em)"), "90px")
        XCTAssertEqual(topLevel("calc(10% + 20%)"), "30%")
    }

    // MARK: - calc-mix inside the math functions

    func testCalcMixInsideMathFunctions() {
        // calc-mix() is a valid argument of min(), max(), and clamp() (the
        // validator excludes it from the non-math-function rejection there).
        // min((10 × 0.5 + 20 × 0.5), 30px) = 15px.
        XCTAssertEqual(topLevel("min(calc-mix(10px, 20px), 30px)"), "15px")
        XCTAssertNotNil(parseValue("max(calc-mix(1px 50%, 3px 50%), 2px)"))
        XCTAssertNotNil(parseValue("clamp(calc-mix(1px, 3px), 0px, 5px)"))
    }
}