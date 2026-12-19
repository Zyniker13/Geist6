//
//  ColorConvert.swift
//  CSS Color 4 — the color-space conversion layer.
//
//  color-mix() and the relative-color syntax interpolate a color's components
//  inside one color space, so a color written in one space has to be expressed
//  in another before the components can be averaged and written back. This file
//  is that translation: pure math between the spaces, with no parsing or
//  serialization.
//
//  Every matrix and transfer function is the CSS Color 4 §19 reference
//  implementation. The conversions were checked against the WPT fixtures: for
//  example `color-mix(white, blue)` defaults to oklab, and converting white and
//  blue to oklab and averaging gives oklab(0.726 -0.016 -0.156), which is what
//  the fixture expects.
//
//  Component ranges (the native range of each space):
//    sRGB   gamma-encoded channels, [0, 1] (extended sRGB may exceed)
//    lab    L in [0, 100], a and b in roughly [-125, 125]
//    lch    L in [0, 100], C >= 0, hue in degrees [0, 360)
//    oklab  L in [0, 1], a and b in roughly [-0.4, 0.4]
//    oklch  L in [0, 1], C >= 0, hue in degrees [0, 360)
//    xyz    CIE XYZ, D65-adapted (xyz-d65) or D50-adapted (xyz-d50)
//

import Foundation

// MARK: - Small helpers

/// A signed cube root. `pow(x, 1/3)` returns NaN for a negative x, and the LMS
/// cone responses can be negative for out-of-gamut colors, so the OKLab path
/// needs a cube root that keeps the sign.
func ccCbrt(_ x: Double) -> Double {
    x >= 0 ? pow(x, 1.0 / 3.0) : -pow(-x, 1.0 / 3.0)
}

/// Multiply a 3x3 row-major matrix by a 3-component vector.
func ccMultiply(_ m: [[Double]], _ v: [Double]) -> [Double] {
    (0..<3).map { i in m[i][0] * v[0] + m[i][1] * v[1] + m[i][2] * v[2] }
}

// MARK: - sRGB transfer functions (extended sRGB, Color 4 §11.1)

/// The sRGB transfer function, gamma-encoded to linear-light. Extended sRGB
/// allows values below 0 and above 1, so negatives are reflected rather than
/// clamped.
func ccLinearizeSrgb(_ c: Double) -> Double {
    let sign: Double = c < 0 ? -1 : 1
    let a = abs(c)
    if a <= 0.04045 {
        return c / 12.92
    }
    return sign * pow((a + 0.055) / 1.055, 2.4)
}

/// The inverse sRGB transfer, linear-light to gamma-encoded.
func ccEncodeSrgb(_ c: Double) -> Double {
    let sign: Double = c < 0 ? -1 : 1
    let a = abs(c)
    if a > 0.0031308 {
        return sign * (1.055 * pow(a, 1.0 / 2.4) - 0.055)
    }
    return 12.92 * c
}

/// Gamma-encoded sRGB channels to linear-light sRGB. The srgb-linear space is
/// sRGB's primaries and white with the transfer function removed, so the
/// conversion is the sRGB transfer applied per channel (Color 4 §11.1).
func ccSrgbToLinear(_ srgb: [Double]) -> [Double] {
    srgb.map(ccLinearizeSrgb)
}

/// Linear-light sRGB (srgb-linear) channels to gamma-encoded sRGB channels.
func ccLinearToSrgb(_ lin: [Double]) -> [Double] {
    lin.map(ccEncodeSrgb)
}

// MARK: - Matrices (CSS Color 4 §19)
//
// The sRGB <-> XYZ pair is written as the spec's exact rationals; the rest are
// the spec's decimal constants. All are D65 unless the name says otherwise.

/// linear sRGB -> XYZ (D65).
private let ccLinSrgbToXyzD65: [[Double]] = [
    [506752 / 1228815, 87881 / 245763, 12673 / 70218],
    [87098 / 409605, 175762 / 245763, 12673 / 175545],
    [7918 / 409605, 87881 / 737289, 1001167 / 1053270],
]

/// XYZ (D65) -> linear sRGB.
private let ccXyzD65ToLinSrgb: [[Double]] = [
    [12831 / 3959, -329 / 214, -1974 / 3959],
    [-851781 / 878810, 1648619 / 878810, 36519 / 878810],
    [705 / 12673, -2585 / 12673, 705 / 667],
]

