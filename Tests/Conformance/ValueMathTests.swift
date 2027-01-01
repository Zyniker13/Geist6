import XCTest
@testable import CSS

/// Unit tests for the CSS Values 4 math function family evaluated inside
/// calc(). Only exactly representable results are asserted here; the WPT
/// suite pins the fuzzy end-to-end behavior. `evaluateCalc` takes the
/// contents of a calc() expression (without the calc() wrapper).
final class ValueMathTests: XCTestCase {

    // MARK: - Trigonometric functions

    func testSinCosTanWithUnitlessRadians() {
        XCTAssertEqual(evaluateCalc("sin(0)"), "0")
        XCTAssertEqual(evaluateCalc("cos(0)"), "1")
        XCTAssertEqual(evaluateCalc("tan(0)"), "0")
        XCTAssertEqual(evaluateCalc("cos(pi)"), "-1")
        XCTAssertEqual(evaluateCalc("sin(pi / 2)"), "1")
    }

    func testTrigAcceptsAngleUnits() {
        // An angle argument converts to radians before evaluating.
        XCTAssertEqual(evaluateCalc("sin(0deg)"), "0")
        XCTAssertEqual(evaluateCalc("cos(0turn)"), "1")
        XCTAssertEqual(evaluateCalc("tan(0grad)"), "0")
        // A non-angle unit is not a valid trig argument.
        XCTAssertNil(evaluateCalc("sin(1px)"))
    }

    func testCalcTrigRadians() {
        XCTAssertEqual(calcTrigRadians(1, ""), 1.0)
        XCTAssertEqual(calcTrigRadians(1, "rad"), 1.0)
        XCTAssertEqual(calcTrigRadians(0.5, "turn"), Double.pi)
        XCTAssertEqual(calcTrigRadians(0, "deg"), 0)
        XCTAssertEqual(calcTrigRadians(0, "grad"), 0)
        XCTAssertNil(calcTrigRadians(1, "px"))
    }

    func testInverseTrigReturnsDegrees() {
        XCTAssertEqual(evaluateCalc("asin(0)"), "0deg")
        XCTAssertEqual(evaluateCalc("acos(1)"), "0deg")
        XCTAssertEqual(evaluateCalc("atan(0)"), "0deg")
        XCTAssertEqual(evaluateCalc("atan2(0, 1)"), "0deg")
        // Out-of-domain input is NaN, and a NaN calc result computes to 0
        // with the unit normalized (an angle keeps deg).
        XCTAssertEqual(evaluateCalc("asin(2)"), "0deg")
        XCTAssertEqual(evaluateCalc("acos(-2)"), "0deg")
    }

    func testTrigInLargerExpression() {
        // The shape the relative-color WPT cases use: sin of a keyword,
        // scaled back into a percentage.
        XCTAssertEqual(evaluateCalc("(sin(0) + 1) * 50"), "50")
        XCTAssertEqual(evaluateCalc("sin(0) * 100"), "0")
    }

    // MARK: - Power, exponential, and logarithm

    func testPow() {
        XCTAssertEqual(evaluateCalc("pow(2, 3)"), "8")
        XCTAssertEqual(evaluateCalc("pow(2, 0)"), "1")
        XCTAssertEqual(evaluateCalc("pow(9, 0.5)"), "3")
        // An integer exponent keeps the base's unit; a fractional one is unitless.
        XCTAssertEqual(evaluateCalc("pow(2px, 3)"), "8px")
        XCTAssertFalse(evaluateCalc("pow(2px, 0.5)")?.hasSuffix("px") ?? true)
        XCTAssertNil(evaluateCalc("pow(2)"))
    }

