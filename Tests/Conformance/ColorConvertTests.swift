// Unit tests for the CSS Color 4 conversion layer (ColorConvert.swift).
//
// The anchors are the WPT fixtures and the spec's own worked examples: the
// no-space color-mix defaults to oklab, and `color-mix(white, blue)` is
// expected to be oklab(0.726 -0.016 -0.156), which is exactly white and blue
// converted to oklab and averaged. The Lab values match the spec's statement
// that sRGB blue is lab(29.567% 68.298 -112.0294).

import XCTest
@testable import CSS

final class ColorConvertTests: XCTestCase {

    // MARK: - Round trips

    func testSrgbOklabRoundTrip() {
        let colors: [[Double]] = [
            [1, 1, 1], [0, 0, 0], [1, 0, 0], [0, 0, 1],
            [0.5, 0.5, 0.5], [0.2, 0.4, 0.6], [0.9, 0.1, 0.3],
        ]
        for c in colors {
            let back = ccOklabToSrgb(ccSrgbToOklab(c))
            for i in 0..<3 {
                XCTAssertEqual(back[i], c[i], accuracy: 1e-9,
                    "oklab round trip failed for \(c)")
            }
        }
    }

    func testSrgbLabRoundTrip() {
        let colors: [[Double]] = [
            [1, 1, 1], [0, 0, 0], [1, 0, 0], [0, 0, 1],
            [0.5, 0.5, 0.5], [0.2, 0.4, 0.6],
        ]
        for c in colors {
            let back = ccLabToSrgb(ccSrgbToLab(c))
            for i in 0..<3 {
                XCTAssertEqual(back[i], c[i], accuracy: 1e-9,
                    "lab round trip failed for \(c)")
            }
        }
    }

    func testExtendedSrgbNegativeRoundTrip() {
        // Extended sRGB allows negatives; the transfer functions reflect them.
        let c = [-0.2, 0.5, 1.3]
        let lin = c.map(ccLinearizeSrgb)
        let back = lin.map(ccEncodeSrgb)
        for i in 0..<3 {
            XCTAssertEqual(back[i], c[i], accuracy: 1e-9)
        }
        // A negative linearizes to a negative, not a clamp to zero.
        XCTAssertLessThan(ccLinearizeSrgb(-0.5), 0)
    }

    // MARK: - Known values

    func testWhiteIsOklabOneZeroZero() {
        let ok = ccSrgbToOklab([1, 1, 1])
        XCTAssertEqual(ok[0], 1.0, accuracy: 1e-9)
        XCTAssertEqual(ok[1], 0.0, accuracy: 1e-9)
        XCTAssertEqual(ok[2], 0.0, accuracy: 1e-9)
    }

    func testWhiteIsLabHundredZeroZero() {
        let lab = ccSrgbToLab([1, 1, 1])
        XCTAssertEqual(lab[0], 100.0, accuracy: 1e-9)
        // a and b are ~0 but not exactly: the spec's Bradford matrix is a
        // finite-precision approximation, so D65 white does not land exactly
        // on the D50 white point. The spec's own reference has the same ~1e-6
        // residual, so assert neutrality rather than exact zero.
        XCTAssertEqual(lab[1], 0.0, accuracy: 1e-3)
        XCTAssertEqual(lab[2], 0.0, accuracy: 1e-3)
    }

    // The spec's prose says sRGB blue is lab(29.567% 68.298 -112.0294), but
    // that value is illustrative. The spec's executable reference (which this
    // code transcribes) and the WPT fixtures both give a ≈ 68.28-68.29; the
    // fixture `color-mix(in lab, white, blue)` = lab(64.78 34.14 -56.01)
    // implies blue a ≈ 68.28. 0.02 covers the whole spread.
    func testBlueIsKnownLab() {
        let lab = ccSrgbToLab([0, 0, 1])
        XCTAssertEqual(lab[0], 29.57, accuracy: 0.02)
        XCTAssertEqual(lab[1], 68.29, accuracy: 0.02)
        XCTAssertEqual(lab[2], -112.03, accuracy: 0.02)
    }

    func testWhiteIsXyzD65() {
        // The D65 white point in XYZ is (0.9505, 1, 1.089).
        let xyz = ccSrgbToXyzD65([1, 1, 1])
        XCTAssertEqual(xyz[0], 0.9505, accuracy: 0.001)
        XCTAssertEqual(xyz[1], 1.0, accuracy: 0.001)
        XCTAssertEqual(xyz[2], 1.089, accuracy: 0.001)
    }

    // MARK: - Fixture ground truth