/// Bradford chromatic adaptation, D65 -> D50.
private let ccD65ToD50: [[Double]] = [
    [1.0479297925449969, 0.022946870601609652, -0.05019226628920524],
    [0.02962780877005599, 0.9904344267538799, -0.017073799063418826],
    [-0.009243040646204504, 0.015055191490298152, 0.7518742814281371],
]

/// Bradford chromatic adaptation, D50 -> D65.
private let ccD50ToD65: [[Double]] = [
    [0.955473421488075, -0.02309845494876471, 0.06325924320057072],
    [-0.0283697093338637, 1.0099953980813041, 0.021041441191917323],
    [0.012314014864481998, -0.020507649298898964, 1.330365926242124],
]

/// XYZ (D65) -> LMS cone responses.
private let ccXyzToLms: [[Double]] = [
    [0.8190224379967030, 0.3619062600528904, -0.1288737815209879],
    [0.0329836539323885, 0.9292868615863434, 0.0361446663506424],
    [0.0481771893596242, 0.2642395317527308, 0.6335478284694309],
]

/// LMS -> XYZ (D65), the inverse of ccXyzToLms.
private let ccLmsToXyz: [[Double]] = [
    [1.2268798758459243, -0.5578149944602171, 0.2813910456659647],
    [-0.0405757452148008, 1.1122868032803170, -0.0717110580655164],
    [-0.0763729366746601, -0.4214933324022432, 1.5869240198367816],
]

/// Cube-rooted LMS -> OKLab.
private let ccLmsToOklab: [[Double]] = [
    [0.2104542683093140, 0.7936177747023054, -0.0040720430116193],
    [1.9779985324311684, -2.4285922420485799, 0.4505937096174110],
    [0.0259040424655478, 0.7827717124575296, -0.8086757549230774],
]

/// OKLab -> cube-rooted LMS.
private let ccOklabToLms: [[Double]] = [
    [1.0, 0.3963377773761749, 0.2158037573099136],
    [1.0, -0.1055613458156586, -0.0638541728258133],
    [1.0, -0.0894841775298119, -1.2914855480194092],
]

/// The D50 white point as XYZ (Y = 1), used to scale Lab's intermediate values.
private let ccD50Xyz: [Double] = [0.9642957, 1.0, 0.8251046]

// MARK: - sRGB <-> OKLab (Color 4 §2.4, via LMS)

/// Gamma-encoded sRGB channels in [0, 1] to OKLab.
func ccSrgbToOklab(_ rgb: [Double]) -> [Double] {
    let lin = rgb.map(ccLinearizeSrgb)
    let xyz = ccMultiply(ccLinSrgbToXyzD65, lin)
    let lms = ccMultiply(ccXyzToLms, xyz)
    return ccMultiply(ccLmsToOklab, lms.map(ccCbrt))
}

/// OKLab to gamma-encoded sRGB channels. Out-of-gamut results are extended
/// sRGB (they may fall outside [0, 1]); clamping is the caller's decision.
func ccOklabToSrgb(_ oklab: [Double]) -> [Double] {
    let lms = ccMultiply(ccOklabToLms, oklab)
    let xyz = ccMultiply(ccLmsToXyz, lms.map { $0 * $0 * $0 })
    return ccMultiply(ccXyzD65ToLinSrgb, xyz).map(ccEncodeSrgb)
}

// MARK: - Direct lab-family conversions

/// CIE Lab (D50) to OKLab, direct: Lab -> XYZ (D50) -> Bradford -> XYZ (D65)
/// -> linear sRGB -> LMS -> OKLab. There is no sRGB round trip, so an
/// out-of-gamut color keeps its exact components: the linear channels may go
/// negative and the cube root keeps the sign (ccCbrt). color-mix() converts
/// between the lab-family spaces this way (the color-computed-none fixtures
/// pin the model down).
func ccLabToOklab(_ lab: [Double]) -> [Double] {
    let xyzD65 = ccMultiply(ccD50ToD65, ccLabToXyz(lab))
    let lms = ccMultiply(ccXyzToLms, xyzD65)
    return ccMultiply(ccLmsToOklab, lms.map(ccCbrt))
}