    func testExpAndLog() {
        XCTAssertEqual(evaluateCalc("exp(0)"), "1")
        XCTAssertEqual(evaluateCalc("exp(1)"), "2.71828182845905")
        // log(x) is the natural logarithm; log(x, base) is the value first.
        XCTAssertEqual(evaluateCalc("log(1)"), "0")
        XCTAssertEqual(evaluateCalc("log(100, 10)"), "2")
        XCTAssertEqual(evaluateCalc("log(1, 2)"), "0")
        // log(0) is negative infinity, which serializes as calc(-infinity)
        // (the WPT's value_valid cases pin calc(log(0)) as calc(-infinity));
        // properties clamp it (the WPT opacity case).
        XCTAssertEqual(evaluateCalc("log(0)"), "calc(-infinity)")
    }

    // MARK: - Hypotenuse, mod, and rem

    func testHypot() {
        XCTAssertEqual(evaluateCalc("hypot(3, 4)"), "5")
        XCTAssertEqual(evaluateCalc("hypot(3px, 4px)"), "5px")
        XCTAssertEqual(evaluateCalc("hypot(1)"), "1")
        XCTAssertEqual(evaluateCalc("hypot(0, 0)"), "0")
        // No arguments is not a valid hypot.
        XCTAssertNil(evaluateCalc("hypot()"))
    }

    func testModAndRem() {
        // mod(a, b) = a - b * floor(a / b): the result takes the sign of b.
        XCTAssertEqual(evaluateCalc("mod(10, 3)"), "1")
        XCTAssertEqual(evaluateCalc("mod(-10, 3)"), "2")
        XCTAssertEqual(evaluateCalc("mod(10, -3)"), "-2")
        // rem(a, b) is the remainder with the sign of a, like fmod.
        XCTAssertEqual(evaluateCalc("rem(10, 3)"), "1")
        XCTAssertEqual(evaluateCalc("rem(-10, 3)"), "-1")
        XCTAssertEqual(evaluateCalc("rem(10, -3)"), "1")
        // Both keep the dividend's unit.
        XCTAssertEqual(evaluateCalc("mod(10px, 3px)"), "1px")
        XCTAssertEqual(evaluateCalc("rem(10px, 3px)"), "1px")
        // A zero divisor is NaN (the WPT pins calc(mod(1,0)) and calc(rem(1,0))
        // as NaN); inside calc() the NaN funnel serializes it as "0px".
        XCTAssertEqual(evaluateCalc("mod(1, 0)"), "0px")
        XCTAssertEqual(evaluateCalc("rem(1, 0)"), "0px")
    }

    // MARK: - Clamping functions

    func testMinAndMax() {
        XCTAssertEqual(evaluateCalc("min(3, 1, 2)"), "1")
        XCTAssertEqual(evaluateCalc("max(3, 1, 2)"), "3")
        XCTAssertEqual(evaluateCalc("min(3.5, 1.25)"), "1.25")
        XCTAssertEqual(evaluateCalc("max(1)"), "1")
        // The result keeps the selected argument's unit.
        XCTAssertEqual(evaluateCalc("min(3px, 1px)"), "1px")
        // No arguments is not a valid min/max.
        XCTAssertNil(evaluateCalc("min()"))
        XCTAssertNil(evaluateCalc("max()"))
    }

    // The quarter-millimetre length unit is case-insensitive: both `q` and
    // `Q` are valid (CSS Syntax 4.3.3; Values 4 §10.4 absolute lengths). The
    // value parser listed only `Q`, so `101.6q` was rejected; both cases are
    // now accepted as lengths.
    func testQuarterMillimetreUnitIsCaseInsensitive() {
        XCTAssertNotNil(parseValue("101.6q"))
        XCTAssertNotNil(parseValue("101.6Q"))
        // It is a length: it participates in length arithmetic.
        XCTAssertEqual(evaluateCalc("101.6q - 1.6q"), "100q")
    }