    // color-mix(white, blue) has no space, so it defaults to oklab; the WPT
    // expects oklab(0.726 -0.016 -0.156). Converting white and blue to oklab
    // and averaging must land there (the fixture compares within 0.01).
    func testFixtureMixWhiteBlueIsOklab() {
        let white = ccSrgbToOklab([1, 1, 1])
        let blue = ccSrgbToOklab([0, 0, 1])
        let mix = (0..<3).map { (white[$0] + blue[$0]) / 2 }
        XCTAssertEqual(mix[0], 0.726, accuracy: 0.01)
        XCTAssertEqual(mix[1], -0.016, accuracy: 0.01)
        XCTAssertEqual(mix[2], -0.156, accuracy: 0.01)
    }

    // MARK: - Polar forms

    func testLabLchRoundTrip() {
        let labs: [[Double]] = [
            [50, 40, 50], [50, -30, 20], [80, 0, 0], [20, 10, -60],
        ]
        for lab in labs {
            let lch = ccLabToLch(lab)
            let back = ccLchToLab(lch)
            for i in 0..<3 {
                XCTAssertEqual(back[i], lab[i], accuracy: 1e-9)
            }
        }
    }

    func testLabLchHueAngles() {
        // +a is hue 0, +b is hue 90, -a is 180, -b is 270.
        XCTAssertEqual(ccLabToLch([50, 50, 0])[2], 0, accuracy: 1e-9)
        XCTAssertEqual(ccLabToLch([50, 0, 50])[2], 90, accuracy: 1e-9)
        XCTAssertEqual(ccLabToLch([50, -50, 0])[2], 180, accuracy: 1e-9)
        XCTAssertEqual(ccLabToLch([50, 0, -50])[2], 270, accuracy: 1e-9)
        // Chroma is the distance from the a/b axis.
        XCTAssertEqual(ccLabToLch([50, 30, 40])[1], 50, accuracy: 1e-9)
    }

    func testOklabOklchRoundTrip() {
        let oklabs: [[Double]] = [
            [0.5, 0.1, 0.1], [0.7, -0.05, 0.12], [0.3, 0, 0], [0.9, 0.08, -0.1],
        ]
        for ok in oklabs {
            let lch = ccOklabToOklch(ok)
            let back = ccOklchToOklab(lch)
            for i in 0..<3 {
                XCTAssertEqual(back[i], ok[i], accuracy: 1e-9)
            }
        }
    }

    // MARK: - display-p3 and xyz-d50 (fixture ground truth)
    //
    // The anchors are the WPT color-computed-none fixtures, which pin the
    // display-p3 -> sRGB and xyz-d50 -> sRGB conversions. A `none` source
    // channel is substituted as 0 for the numeric conversion, so these check
    // the non-none output channels of cases whose source has a none.

    func testP3SrgbRoundTrip() {
        let srgbs: [[Double]] = [
            [1, 1, 1], [0, 0, 0], [1, 0, 0], [0, 0, 1],
            [0.5, 0.5, 0.5], [0.2, 0.4, 0.6],
        ]
        for c in srgbs {
            let back = ccP3ToSrgb(ccSrgbToP3(c))
            for i in 0..<3 {
                XCTAssertEqual(back[i], c[i], accuracy: 1e-9,
                    "display-p3 round trip failed for \(c)")
            }
        }
    }

    // color(display-p3 none 0.5 1) computes to color(srgb none 0.50960895
    // 1.03498498). The red channel is none (substituted 0 for the conversion);
    // the fixture's red output is none, so green and blue are checked.
    func testP3ToSrgbFixtureValues() {
        let srgb = ccP3ToSrgb([0, 0.5, 1])
        XCTAssertEqual(srgb[1], 0.50960895, accuracy: 1e-7)
        XCTAssertEqual(srgb[2], 1.03498498, accuracy: 1e-7)
    }

    func testXyzD50SrgbRoundTrip() {
        let srgbs: [[Double]] = [
            [1, 1, 1], [0, 0, 0], [1, 0, 0], [0, 0, 1],
            [0.5, 0.5, 0.5], [0.2, 0.4, 0.6],
        ]
        for c in srgbs {
            let back = ccXyzD50ToSrgb(ccSrgbToXyzD50(c))
            for i in 0..<3 {
                XCTAssertEqual(back[i], c[i], accuracy: 1e-9,
                    "xyz-d50 round trip failed for \(c)")
            }
        }
    }

    // color(xyz-d50 0.25 0.5 none) computes to color(srgb -0.17244425
    // 0.8615337 none). The blue channel is none (substituted 0); the fixture's
    // blue output is none, so red and green are checked.
    func testXyzD50ToSrgbFixtureValues() {
        let srgb = ccXyzD50ToSrgb([0.25, 0.5, 0])
        XCTAssertEqual(srgb[0], -0.17244425, accuracy: 1e-7)
        XCTAssertEqual(srgb[1], 0.8615337, accuracy: 1e-7)
    }