/// OKLab to CIE Lab (D50), direct: OKLab -> LMS -> XYZ (D65) -> Bradford ->
/// XYZ (D50) -> Lab. The inverse of ccLabToOklab, likewise with no sRGB round
/// trip and no clipping.
func ccOklabToLab(_ oklab: [Double]) -> [Double] {
    let lms = ccMultiply(ccOklabToLms, oklab)
    let xyzD65 = ccMultiply(ccLmsToXyz, lms.map { $0 * $0 * $0 })
    return ccXyzToLab(ccMultiply(ccD65ToD50, xyzD65))
}

// MARK: - sRGB <-> Lab (Color 4 §2.3, via D50-adapted XYZ)

/// Gamma-encoded sRGB channels in [0, 1] to CIE Lab (L in [0, 100]). The path
/// is sRGB -> XYZ (D65) -> Bradford -> XYZ (D50) -> Lab.
func ccSrgbToLab(_ rgb: [Double]) -> [Double] {
    let lin = rgb.map(ccLinearizeSrgb)
    let xyzD65 = ccMultiply(ccLinSrgbToXyzD65, lin)
    let xyzD50 = ccMultiply(ccD65ToD50, xyzD65)
    return ccXyzToLab(xyzD50)
}

/// CIE Lab (L in [0, 100]) to gamma-encoded sRGB channels.
func ccLabToSrgb(_ lab: [Double]) -> [Double] {
    let xyzD50 = ccLabToXyz(lab)
    let xyzD65 = ccMultiply(ccD50ToD65, xyzD50)
    return ccMultiply(ccXyzD65ToLinSrgb, xyzD65).map(ccEncodeSrgb)
}

// MARK: - XYZ (D50) <-> Lab

private let ccLabEpsilon: Double = 216.0 / 24389.0
private let ccLabKappa: Double = 24389.0 / 27.0

/// D50-adapted XYZ to Lab. The input is already divided by the D50 white point.
private func ccXyzToLab(_ xyz: [Double]) -> [Double] {
    let scaled = (0..<3).map { xyz[$0] / ccD50Xyz[$0] }
    func f(_ v: Double) -> Double {
        v > ccLabEpsilon ? ccCbrt(v) : (ccLabKappa * v + 16) / 116
    }
    let fx = scaled.map(f)
    return [116 * fx[1] - 16, 500 * (fx[0] - fx[1]), 200 * (fx[1] - fx[2])]
}

/// Lab to D50-adapted XYZ (scaled by the D50 white point, matching ccXyzToLab).
private func ccLabToXyz(_ lab: [Double]) -> [Double] {
    let fy = (lab[0] + 16) / 116
    let fx = lab[1] / 500 + fy
    let fz = fy - lab[2] / 200
    let fx3 = fx * fx * fx
    let fz3 = fz * fz * fz
    let xyz = [
        fx3 > ccLabEpsilon ? fx3 : (116 * fx - 16) / ccLabKappa,
        lab[0] > ccLabKappa * ccLabEpsilon ? pow(fy, 3) : lab[0] / ccLabKappa,
        fz3 > ccLabEpsilon ? fz3 : (116 * fz - 16) / ccLabKappa,
    ]
    return (0..<3).map { xyz[$0] * ccD50Xyz[$0] }
}

// MARK: - XYZ (D65) accessors (for the xyz and xyz-d65 spaces)

/// Gamma-encoded sRGB channels in [0, 1] to XYZ (D65).
func ccSrgbToXyzD65(_ rgb: [Double]) -> [Double] {
    ccMultiply(ccLinSrgbToXyzD65, rgb.map(ccLinearizeSrgb))
}

/// XYZ (D65) to gamma-encoded sRGB channels.
func ccXyzD65ToSrgb(_ xyz: [Double]) -> [Double] {
    ccMultiply(ccXyzD65ToLinSrgb, xyz).map(ccEncodeSrgb)
}

// MARK: - display-p3 <-> sRGB (Color 4 §11.2)
//
// display-p3 uses the sRGB transfer function and the D65 white point, so the
// conversion between them is a single matrix on the linear-light channels:
// gamma-decode the input, apply the matrix, gamma-encode the output. The
// display-p3 -> sRGB matrix is the inverse of the spec's sRGB -> display-p3
// matrix; both are written at full precision and the round trip is exact to
// 1e-16. The values reproduce the WPT display-p3 fixtures to 1e-9.