    func testClamp() {
        // clamp(min, val, max) = max(min, min(val, max)).
        XCTAssertEqual(evaluateCalc("clamp(1, 5, 9)"), "5")
        XCTAssertEqual(evaluateCalc("clamp(1, -5, 9)"), "1")
        XCTAssertEqual(evaluateCalc("clamp(1, 15, 9)"), "9")
        XCTAssertEqual(evaluateCalc("clamp(1px, 5px, 3px)"), "3px")
        // clamp takes exactly three arguments.
        XCTAssertNil(evaluateCalc("clamp(1, 2)"))
        XCTAssertNil(evaluateCalc("clamp(1, 2, 3, 4)"))
    }

    // MARK: - Units in arithmetic

    /// Evaluate a calc and assert the result is `value` in `unit` (within
    /// floating-point slack for the unit conversions).
    private func assertCalc(_ expr: String, _ value: Double, _ unit: String,
                            file: StaticString = #filePath,
                            line: UInt = #line) {
        guard let text = evaluateCalc(expr) else {
            XCTFail("\(expr) did not evaluate", file: file, line: line)
            return
        }
        guard !unit.isEmpty ? text.hasSuffix(unit) : true,
              let v = Double(unit.isEmpty ? text
                                 : String(text.dropLast(unit.count))) else {
            XCTFail("\(expr) evaluated to \(text), expected \(value)\(unit)",
                    file: file, line: line)
            return
        }
        XCTAssertEqual(v, value, accuracy: 1e-9, file: file, line: line)
    }

    func testAngleAdditionAcrossUnits() {
        // Angles add and subtract across units: both convert to a common
        // unit (Values 4 §10.2), and the result serializes in degrees. The
        // relative-color WPT cases pin the hue results.
        assertCalc("90deg + (pi * 0.5rad)", 180, "deg")
        assertCalc("0.25turn + 100grad", 180, "deg")
        assertCalc("1turn - 90deg", 270, "deg")
        // Same-unit operands need no conversion and keep the unit.
        XCTAssertEqual(evaluateCalc("2rad + 2rad"), "4rad")
        // A length and an angle are not compatible.
        XCTAssertNil(evaluateCalc("10px + 1deg"))
    }

    func testLengthUnitsCombineAcrossUnits() {
        // Two length dimensions of different units combine as-is, keeping the
        // left operand's unit (Values 4 §10.2): the WPT
        // contrast-color-function-calc-container case pins sign(20cqw - 10px)
        // inside a color() component. Every length unit is a <length>, so no
        // conversion is defined between them and the result stays a <length>.
        XCTAssertEqual(evaluateCalc("20cqw - 10px"), "10cqw")
        XCTAssertEqual(evaluateCalc("10px - 5cqh"), "5px")
        // A percentage and a length cannot be combined into one number (no
        // conversion is defined between them), so the sum stays unresolved and
        // serializes as calc() with the percentage term first (the WPT
        // calc-mix-serialize text-indent cases and the
        // getComputedStyle-calc-mixed-units fixtures pin calc(10px + 20%) ->
        // calc(20% + 10px)). A unitless number, an angle, or a time likewise
        // does not combine with a length: 1px + 1 and 10px + 1deg stay
        // invalid, and the WPT color-invalid-relative-color cases pin
        // calc(r + 1%) and calc(h + 1%) as invalid.
        XCTAssertEqual(evaluateCalc("1px + 1%"), "calc(1% + 1px)")
        XCTAssertEqual(evaluateCalc("1% + 1px"), "calc(1% + 1px)")
        XCTAssertNil(evaluateCalc("1px + 1"))
        XCTAssertNil(evaluateCalc("10px + 1deg"))
        XCTAssertNil(evaluateCalc("1px + 1s"))
    }