    // color(xyz none 0.5 1) computes to color(srgb none 0.99095134
    // 0.97994511). The x channel is none (substituted 0); the fixture's red
    // output is none, so green and blue are checked.
    func testXyzD65ToSrgbFixtureValues() {
        let srgb = ccXyzD65ToSrgb([0, 0.5, 1])
        XCTAssertEqual(srgb[1], 0.99095134, accuracy: 1e-7)
        XCTAssertEqual(srgb[2], 0.97994511, accuracy: 1e-7)
    }

    // color-computed-relative-color.html pins the rec2020 <-> sRGB conversions:
    // color(from color(srgb 0.25 0.5 0.75) rec2020 r g b) computes to
    // color(rec2020 0.420493 0.518024 0.741381), and the reverse computes to
    // color(srgb -0.328686 0.491201 0.76185). rec2020's transfer is an unclamped
    // gamma 2.4, so the sRGB direction can leave the [0, 1] cube.
    func testRec2020FixtureValues() {
        let rec = ccSrgbToRec2020([0.25, 0.5, 0.75])
        XCTAssertEqual(rec[0], 0.420493, accuracy: 1e-5)
        XCTAssertEqual(rec[1], 0.518024, accuracy: 1e-5)
        XCTAssertEqual(rec[2], 0.741381, accuracy: 1e-5)
        let srgb = ccRec2020ToSrgb([0.25, 0.5, 0.75])
        XCTAssertEqual(srgb[0], -0.328686, accuracy: 1e-5)
        XCTAssertEqual(srgb[1], 0.491201, accuracy: 1e-5)
        XCTAssertEqual(srgb[2], 0.76185, accuracy: 1e-5)
    }

    func testRec2020SrgbRoundTrip() {
        let srgbs: [[Double]] = [
            [1, 1, 1], [0, 0, 0], [1, 0, 0], [0, 0, 1],
            [0.5, 0.5, 0.5], [0.2, 0.4, 0.6],
        ]
        for c in srgbs {
            let back = ccRec2020ToSrgb(ccSrgbToRec2020(c))
            for i in 0..<3 {
                XCTAssertEqual(back[i], c[i], accuracy: 1e-9, "rec2020 round trip")
            }
        }
    }

    // rec2020's transfer is unclamped, so an out-of-gamut rec2020 channel maps to
    // an sRGB channel outside [0, 1] and must still round-trip.
    func testRec2020ExtendedNegativeRoundTrip() {
        let rec: [Double] = [-0.3, 0.5, 1.2]
        let back = ccSrgbToRec2020(ccRec2020ToSrgb(rec))
        for i in 0..<3 {
            XCTAssertEqual(back[i], rec[i], accuracy: 1e-9, "rec2020 extended round trip")
        }
    }

    // color-computed-relative-color.html pins the a98-rgb <-> sRGB conversions:
    // color(from color(srgb 0.25 0.5 0.75) a98-rgb r g b) computes to
    // color(a98-rgb 0.346741 0.496104 0.736143), and the reverse computes to
    // color(srgb -0.153577 0.503993 0.764016). a98-rgb's transfer is an
    // unclamped power 563/256, so the sRGB direction can leave the [0, 1] cube.
    // The 1e-4 accuracy covers the primaries-derived matrices' ~6e-5 residual.
    func testA98FixtureValues() {
        let a98 = ccSrgbToA98([0.25, 0.5, 0.75])
        XCTAssertEqual(a98[0], 0.346741, accuracy: 1e-4)
        XCTAssertEqual(a98[1], 0.496104, accuracy: 1e-4)
        XCTAssertEqual(a98[2], 0.736143, accuracy: 1e-4)
        let srgb = ccA98ToSrgb([0.25, 0.5, 0.75])
        XCTAssertEqual(srgb[0], -0.153577, accuracy: 1e-4)
        XCTAssertEqual(srgb[1], 0.503993, accuracy: 1e-4)
        XCTAssertEqual(srgb[2], 0.764016, accuracy: 1e-4)
    }

    func testA98SrgbRoundTrip() {
        let srgbs: [[Double]] = [
            [1, 1, 1], [0, 0, 0], [1, 0, 0], [0, 0, 1],
            [0.5, 0.5, 0.5], [0.2, 0.4, 0.6],
        ]
        for c in srgbs {
            let back = ccA98ToSrgb(ccSrgbToA98(c))
            for i in 0..<3 {
                XCTAssertEqual(back[i], c[i], accuracy: 1e-9, "a98 round trip")
            }
        }
    }