/// linear display-p3 -> linear sRGB.
private let ccLinP3ToLinSrgb: [[Double]] = [
    [1.2249401650073881, -0.2249401696690172, 0.0],
    [-0.04205696673504219, 1.0420569635036971, 0.0],
    [-0.01963755543599064, -0.0786361009949876, 1.098273601695684],
]

/// linear sRGB -> linear display-p3 (the inverse of ccLinP3ToLinSrgb).
private let ccLinSrgbToLinP3: [[Double]] = [
    [0.8224619778636232, 0.1775380265440762, 0.0],
    [0.03319420843131737, 0.9668057948475048, 0.0],
    [0.01708263385551505, 0.07239748896965208, 0.9105199273259832],
]

/// Gamma-encoded display-p3 channels to gamma-encoded sRGB channels.
func ccP3ToSrgb(_ p3: [Double]) -> [Double] {
    ccMultiply(ccLinP3ToLinSrgb, p3.map(ccLinearizeSrgb)).map(ccEncodeSrgb)
}

/// Gamma-encoded sRGB channels to gamma-encoded display-p3 channels.
func ccSrgbToP3(_ srgb: [Double]) -> [Double] {
    ccMultiply(ccLinSrgbToLinP3, srgb.map(ccLinearizeSrgb)).map(ccEncodeSrgb)
}

/// Linear display-p3 (display-p3-linear) channels to gamma-encoded sRGB
/// channels: the display-p3-linear space is display-p3 with the transfer
/// function removed, so the conversion is the linear P3 -> linear sRGB matrix
/// followed by the sRGB transfer (Color 4 §11.1).
func ccP3LinearToSrgb(_ p3: [Double]) -> [Double] {
    ccMultiply(ccLinP3ToLinSrgb, p3).map(ccEncodeSrgb)
}

/// Gamma-encoded sRGB channels to linear display-p3 (display-p3-linear)
/// channels: the inverse of ccP3LinearToSrgb — the sRGB transfer is removed
/// per channel, then the linear sRGB -> linear P3 matrix applies (Color 4
/// §11.1).
func ccSrgbToP3Linear(_ srgb: [Double]) -> [Double] {
    ccMultiply(ccLinSrgbToLinP3, srgb.map(ccLinearizeSrgb))
}

// MARK: - rec2020 <-> sRGB (CSS Color 4)
//
// rec2020 uses the BT.1886 gamma 2.4 transfer: no linear segment, and unclamped,
// so negative rec2020 values map to negative linear-light values and back. Both
// directions go through XYZ (D65): gamma-encoded sRGB <-> linear sRGB <->
// XYZ (D65) <-> linear rec2020 <-> gamma-encoded rec2020.

/// rec2020 gamma-encoded to linear-light (BT.1886 gamma 2.4, sign-preserving).
func ccLin2020(_ c: Double) -> Double {
    let sign: Double = c < 0 ? -1 : 1
    return sign * pow(abs(c), 2.4)
}

/// Linear-light to rec2020 gamma-encoded (the inverse of `ccLin2020`).
func ccGam2020(_ c: Double) -> Double {
    let sign: Double = c < 0 ? -1 : 1
    return sign * pow(abs(c), 1.0 / 2.4)
}

/// linear rec2020 -> XYZ (D65), the spec's exact rationals.
private let ccLin2020ToXyzD65: [[Double]] = [
    [63426534 / 99577255, 20160776 / 139408157, 47086771 / 278816314],
    [26158966 / 99577255, 472592308 / 697040785, 8267143 / 139408157],
    [0, 19567812 / 697040785, 295819943 / 278816314],
]

/// XYZ (D65) -> linear rec2020, the spec's exact rationals.
private let ccXyzD65ToLin2020: [[Double]] = [
    [30757411 / 17917100, -6372589 / 17917100, -4539589 / 17917100],
    [-19765991 / 29648200, 47925759 / 29648200, 467509 / 29648200],
    [792561 / 44930125, -1921689 / 44930125, 42328811 / 44930125],
]

/// Gamma-encoded sRGB channels to gamma-encoded rec2020 channels.
func ccSrgbToRec2020(_ srgb: [Double]) -> [Double] {
    let xyz = ccMultiply(ccLinSrgbToXyzD65, srgb.map(ccLinearizeSrgb))
    return ccMultiply(ccXyzD65ToLin2020, xyz).map(ccGam2020)
}