    func testAngleDivisionCancelsUnits() {
        // angle / angle is a unitless number: the ratio in a common unit.
        // 50deg * (180 / pi) is 2864.79deg, the same angle as 50rad, so
        // the quotient is exactly 1 (the WPT sin(l * ...) case).
        assertCalc("50rad / (50deg * (180 / pi))", 1, "")
        assertCalc("360deg / 1turn", 1, "")
        // angle / number keeps the angle's unit.
        assertCalc("50rad / 50", 1, "rad")
        assertCalc("90deg / 3", 30, "deg")
        // Dimensions of the same unit divide to a unitless number.
        assertCalc("10px / 5px", 2, "")
        // number / dimension and dimension * dimension are invalid.
        XCTAssertNil(evaluateCalc("1 / 2rad"))
        XCTAssertNil(evaluateCalc("2px * 3px"))
        // The font-relative-units case: a length quotient times an angle.
        assertCalc("1em / 1px * 1deg", 16, "deg")
    }

    // MARK: - Constants and basics

    func testConstants() {
        // Computed numbers serialize at 15 significant digits (see
        // testComputedNumbersSerializeTo15SignificantDigits); pi and e round
        // there, and no WPT case expects more than 11 significant digits.
        XCTAssertEqual(evaluateCalc("pi"), "3.14159265358979")
        XCTAssertEqual(evaluateCalc("e"), "2.71828182845905")
        XCTAssertEqual(evaluateCalc("pi * 0"), "0")
        XCTAssertEqual(evaluateCalc("2 * pi"), "6.28318530717959")
    }

    // MARK: - Calc constants in parsed values

    // CSS Values 4 section 10.5 defines <calc-constant> = pi | e | infinity
    // | NaN, and these are valid operands inside calc() and the math
    // functions. The evaluator always accepted them, but the operand
    // validators (validateCalcContents and validateNumericExpression)
    // rejected pi and e as unknown idents, so parseValue rejected inputs
    // like calc(sibling-index() * 2rad * pi) — the WPT tree-counting
    // calc-sibling-function-parsing value_valid cases. Unknown idents are
    // still rejected, and the keywords stay case-insensitive like the other
    // calc keywords.
    func testCalcConstantsParse() {
        XCTAssertNotNil(parseValue("calc(pi)"))
        XCTAssertNotNil(parseValue("calc(2rad * pi)"))
        XCTAssertNotNil(parseValue("calc(e)"))
        XCTAssertNotNil(parseValue("calc(pi * 1rad)"))
        // The two WPT tree-counting cases the validators used to reject.
        XCTAssertNotNil(parseValue("calc(sibling-index() * 2rad * pi)"))
        XCTAssertNotNil(parseValue("calc(sibling-count() * 1rad * pi)"))
        // Math functions accept calc constants as operands too.
        XCTAssertNotNil(parseValue("min(1, pi)"))
        XCTAssertNotNil(parseValue("max(e, 1)"))
        // Case-insensitive, like infinity and NaN.
        XCTAssertNotNil(parseValue("calc(PI)"))
        XCTAssertNotNil(parseValue("calc(E)"))
        // infinity and NaN keep working.
        XCTAssertNotNil(parseValue("calc(infinity)"))
        XCTAssertNotNil(parseValue("calc(NaN)"))
        // Unknown idents are still rejected, in calc() and in math functions
        // ("r" is not: it is a relative-color component keyword the validator
        // accepts everywhere and the color parser confines to a relative color).
        XCTAssertNil(parseValue("calc(r)"))
        XCTAssertNil(parseValue("calc(pi r)"))
        XCTAssertNil(parseValue("min(1, z)"))
    }

    func testPreExistingFunctionsStillWork() {
        // The sign/abs/sqrt/round family predates the math expansion and must
        // keep working alongside it.
        XCTAssertEqual(evaluateCalc("sign(-4)"), "-1")
        XCTAssertEqual(evaluateCalc("abs(-2.5)"), "2.5")
        XCTAssertEqual(evaluateCalc("sqrt(16)"), "4")
        XCTAssertEqual(evaluateCalc("round(2.5)"), "3")
        XCTAssertEqual(evaluateCalc("floor(2.9)"), "2")
        XCTAssertEqual(evaluateCalc("ceil(2.1)"), "3")
        // NaN from sqrt(-1) computes to 0; a unitless NaN resolves to px.
        XCTAssertEqual(evaluateCalc("sqrt(-1)"), "0px")
    }

