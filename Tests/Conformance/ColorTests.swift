// Color parsing and serialization unit tests (M5), named after the
// behaviors the WPT fixtures exercise.
//
// These cover the relative-color component model: how a component after
// "from <source>" resolves, and the scale each notation writes in. The
// bare-number scaling cases mirror the WPT's relative-color parsing
// cases (rgb(from rebeccapurple 25 g b / alpha) and friends).

import XCTest
@testable import CSS

final class ColorTests: XCTestCase {
    // A bare number in an r/g/b position of an rgb()/rgba() target is
    // 0-255 (rgb() notation), so the color(srgb ...) result normalizes
    // it by dividing by 255: 25 becomes 25/255, 255 becomes 1.
    func testRelativeColorBareNumberComponentScaling() {
        let c = parseColor("rgb(from rebeccapurple 25 g b / alpha)")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.components.count, 3)
        XCTAssertEqual(c?.components[0], .number(25.0 / 255.0))

        let d = parseColor("rgb(from indianred 255 g b)")
        XCTAssertNotNil(d)
        XCTAssertEqual(d?.components[0], .number(1))
    }

    // A component keyword (r/g/b) resolves to the source's own value, so
    // it is not divided by 255 again; a keyword over an rgb(255, 0, 0)
    // source serializes as 1, 0, 0.
    func testRelativeColorKeywordComponentNotRescaled() {
        XCTAssertEqual(
            serialize(color: parseColor("rgb(from rgb(255, 0, 0) r g b)")!),
            "color(srgb 1 0 0)")
        // The same case the WPT exercises: keywords plus the alpha
        // keyword over a named source. rebeccapurple carries no alpha,
        // so the alpha keyword resolves to opaque and the alpha is
        // dropped; a source with an alpha keeps it.
        XCTAssertEqual(
            serialize(color: parseColor("rgb(from rebeccapurple r g b / alpha)")!),
            "color(srgb 0.4 0.2 0.6)")
        XCTAssertEqual(
            serialize(color:
                parseColor("rgb(from rgb(20%, 40%, 60%, 80%) r g b / alpha)")!),
            "color(srgb 0.2 0.4 0.6 / 0.8)")
    }

    // The alpha position is [0, 1] in every notation, so a bare number
    // there is not scaled.
    func testRelativeColorAlphaBareNumberNotScaled() {
        XCTAssertEqual(
            serialize(color: parseColor("rgb(from red r g b / 0.5)")!),
            "color(srgb 1 0 0 / 0.5)")
    }

    // A percentage component in an rgb()/rgba() target is a percentage of
    // the 0-255 range; a bare number beside it is scaled like the rest.
    func testRelativeColorPercentageComponent() {
        let c = parseColor("rgb(from rebeccapurple r 20% 10)")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.components[1], .percentage(20))
        XCTAssertEqual(c?.components[2], .number(10.0 / 255.0))
        let s = serialize(color: c!)
        XCTAssertTrue(s.hasPrefix("color(srgb 0.4 0.2 "), s)
    }

    // A none hue keeps the hsl() form even when the saturation and lightness
    // are numeric (Color 4 §13.4): it must not convert to sRGB with hue 0.
    func testNoneHueKeepsHSLForm() {
        let c = parseColor("hsl(none 50% 50%)")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.space, .hsl)
        XCTAssertEqual(c?.components[0], ColorComponent.none)
        XCTAssertEqual(serialize(color: c!), "hsl(none 50% 50%)")
        // The hue keyword of a relative color resolves to the none hue.
        XCTAssertEqual(
            serialize(color: parseColor(
                "hsl(from hsl(none 50% 50%) h s l)")!),
            "hsl(none 50% 50%)")
    }

    // A percentage component in the lab family resolves against a
    // per-component reference range (Color 4 §8.4/§8.5; WPT
    // color-valid-lab): lightness is 100 for lab()/lch() and 1 for
    // oklab()/oklch(); the a/b components (lab, oklab) and the c component
    // (lch, oklch) are 125 for lab(), 150 for lch(), and 0.4 for
    // oklab()/oklch(). Two WPT relative-color cases round-trip a source's
    // components through calc() percentages and must come back unchanged.
    func testRelativeColorPercentageChromaInversion() {
        let c = parseColor(
            "lch(from lch(0.7 45 30) calc((l / 100) * 100%) "
            + "calc((c / 150) * 100%) calc((h / 360) * 360deg) "
            + "/ calc(alpha * 100%))")
        XCTAssertNotNil(c)
        XCTAssertEqual(serialize(color: c!), "lch(0.7 45 30)")
        let d = parseColor(
            "oklch(from oklch(0.7 0.45 30) calc(l * 100%) "
            + "calc((c / 0.4) * 100%) calc((h / 360) * 360deg) "
            + "/ calc(alpha * 100%))")
        XCTAssertNotNil(d)
        XCTAssertEqual(serialize(color: d!), "oklch(0.7 0.45 30)")
    }

    // Plain-parse percentages serialize against the same per-component
    // reference ranges (WPT color-valid-lab).
    func testLabFamilyPercentageSerialization() {
        XCTAssertEqual(
            serialize(color: parseColor("lch(50% 50% 20)")!),
            "lch(50 75 20)")
        XCTAssertEqual(
            serialize(color: parseColor("oklch(50% 50% 20)")!),
            "oklch(0.5 0.2 20)")
        XCTAssertEqual(
            serialize(color: parseColor("lab(50% 50% -20%)")!),
            "lab(50 62.5 -25)")
        XCTAssertEqual(
            serialize(color: parseColor("oklab(50% 50% -20%)")!),
            "oklab(0.5 0.2 -0.08)")
    }

    // Inside calc(), the "a" keyword is the a* component of a lab/oklab
    // source, not alpha (Color 5 §relative-color; WPT
    // color-computed-relative-color). In the alpha position it stays the
    // alpha keyword.
    func testRelativeColorCalcAKeywordIsAChannel() {
        XCTAssertEqual(
            serialize(color: parseColor(
                "lab(from lab(25 20 50) calc(l) calc(a) calc(b))")!),
            "lab(25 20 50)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "oklab(from oklab(0.25 0.2 0.5) calc(l) calc(a) "
                + "calc(b))")!),
            "oklab(0.25 0.2 0.5)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "lab(from lab(50 5 10 / 0.8) calc(l + 1) calc(a + 1) "
                + "calc(b + 1) / calc(alpha + 0.01))")!),
            "lab(51 6 11 / 0.81)")
        // The full percentage inversion round-trip, with a/125 inside calc.
        XCTAssertEqual(
            serialize(color: parseColor(
                "lab(from lab(25 20 50) calc((l / 100) * 100%) "
                + "calc((a / 125) * 100%) calc((b / 125) * 100%) "
                + "/ calc(alpha * 100%))")!),
            "lab(25 20 50)")
        // In the alpha position, "a" is still the alpha keyword.
        XCTAssertEqual(
            serialize(color: parseColor(
                "lab(from lab(25 20 50) l a a / a)")!),
            "lab(25 20 20)")
    }

    // Math functions (calc() and the Values 4 family) are valid relative-color
    // components (Color 5 §relative-color; WPT clamp-color-computed and
    // color-computed-relative-color): the component keywords resolve inside
    // them and the result converts like a calc() component.
    func testRelativeColorMathFunctionComponents() {
        // clamp() around a component keyword (WPT clamp-color-computed).
        XCTAssertEqual(
            serialize(color: parseColor(
                "rgb(from red clamp(r, 30, 300) g b)")!),
            "color(srgb 1 0 0)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "rgb(from red clamp(30, 300, r) g b)")!),
            "color(srgb 1 0 0)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "rgb(from red clamp(r - 30, r, 300) g b)")!),
            "color(srgb 1 0 0)")
        // A none bound is unbounded (Values 4; the WPT expects the source's
        // value through the clamp).
        XCTAssertEqual(
            serialize(color: parseColor(
                "rgb(from red clamp(3, r, none) g b)")!),
            "color(srgb 1 0 0)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "rgb(from red clamp(none, r, 300) g b)")!),
            "color(srgb 1 0 0)")
        // A math function without keywords still normalizes through the
        // rgb()-notation 0-255 path.
        XCTAssertEqual(
            serialize(color: parseColor(
                "rgb(from red clamp(255, 0, 255) g b)")!),
            "color(srgb 1 0 0)")
        // pow() over a component keyword evaluates the keyword exactly like
        // calc() does: an oklch source's lightness goes straight through, and
        // an sRGB channel keyword keeps the source's native 0-255 value (which
        // the rgb() target normalizes to [0, 1]).
        XCTAssertEqual(
            serialize(color: parseColor(
                "oklch(from oklch(0.5 0.1 100) pow(l, 1) c h)")!),
            "oklch(0.5 0.1 100)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "rgb(from red pow(r, 1) g b)")!),
            "color(srgb 1 0 0)")
    }

    func testRelativeColorThroughValueEvaluator() {
        // The css-values fixtures (clamp-color-computed) evaluate through
        // parseValue/evaluateValue, not the color parser directly: the math
        // functions must accept the relative-color component keywords, and a
        // relative color must evaluate to its computed serialization.
        XCTAssertNotNil(parseValue("rgb(from red clamp(r, 30, 300) g b)"))
        XCTAssertEqual(
            evaluateValue(parseValue(
                "rgb(from red clamp(r, 30, 300) g b)")!),
            "color(srgb 1 0 0)")
        XCTAssertEqual(
            evaluateValue(parseValue(
                "rgb(from red clamp(none, r, r + 30) g b)")!),
            "color(srgb 1 0 0)")
        // A plain clamp over numbers still evaluates through the value path.
        XCTAssertEqual(
            evaluateValue(parseValue("rgb(clamp(10, 20, 30) 0 0)")!),
            "rgb(20, 0, 0)")
    }

    // A lab-family target's component keywords are the target space's
    // components, resolved against the source converted into that space —
    // inside math functions too (Color 5 §relative-color; WPT
    // clamp-color-computed: oklch(from green pow(l, 1) c h) computes to
    // oklch(0.519752 0.176858 142.4953), green's oklch lightness). The calc
    // path used to resolve `l` through the source's HSL lightness (25.098 for
    // green), which the oklch target clamped to 1.
    func testRelativeColorTargetSpaceKeywordsInMathFunctions() {
        // The direct (non-calc) path is WPT-pinned: green as oklch is
        // 0.519752 0.176858 142.4953.
        let direct = serialize(color: parseColor("oklch(from green l c h)")!)
        XCTAssertTrue(direct.hasPrefix("oklch(0.51975183"), direct)
        // The math functions must agree with the direct path.
        XCTAssertEqual(
            serialize(color: parseColor("oklch(from green pow(l, 1) c h)")!),
            direct)
        XCTAssertEqual(
            serialize(color: parseColor("oklch(from green calc(l) c h)")!),
            direct)
        // The value evaluator routes the same case (the css-values fixtures).
        let value = parseValue("oklch(from green pow(l, 1) c h)")
        XCTAssertNotNil(value)
        XCTAssertEqual(evaluateValue(value!), direct)
    }

    // An all-numeric hsl() still converts to sRGB (the computed value of
    // hsl() is rgb()); only a none component keeps the hsl() form.
    func testNumericHSLConvertsToSRGB() {
        let c = parseColor("hsl(180 50% 50%)")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.space, .sRGB)
        let s = serialize(color: c!)
        XCTAssertTrue(s.hasPrefix("rgb("), s)
    }

    // An hwb() with a none component keeps the hwb() form (Color 4 §13.4):
    // it cannot convert to sRGB. A bare number for whiteness or blackness
    // is a percentage; an all-numeric hwb() still converts to sRGB.
    func testHWBComponents() {
        let c = parseColor("hwb(180 99.999% none)")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.space, .hwb)
        XCTAssertEqual(serialize(color: c!), "hwb(180 99.999% none)")
        let d = parseColor("hwb(none none 99.999%)")
        XCTAssertNotNil(d)
        XCTAssertEqual(serialize(color: d!), "hwb(none none 99.999%)")
        let e = parseColor("hwb(180 100% 25%)")
        XCTAssertNotNil(e)
        XCTAssertEqual(e?.space, .sRGB)
        let f = parseColor("hwb(11 33 44)")
        XCTAssertNotNil(f)
        XCTAssertEqual(f?.space, .sRGB)
    }

    // Color 4 §4.4: an alpha outside [0, 1] (or [0%, 100%]) clamps to the
    // endpoint at parse time. rgb(), color(), and the alpha() function
    // already clamped; hsl() and hwb() did not, so a raw out-of-range alpha
    // leaked into serialization (WPT color-computed-hsl:
    // hsla(-300, 100%, 37.5%, 12) is rgb(191, 191, 0), and the -3 variant
    // is rgba(191, 191, 0, 0)). The clamp lives in CSSColor.init, so every
    // notation is covered and a new parser cannot forget it.
    func testHSLAndHWBClampAlpha() {
        // Above the maximum clamps to opaque, below the minimum to clear.
        XCTAssertEqual(parseColor("hsl(180 50% 50% / 2)")?.alpha, .number(1))
        XCTAssertEqual(parseColor("hsl(180 50% 50% / 200%)")?.alpha, .percentage(100))
        XCTAssertEqual(parseColor("hsl(180 50% 50% / -1)")?.alpha, .number(0))
        XCTAssertEqual(parseColor("hwb(180 50% 50% / 2)")?.alpha, .number(1))
        XCTAssertEqual(parseColor("hwb(180 50% 50% / -1)")?.alpha, .number(0))
        // Serialization reflects the clamp: opaque drops the alpha, and a
        // clamped-to-0 alpha is still written.
        let opaque = serialize(color: parseColor("hsl(180 50% 50% / 2)")!)
        XCTAssertTrue(opaque.hasPrefix("rgb("), "opaque hsl serializes as rgb()")
        XCTAssertFalse(opaque.contains("/"), "opaque hsl drops the alpha")
        let clear = serialize(color: parseColor("hsl(180 50% 50% / -1)")!)
        XCTAssertTrue(clear.hasPrefix("rgba("), "clear hsl serializes as rgba()")
        XCTAssertTrue(clear.hasSuffix(", 0)"), "clear hsl keeps the zero alpha")
    }

    // The HWB mix must not double-round: HSL(H, 100%, 50%) has half-integer
    // channels (hsl 90 is rgb(127.5, 255, 0)), and rounding them to 8-bit
    // before the whiteness/blackness mix shifts the result by one (WPT:
    // hwb(90 50% 0%) is rgb(191, 255, 128), not rgb(192, 255, 128)).
    func testHWBMixDoesNotDoubleRound() {
        XCTAssertEqual(serialize(color: parseColor("hwb(90 50% 0%)")!),
                       "rgb(191, 255, 128)")
        XCTAssertEqual(serialize(color: parseColor("hwb(90 50% 12.5%)")!),
                       "rgb(175, 223, 128)")
        XCTAssertEqual(serialize(color: parseColor("hwb(90 50% 25%)")!),
                       "rgb(159, 191, 128)")
        XCTAssertEqual(serialize(color: parseColor("hwb(90 50% 37.5%)")!),
                       "rgb(143, 159, 128)")
        // The w + b >= 1 gray path and the mixes that were already correct
        // must not change.
        XCTAssertEqual(serialize(color: parseColor("hwb(90 50% 50%)")!),
                       "rgb(128, 128, 128)")
        XCTAssertEqual(serialize(color: parseColor("hwb(90 0% 50%)")!),
                       "rgb(64, 128, 0)")
    }

    // A color-mix over hwb() sources mixes the components as authored, not
    // through an sRGB round trip (WPT color-computed-powerless and
    // color-computed-color-mix-function): an all-numeric hwb() keeps its
    // authored hue, whiteness, and blackness, and the result serializes in
    // color() form with float precision (0.71195538, not the 8-bit 182/255).
    func testColorMixHwbSourceMixesInAuthoredComponents() {
        let a = parseColor("color-mix(in hwb, hwb(180 99.999% 0%), "
                           + "hwb(11 33 44))")
        XCTAssertNotNil(a)
        XCTAssertTrue(wptFuzzyColorEqual(serialize(color: a!),
                                         "color(srgb 0.71195538 0.78 0.664995)"),
                      serialize(color: a!))
        let b = parseColor("color-mix(in hwb, hwb(180 100% 25%), "
                           + "hwb(11 33 44))")
        XCTAssertNotNil(b)
        XCTAssertTrue(wptFuzzyColorEqual(serialize(color: b!),
                                         "color(srgb 0.65841584 0.65841584 "
                                         + "0.65841584)"),
                      serialize(color: b!))
    }

    // `none` components substitute from the other endpoint per component
    // (Color 5 §color-mix), and an all-`none` pair stays hwb(none none none)
    // (WPT color-computed-powerless and color-computed-color-mix-function).
    func testColorMixHwbNoneSubstitutedPerComponent() {
        let a = parseColor("color-mix(in hwb, hwb(none none none), "
                           + "hwb(30deg 30% 40%))")
        XCTAssertNotNil(a)
        XCTAssertTrue(wptFuzzyColorEqual(serialize(color: a!),
                                         "color(srgb 0.6 0.45 0.3)"),
                      serialize(color: a!))
        let b = parseColor("color-mix(in hwb, hwb(120deg 10% 20%), "
                           + "hwb(none none none))")
        XCTAssertNotNil(b)
        XCTAssertTrue(wptFuzzyColorEqual(serialize(color: b!),
                                         "color(srgb 0.1 0.8 0.1)"),
                      serialize(color: b!))
        let c = parseColor("color-mix(in hwb, hwb(none none none), "
                           + "hwb(none none none))")
        XCTAssertNotNil(c)
        XCTAssertEqual(serialize(color: c!), "hwb(none none none)")
    }

    // `none` components in hsl() color-mix substitute from the other endpoint
    // per component (Color 5 §color-mix), mirroring the hwb() path: each
    // `none` takes the other endpoint's value, and an all-`none` pair stays
    // hsl(none none none) (WPT color-computed-none and
    // color-computed-color-mix-function).
    func testColorMixHslNoneSubstitutedPerComponent() {
        let a = parseColor("color-mix(in hsl, hsl(none 50% 50%), "
                           + "hsl(11 33 44))")
        XCTAssertNotNil(a)
        XCTAssertTrue(wptFuzzyColorEqual(serialize(color: a!),
                                         "color(srgb 0.66505 0.34646833 "
                                         + "0.27495)"),
                      serialize(color: a!))
        let b = parseColor("color-mix(in hsl, hsl(180 50% 50%), "
                           + "hsl(180 50% none))")
        XCTAssertNotNil(b)
        XCTAssertTrue(wptFuzzyColorEqual(serialize(color: b!),
                                         "color(srgb 0.25 0.75 0.75)"),
                      serialize(color: b!))
        let c = parseColor("color-mix(in hsl, hsl(none none none), "
                           + "hsl(none none none))")
        XCTAssertNotNil(c)
        XCTAssertEqual(serialize(color: c!), "hsl(none none none)")
    }

    // Tiny components serialize in plain decimal, never scientific notation:
    // browsers write CSS numbers without an exponent (WPT:
    // hsl(from oklch(0 0.2 180) h s l) is color(srgb -0.0266189 0.00845442
    // 0.00006795), while Swift's String(Double) writes the last component
    // as 6.794727041170567e-05).
    func testTinyComponentsSerializeAsPlainDecimal() {
        XCTAssertEqual(serializeNumber(0.00006794727041170567),
                       "0.00006794727041170567")
        XCTAssertEqual(serializeNumber(6.795e-05), "0.00006795")
        XCTAssertEqual(serializeNumber(-1.5e-7), "-0.00000015")
        XCTAssertEqual(serializeNumber(1e21), "1000000000000000000000")
        // Values Swift already writes in decimal keep the shortest form.
        XCTAssertEqual(serializeNumber(0.75), "0.75")
        XCTAssertEqual(serializeNumber(127.5), "127.5")
        XCTAssertEqual(serializeNumber(50), "50")
        // The end-to-end case that regressed when hsl()/hwb() sources kept
        // float precision.
        XCTAssertEqual(serialize(color: parseColor(
            "hsl(from oklch(0 0.2 180) h s l)")!),
            "color(srgb -0.02661890443967671 0.008454424573676712 "
                + "0.00006794727041170567)")
    }

    // A relative color's source must keep float precision: an hwb() source
    // converts to sRGB without rounding to 8 bits, so resolving the target
    // components against a gray source is exact (WPT: hsl(from hwb(180 100%
    // 100%) h s l) is hsl(none 0% 50%), not hsl(none 0% 50.196%)).
    func testRelativeColorHWBSourceKeepsFloatPrecision() {
        XCTAssertEqual(serialize(color: parseColor(
            "hsl(from hwb(180 100% 100%) h s l)")!),
            "hsl(none 0% 50%)")
        XCTAssertEqual(serialize(color: parseColor(
            "hsl(from hwb(0 100% 100%) h s l)")!),
            "hsl(none 0% 50%)")
        XCTAssertEqual(serialize(color: parseColor(
            "hsl(from hwb(180 100% 25%) h s l)")!),
            "hsl(none 0% 80%)")
        // The all-numeric hsl target converts through float sRGB too: the
        // components are exact fractions (0.75, 0.25, 0.25), not 8-bit ones.
        XCTAssertEqual(serialize(color: parseColor(
            "hsl(from hsl(0 50% 50%) h s l)")!),
            "color(srgb 0.75 0.25 0.25)")
        // A plain hwb() still rounds to 8 bits when it serializes.
        XCTAssertEqual(serialize(color: parseColor("hwb(180 100% 100%)")!),
                       "rgb(128, 128, 128)")
    }

    // A near-white-but-not-white hwb() source keeps its float precision. The
    // w+b < 1 mix used to round its channels to 8 bits, collapsing
    // hwb(180 99.96% 0%) (sRGB [0.9996, 1, 1]) to pure white, so a relative
    // color read an achromatic source and snapped: lch(from hwb(180 99.96% 0%)
    // l c h) computed to lch(100 0 none). The converted chroma (0.037 in lch,
    // 1.08e-4 in oklch) is above both targets' gray thresholds, so the source
    // is not achromatic and must resolve to its real near-white color (WPT
    // color-computed-powerless). The w+b >= 1 gray path already kept float
    // precision; this makes the mix path consistent with it.
    func testRelativeColorNearWhiteHWBKeepsFloatPrecision() {
        func eq(_ input: String, _ expected: String) {
            let got = serialize(color: parseColor(input)!)
            XCTAssertTrue(wptFuzzyColorEqual(got, expected),
                          input + " => " + got + ", expected " + expected)
        }
        // lch target: chroma 0.037 is above the lch gray threshold, no snap.
        eq("lch(from hwb(180 99.96% 0%) l c h)",
           "lch(99.99217316 0.03700168 199.69671723)")
        eq("lch(from hwb(180 99.96% 0%) l calc(c * 1000) h)",
           "lch(99.99217316 37.00167721 199.69671723)")
        // oklch target: chroma 1.08e-4 is above the oklch gray threshold, no
        // snap.
        eq("oklch(from hwb(180 99.96% 0%) l c h)",
           "oklch(0.9999228 0.00010809 197.15662501)")
        eq("oklch(from hwb(180 99.96% 0%) l calc(c * 1000) h)",
           "oklch(0.9999228 0.10809394 197.15662501)")
    }

    // A lab-family source with a `none` component converts to HSL per
    // component (Color 4): the `none` components read as their neutral 0
    // inside the conversion, and each output component is `none` by the
    // per-component rule. l is `none` iff the source L is `none`; s is `none`
    // iff every chroma component is `none` (a present zero computes to 0%);
    // h is `none` when the source is achromatic (every chroma component
    // `none` or 0) or a polar source whose hue is `none`. An all-computed
    // result serializes as color(srgb ...); a result with any `none` stays in
    // hsl() notation. The none-unaware path below collapsed every one of these
    // to [none, none, none].
    func testRelativeColorHSLSourceLabFamilyNonePropagation() {
        func eq(_ input: String, _ expected: String) {
            let got = serialize(color: parseColor(input)!)
            XCTAssertTrue(wptFuzzyColorEqual(got, expected),
                          input + " => " + got + ", expected " + expected)
        }
        // An all-`none` source stays all-`none` (a control: the path must not
        // start computing components that are `none`).
        eq("hsl(from lab(none none none) h s l)", "hsl(none none none)")
        eq("hsl(from lch(none none none) h s l)", "hsl(none none none)")
        // L is `none`: h and s compute, l is `none`.
        eq("hsl(from lab(none 10 10) h s l)", "hsl(15.41935071 846.24593338% none)")
        eq("hsl(from oklch(none 0.2 180) h s l)", "hsl(345.65323987 193.08743918% none)")
        // Every chroma component `none`: s is `none`, h is `none`
        // (achromatic), l computes.
        eq("hsl(from lab(50 none none) h s l)", "hsl(none none 46.63266093%)")
        eq("hsl(from lch(20 none 180) h s l)", "hsl(none none 18.93757452%)")
        eq("hsl(from oklab(0.5 none none) h s l)", "hsl(none none 38.8572859%)")
        // A polar source whose hue is `none`: h is `none`, s and l compute.
        eq("hsl(from lch(20 20 none) h s l)", "hsl(none 35.05613281% 21.64776943%)")
        eq("hsl(from oklch(0.2 0.2 none) h s l)", "hsl(none 250.47260791% 8.44443686%)")
        // One chroma component `none`, the other present: not achromatic, so h
        // and s compute; with L present every component computes and the result
        // serializes as color(srgb ...).
        eq("hsl(from lab(50 none 10) h s l)", "color(srgb 0.48695869 0.46487838 0.39973421)")
        eq("hsl(from lab(50 10 none) h s l)", "color(srgb 0.53211144 0.44322485 0.46796893)")
        eq("hsl(from oklab(0.5 none 0.1) h s l)", "color(srgb 0.4759136 0.37572819 0.02451529)")
        // L `none` with one chroma component present: h and s compute, l is
        // `none`.
        eq("hsl(from lab(none none 10) h s l)", "hsl(221.36868606 238.90028442% none)")
        eq("hsl(from lch(none 20 none) h s l)", "hsl(none 266.58541811% none)")
    }

    // A none-bearing hsl()/hwb()/lab-family source resolving into a
    // lab-family target (lab, oklab, lch, oklch) masks per component, the
    // model sourceHSLLabFamilyNone implements for hsl() targets: each `none`
    // masks only the target components it feeds — a `none` lightness masks L;
    // a missing chroma (every chroma component `none`) masks C and, for a
    // cartesian target, a and b; a `none` hue, a missing chroma, or an
    // achromatic source masks the hue. The present components convert exactly,
    // reading `none` as its neutral 0. The none-unaware path collapsed every
    // cross-space source with any `none` to all `none` (lch(from oklch(0.2
    // none 180) l c h) is lch(7.22637037 none none), not lch(none none none)).
    func testRelativeColorLabFamilyTargetNoneMasksPerComponent() {
        func eq(_ input: String, _ expected: String) {
            let got = serialize(color: parseColor(input)!)
            XCTAssertTrue(wptFuzzyColorEqual(got, expected),
                          input + " => " + got + ", expected " + expected)
        }
        // Controls: an all-`none` source stays all-`none` — the path must not
        // start computing components that are `none`.
        eq("lch(from lab(none none none) l c h)", "lch(none none none)")
        eq("lch(from oklch(none none none) l c h)", "lch(none none none)")
        eq("lab(from hsl(none none none) l a b)", "lab(none none none)")
        eq("lab(from hwb(none none none) l a b)", "lab(none none none)")
        // L `none` masks only L (the fixture that disproved the
        // whole-result-missing rule for partial sources).
        eq("lch(from oklch(0.2 none 180) l c h)", "lch(7.22637037 none none)")
        eq("lch(from lab(none 10 10) l c h)", "lch(none 14.14213562 45)")
        // A missing chroma masks C and the hue; L computes.
        eq("lch(from lab(50 none none) l c h)", "lch(50 none none)")
        eq("oklch(from lab(50 none none) l c h)", "oklch(0.56896552 none none)")
        eq("lch(from oklab(0.5 none none) l c h)", "lch(42 none none)")
        // A `none` hue masks only the hue; a present chroma still gives a
        // computed hue.
        eq("lch(from lab(50 10 none) l c h)", "lch(50 10 0)")
        eq("oklch(from lab(50 10 none) l c h)",
           "oklch(0.57220592 0.02980361 359.47844895)")
        // A cartesian target reads the source's own a and b positionally.
        eq("lab(from oklab(none 0.1 0.1) l a b)",
           "lab(none -1.96485158 6.29937155)")
        // hsl() and hwb() sources mask per component too.
        eq("lch(from hsl(none 50% 50%) l c h)",
           "lch(46.42043661 59.74639249 none)")
        eq("oklch(from hsl(none 50% 50%) l c h)",
           "oklch(0.55233858 0.16366995 none)")
        eq("lch(from hwb(180 none 25%) l c h)",
           "lch(69.91337803 42.54334477 196.45478916)")
        eq("oklch(from hwb(180 none 25%) l c h)",
           "oklch(0.72924735 0.12448121 194.7689599)")
        // Cross-family lab<->oklab conversions keep the browser's exact values.
        eq("oklch(from lab(none 10 10) l c h)",
           "oklch(none 0.3755088 12.38482735)")
        // A missing chroma does not mask the hue of a polar target: the
        // zero fill of hwb(180, none, none) is hsl(180, 100%, 50%) ->
        // rgb(0, 255, 255), not a gray, so the hue survives.
        eq("lch(from hwb(180 none none) l c h)",
           "lch(none none 196.45478916)")
        eq("oklch(from hwb(180 none none) l c h)",
           "oklch(none none 194.7689599)")
        // A control: an hsl() source with a none saturation zero-fills
        // to a gray, which masks the target hue.
        eq("lch(from hsl(180 none 50%) l c h)",
           "lch(53.38896474 none none)")
    }

    // A color() source stores its components in [0, 1] even when they are
    // out of gamut, so the r/g/b keywords resolve to the source's own
    // values: the range detection must not read 1.7 as a 0-255 number.
    func testRelativeColorKeywordOutOfGamutColorSource() {
        XCTAssertEqual(
            serialize(color: parseColor(
                "color(from color(srgb 1.7 1.5 1.3) srgb r g b)")!),
            "color(srgb 1.7 1.5 1.3)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "color(from color(a98-rgb 1.7 1.5 1.3) a98-rgb r g b)")!),
            "color(a98-rgb 1.7 1.5 1.3)")
    }

    // lab()/lch()/oklab()/oklch() serialize in their function form (Color 4
    // §16.3/§16.4), not in color() form.
    func testLabFamilySerializesInFunctionForm() {
        XCTAssertEqual(serialize(color: parseColor("lab(60 30 50)")!),
                       "lab(60 30 50)")
        XCTAssertEqual(serialize(color: parseColor("lch(30 40 50)")!),
                       "lch(30 40 50)")
        XCTAssertEqual(serialize(color: parseColor("oklab(0.6 0.3 0.5)")!),
                       "oklab(0.6 0.3 0.5)")
        XCTAssertEqual(serialize(color: parseColor("oklch(0.6 0.3 50)")!),
                       "oklch(0.6 0.3 50)")
    }

    // A lightness percentage resolves against the space's reference range
    // (lab()/lch() 0-100, oklab()/oklch() 0-1); an alpha is appended after a
    // slash when not opaque and dropped when opaque.
    func testLabFamilyPercentageAndAlpha() {
        XCTAssertEqual(serialize(color: parseColor("lch(50% 20 30)")!),
                       "lch(50 20 30)")
        XCTAssertEqual(serialize(color: parseColor("oklch(50% 20 30)")!),
                       "oklch(0.5 20 30)")
        XCTAssertEqual(serialize(color: parseColor("lab(60 30 50 / 0.51)")!),
                       "lab(60 30 50 / 0.51)")
        XCTAssertEqual(serialize(color: parseColor("lab(60 30 50 / 1)")!),
                       "lab(60 30 50)")
    }

    // A lab-family relative-color result clamps lightness to the space's range,
    // clamps chroma to [0, ∞), and normalizes the hue to [0, 360) (Color 5
    // §relative-color); the a/b channels of lab()/oklab() are not clamped.
    func testRelativeColorLabFamilyClampsAndNormalizes() {
        // Keyword components resolve to the (clamped/normalized) source values.
        XCTAssertEqual(
            serialize(color: parseColor(
                "lab(from lab(200 300 400 / 500%) l a b / alpha)")!),
            "lab(100 300 400)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "oklab(from oklab(2 3 4 / 500%) l a b / alpha)")!),
            "oklab(1 3 4)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "lch(from lch(200 300 400 / 500%) l c h / alpha)")!),
            "lch(100 300 40)")
        // Literal out-of-range components clamp too.
        XCTAssertEqual(
            serialize(color: parseColor(
                "lab(from lab(0.7 45 30 / 40%) 200 300 400 / 500)")!),
            "lab(100 300 400)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "oklab(from oklab(0.7 0.45 0.3 / 40%) 2 3 4 / 500)")!),
            "oklab(1 3 4)")
        // A hue outside [0, 360) normalizes; a negative chroma clamps to 0.
        XCTAssertEqual(
            serialize(color: parseColor(
                "lch(from lch(0.7 45 30 / 40%) 50 120 400 / 500)")!),
            "lch(50 120 40)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "lch(from lch(0.7 45 30 / 40%) 50 -120 40 / 500)")!),
            "lch(50 0 40)")
    }

    func testRelativeColorNegativeAngleDimension() {
        // A negative angle dimension keeps its sign and normalizes with
        // positive modulo (Color 4): -400deg -> 320, not 40. splitDimension
        // was skipping the leading sign without recording it, so "-400deg"
        // parsed as +400. WPT color-computed-relative-color cases 8 and 11.
        XCTAssertEqual(
            serialize(color: parseColor(
                "lch(from lch(0.7 45 30 / 40%) 50 120 -400deg / -500)")!),
            "lch(50 120 320 / 0)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "oklch(from oklch(0.7 0.45 30 / 40%) 0.5 1.2 -400deg / -500)")!),
            "oklch(0.5 1.2 320 / 0)")
    }

    // The alpha position of a relative color clamps a component keyword's raw
    // value on its native serialization scale to [0, 1] as a plain number
    // (Color 5 §relative-color; WPT color-computed-relative-color): a
    // percentage's numeric value is used directly (s -> 50% -> 50 -> 1), an
    // rgb()/named channel as stored (r -> 102 -> 1), so an out-of-range
    // component keyword gives an opaque alpha.
    func testRelativeColorAlphaPositionComponentKeywordClamps() {
        // r = 102 (named source) clamps to 1: opaque.
        XCTAssertEqual(
            serialize(color: parseColor(
                "rgb(from rebeccapurple r r r / r)")!),
            "color(srgb 0.4 0.4 0.4)")
        // r = 20% (percentage source): the numeric value 20 clamps to 1.
        XCTAssertEqual(
            serialize(color: parseColor(
                "rgb(from rgb(20%, 40%, 60%, 80%) r r r / r)")!),
            "color(srgb 0.2 0.2 0.2)")
        // s = 50% (from an rgb source, converted): 50 clamps to 1. The WPT
        // case puts the alpha keyword in the saturation slot: hsl(270, 1%,
        // 40%) — a bare-number saturation is a percentage.
        XCTAssertEqual(
            serialize(color: parseColor(
                "hsl(from rebeccapurple h alpha l / s)")!),
            "color(srgb 0.4 0.396 0.404)")
        // l = 40%: 40 clamps to 1.
        XCTAssertEqual(
            serialize(color: parseColor(
                "hsl(from rebeccapurple h l l / l)")!),
            "color(srgb 0.4 0.24 0.56)")
        // w = 20% from an sRGB source: 20 clamps to 1. The channels are the
        // exact hwb(270, 20%, 20%) values: a relative-color result keeps full
        // float precision, and the WPT's color-computed-relative-color expects
        // color(srgb 0.5 0.2 0.8) for the same shape (h w 20%).
        XCTAssertEqual(
            serialize(color: parseColor(
                "hwb(from rebeccapurple h w w / w)")!),
            "color(srgb 0.5 0.2 0.8)")
        // b = 40% (b's stored channel is 153): clamps to 1. The channels are
        // the exact hwb(270, 1%, 20%) values (the alpha keyword's 1 lands in
        // the whiteness slot as 1%), again at full float precision.
        XCTAssertEqual(
            serialize(color: parseColor(
                "hwb(from rebeccapurple h alpha w / b)")!),
            "color(srgb 0.405 0.01 0.8)")
        // A lab-family "a" in the alpha position is the a* component: a* = 20
        // clamps to 1 (lab), a* = 0.2 stays 0.2 (oklab), regardless of the
        // source's own alpha.
        XCTAssertEqual(
            serialize(color: parseColor(
                "lab(from lab(25 20 50 / 40%) l a a / a)")!),
            "lab(25 20 20)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "oklab(from oklab(0.25 0.2 0.5) l a a / a)")!),
            "oklab(0.25 0.2 0.2 / 0.2)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "oklab(from oklab(0.25 0.2 0.5 / 40%) l a a / a)")!),
            "oklab(0.25 0.2 0.2 / 0.2)")
    }

    // A relative color whose alpha is none keeps the target's functional
    // notation: none can only be serialized in a notation that carries it
    // (Color 4 §8.5; WPT color-computed-relative-color). Concrete components
    // with a none alpha stay in hsl()/hwb() form instead of collapsing to
    // rgb().
    func testRelativeColorNoneAlphaKeepsFunctionalNotation() {
        XCTAssertEqual(
            serialize(color: parseColor(
                "hsl(from rebeccapurple h s l / none)")!),
            "hsl(270 50% 40% / none)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "hsl(from hsl(120deg 20% 50% / .5) h s l / none)")!),
            "hsl(120 20% 50% / none)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "hsl(from hsl(120deg 20% 50% / none) h s l / alpha)")!),
            "hsl(120 20% 50% / none)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "hwb(from rebeccapurple h w b / none)")!),
            "hwb(270 20% 40% / none)")
    }

    // An all-numeric hwb() source resolves an hwb target's h/w/b keywords
    // from the components as written, not through its sRGB representation:
    // the round trip loses them (an overflow w + b becomes a gray, 8-bit
    // rounding destroys near-gray precision), the same way color-mix() in
    // the hwb space does (WPT: hwb(from hwb(120deg 20% 50% / .5) h w b /
    // none) is hwb(120 20% 50% / none), not 20% 49.8039215686%).
    func testRelativeColorHwbKeywordsReadSourceComponentsAsWritten() {
        XCTAssertEqual(
            serialize(color: parseColor(
                "hwb(from hwb(120deg 20% 50% / .5) h w b / none)")!),
            "hwb(120 20% 50% / none)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "hwb(from hwb(120deg 20% 50% / .5) none w b / alpha)")!),
            "hwb(none 20% 50% / 0.5)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "hwb(from hwb(120deg 20% 50% / none) h w b / alpha)")!),
            "hwb(120 20% 50% / none)")
    }

    // An achromatic source has no hue or chroma to read: the hue keyword
    // resolves to none and the chroma keyword to 0, in every target space
    // (Color 4 §13.4; WPT: hwb(from hsl(180 0 50%) h w b) is hwb(none 50%
    // 50%), lch(from hsl(180 0 50%) l c h) is lch(53.38896474 0 none),
    // hsl(from lch(20 0 180) h s l) is hsl(none 0% 18.93757452%)). The check
    // is on exact zeros: a tiny-but-nonzero saturation keeps its hue, and a
    // same-space source keeps its stored components at zero chroma.
    func testRelativeColorAchromaticSourceHasNoHueOrChroma() {
        // hsl() source with zero saturation: hwb() and polar targets.
        XCTAssertEqual(
            serialize(color: parseColor(
                "hwb(from hsl(180 0 50%) h w b)")!),
            "hwb(none 50% 50%)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "lch(from hsl(180 0 50%) l c h)")!),
            "lch(53.38896474111432 0 none)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "oklch(from hsl(180 0 50%) l c h)")!),
            "oklch(0.5981807305268477 0 none)")
        // hsl() source with black lightness.
        XCTAssertEqual(
            serialize(color: parseColor(
                "hwb(from hsl(180 50% 0) h w b)")!),
            "hwb(none 0% 100%)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "lch(from hsl(180 50% 0) l c h)")!),
            "lch(0 0 none)")
        // lch()/oklch() source with zero chroma, polar targets.
        XCTAssertEqual(
            serialize(color: parseColor(
                "lch(from oklch(0.2 0 180) l c h)")!),
            "lch(7.226370370370372 0 none)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "oklch(from lch(20 0 180) l c h)")!),
            "oklch(0.3103448279847176 0 none)")
        // lab-family source, hsl() target: hue none, saturation 0, lightness
        // still converts.
        XCTAssertEqual(
            serialize(color: parseColor(
                "hsl(from lch(20 0 180) h s l)")!),
            "hsl(none 0% 18.9375747833%)")
        // A tiny-but-nonzero saturation below the near-achromatic tolerance
        // (Color 5 §12.5) is treated as achromatic: the hue becomes none and
        // the result keeps the hwb() form.
        let tiny = serialize(color: parseColor(
            "hwb(from hsl(180 0.001% 50%) h w b)")!)
        XCTAssertTrue(tiny.hasPrefix("hwb(none"), tiny)
        // A same-space source keeps its stored components even at zero chroma.
        XCTAssertEqual(
            serialize(color: parseColor(
                "lch(from lch(20 0 180) l c h)")!),
            "lch(20 0 180)")
    }

    // An hwb() source with a `none` component keeps the hwb() form and cannot
    // convert to sRGB (Color 4 §13.4): reading its h/s/l converts per-component
    // to HSL, so a none stays none and the numeric components convert exactly,
    // instead of the source collapsing to hsl(none none none) (WPT:
    // hsl(from hwb(none 25% 25%) h s l) is hsl(none 50% 50%),
    // hsl(from hwb(none none 25%) h s l) is hsl(none 100% 37.5%),
    // hsl(from hwb(180 none 25%) h s l) is color(srgb 0 0.75 0.75)).
    func testRelativeColorHslFromHwbNoneSourceConvertsPerComponent() {
        XCTAssertEqual(
            serialize(color: parseColor(
                "hsl(from hwb(none 25% 25%) h s l)")!),
            "hsl(none 50% 50%)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "hsl(from hwb(none none 25%) h s l)")!),
            "hsl(none 100% 37.5%)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "hsl(from hwb(180 none 25%) h s l)")!),
            "color(srgb 0 0.75 0.75)")
    }

    // An RGB-family source whose three channels are equal (any gray, black and
    // white included) is achromatic: a polar target reads its chroma as 0 and
    // its hue as none, exactly as the lab-family cases above (WPT:
    // lch(from color(display-p3 0 0 0) l c h / alpha) is lch(0 0 none)). The
    // comparison is exact in the source space, so a tiny channel difference is
    // not achromatic and keeps its hue.
    func testRelativeColorRGBFamilyAchromaticSourceHasNoHue() {
        // display-p3 black: three equal (zero) channels, WPT-pinned results.
        XCTAssertEqual(
            serialize(color: parseColor(
                "lch(from color(display-p3 0 0 0) l c h / alpha)")!),
            "lch(0 0 none)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "oklch(from color(display-p3 0 0 0) l c h / alpha)")!),
            "oklch(0 0 none)")
        // A gray sRGB source (equal channels) is achromatic too: chroma 0 and
        // hue none, while the lightness still converts.
        let gray = serialize(color: parseColor(
            "lch(from color(srgb 0.5 0.5 0.5) l c h)")!)
        XCTAssertTrue(gray.hasSuffix(" 0 none)"), gray)
        // Channels that differ are not achromatic: the hue survives as a
        // number (WPT: lch(from color(srgb 0.25 0.5 0.75) l c h) has a hue).
        let chromatic = serialize(color: parseColor(
            "lch(from color(srgb 0.25 0.5 0.75) l c h)")!)
        XCTAssertFalse(chromatic.hasSuffix(" 0 none)"), chromatic)
    }

    // The alpha keyword in a component position resolves to the alpha on the
    // [0, 1] scale: a percentage alpha is [0, 100] and becomes 0-1 (WPT:
    // hsl(from rgb(20%, 40%, 60%, 80%) h alpha alpha / alpha) has s = l =
    // 0.8, not 80%), matching calc()'s resolution of the keyword. The alpha
    // position keeps the alpha's own meaning: 80% -> 0.8.
    func testRelativeColorAlphaKeywordInComponentPosition() {
        let c = parseColor(
            "hsl(from rgb(20%, 40%, 60%, 80%) h alpha alpha / alpha)")
        XCTAssertNotNil(c)
        // s and l resolve to the alpha on the [0, 1] scale (0.8), giving an
        // almost-black color instead of 80%-saturated.
        XCTAssertEqual(numericComponent(c, 0) ?? -1, 0.008, accuracy: 0.0005)
        XCTAssertEqual(numericComponent(c, 1) ?? -1, 0.008, accuracy: 0.0005)
        XCTAssertEqual(numericComponent(c, 2) ?? -1, 0.008, accuracy: 0.0005)
        let s = serialize(color: c!)
        XCTAssertTrue(s.hasSuffix("/ 0.8)"), s)
    }

    // A none component stays none; a color written in color() notation keeps
    // the color() form.
    func testLabFamilyNoneAndColorNotation() {
        XCTAssertEqual(serialize(color: parseColor("oklch(0.25 0 none)")!),
                       "oklch(0.25 0 none)")
        let s = serialize(color: parseColor("color(lab 0.6 0.3 0.5)")!)
        XCTAssertTrue(s.hasPrefix("color(lab "), s)
    }

    // The numeric value of a component, for asserting a conversion's result
    // without depending on the serializer's shortest-round-trip formatting.
    private func numericComponent(_ color: CSSColor?, _ index: Int) -> Double? {
        guard let color, index < color.components.count else { return nil }
        if case .number(let v) = color.components[index] { return v }
        return nil
    }

    // A relative-color r/g/b keyword over a wide-gamut color() source converts
    // the source to sRGB first, because r/g/b name the target's channels
    // (Color 4 §relative-color). A none component computes as 0 inside the
    // conversion, but a none at the resolved position stays none in the result:
    // only the missing channels are none, the present ones convert normally.
    // The expected values are the color-computed-none / relative-color
    // fixtures, which pin the exact matrices down.
    func testRelativeColorWideGamutSourceConvertsToSRGB() throws {
        // display-p3 none 0.5 1 -> srgb none 0.50960895 1.03498498.
        let p3 = parseColor("rgb(from color(display-p3 none 0.5 1) r g b)")
        XCTAssertNotNil(p3)
        XCTAssertEqual(p3?.space, .sRGB)
        XCTAssertEqual(p3?.components[0], ColorComponent.none)
        XCTAssertEqual(try XCTUnwrap(numericComponent(p3, 1)),
                       0.50960895, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(numericComponent(p3, 2)),
                       1.03498498, accuracy: 1e-6)

        // xyz none 0.5 1 -> srgb none 0.99095134 0.97994511.
        let xyz = parseColor("rgb(from color(xyz none 0.5 1) r g b)")
        XCTAssertNotNil(xyz)
        XCTAssertEqual(xyz?.components[0], ColorComponent.none)
        XCTAssertEqual(try XCTUnwrap(numericComponent(xyz, 1)),
                       0.99095134, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(numericComponent(xyz, 2)),
                       0.97994511, accuracy: 1e-6)

        // xyz-d50 none 0.5 1 -> srgb none 0.99628519 1.11843052.
        let d50 = parseColor("rgb(from color(xyz-d50 none 0.5 1) r g b)")
        XCTAssertNotNil(d50)
        XCTAssertEqual(d50?.components[0], ColorComponent.none)
        XCTAssertEqual(try XCTUnwrap(numericComponent(d50, 1)),
                       0.99628519, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(numericComponent(d50, 2)),
                       1.11843052, accuracy: 1e-6)
    }

    // A same-space color() source is never converted: the r/g/b keywords
    // already name the source's own channels. color(display-p3 ... display-p3
    // r g b) keeps the source's display-p3 values (the target-space guard in
    // rcSRGBKeyword; the color-computed-relative-color fixtures pin this).
    func testRelativeColorSameSpaceSourceNotConverted() {
        let c = parseColor("color(from color(display-p3 0.25 0.5 1) "
                           + "display-p3 r g b)")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.space, .displayP3)
        XCTAssertEqual(numericComponent(c, 0), 0.25)
        XCTAssertEqual(numericComponent(c, 1), 0.5)
        XCTAssertEqual(numericComponent(c, 2), 1)
    }

    // Relative colors over linear-space and wide-gamut sources convert
    // through sRGB (cmToSRGB), and the color-mix() sRGB fallback converts
    // the same way. The color-computed-relative-color fixtures pin the
    // identity round-trips down: a color-mix over identical sources reads
    // back as the original components, and a nested xyz round trip through
    // a linear space returns the original xyz values.
    func testRelativeColorLinearSpaceRoundTrips() throws {
        // A color-mix(in xyz, X, X) over identical linear-space sources:
        // the mix converts each source to sRGB and interpolates there, and
        // the r/g/b keywords convert back, so the identity round trip holds.
        let mixCases: [(String, ColorSpace, Double, Double, Double)] = [
            ("color(from color-mix(in xyz, color(srgb-linear 0.7 0.5 0.3), "
                + "color(srgb-linear 0.7 0.5 0.3)) srgb-linear r g b / alpha)",
             .sRGBLinear, 0.7, 0.5, 0.3),
            ("color(from color-mix(in xyz, color(a98-rgb 0.7 0.5 0.3), "
                + "color(a98-rgb 0.7 0.5 0.3)) a98-rgb r g b / alpha)",
             .a98RGB, 0.7, 0.5, 0.3),
            ("color(from color-mix(in xyz, color(prophoto-rgb 0.7 0.5 0.3), "
                + "color(prophoto-rgb 0.7 0.5 0.3)) prophoto-rgb r g b "
                + "/ alpha)",
             .proPhotoRGB, 0.7, 0.5, 0.3),
            ("color(from color-mix(in xyz, "
                + "color(display-p3-linear 0.7 0.5 0.3), "
                + "color(display-p3-linear 0.7 0.5 0.3)) display-p3-linear "
                + "r g b / alpha)",
             .displayP3Linear, 0.7, 0.5, 0.3),
        ]
        for (input, space, r, g, b) in mixCases {
            let c = try XCTUnwrap(parseColor(input), input)
            XCTAssertEqual(c.space, space, input)
            XCTAssertEqual(try XCTUnwrap(numericComponent(c, 0)), r,
                           accuracy: 1e-6, input)
            XCTAssertEqual(try XCTUnwrap(numericComponent(c, 1)), g,
                           accuracy: 1e-6, input)
            XCTAssertEqual(try XCTUnwrap(numericComponent(c, 2)), b,
                           accuracy: 1e-6, input)
            // The sources are opaque, so / alpha is 1.
            XCTAssertEqual(alphaValue(c.alpha), 1, input)
        }

        // A nested xyz round trip through a linear space: the inner color
        // converts xyz -> sRGB -> the linear space, and the outer x/y/z
        // keywords convert back through sRGB to xyz, so the identity holds.
        let roundTripCases: [(String, ColorSpace)] = [
            ("color(from color(from color(xyz-d50 0.99 0.88 0.77) "
                + "srgb-linear r g b) xyz-d50 x y z)", .XYZD50),
            ("color(from color(from color(xyz-d50 0.99 0.88 0.77) "
                + "a98-rgb r g b) xyz-d50 x y z)", .XYZD50),
            ("color(from color(from color(xyz-d50 0.99 0.88 0.77) "
                + "prophoto-rgb r g b) xyz-d50 x y z)", .XYZD50),
            ("color(from color(from color(xyz-d65 0.99 0.88 0.77) "
                + "srgb-linear r g b) xyz-d65 x y z)", .XYZD65),
            ("color(from color(from color(xyz-d65 0.99 0.88 0.77) "
                + "a98-rgb r g b) xyz-d65 x y z)", .XYZD65),
            ("color(from color(from color(xyz-d65 0.99 0.88 0.77) "
                + "prophoto-rgb r g b) xyz-d65 x y z)", .XYZD65),
        ]
        for (input, space) in roundTripCases {
            let c = try XCTUnwrap(parseColor(input), input)
            XCTAssertEqual(c.space, space, input)
            XCTAssertEqual(try XCTUnwrap(numericComponent(c, 0)), 0.99,
                           accuracy: 1e-6, input)
            XCTAssertEqual(try XCTUnwrap(numericComponent(c, 1)), 0.88,
                           accuracy: 1e-6, input)
            XCTAssertEqual(try XCTUnwrap(numericComponent(c, 2)), 0.77,
                           accuracy: 1e-6, input)
        }
    }

    // A relative-color r/g/b keyword over a lab-family source (lab/lch/oklab/
    // oklch) converts through sRGB first, because r/g/b name the target's
    // channels (Color 4 §relative-color). The expected values are the
    // relative-color-out-of-gamut fixtures: the sources are deliberately out
    // of sRGB gamut, so the converted channels leave [0, 1].
    func testRelativeColorLabFamilySourceConvertsToSRGB() throws {
        let cases: [(String, Double, Double, Double)] = [
            ("rgb(from lab(100 104.3 -50.9) r g b)", 1.5935, 0.58776, 1.40555),
            ("rgb(from lab(0 104.3 -50.9) r g b)", 0.35137, -0.21392, 0.29945),
            ("rgb(from lch(100 116 334) r g b)", 1.59336, 0.58802, 1.40517),
            ("rgb(from lch(0 116 334) r g b)", 0.3513, -0.21385, 0.29918),
            ("rgb(from oklab(1 0.365 -0.16) r g b)", 1.59297, 0.3602, 1.38555),
            ("rgb(from oklab(0 0.365 -0.16) r g b)", 0.07636, -0.04559, 0.09322),
            ("rgb(from oklch(1 0.399 336.3) r g b)", 1.59331, 0.35856, 1.38647),
            ("rgb(from oklch(0 0.399 336.3) r g b)", 0.07651, -0.04579, 0.0937),
        ]
        for (input, r, g, b) in cases {
            let c = parseColor(input)
            XCTAssertNotNil(c, input)
            XCTAssertEqual(c?.space, .sRGB, input)
            XCTAssertEqual(try XCTUnwrap(numericComponent(c, 0)), r,
                           accuracy: 1e-3, input)
            XCTAssertEqual(try XCTUnwrap(numericComponent(c, 1)), g,
                           accuracy: 1e-3, input)
            XCTAssertEqual(try XCTUnwrap(numericComponent(c, 2)), b,
                           accuracy: 1e-3, input)
        }
        // An all-none source stays all-none (the color-computed-none fixtures).
        let n = parseColor("rgb(from lab(none none none) r g b)")
        XCTAssertNotNil(n)
        XCTAssertEqual(n?.components,
                       [ColorComponent.none, ColorComponent.none,
                        ColorComponent.none])
    }

    // A wide-gamut color() source (display-p3, xyz) converts to sRGB wherever
    // a relative color or a color-mix needs sRGB channels (Color 4
    // §relative-color, §color-mix). The expected values are the
    // relative-color-out-of-gamut and color-mix-out-of-gamut fixtures: the
    // source is deliberately out of sRGB gamut, so the converted channels
    // leave [0, 1]. The 8-bit rounding of hslToSRGB/hwbToSRGB stays inside
    // the harness's 0.01 comparison epsilon.
    func testWideGamutColorSourcesConvertToSRGB() throws {
        let cases: [(String, Double, Double, Double)] = [
            ("hsl(from color(display-p3 0 1 0) h s l / alpha)",
             -0.5116, 1.01827, -0.31067),
            ("hwb(from color(display-p3 0 1 0) h w b / alpha)",
             -0.5116, 1.01827, -0.31067),
            ("color-mix(in hsl, color(display-p3 0 1 0) 100%, rgb(0, 0, 0) 0%)",
             -0.511814, 1.01832, -0.310726),
            ("color-mix(in hwb, color(display-p3 0 1 0) 100%, rgb(0, 0, 0) 0%)",
             -0.511814, 1.01832, -0.310726),
        ]
        for (input, r, g, b) in cases {
            let c = parseColor(input)
            XCTAssertNotNil(c, input)
            XCTAssertEqual(c?.space, .sRGB, input)
            XCTAssertEqual(try XCTUnwrap(numericComponent(c, 0)), r,
                           accuracy: 0.005, input)
            XCTAssertEqual(try XCTUnwrap(numericComponent(c, 1)), g,
                           accuracy: 0.005, input)
            XCTAssertEqual(try XCTUnwrap(numericComponent(c, 2)), b,
                           accuracy: 0.005, input)
        }
    }

    // MARK: - color-mix() with none components into sRGB

    // A single color with a `none` component is expressed in the mix space
    // with its `none`s kept (Color 5 §color-mix; the color-computed-none
    // fixtures): color-mix(in srgb, color(display-p3 none 0.5 1)) computes
    // to color(srgb none 0.50960895 1.03498498) — the `none` converts as 0
    // inside the conversion and stays `none` at its own position.
    func testColorMixSingleNoneDisplayP3() {
        let c = parseColor("color-mix(in srgb, color(display-p3 none 0.5 1))")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.space, .sRGB)
        XCTAssertEqual(c?.components[0], ColorComponent.none)
        guard let g = numericComponent(c, 1),
              let b = numericComponent(c, 2) else {
            return XCTFail("g/b should be numbers")
        }
        XCTAssertEqual(g, 0.50960895, accuracy: 1e-6)
        XCTAssertEqual(b, 1.03498498, accuracy: 1e-6)
    }

    func testColorMixSingleNoneXyz() {
        let c = parseColor("color-mix(in srgb, color(xyz none 0.5 1))")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.components[0], ColorComponent.none)
        guard let g = numericComponent(c, 1),
              let b = numericComponent(c, 2) else {
            return XCTFail("g/b should be numbers")
        }
        XCTAssertEqual(g, 0.99095134, accuracy: 1e-6)
        XCTAssertEqual(b, 0.97994511, accuracy: 1e-6)
    }

    func testColorMixSingleNoneRgbKeepsNoneInColorForm() {
        let c = parseColor("color-mix(in srgb, rgb(none 50 100))")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.space, .sRGB)
        XCTAssertEqual(c?.components[0], ColorComponent.none)
        guard let g = numericComponent(c, 1),
              let b = numericComponent(c, 2) else {
            return XCTFail("g/b should be numbers")
        }
        XCTAssertEqual(g, 50.0 / 255.0, accuracy: 1e-9)
        XCTAssertEqual(b, 100.0 / 255.0, accuracy: 1e-9)
        // The result serializes in color() function form with the `none` kept.
        let s = serialize(color: c!)
        XCTAssertTrue(s.hasPrefix("color(srgb none "), "got: \(s)")
    }

    // Two endpoints: a `none` is substituted from the other color and stays
    // `none` only when both are `none` (Color 5 §color-mix).
    func testColorMixTwoNoneSubstitutedFromOther() {
        let c = parseColor("color-mix(in srgb, color(display-p3 none 0.5 1), "
                           + "color(srgb 0.11 0.33 0.44))")
        XCTAssertNotNil(c)
        guard let r = numericComponent(c, 0), let g = numericComponent(c, 1),
              let b = numericComponent(c, 2) else {
            return XCTFail("all channels should be numbers")
        }
        XCTAssertEqual(r, 0.11, accuracy: 1e-9)
        XCTAssertEqual(g, 0.41980447, accuracy: 1e-6)
        XCTAssertEqual(b, 0.73749249, accuracy: 1e-6)
    }

    func testColorMixTwoAllNoneStaysNone() {
        let c = parseColor("color-mix(in srgb, color(display-p3 none none none), "
                           + "color(display-p3 none none none))")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.components[0], ColorComponent.none)
        XCTAssertEqual(c?.components[1], ColorComponent.none)
        XCTAssertEqual(c?.components[2], ColorComponent.none)
    }

    // When both endpoint alphas are `none` the result alpha is `none`, which
    // an sRGB color() value cannot carry: the hsl()/hwb() mixes keep the polar
    // form, and the sRGB path keeps the `none` in color() form (WPT
    // color-computed-color-mix-function).
    // 50%/50% endpoints: their sRGB form (0.25, 0.75, 0.25) round-trips
    // through rgbToHSL exactly, so the mix pins to an exact string. (The WPT
    // fixture's 40% values carry that round trip's float noise and compare
    // fuzzily there.)
    func testColorMixBothNoneAlphaKeepsHslForm() {
        let c = parseColor("color-mix(in hsl, hsl(120deg 50% 50% / none), "
                           + "hsl(0deg 50% 50% / none))")
        XCTAssertEqual(serialize(color: c!), "hsl(60 50% 50% / none)")
    }

    func testColorMixBothNoneAlphaKeepsHwbForm() {
        let c = parseColor("color-mix(in hwb, hwb(120deg 25% 12.5% / none), "
                           + "hwb(30deg 37.5% 25% / none))")
        XCTAssertEqual(serialize(color: c!), "hwb(75 31.25% 18.75% / none)")
    }

    // Controls: a single `none` alpha yields a number result alpha, and the
    // hsl() mix still computes to its sRGB value (the same fixture pins both).
    func testColorMixSingleNoneAlphaStillComputesToSRGB() {
        let c = parseColor("color-mix(in hsl, hsl(120deg 40% 40% / none), "
                           + "hsl(0deg 40% 40%))")
        XCTAssertEqual(serialize(color: c!), "color(srgb 0.56 0.56 0.24)")
        let d = parseColor("color-mix(in hsl, hsl(120deg 40% 40% / none), "
                           + "hsl(0deg 40% 40% / 0.5))")
        XCTAssertEqual(serialize(color: d!),
                       "color(srgb 0.56 0.56 0.24 / 0.5)")
    }

    func testColorMixBothNoneAlphaSrgbKeepsNone() {
        let c = parseColor("color-mix(in srgb, color(srgb .25 .5 .75 / none), "
                           + "color(srgb .75 .25 .25 / none))")
        XCTAssertEqual(serialize(color: c!), "color(srgb 0.5 0.375 0.5 / none)")
    }

    // A space that falls back to sRGB interpolation keeps the `none` alpha too.
    func testColorMixBothNoneAlphaFallbackSpaceKeepsNone() {
        let c = parseColor("color-mix(in display-p3, "
                           + "color(display-p3 .25 .5 .75 / none), "
                           + "color(display-p3 .75 .25 .25 / none))")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.alpha, ColorComponent.none)
        let s = serialize(color: c!)
        XCTAssertTrue(s.hasSuffix(" / none)"), s)
    }

    // An hsl()/lab() source with any `none` leaves every channel
    // indeterminate (the hue drives all three channels; lightness/a/b shift
    // all three), so it is fully substituted from the other endpoint.
    func testColorMixHslNoneAllTakesOtherEndpoint() {
        let c = parseColor("color-mix(in srgb, hsl(none none none), "
                           + "color(srgb 0.11 0.33 0.44))")
        XCTAssertNotNil(c)
        XCTAssertEqual(numericComponent(c, 0), 0.11)
        XCTAssertEqual(numericComponent(c, 1), 0.33)
        XCTAssertEqual(numericComponent(c, 2), 0.44)
    }

    func testColorMixLabNoneAllTakesOtherEndpoint() {
        let c = parseColor("color-mix(in srgb, lab(none none none), "
                           + "color(srgb 0.11 0.33 0.44))")
        XCTAssertNotNil(c)
        XCTAssertEqual(numericComponent(c, 0), 0.11)
        XCTAssertEqual(numericComponent(c, 1), 0.33)
        XCTAssertEqual(numericComponent(c, 2), 0.44)
    }

    // MARK: - color-mix() with none components from hwb into hsl

    // A single hwb() color mixed in the hsl space is expressed in hsl, carrying
    // `none` per-component (the color-computed-none fixtures pin this down). A
    // result with a `none` keeps the hsl() form; an all-numeric result computes
    // to its sRGB value and serializes as color(srgb ...).
    func testColorMixSingleHWBToHSLKeepsNoneForm() {
        // A `none` hue carries into the hsl hue; saturation and lightness are
        // computed from whiteness and blackness (0.5 * (1 + w - b) and
        // (1 - w - b) / (1 - |w - b|)).
        let c = parseColor("color-mix(in hsl, hwb(none 25% 25%))")
        XCTAssertEqual(serialize(color: c!), "hsl(none 50% 50%)")
        // Both whiteness and blackness `none`: saturation and lightness are
        // `none` and the hue carries over.
        let d = parseColor("color-mix(in hsl, hwb(180 none none))")
        XCTAssertEqual(serialize(color: d!), "hsl(180 none none)")
        // Every component `none`.
        let e = parseColor("color-mix(in hsl, hwb(none none none))")
        XCTAssertEqual(serialize(color: e!), "hsl(none none none)")
    }

    func testColorMixSingleHWBToHSLSaturation() {
        // Whiteness 25%, blackness `none` (read as 0): lightness 62.5%,
        // saturation 100%.
        let c = parseColor("color-mix(in hsl, hwb(none 25% none))")
        XCTAssertEqual(serialize(color: c!), "hsl(none 100% 62.5%)")
        // Whiteness `none`, blackness 25%: lightness 37.5%, saturation 100%.
        let d = parseColor("color-mix(in hsl, hwb(none none 25%))")
        XCTAssertEqual(serialize(color: d!), "hsl(none 100% 37.5%)")
    }

    // A two-endpoint mix of an hwb() carrying `none` into the hsl space: the
    // hwb endpoint converts to hsl(none 50% 50%) keeping the none hue, the hue
    // is substituted from the hsl endpoint, and the all-numeric result computes
    // to sRGB (WPT color-computed-none color-mix-function).
    func testColorMixHwbNoneIntoHslSubstitutesHue() {
        let c = parseColor("color-mix(in hsl, hwb(none 25% 25%), hsl(11 33 44))")
        XCTAssertEqual(c?.space, .sRGB)
        XCTAssertTrue(c?.isColorFunction == true)
        let cr = numericComponent(c, 0), cg = numericComponent(c, 1),
            cb = numericComponent(c, 2)
        XCTAssertEqual(cr ?? -1, 0.66505, accuracy: 1e-4)
        XCTAssertEqual(cg ?? -1, 0.346468, accuracy: 1e-4)
        XCTAssertEqual(cb ?? -1, 0.27495, accuracy: 1e-4)
    }

    func testColorMixSingleHWBAllNumericComputesToSRGB() {
        // An all-numeric result computes to its sRGB value: hwb(180 none 25%)
        // is hsl(180 100% 37.5%), which is color(srgb 0 0.75 0.75).
        let c = parseColor("color-mix(in hsl, hwb(180 none 25%))")
        XCTAssertEqual(c?.space, .sRGB)
        XCTAssertTrue(c?.isColorFunction == true)
        let cr = numericComponent(c, 0), cg = numericComponent(c, 1),
            cb = numericComponent(c, 2)
        XCTAssertEqual(cr ?? -1, 0, accuracy: 1e-6)
        XCTAssertEqual(cg ?? -1, 0.75, accuracy: 1e-2)
        XCTAssertEqual(cb ?? -1, 0.75, accuracy: 1e-2)
        // hwb(180 25% none) is hsl(180 100% 62.5%) = color(srgb 0.25 1 1).
        let d = parseColor("color-mix(in hsl, hwb(180 25% none))")
        XCTAssertEqual(d?.space, .sRGB)
        XCTAssertEqual(numericComponent(d, 0) ?? -1, 0.25, accuracy: 1e-2)
        XCTAssertEqual(numericComponent(d, 1) ?? -1, 1, accuracy: 1e-2)
        XCTAssertEqual(numericComponent(d, 2) ?? -1, 1, accuracy: 1e-2)
    }

    // MARK: - color-mix() of a single all-`none` color

    // A single color whose every component is `none` carries no color
    // information, so mixing it into the mix space yields that space with
    // `none` components (the color-computed-none fixtures pin this down).
    // Before this the source's own space was kept instead of the mix space.
    func testColorMixSingleAllNoneTakesMixSpace() {
        // An sRGB-ish all-`none` source mixed in hsl yields hsl, not the source.
        let a = parseColor("color-mix(in hsl, color(display-p3 none none none))")
        XCTAssertEqual(serialize(color: a!), "hsl(none none none)")
        // An rgb() all-`none` source mixed in hwb yields hwb.
        let b = parseColor("color-mix(in hwb, rgb(none none none))")
        XCTAssertEqual(serialize(color: b!), "hwb(none none none)")
        // An hsl() all-`none` source mixed in lab yields lab.
        let c = parseColor("color-mix(in lab, hsl(none none none))")
        XCTAssertEqual(serialize(color: c!), "lab(none none none)")
        // An hwb() all-`none` source mixed in lch yields lch.
        let d = parseColor("color-mix(in lch, hwb(none none none))")
        XCTAssertEqual(serialize(color: d!), "lch(none none none)")
        // An rgb() all-`none` source mixed in oklch yields oklch.
        let e = parseColor("color-mix(in oklch, rgb(none none none))")
        XCTAssertEqual(serialize(color: e!), "oklch(none none none)")
    }

    func testColorMixSingleAllNoneSameSpaceUnchanged() {
        // Mixing an all-`none` color in its own space is unchanged: it stays
        // all-`none` in that space.
        let c = parseColor("color-mix(in hsl, hsl(none none none))")
        XCTAssertEqual(serialize(color: c!), "hsl(none none none)")
        let d = parseColor("color-mix(in lab, lab(none none none))")
        XCTAssertEqual(serialize(color: d!), "lab(none none none)")
    }

    // MARK: - color-mix() with none components in the lab family

    // A lab-family color mixed in another lab-family space converts directly
    // (Lab <-> OKLab through the ColorConvert matrices, no sRGB round trip),
    // and its `none`s carry into the target where the shape allows it
    // (the color-computed-none fixtures pin this down). Polar to polar is
    // positional: lch(none 20 180) mixed in oklch is oklch(none 0.26412556
    // 175.27132911).
    func testColorMixLabFamilySinglePolarToPolar() {
        let c = parseColor("color-mix(in oklch, lch(none 20 180))")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.space, .oklch)
        XCTAssertEqual(c?.components[0], ColorComponent.none)
        guard let chroma = numericComponent(c, 1),
              let hue = numericComponent(c, 2) else {
            return XCTFail("C and hue should be numbers")
        }
        XCTAssertEqual(chroma, 0.26412556, accuracy: 1e-6)
        XCTAssertEqual(hue, 175.27132911, accuracy: 1e-6)
    }

    // Cartesian to polar: a single `none` on a or b does not mark C or the
    // hue — they compute from the other component (lab(50 none 10) mixed in
    // lch is lch(50 10 90)).
    func testColorMixLabFamilySingleCartesianToPolar() {
        let c = parseColor("color-mix(in lch, lab(50 none 10))")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.space, .lch)
        XCTAssertEqual(numericComponent(c, 0), 50.0)
        XCTAssertEqual(numericComponent(c, 1), 10.0)
        XCTAssertEqual(numericComponent(c, 2), 90.0)
    }

    // Both a and b `none`: C and the hue have no determining component left,
    // so they stay `none` too (lab(50 none none) mixed in lch is
    // lch(50 none none)).
    func testColorMixLabFamilySingleBothChromaNone() {
        let c = parseColor("color-mix(in lch, lab(50 none none))")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.space, .lch)
        XCTAssertEqual(numericComponent(c, 0), 50.0)
        XCTAssertEqual(c?.components[1], ColorComponent.none)
        XCTAssertEqual(c?.components[2], ColorComponent.none)
        let s = serialize(color: c!)
        XCTAssertEqual(s, "lch(50 none none)")
    }

    // Two endpoints: the converted color's `none` components are substituted
    // from the other color (lab(50 none 10) with lch(11 33 44) is
    // lch(30.5 21.5 67)).
    func testColorMixLabFamilyTwoNoneSubstituted() {
        let c = parseColor("color-mix(in lch, lab(50 none 10), "
                           + "lch(11 33 44))")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.space, .lch)
        XCTAssertEqual(numericComponent(c, 0), 30.5)
        XCTAssertEqual(numericComponent(c, 1), 21.5)
        XCTAssertEqual(numericComponent(c, 2), 67.0)
    }

    // A converted color whose chroma is gray has no hue to carry over, so its
    // hue is `none` and substituted from the other endpoint (the gray-hue
    // rule): lab(50 0 0) with lch(11 33 44) is lch(30.5 16.5 44).
    func testColorMixLabFamilyGrayHueSubstituted() {
        let c = parseColor("color-mix(in lch, lab(50 0 0), lch(11 33 44))")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.space, .lch)
        XCTAssertEqual(numericComponent(c, 0), 30.5)
        XCTAssertEqual(numericComponent(c, 1), 16.5)
        XCTAssertEqual(numericComponent(c, 2), 44.0)
    }

    // Cartesian to cartesian is positional and direct: oklab(0.5 none 0.1)
    // mixed in lab is lab(42.22128134 none 47.39513153) — the `none` stays
    // at a, and the conversion does not round-trip through sRGB.
    func testColorMixLabFamilyDirectCartesianToCartesian() {
        let c = parseColor("color-mix(in lab, oklab(0.5 none 0.1))")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.space, .lab)
        XCTAssertEqual(c?.components[1], ColorComponent.none)
        guard let l = numericComponent(c, 0),
              let b = numericComponent(c, 2) else {
            return XCTFail("L and b should be numbers")
        }
        XCTAssertEqual(l, 42.22128134, accuracy: 1e-6)
        XCTAssertEqual(b, 47.39513153, accuracy: 1e-6)
    }

    // An out-of-gamut lab-family source mixed in hsl must convert through the
    // canonical HSL form: rgbToHSL yields a negative saturation when the sRGB
    // max+min is negative, and interpolating that representation lands on the
    // wrong sRGB. Folding the sign into the hue ((h, -s) == (h + 180, s)) is
    // what the browsers do (WPT color-computed-powerless):
    // color-mix(in hsl, lch(0 20 180), hsl(11 33 44)) computes to
    // color(srgb 0.50491258 -0.10064731 -0.05423751), and the oklch source to
    // color(srgb 0.45902161 -0.02810385 -0.01451808).
    func testColorMixOutOfGamutLabFamilyCanonicalHSL() {
        let c = parseColor("color-mix(in hsl, lch(0 20 180), hsl(11 33 44))")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.space, .sRGB)
        guard let r = numericComponent(c, 0),
              let g = numericComponent(c, 1),
              let b = numericComponent(c, 2) else {
            return XCTFail("srgb components should be numbers")
        }
        XCTAssertEqual(r, 0.50491258, accuracy: 1e-6)
        XCTAssertEqual(g, -0.10064731, accuracy: 1e-6)
        XCTAssertEqual(b, -0.05423751, accuracy: 1e-6)

        let d = parseColor("color-mix(in hsl, oklch(0 0.2 180), hsl(11 33 44))")
        XCTAssertNotNil(d)
        XCTAssertEqual(d?.space, .sRGB)
        guard let r2 = numericComponent(d, 0),
              let g2 = numericComponent(d, 1),
              let b2 = numericComponent(d, 2) else {
            return XCTFail("srgb components should be numbers")
        }
        XCTAssertEqual(r2, 0.45902161, accuracy: 1e-6)
        XCTAssertEqual(g2, -0.02810385, accuracy: 1e-6)
        XCTAssertEqual(b2, -0.01451808, accuracy: 1e-6)
    }

    // Parse + serialize helper that fails the test instead of trapping when
    // the input does not parse (a force-unwrap crash would take the whole
    // test run down).
    private func assertColorComputes(_ input: String, to expected: String,
                                     file: StaticString = #filePath,
                                     line: UInt = #line) {
        guard let color = parseColor(input) else {
            return XCTFail(input + " did not parse", file: file, line: line)
        }
        XCTAssertEqual(serialize(color: color), expected, file: file, line: line)
    }

    // A calc() component evaluating to ±infinity clamps like any
    // out-of-range value: rgb() channels clamp to [0, 255] and alpha to
    // [0, 1], and NaN computes to 0 (Color 4 §8.4.1; the calc keywords come
    // from Values 4 §10.5). The WPT color-computed-rgb cases pin these.
    func testRGBInfinityComponentsClamp() {
        assertColorComputes("rgb(calc(-infinity), 0, 0)", to: "rgb(0, 0, 0)")
        assertColorComputes("rgb(0, calc(-infinity), 0)", to: "rgb(0, 0, 0)")
        assertColorComputes("rgb(0, 0, calc(-infinity))", to: "rgb(0, 0, 0)")
    }

    func testRGBAInfinityNaNAlphaClamp() {
        assertColorComputes("rgba(0, 0, 0, calc(infinity))", to: "rgb(0, 0, 0)")
        assertColorComputes("rgba(0, 0, 0, calc(-infinity))", to: "rgba(0, 0, 0, 0)")
        assertColorComputes("rgba(0, 0, 0, calc(NaN))", to: "rgba(0, 0, 0, 0)")
        assertColorComputes("rgba(0, 0, 0, calc(0 / 0))", to: "rgba(0, 0, 0, 0)")
    }

    // A non-finite hue (calc(infinity), calc(-infinity)) has no direction, so
    // it normalizes to 0 (Color 4 §8.4.5/§8.4.9; the WPT color-valid-hsl /
    // color-valid-hwb cases). Without the guard in hslToSRGB / hwbToSRGB the
    // truncatingRemainder on an infinite hue yields NaN and the channels come
    // out NaN. (calc(0 / 0) is a separate evaluator gap — division by zero —
    // and does not parse yet.)
    func testNonFiniteHueNormalizesToZero() {
        assertColorComputes("hsl(calc(infinity) 100% 50%)", to: "rgb(255, 0, 0)")
        assertColorComputes("hsl(calc(-infinity) 100% 50%)", to: "rgb(255, 0, 0)")
        assertColorComputes("hwb(calc(infinity) 20% 10%)", to: "rgb(230, 51, 51)")
        assertColorComputes("hwb(calc(-infinity) 20% 10%)", to: "rgb(230, 51, 51)")
    }

    // CSS comments may appear anywhere whitespace is allowed, including inside a
    // color function; they must not affect parsing (CSS Syntax 3.1; the WPT
    // color-computed-rgb and color-computed-named-color cases pin this).
    func testCommentsDoNotAffectColorParsing() {
        assertColorComputes("rgb(/* R */ 10%, /* G */ 20%, /* B */ 30%)",
                            to: "rgb(26, 51, 77)")
        assertColorComputes("rgb(/* R */0, /* G */51, /* B */255)",
                            to: "rgb(0, 51, 255)")
        assertColorComputes("/**/transparent", to: "rgba(0, 0, 0, 0)")
    }

    // The legacy comma rgb()/rgba() syntax has two grammar rules the modern
    // space syntax does not: the none keyword is invalid, and the three
    // components must be all numbers or all percentages (Color 4 §8.4.1,
    // §8.4.2; the WPT color-invalid-rgb.html pins both). The alpha argument
    // is exempt from the uniformity rule (the WPT color-valid-rgb.html
    // accepts percentage components with a number alpha).
    func testLegacyRgbSyntaxRules() {
        // The none keyword is invalid in legacy comma syntax.
        XCTAssertNil(parseColor("rgb(none, none, none)"))
        XCTAssertNil(parseColor("rgb(128, 0, none)"))
        XCTAssertNil(parseColor("rgba(none, none, none, none)"))
        // The components must be all numbers or all percentages.
        XCTAssertNil(parseColor("rgb(10%, 50%, 0)"))
        XCTAssertNil(parseColor("rgb(255, 50%, 0%)"))
        XCTAssertNil(parseColor("rgba(10%, 50%, 0, 1)"))
        XCTAssertNil(parseColor("rgba(255, 50%, 0%, 1)"))
        // Controls: uniform legacy syntax and the modern syntax still parse.
        XCTAssertNotNil(parseColor("rgb(10%, 50%, 0%)"))
        XCTAssertNotNil(parseColor("rgb(10, 50, 0)"))
        XCTAssertNotNil(parseColor("rgba(10%, 50%, 0%, 1)"))
        XCTAssertNotNil(parseColor("rgb(none none none)"))
        XCTAssertNotNil(parseColor("rgb(250% 51 40%)"))
    }

    // The legacy comma hsl()/hsla() syntax requires percentage saturation and
    // lightness: a bare number or the none keyword is invalid there (Color 4
    // §8.3; the WPT color-invalid-hsl.html pins both rules). The modern space
    // syntax accepts bare numbers and none, and the hue takes a number or angle.
    func testLegacyHslSyntaxRules() {
        XCTAssertNil(parseColor("hsl(10, 50%, 0)"))
        XCTAssertNil(parseColor("hsl(0, 50, 30%)"))
        XCTAssertNil(parseColor("hsl(0, 50%, 30)"))
        XCTAssertNil(parseColor("hsla(10, 50%, 0, 1)"))
        XCTAssertNil(parseColor("hsl(0, 50, 30%, 1)"))
        XCTAssertNil(parseColor("hsl(0, 50%, 30, 1)"))
        // Controls: uniform legacy syntax and the modern syntax still parse.
        XCTAssertNotNil(parseColor("hsl(10, 50%, 0%)"))
        XCTAssertNotNil(parseColor("hsl(120deg, 50%, 50%)"))
        XCTAssertNotNil(parseColor("hsla(120, 100%, 50%, 0.5)"))
        XCTAssertNotNil(parseColor("hsl(120 30 50)"))
        XCTAssertNotNil(parseColor("hsl(120 none none)"))
    }

    // A relative-color component position takes an angle only where the family
    // has a hue: hsl/hwb index 0 and lch/oklch index 2. The rgb and lab/oklab
    // families have no hue, so an angle is invalid in any of their component
    // slots (Color 4 §12.2; the WPT color-invalid-relative-color.html pins
    // angles in non-hue slots of rgb() and lab()-family targets).
    func testRelativeColorAngleRules() {
        XCTAssertNil(parseColor("rgb(from rebeccapurple r 10 10deg)"))
        XCTAssertNil(parseColor("rgb(from rgb(10%, 20%, 30%, 40%) r 10 10deg)"))
        XCTAssertNil(parseColor("lab(from lab(.25 20 50) l 10 10deg)"))
        XCTAssertNil(parseColor("lab(from lab(.25 20 50 / 40%) l 10 10deg)"))
        XCTAssertNil(parseColor("oklab(from oklab(.25 20 50) l 10 10deg)"))
        XCTAssertNil(parseColor("oklab(from oklab(.25 20 50 / 40%) l 10 10deg)"))
        // Angles in a first slot were already rejected; keep them rejected.
        XCTAssertNil(parseColor("rgb(from rebeccapurple r 10deg 10)"))
        XCTAssertNil(parseColor("lab(from lab(.25 20 50) l 10deg 10)"))
        // Controls: hue positions of hue families and non-angle components.
        XCTAssertNotNil(parseColor("hsl(from rebeccapurple 0deg 0% 0%)"))
        XCTAssertNotNil(parseColor("hsl(from rebeccapurple 25deg s l)"))
        XCTAssertNotNil(parseColor("rgb(from rebeccapurple r g b)"))
        XCTAssertNotNil(parseColor("lab(from lab(25 20 50) l a b)"))
    }

    /// The color() function's own syntax rules (Color 4 §9.4): commas are an
    /// error ("Using commas inside this function is an error"), and the
    /// lab-family spaces restrict color() components to numbers and none —
    /// WPT pins color(lab 20% 0 10 / 50%) and color(oklab ...) as invalid
    /// while color(srgb 20% 0 10/50%) is valid.
    func testColorFunctionSyntaxRules() {
        // Commas inside color() are an error (WPT color-invalid-color-function).
        XCTAssertNil(parseColor("color(srgb 0, 0, 0)"))
        XCTAssertNil(parseColor("color(display-p3 0.3, 0.2, 0.1)"))
        // The lab-family spaces take numbers, not percentages, in color()
        // (WPT color-invalid-lab).
        XCTAssertNil(parseColor("color(lab 20% 0 10 / 50%)"))
        XCTAssertNil(parseColor("color(oklab 20% 0 10 / 50%)"))
        // Controls: the rgb-family spaces accept mixed number/percentage
        // components (WPT color-valid-color-function).
        XCTAssertNotNil(parseColor("color(srgb 20% 0 10/50%)"))
        XCTAssertNotNil(parseColor("color(display-p3 0.3 0.2 0.1)"))
        // Numbers and none stay valid for the lab-family spaces.
        XCTAssertNotNil(parseColor("color(lab 20 0 10)"))
        XCTAssertNotNil(parseColor("color(lab none 0 0)"))
    }

    // A `none` alpha is valid in the modern space-separated syntax of any color
    // function (Color 5 §color-mix): it stands for an unspecified alpha. The
    // legacy comma syntax rejects it (WPT color-invalid-rgb and
    // color-invalid-hsl pin those as parse errors).
    func testNoneAlphaParses() {
        func alphaIsNone(_ input: String) -> Bool {
            guard let c = parseColor(input), let a = c.alpha else { return false }
            if case .none = a { return true }
            return false
        }
        XCTAssertTrue(alphaIsNone("hsl(120deg 40% 40% / none)"))
        XCTAssertTrue(alphaIsNone("hwb(120deg 10% 20% / none)"))
        XCTAssertTrue(alphaIsNone("rgb(10 20 30 / none)"))
        // The legacy comma syntax has no none alpha.
        XCTAssertNil(parseColor("hsl(120, 40%, 40%, none)"))
        XCTAssertNil(parseColor("rgb(10, 20, 30, none)"))
        // Controls: a numeric alpha still parses, and a missing alpha is nil.
        XCTAssertTrue(parseColor("hsl(120deg 40% 40% / 0.5)")?.alpha != nil)
        XCTAssertNil(parseColor("hsl(120deg 40% 40%)")?.alpha)
    }

    // A color-mix() with a single `none` alpha substitutes the other color's
    // alpha and premultiplies (Color 5 §color-mix). These are the exact values
    // color-computed-color-mix-function.html pins.
    func testColorMixSingleNoneAlpha() {
        XCTAssertEqual(
            serialize(color: parseColor(
                "color-mix(in hsl, hsl(120deg 40% 40% / none), hsl(0deg 40% 40%))")!),
            "color(srgb 0.56 0.56 0.24)")
        XCTAssertEqual(
            serialize(color: parseColor(
                "color-mix(in hsl, hsl(120deg 40% 40% / none), hsl(0deg 40% 40% / 0.5))")!),
            "color(srgb 0.56 0.56 0.24 / 0.5)")
    }

    // The angle-unit arithmetic inside a relative-color calc (WPT
    // color-computed-relative-color): 50deg * (180 / pi) is 50rad, so the
    // division cancels to 1 and sin(50 rad) sets the lightness; the two
    // oklch hue calcs add angles across units (90deg + 90deg, 90deg + 90deg).
    func testRelativeColorCalcAngleArithmetic() throws {
        let hslCase = parseColor(
            "hsl(from hsl(50 50 50) h s calc((sin(l * "
            + "(50rad / (50deg * (180 / pi)))) + 1) * 50))")
        XCTAssertNotNil(hslCase)
        // color(srgb 0.553 0.492 0.184), the WPT's fuzzy expectation.
        XCTAssertEqual(try XCTUnwrap(numericComponent(hslCase, 0)), 0.553,
                       accuracy: 1e-3)
        XCTAssertEqual(try XCTUnwrap(numericComponent(hslCase, 1)), 0.492,
                       accuracy: 1e-3)
        XCTAssertEqual(try XCTUnwrap(numericComponent(hslCase, 2)), 0.184,
                       accuracy: 1e-3)
        // oklch(0.5 0.3 180): both hue calcs are 180deg.
        let hue1 = parseColor("oklch(from blue .5 .3 calc(90deg + (pi * 0.5rad)))")
        XCTAssertNotNil(hue1)
        XCTAssertEqual(try XCTUnwrap(numericComponent(hue1, 2)), 180,
                       accuracy: 1e-9)
        let hue2 = parseColor("oklch(from blue .5 .3 calc(0.25turn + 100grad))")
        XCTAssertNotNil(hue2)
        XCTAssertEqual(try XCTUnwrap(numericComponent(hue2, 2)), 180,
                       accuracy: 1e-9)
    }

    // The w/b calc() keywords of an hwb() target (WPT
    // color-computed-relative-color): "b" is blackness, not the sRGB blue
    // channel, and "w" is not a keyword of any other target space. Both
    // serialize as bare 0-100 numbers — the hwb() scale where a bare number
    // is a percentage — so the calc arithmetic works in the source's native
    // scale (Color 4 §8.4.9).
    func testRelativeColorHWBCalcKeywords() throws {
        // calc(h)/calc(w)/calc(b) over rebeccapurple: hue 270, whiteness 20,
        // blackness 40 — the color round-trips to itself.
        let plain = parseColor("hwb(from rebeccapurple calc(h) calc(w) calc(b))")
        XCTAssertNotNil(plain)
        // The WPT asserts this case fuzzily (color-computed-relative-color
        // expects color(srgb 0.4 0.2 0.6)): the spec formula's arithmetic
        // (w + (1 - w - b) * channel) lands the blue channel one ULP above
        // 0.6 in IEEE doubles, so compare the components with accuracy
        // instead of the serialized string.
        XCTAssertEqual(try XCTUnwrap(numericComponent(plain, 0)), 0.4,
                       accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(numericComponent(plain, 1)), 0.2,
                       accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(numericComponent(plain, 2)), 0.6,
                       accuracy: 1e-9)
        // A percentage-channel source converts through sRGB first, and the
        // alpha keyword carries the source alpha through calc(). The WPT's
        // fuzzy expectation is color(srgb 0.2 0.4 0.6 / 0.8); the blue
        // channel again carries the one-ULP float artifact.
        let pct = parseColor(
            "hwb(from rgb(20%, 40%, 60%, 80%) calc(h) calc(w) calc(b) / calc(alpha))")
        XCTAssertNotNil(pct)
        XCTAssertEqual(try XCTUnwrap(numericComponent(pct, 0)), 0.2,
                       accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(numericComponent(pct, 1)), 0.4,
                       accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(numericComponent(pct, 2)), 0.6,
                       accuracy: 1e-9)
        if case .some(.number(let a)) = pct?.alpha {
            XCTAssertEqual(a, 0.8, accuracy: 1e-9)
        } else {
            XCTFail("expected a numeric alpha")
        }
        // Arithmetic on the bare-number scale: (w / 100) * 100% rebuilds the
        // percentage and (h / 360) * 360deg keeps the hue an angle; a 100%
        // alpha serializes as opaque, so the serialization carries no "/ ...".
        let arith = parseColor(
            "hwb(from rebeccapurple calc((h / 360) * 360deg) "
            + "calc((w / 100) * 100%) calc((b / 100) * 100%) / calc(alpha * 100%))")
        XCTAssertNotNil(arith)
        XCTAssertEqual(try XCTUnwrap(numericComponent(arith, 0)), 0.4,
                       accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(numericComponent(arith, 1)), 0.2,
                       accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(numericComponent(arith, 2)), 0.6,
                       accuracy: 1e-9)
        XCTAssertFalse(serialize(color: arith!).contains("/"))
        // An hwb source keeps its own components, and w + 1 adds one
        // percentage point (the WPT's fuzzy expectation).
        let chained = parseColor(
            "hwb(from hwb(20 30 40 / 0.8) calc(h + 1) calc(w + 1) calc(b + 1) "
            + "/ calc(alpha + 0.01))")
        XCTAssertNotNil(chained)
        XCTAssertTrue(wptFuzzyColorEqual(serialize(color: chained!),
                                         "color(srgb 0.59 0.41 0.31 / 0.81)"),
                      serialize(color: chained!))
        // "b" stays the blue channel for every other target space, and the
        // r/g/b calc keywords still divide by 255 for an rgb() target.
        let blue = parseColor("rgb(from rebeccapurple calc(r) calc(g) calc(b))")
        XCTAssertNotNil(blue)
        XCTAssertEqual(serialize(color: blue!), "color(srgb 0.4 0.2 0.6)")
    }

    // color-layers() (CSS Color 6): the layer stack parses onto a placeholder
    // color, serializes in the color-layers() form with the default `normal`
    // blend mode omitted, and is rejected where components are needed.
    func testColorLayersParsingAndSerialization() throws {
        // One layer, no blend mode.
        let one = try XCTUnwrap(parseColor("color-layers(red)"))
        XCTAssertEqual(one.colorLayers?.blendMode, nil)
        XCTAssertEqual(one.colorLayers?.layers.count, 1)
        XCTAssertEqual(serialize(color: one), "color-layers(rgb(255, 0, 0))")
        // The default blend mode is kept in the payload but omitted on output.
        let normal = try XCTUnwrap(parseColor("color-layers(normal, red)"))
        XCTAssertEqual(normal.colorLayers?.blendMode, "normal")
        XCTAssertEqual(serialize(color: normal), "color-layers(rgb(255, 0, 0))")
        // A non-default blend mode serializes before the layers.
        let multi = try XCTUnwrap(
            parseColor("color-layers(multiply, red, blue, green)"))
        XCTAssertEqual(multi.colorLayers?.blendMode, "multiply")
        XCTAssertEqual(multi.colorLayers?.layers.count, 3)
        XCTAssertEqual(serialize(color: multi),
                       "color-layers(multiply, rgb(255, 0, 0), "
                       + "rgb(0, 0, 255), rgb(0, 128, 0))")
        // "color" is a blend-mode keyword, not a named color, so the first
        // item is the blend mode even when it looks like a color word.
        let colorMode = try XCTUnwrap(parseColor("color-layers(color, red)"))
        XCTAssertEqual(colorMode.colorLayers?.blendMode, "color")
        XCTAssertEqual(colorMode.colorLayers?.layers.count, 1)
        // A nested color-layers() is a layer like any other.
        let nested = try XCTUnwrap(
            parseColor("color-layers(color-layers(red, blue), green)"))
        XCTAssertEqual(nested.colorLayers?.layers.count, 2)
        XCTAssertNotNil(nested.colorLayers?.layers[0].colorLayers)
        XCTAssertEqual(serialize(color: nested),
                       "color-layers(color-layers(rgb(255, 0, 0), "
                       + "rgb(0, 0, 255)), rgb(0, 128, 0))")
        // Complex layers keep their computed forms, and commas inside a layer
        // function stay inside the layer.
        let complex = try XCTUnwrap(parseColor(
            "color-layers(rgba(0, 0, 0, 0.5), color(display-p3 1 0.5 0))"))
        XCTAssertEqual(complex.colorLayers?.layers.count, 2)
        XCTAssertEqual(serialize(color: complex),
                       "color-layers(rgba(0, 0, 0, 0.5), "
                       + "color(display-p3 1 0.5 0))")
        // Round-trip stability: serializing a parsed value and parsing the
        // result gives an equal color.
        for input in ["color-layers(red)", "color-layers(multiply, red, blue)",
                      "color-layers(color-layers(red, blue), green)"] {
            let first = try XCTUnwrap(parseColor(input))
            let second = try XCTUnwrap(parseColor(serialize(color: first)))
            XCTAssertEqual(first, second, input)
        }
        // Equality covers the payload: the same stack twice is equal, a
        // different blend mode or layer list is not.
        XCTAssertEqual(parseColor("color-layers(multiply, red, blue)"),
                       parseColor("color-layers(multiply, red, blue)"))
        XCTAssertNotEqual(parseColor("color-layers(multiply, red, blue)"),
                          parseColor("color-layers(screen, red, blue)"))
        XCTAssertNotEqual(parseColor("color-layers(multiply, red, blue)"),
                          parseColor("color-layers(multiply, red)"))
    }

    func testColorLayersInvalidShapes() {
        // The WPT color-invalid-color-layers-function shapes: no layers, a
        // lone blend mode, space-separated layers, empty items, unknown blend
        // modes, a repeated blend-mode keyword, and layers that are not
        // colors.
        let invalid = [
            "color-layers()", "color-layers(normal)", "color-layers(multiply)",
            "color-layers(red blue)", "color-layers(red, blue, )",
            "color-layers(, red, blue)", "color-layers(plus-lighter, red, blue)",
            "color-layers(foo-bar, red)", "color-layers(custom-ident, red)",
            "color-layers(calc(12px + 100%), red, blue)",
            "color-layers(50%, red, blue)", "color-layers(in srgb, red, blue)",
            "color-layers(display-p3, red, blue)",
            "color-layers(multiply, multiply, red, blue)",
            "color-layers(normal, normal, red, blue)",
            "color-layers(not-a-color)", "color-layers(rgb(1, 2))",
            "color-layers(red, blue, )",
        ]
        for input in invalid {
            XCTAssertNil(parseColor(input), input)
        }
    }

    func testColorLayersRejectedWhereComponentsAreNeeded() throws {
        // An unresolved layer stack has no components: color-mix endpoints and
        // relative-color sources reject it.
        XCTAssertNil(parseColor("color-mix(in srgb, color-layers(red, blue), red)"))
        XCTAssertNil(parseColor("color-mix(in srgb, red, color-layers(red))"))
        XCTAssertNil(parseColor("lch(from color-layers(red, blue) l c h)"))
        XCTAssertNil(parseColor(
            "color(from color-layers(red, blue) srgb l c h)"))
        // light-dark selects one of two colors without reading components, so
        // the payload passes through.
        let chosen = try XCTUnwrap(
            parseColor("light-dark(color-layers(red, blue), green)"))
        XCTAssertEqual(serialize(color: chosen),
                       "color-layers(rgb(255, 0, 0), rgb(0, 0, 255))")
    }
}