/// Gamma-encoded rec2020 channels to gamma-encoded sRGB channels. Out-of-gamut
/// rec2020 values map to sRGB channels below 0 or above 1.
func ccRec2020ToSrgb(_ rec: [Double]) -> [Double] {
    let xyz = ccMultiply(ccLin2020ToXyzD65, rec.map(ccLin2020))
    return ccMultiply(ccXyzD65ToLinSrgb, xyz).map(ccEncodeSrgb)
}

// MARK: - a98-rgb <-> sRGB (CSS Color 4)
//
// a98-rgb (Adobe RGB 1998) uses a pure power transfer function — exponent
// 563/256, sign-preserving and unclamped, so out-of-gamut values stay signed —
// and the D65 white point. Both directions go through XYZ (D65): gamma-encoded
// sRGB <-> linear sRGB <-> XYZ (D65) <-> linear a98 <-> gamma-encoded a98. The
// linear a98 <-> XYZ (D65) pair is derived from the a98 primaries and the D65
// white point (the same D65 the sRGB matrices use); it reproduces the WPT a98
// relative-color fixtures to well under the comparison fuzz.

/// a98-rgb gamma-encoded to linear-light (pure power 563/256, sign-preserving).
func ccLinA98(_ c: Double) -> Double {
    let sign: Double = c < 0 ? -1 : 1
    return sign * pow(abs(c), 563.0 / 256.0)
}

/// Linear-light to a98-rgb gamma-encoded (the inverse of `ccLinA98`).
func ccGamA98(_ c: Double) -> Double {
    let sign: Double = c < 0 ? -1 : 1
    return sign * pow(abs(c), 256.0 / 563.0)
}

/// linear a98 -> XYZ (D65).
private let ccLinA98ToXyzD65: [[Double]] = [
    [0.5766690429101305, 0.1855582379065463, 0.18822864623499466],
    [0.29734497525053605, 0.6273635662554661, 0.07529145849399786],
    [0.02703136138641234, 0.07068885253582723, 0.9913375368376386],
]

/// XYZ (D65) -> linear a98 (the inverse of ccLinA98ToXyzD65).
private let ccXyzD65ToLinA98: [[Double]] = [
    [2.0415879038107465, -0.5650069742788597, -0.34473135077832967],
    [-0.9692436362808798, 1.8759675015077206, 0.041555057407175605],
    [0.013444280632031154, -0.11836239223101841, 1.0151749943912058],
]

/// Gamma-encoded sRGB channels to gamma-encoded a98-rgb channels.
func ccSrgbToA98(_ srgb: [Double]) -> [Double] {
    let xyz = ccMultiply(ccLinSrgbToXyzD65, srgb.map(ccLinearizeSrgb))
    return ccMultiply(ccXyzD65ToLinA98, xyz).map(ccGamA98)
}

/// Gamma-encoded a98-rgb channels to gamma-encoded sRGB channels. Out-of-gamut
/// a98 values map to sRGB channels below 0 or above 1.
func ccA98ToSrgb(_ a98: [Double]) -> [Double] {
    let xyz = ccMultiply(ccLinA98ToXyzD65, a98.map(ccLinA98))
    return ccMultiply(ccXyzD65ToLinSrgb, xyz).map(ccEncodeSrgb)
}

// MARK: - prophoto-rgb <-> sRGB (CSS Color 4)
//
// prophoto-rgb (Kodak ProPhoto RGB) uses a pure power 1.8 transfer,
// sign-preserving and unclamped like a98's, so out-of-gamut values stay
// signed. Unlike a98/rec2020 its white point is D50, so the conversion
// adapts the white point with Bradford (the same ccD65ToD50/ccD50ToD65
// matrices the xyz-d50 and Lab paths use): gamma-encoded sRGB <-> linear
// sRGB <-> XYZ (D65) <-> XYZ (D50) <-> linear prophoto <-> gamma-encoded
// prophoto. The linear prophoto <-> XYZ (D50) pair is the published
// ProPhoto matrix (the one Chromium and WebKit use); it reproduces the WPT
// prophoto relative-color fixtures to ~5e-5, well under the comparison fuzz.

/// prophoto-rgb gamma-encoded to linear-light (pure power 1.8, sign-preserving).
func ccLinProPhoto(_ c: Double) -> Double {
    let sign: Double = c < 0 ? -1 : 1
    return sign * pow(abs(c), 1.8)
}