    func testTopLevelMathFunctionDispatch() {
        // Math functions evaluated at the top level (not inside calc()) go through
        // evaluateFunction's math dispatch and reuse applyMathFunction. These are the
        // shapes the css-values serialize WPT cases use for opacity. Before the
        // dispatch existed evaluateValue returned nil for each of these.
        func topLevel(_ input: String) -> String? {
            guard let value = parseValue(input) else { return nil }
            return evaluateValue(value)
        }
        XCTAssertEqual(topLevel("round(1.1, 1)"), "1")
        XCTAssertEqual(topLevel("mod(1, 1)"), "0")
        XCTAssertEqual(topLevel("rem(1, 1)"), "0")
        XCTAssertEqual(topLevel("sqrt(1)"), "1")
        XCTAssertEqual(topLevel("pow(1, 1)"), "1")
        XCTAssertEqual(topLevel("hypot(1)"), "1")
        XCTAssertEqual(topLevel("exp(0)"), "1")
        XCTAssertEqual(topLevel("log(1)"), "0")
        // A zero divisor is NaN (the WPT pins calc(mod(1,0)) as NaN); the NaN
        // serializes as calc(NaN) (the WPT's numeric-testcommon cases pin the
        // calc() keyword form).
        XCTAssertEqual(topLevel("mod(1, 0)"), "calc(NaN)")
    }

    // MARK: - Number serialization sign

    func testNumberTextDoesNotDoubleSign() {
        // A negative value already carries its sign (the tokenizer stores a
        // negative value for a negative token), so numberText must not prepend
        // another sign prefix. The old code did, producing "--0.4", which then
        // re-parsed as a stray "-" delimiter followed by a number and broke the
        // calc()/min() argsText behind the opacity computed-value cases.
        XCTAssertEqual(numberText(-0.4, sign: .minus), "-0.4")
        XCTAssertEqual(numberText(-2.0, sign: .minus), "-2")
        XCTAssertEqual(numberText(-0.4, sign: nil), "-0.4")
        // A non-negative value still gets the forced sign prefix.
        XCTAssertEqual(numberText(0.4, sign: .minus), "-0.4")
        XCTAssertEqual(numberText(0.4, sign: .plus), "+0.4")
        XCTAssertEqual(numberText(0.4, sign: nil), "0.4")
    }

    // MARK: - Computed number serialization precision

    func testComputedNumbersSerializeTo15SignificantDigits() {
        // Browsers do not surface the full round-trip precision of binary
        // arithmetic in computed values: the WPT's minmax-number-serialize
        // cases expect calc(min(.1) + min(.2)) to serialize as "0.3", not
        // "0.30000000000000004".
        XCTAssertEqual(evaluateCalc("min(.1) + min(.2)"), "0.3")
        XCTAssertEqual(evaluateCalc("max(.1) + max(.2)"), "0.3")
        XCTAssertEqual(numberText(0.1 + 0.2, sign: nil), "0.3")
        // Values already exact within 15 significant digits are unchanged,
        // and rounding may promote a value to a whole number.
        XCTAssertEqual(numberText(0.1, sign: nil), "0.1")
        XCTAssertEqual(numberText(0.3, sign: nil), "0.3")
        XCTAssertEqual(numberText(9.999999999999999, sign: nil), "10")
        // Color components keep full round-trip precision (pinned by
        // ColorTests.testTinyComponentsSerializeAsPlainDecimal; the WPT
        // compares them fuzzily), so the color serializer is untouched.
        XCTAssertEqual(serializeNumber(0.00006794727041170567),
                       "0.00006794727041170567")
    }