    // a98-rgb's transfer is unclamped, so an out-of-gamut a98 channel maps to
    // an sRGB channel outside [0, 1] and must still round-trip.
    func testA98ExtendedNegativeRoundTrip() {
        let a98: [Double] = [-0.3, 0.5, 1.2]
        let back = ccSrgbToA98(ccA98ToSrgb(a98))
        for i in 0..<3 {
            XCTAssertEqual(back[i], a98[i], accuracy: 1e-9, "a98 extended round trip")
        }
    }

    // color-computed-relative-color.html pins the prophoto-rgb <-> sRGB
    // conversions: color(from color(srgb 0.25 0.5 0.75) prophoto-rgb r g b)
    // computes to color(prophoto-rgb 0.374929 0.416494 0.663803), and the
    // reverse computes to color(srgb -0.510562 0.61232 0.825249).
    // prophoto-rgb's transfer is an unclamped power 1.8, so the sRGB direction
    // can leave the [0, 1] cube. The 1e-4 accuracy covers the published
    // matrix's ~5e-5 residual against the fixtures.
    func testProPhotoFixtureValues() {
        let pro = ccSrgbToProPhoto([0.25, 0.5, 0.75])
        XCTAssertEqual(pro[0], 0.374929, accuracy: 1e-4)
        XCTAssertEqual(pro[1], 0.416494, accuracy: 1e-4)
        XCTAssertEqual(pro[2], 0.663803, accuracy: 1e-4)
        let srgb = ccProPhotoToSrgb([0.25, 0.5, 0.75])
        XCTAssertEqual(srgb[0], -0.510562, accuracy: 1e-4)
        XCTAssertEqual(srgb[1], 0.61232, accuracy: 1e-4)
        XCTAssertEqual(srgb[2], 0.825249, accuracy: 1e-4)
    }

    func testProPhotoSrgbRoundTrip() {
        let srgbs: [[Double]] = [
            [1, 1, 1], [0, 0, 0], [1, 0, 0], [0, 0, 1],
            [0.5, 0.5, 0.5], [0.2, 0.4, 0.6],
        ]
        for c in srgbs {
            let back = ccProPhotoToSrgb(ccSrgbToProPhoto(c))
            for i in 0..<3 {
                XCTAssertEqual(back[i], c[i], accuracy: 1e-9, "prophoto round trip")
            }
        }
    }

    // prophoto-rgb's white is D50, and the conversion adapts it to D65 on the
    // way to sRGB, so prophoto white maps to sRGB white. The 1e-3 accuracy
    // covers the published matrix's ~1e-4 rounding; a missing Bradford
    // adaptation would be off by far more.
    func testProPhotoWhiteMapsToSrgbWhite() {
        let srgb = ccProPhotoToSrgb([1, 1, 1])
        for i in 0..<3 {
            XCTAssertEqual(srgb[i], 1.0, accuracy: 1e-3, "prophoto white")
        }
    }

    // prophoto-rgb's transfer is unclamped, so an out-of-gamut prophoto channel
    // maps to an sRGB channel outside [0, 1] and must still round-trip.
    func testProPhotoExtendedNegativeRoundTrip() {
        let pro: [Double] = [-0.3, 0.5, 1.2]
        let back = ccSrgbToProPhoto(ccProPhotoToSrgb(pro))
        for i in 0..<3 {
            XCTAssertEqual(back[i], pro[i], accuracy: 1e-9, "prophoto extended round trip")
        }
    }

    // color-computed-relative-color.html pins the srgb-linear conversion:
    // color(from color(srgb 0.25 0.5 0.75) srgb-linear r g b) computes to
    // color(srgb-linear 0.0508761 0.214041 0.522522). srgb-linear is sRGB's
    // primaries and white with the transfer function removed, so the conversion
    // is the sRGB transfer applied per channel (an exact computation).
    func testSrgbLinearFixtureValues() {
        let lin = ccSrgbToLinear([0.25, 0.5, 0.75])
        XCTAssertEqual(lin[0], 0.0508761, accuracy: 1e-6)
        XCTAssertEqual(lin[1], 0.214041, accuracy: 1e-6)
        XCTAssertEqual(lin[2], 0.522522, accuracy: 1e-6)
    }

    func testSrgbLinearRoundTrip() {
        let srgbs: [[Double]] = [
            [1, 1, 1], [0, 0, 0], [0.5, 0.5, 0.5], [0.2, 0.4, 0.6],
        ]
        for c in srgbs {
            let back = ccLinearToSrgb(ccSrgbToLinear(c))
            for i in 0..<3 {
                XCTAssertEqual(back[i], c[i], accuracy: 1e-9, "srgb-linear round trip")
            }
        }
    }
}