/// Linear-light to prophoto-rgb gamma-encoded (the inverse of `ccLinProPhoto`).
func ccGamProPhoto(_ c: Double) -> Double {
    let sign: Double = c < 0 ? -1 : 1
    return sign * pow(abs(c), 1.0 / 1.8)
}

/// linear prophoto -> XYZ (D50), the published ProPhoto matrix.
private let ccLinProPhotoToXyzD50: [[Double]] = [
    [0.7976749, 0.1351917, 0.0313534],
    [0.2880402, 0.7118741, 0.0000857],
    [0.0, 0.0, 0.82521],
]

/// XYZ (D50) -> linear prophoto, the numeric inverse of ccLinProPhotoToXyzD50.
private let ccXyzD50ToLinProPhoto: [[Double]] = [
    [1.3459433669363314, -0.2556075180707466, -0.05111183237794368],
    [-0.5445988224617447, 1.5081673018116568, 0.020535105951705396],
    [0.0, 0.0, 1.2118127506937628],
]

/// Gamma-encoded sRGB channels to gamma-encoded prophoto-rgb channels.
func ccSrgbToProPhoto(_ srgb: [Double]) -> [Double] {
    let xyz = ccSrgbToXyzD50(srgb)
    return ccMultiply(ccXyzD50ToLinProPhoto, xyz).map(ccGamProPhoto)
}

/// Gamma-encoded prophoto-rgb channels to gamma-encoded sRGB channels.
/// Out-of-gamut prophoto values map to sRGB channels below 0 or above 1.
func ccProPhotoToSrgb(_ pro: [Double]) -> [Double] {
    let xyz = ccMultiply(ccLinProPhotoToXyzD50, pro.map(ccLinProPhoto))
    return ccXyzD50ToSrgb(xyz)
}

// MARK: - xyz-d50 <-> sRGB (Color 4 §11.2)
//
// xyz-d50 is adapted to the D50 white point while the sRGB path is D65, so the
// conversion adapts the white point with Bradford (the same ccD50ToD65 /
// ccD65ToD50 matrices the Lab path uses) and then goes through XYZ (D65) and
// the sRGB transfer function.

/// xyz-d50 to gamma-encoded sRGB channels.
func ccXyzD50ToSrgb(_ xyz: [Double]) -> [Double] {
    let xyzD65 = ccMultiply(ccD50ToD65, xyz)
    return ccMultiply(ccXyzD65ToLinSrgb, xyzD65).map(ccEncodeSrgb)
}

/// Gamma-encoded sRGB channels to xyz-d50.
func ccSrgbToXyzD50(_ srgb: [Double]) -> [Double] {
    let xyzD65 = ccMultiply(ccLinSrgbToXyzD65, srgb.map(ccLinearizeSrgb))
    return ccMultiply(ccD65ToD50, xyzD65)
}

// MARK: - Polar forms (Lab <-> Lch, OKLab <-> OKLch)

/// Lab (L in [0, 100]) to Lch (L in [0, 100], C >= 0, hue in degrees). A color
/// with no chroma gets hue 0; the gray-hue rule is the caller's decision.
func ccLabToLch(_ lab: [Double]) -> [Double] {
    let c = sqrt(lab[1] * lab[1] + lab[2] * lab[2])
    var h = atan2(lab[2], lab[1]) * 180 / .pi
    if h < 0 { h += 360 }
    return [lab[0], c, h]
}

/// Lch to Lab.
func ccLchToLab(_ lch: [Double]) -> [Double] {
    let rad = lch[2] * .pi / 180
    return [lch[0], lch[1] * cos(rad), lch[1] * sin(rad)]
}

/// OKLab (L in [0, 1]) to OKLch (L in [0, 1], C >= 0, hue in degrees).
func ccOklabToOklch(_ oklab: [Double]) -> [Double] {
    let c = sqrt(oklab[1] * oklab[1] + oklab[2] * oklab[2])
    var h = atan2(oklab[2], oklab[1]) * 180 / .pi
    if h < 0 { h += 360 }
    return [oklab[0], c, h]
}

/// OKLch to OKLab.
func ccOklchToOklab(_ oklch: [Double]) -> [Double] {
    let rad = oklch[2] * .pi / 180
    return [oklch[0], oklch[1] * cos(rad), oklch[1] * sin(rad)]
}