    // The color-internal calc evaluation (exact: true) keeps full round-trip
    // precision: its result is an intermediate value re-parsed as a
    // ColorComponent and re-serialized by the color serializer, so rounding
    // here would drop the last digits of a component (pinned by
    // ColorTests.testRelativeColorTargetSpaceKeywordsInMathFunctions). The
    // default (computed-value serialization) still rounds to 15 significant
    // digits.
    func testExactCalcKeepsFullPrecision() {
        XCTAssertEqual(evaluateCalc("0.1 + 0.2"), "0.3")
        XCTAssertEqual(evaluateCalc("0.1 + 0.2", exact: true),
                       "0.30000000000000004")
        // Integer results keep the same shape in both modes.
        XCTAssertEqual(evaluateCalc("pow(2, 3)", exact: true), "8")
        // The NaN funnel (NaN computes to 0, unitless resolves to px) runs
        // before the precision choice, so it is identical in both modes.
        XCTAssertEqual(evaluateCalc("0 / 0"), "0px")
        XCTAssertEqual(evaluateCalc("0 / 0", exact: true), "0px")
    }

    // A zero divisor makes round/mod/rem NaN (the WPT round-mod-rem-serialize
    // cases pin calc(round(1,0)), calc(mod(1,0)), and calc(rem(1,0)) as NaN,
    // computed as 0). round() with a nonzero step rounds to the nearest
    // multiple of the step, not to the nearest integer.
    func testRoundModRemZeroDivisorIsNaN() {
        XCTAssertTrue(applyMathFunction("round", [(1, ""), (0, "")])?.0.isNaN
                          == true)
        XCTAssertTrue(applyMathFunction("mod", [(1, ""), (0, "")])?.0.isNaN
                          == true)
        XCTAssertTrue(applyMathFunction("rem", [(1, ""), (0, "")])?.0.isNaN
                          == true)
        // A nonzero step still rounds: to the nearest multiple of the step.
        XCTAssertEqual(applyMathFunction("round", [(1.1, ""), (1, "")])?.0, 1)
        XCTAssertEqual(applyMathFunction("round", [(2.5, ""), (2, "")])?.0, 2)
        XCTAssertEqual(applyMathFunction("round", [(1.5, "")])?.0, 2)
        // Inside calc(), the NaN funnel serializes the result as "0px" (the
        // unitless NaN default), the same shape as 0 / 0.
        XCTAssertEqual(evaluateCalc("round(1,0)"), "0px")
        XCTAssertEqual(evaluateCalc("mod(1,0)"), "0px")
        XCTAssertEqual(evaluateCalc("rem(1,0)"), "0px")
    }

    // MARK: - NaN, infinity, and times in min()/max()

    // NaN and +/-infinity propagate through calc arithmetic per IEEE 754 and
    // bypass the unit-compatibility check: the WPT calc-infinity-nan-computed
    // cases pin calc(10pc - 199pt / NaN) and calc(infinity * 1px - infinity *
    // 1%) as NaN (computed as 0px) rather than invalid. A NaN argument also
    // makes min()/max() NaN, with the unit following the first non-NaN
    // argument.
    func testNaNAndInfinityBypassUnitChecks() {
        XCTAssertEqual(evaluateCalc("10.135262721212548pc - 199pt / NaN"), "0px")
        XCTAssertEqual(evaluateCalc("min(50%, NaN * 1px) + 10px"), "0px")
        XCTAssertEqual(evaluateCalc("infinity * 1px - infinity * 1%"), "0px")
        XCTAssertEqual(evaluateCalc("infinity * 1px - max(infinity * 1%, 0%)"), "0px")
        // Inside applyClampingFunction, a NaN argument yields NaN with the
        // first non-NaN argument's unit.
        let minResult = applyClampingFunction("min", [(50, "%"), (Double.nan, "px")])
        XCTAssertTrue(minResult?.0.isNaN == true)
        XCTAssertEqual(minResult?.1, "%")
        let maxResult = applyClampingFunction("max", [(Double.nan, "s"), (1, "s")])
        XCTAssertTrue(maxResult?.0.isNaN == true)
        XCTAssertEqual(maxResult?.1, "s")
    }

    // min()/max() compare times in a common unit and serialize in seconds: the
    // WPT minmax-time-serialize cases pin min(1ms) as 0.001s and min(900ms, 1s)
    // as 0.9s (900ms is less than 1s once converted). Seconds-only inputs are
    // unchanged.
    func testMinMaxConvertsTimesToSeconds() {
        func topLevel(_ input: String) -> String? {
            guard let value = parseValue(input) else { return nil }
            return evaluateValue(value)
        }
        XCTAssertEqual(topLevel("min(1ms)"), "0.001s")
        XCTAssertEqual(topLevel("max(1ms)"), "0.001s")
        XCTAssertEqual(topLevel("min(900ms, 1s)"), "0.9s")
        XCTAssertEqual(topLevel("max(1100ms, 1s)"), "1.1s")
        XCTAssertEqual(topLevel("min(1s)"), "1s")
        XCTAssertEqual(topLevel("min(1s, 2s, 3s)"), "1s")
        XCTAssertEqual(topLevel("max(3s, 2s, 1s)"), "3s")
        // The same rule applies inside calc().
        XCTAssertEqual(evaluateCalc("min(1ms)"), "0.001s")
        XCTAssertEqual(evaluateCalc("min(900ms, 1s)"), "0.9s")
    }

    // MARK: - String tags and stylistic() in computed values

    func testStringTagsKeepTheirQuotes() {
        // font-feature-settings and font-variation-settings keep their string
        // tags quoted in the computed value (the WPT's
        // using-font-relative-units cases pin "swsh" 10 and "xhgt" 10): a
        // bare <string> component serializes with quotes, like the token
        // serializer already does.
        func topLevel(_ input: String) -> String? {
            guard let value = parseValue(input) else { return nil }
            return evaluateValue(value)
        }
        XCTAssertEqual(topLevel("\"swsh\" 10"), "\"swsh\" 10")
        XCTAssertEqual(topLevel("\"xhgt\" 10"), "\"xhgt\" 10")
        // A list of string tags keeps every tag quoted; the items join with
        // spaces.
        XCTAssertEqual(topLevel("\"swsh\" 10 \"ss01\" 0"),
                       "\"swsh\" 10 \"ss01\" 0")
        // ident() still strips its quotes: its result is an identifier.
        XCTAssertEqual(topLevel("ident(\"test-\")"), "test-")
    }

    func testStylisticEvaluatesItsArguments() {
        // stylistic() (Fonts 5, font-variant-alternates) evaluates its
        // ident-like arguments and serializes them inside the function: the
        // WPT pins stylistic(ident("test-" calc(10px / 1px))) as
        // stylistic(test-10).
        func topLevel(_ input: String) -> String? {
            guard let value = parseValue(input) else { return nil }
            return evaluateValue(value)
        }
        XCTAssertEqual(
            topLevel("stylistic(ident(\"test-\" calc(10px / 1px)))"),
            "stylistic(test-10)")
        XCTAssertEqual(topLevel("stylistic(foo)"), "stylistic(foo)")
        XCTAssertEqual(topLevel("stylistic(foo, bar)"),
                       "stylistic(foo, bar)")
    }

    func testIdentRejectsFunctionArgumentsThatAreNotNumbers() {
        // ident() (css-ident-4) concatenates its arguments into one identifier.
        // A function argument is only allowed when it evaluates to a plain
        // number; a color function evaluates to a color, not a number, so the
        // whole value is none (the WPT's ident-function-computed
        // rgb(1, 2, 3) case pins this).
        func topLevel(_ input: String) -> String? {
            guard let value = parseValue(input) else { return nil }
            return evaluateValue(value)
        }
        XCTAssertEqual(topLevel("ident(myident)"), "myident")
        XCTAssertEqual(topLevel("ident(5px)"), "none")
        XCTAssertEqual(topLevel("ident(rgb(1, 2, 3))"), "none")
    }
}