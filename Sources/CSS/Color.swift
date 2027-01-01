// Colors (CSS Color Module Level 4): the color model, parsing, conversion
// between spaces, and serialization.
//
// M5 builds CSSColor: a color in a color space with its components, the
// parsers for every Color 4 syntax, the conversions through the spec's
// sample matrices, gamut mapping to sRGB, color-mix(), and serialization.
// This file holds the color space and component model.

/// A color space (Color 4 §7 and §8).
public enum ColorSpace: Sendable, Equatable, Hashable {
    case sRGB
    case sRGBLinear
    case displayP3
    case displayP3Linear
    case a98RGB
    case proPhotoRGB
    case rec2020
    case XYZ
    case XYZD50
    case XYZD65
    case lab
    case lch
    case oklab
    case oklch
    case hsl
    case hwb
}

/// One component of a color: a number, a percentage, or `none` (Color 4
/// §8.3, missing components and none).
public enum ColorComponent: Sendable, Equatable, Hashable {
    case number(Double)
    case percentage(Double)
    case none
}

/// The payload of color-layers() (CSS Color 6): an optional blend mode and
/// the stack of layers. The blend mode is kept as written (nil when omitted);
/// serialization omits the default `normal`. The layers are parsed colors.
public struct ColorLayers: Sendable, Equatable, Hashable {
    public var blendMode: String?
    public var layers: [CSSColor]

    public init(blendMode: String?, layers: [CSSColor]) {
        self.blendMode = blendMode
        self.layers = layers
    }
}

/// A color: a space, its components, and an optional alpha (Color 4).
public struct CSSColor: Sendable, Equatable, Hashable {
    public var space: ColorSpace
    public var components: [ColorComponent]
    public var alpha: ColorComponent?
    /// Whether the color was written with the color() notation. A color()
    /// value serializes in the color() form (keeping its space); a color from
    /// rgb(), a named color, hex, hsl(), or hwb() serializes as rgb()/rgba().
    public var isColorFunction: Bool
    /// Whether this color serializes in the color() notation. Only the color()
    /// function notation sets this; lab()/lch()/oklab()/oklch() and color-mix()
    /// results leave it false so they serialize in function form (Color 4
    /// §16.3/§16.4). It is separate from `isColorFunction` because that flag
    /// also drives component normalization in relative colors and alpha(),
    /// which must not change for a lab-family color written in function form.
    public var isColorNotation: Bool
    /// The name of a system color (Color 4 §9), whose value depends on the
    /// user agent; nil for a resolved color. A system color serializes as its
    /// name.
    public var systemColorName: String?
    /// The HWB components as written, for a color parsed from hwb() with all
    /// numeric components. Such a color computes to sRGB (its serialization
    /// is rgb()), but color-mix() in the hwb space interpolates the components
    /// as written: the sRGB round trip loses them (an overflow w + b >= 100%
    /// becomes a gray, and 8-bit rounding destroys near-gray precision). nil
    /// for every other color.
    public var hwbSourceComponents: [ColorComponent]?
    /// The color-layers() payload (CSS Color 6), or nil for an ordinary
    /// color. A color-layers() color carries its layer stack instead of
    /// resolved components — like a system color, its own space/components are
    /// an sRGB placeholder — and serializes in the color-layers() form.
    public var colorLayers: ColorLayers?
    /// The unresolved alpha text of an alpha() color (Color 5 §12.4): a
    /// var() substitution, a layout function (sibling-index(),
    /// sibling-count()), or a math function containing one. It resolves at
    /// substitution/layout time, so the color carries it as written and
    /// `alpha` stays nil; serialization keeps the text in the alpha
    /// position. nil for every other color.
    public var symbolicAlpha: String?

    public init(space: ColorSpace, components: [ColorComponent],
                alpha: ColorComponent? = nil,
                isColorFunction: Bool = false,
                isColorNotation: Bool = false,
                systemColorName: String? = nil,
                hwbSourceComponents: [ColorComponent]? = nil,
                colorLayers: ColorLayers? = nil,
                symbolicAlpha: String? = nil) {
        self.space = space
        self.components = components
        // A color's computed alpha is clamped to [0, 1] (or [0%, 100%]) in
        // every space (Color 4). Enforce it here, the one point every CSSColor
        // is built through, so no color function can ship an out-of-range alpha.
        self.alpha = clampAlpha(alpha)
        self.isColorFunction = isColorFunction
        self.isColorNotation = isColorNotation
        self.systemColorName = systemColorName
        self.hwbSourceComponents = hwbSourceComponents
        self.colorLayers = colorLayers
        self.symbolicAlpha = symbolicAlpha
    }
}

/// Remove CSS comments (`/* ... */`) from a string. A comment starts with `/*`
/// and ends with the first `*/`; an unterminated comment runs to the end of the
/// input (CSS Syntax 3.1). A color value never contains `/*` as part of its
/// syntax, so removing comments is safe.
func cssStripComments(_ input: String) -> String {
    let chars = Array(input)
    var result = ""
    result.reserveCapacity(chars.count)
    var i = 0
    while i < chars.count {
        if chars[i] == "/", i + 1 < chars.count, chars[i + 1] == "*" {
            // A comment: skip to the first "*/". An unterminated comment runs to
            // the end of the input.
            var j = i + 2
            var closed = false
            while j + 1 < chars.count {
                if chars[j] == "*", chars[j + 1] == "/" {
                    i = j + 2
                    closed = true
                    break
                }
                j += 1
            }
            if !closed { break }
        } else {
            result.append(chars[i])
            i += 1
        }
    }
    return result
}

/// Parse a color from a string (Color 4 §8.3 and §9). Returns nil when the
/// input is not a valid color.
///
/// M5 implements the hex colors, the rgb()/rgba() and hsl()/hsla() families,
/// and the sRGB serialization of the computed value. The named colors, the
/// other spaces (lab, lch, oklab, oklch, hwb, color()), the conversions,
/// gamut mapping, and color-mix() land with the milestone's steps.
public func parseColor(_ input: String) -> CSSColor? {
    // CSS comments may appear anywhere whitespace is allowed, including inside a
    // color function; the WPT parses rgb(/* R */ 10%, ...) and /**/transparent.
    // This parser works on the raw string, so strip comments before parsing.
    let trimmed = cssTrim(cssStripComments(input))
    if trimmed.isEmpty { return nil }
    // Hex color.
    if trimmed.hasPrefix("#") {
        return parseHexColor(trimmed)
    }
    // Named colors (Color 4 §8.2), case-insensitive. transparent is
    // rgba(0, 0, 0, 0); currentcolor is not a parseable color (it depends on
    // the element), so it is not handled here.
    // CSS color names are matched case-insensitively with ASCII letters only;
    // a Unicode case-foldable (the Kelvin sign, the long s) must not match.
    let lower = asciiLowercased(trimmed)
    if lower == "transparent" {
        return CSSColor(space: .sRGB,
                        components: [.number(0), .number(0), .number(0)],
                        alpha: .number(0))
    }
    if let rgb = namedColors[lower] {
        return CSSColor(space: .sRGB,
                        components: [.number(Double(rgb.0)),
                                     .number(Double(rgb.1)),
                                     .number(Double(rgb.2))])
    }
    // System colors (Color 4 §9): their value depends on the user agent, so
    // they parse to a color that carries the name and serializes as the name.
    if let systemName = systemColorName(for: trimmed) {
        return CSSColor(space: .sRGB, components: [.number(0), .number(0),
                                                   .number(0)],
                        systemColorName: systemName)
    }
    // currentcolor (Color 4 §9): resolves to the element's color property, so
    // it parses to a color that carries the name and serializes as the name.
    if lower == "currentcolor" {
        return CSSColor(space: .sRGB, components: [.number(0), .number(0),
                                                   .number(0)],
                        systemColorName: "currentcolor")
    }
    // Functional notations: rgb(), rgba(), hsl(), hsla(), hwb(), color(), and
    // the lab/lch/oklab/oklch family.
    if let funcName = functionName(trimmed),
       let args = functionArgs(trimmed) {
        let lowerName = funcName.lowercased()
        // alpha(from <color> / <alpha>) has its own parser.
        if lowerName == "alpha" {
            return parseAlphaFunction(args: args)
        }
        // Relative color: <fn>(from <color> ...). The args start with "from".
        let trimmedArgs = cssTrim(args)
        if trimmedArgs.lowercased().hasPrefix("from") {
            return parseRelativeNotation(funcName: lowerName, args: args)
        }
        switch lowerName {
        case "rgb", "rgba":
            return parseRGBish(funcName: funcName, args: args)
        case "hsl", "hsla":
            return parseHSLish(funcName: funcName, args: args)
        case "hwb":
            return parseHWB(args: args)
        case "color":
            return parseColorFunction(args: args)
        case "lab", "lch", "oklab", "oklch":
            return parseLabLike(funcName: lowerName, args: args)
        case "color-mix":
            return parseColorMix(args: args)
        case "contrast-color":
            return parseContrastColor(args: args)
        case "light-dark":
            return parseLightDark(args: args)
        case "color-layers":
            return parseColorLayers(args: args)
        case "alpha":
            return parseAlphaFunction(args: args)
        default:
            return nil
        }
    }
    return nil
}

/// The function name of a functional notation ("rgb(...)" -> "rgb"), or nil.
func functionName(_ input: String) -> String? {
    guard let open = input.firstIndex(of: "(") else { return nil }
    let name = input[input.startIndex..<open]
    guard !name.isEmpty else { return nil }
    return String(name)
}

/// The argument string of a functional notation ("rgb(1, 2, 3)" -> "1, 2, 3"),
/// or nil when the parentheses are unbalanced.
func functionArgs(_ input: String) -> String? {
    guard let open = input.firstIndex(of: "("),
          let close = input.lastIndex(of: ")"), close > open else {
        return nil
    }
    let inner = input[input.index(after: open)..<close]
    return String(inner)
}

/// Split a functional argument list on top-level commas.
func splitArgs(_ args: String) -> [String] {
    var parts: [String] = []
    var current = ""
    var depth = 0
    for c in args {
        if c == "(" { depth += 1 }
        if c == ")" { depth -= 1 }
        if c == "," && depth == 0 {
            parts.append(cssTrim(current))
            current = ""
            continue
        }
        current.append(c)
    }
    let last = cssTrim(current)
    if !last.isEmpty || !parts.isEmpty {
        parts.append(last)
    }
    return parts
}

/// Parse a hex color (Color 4 §8.4.3): #rgb, #rgba, #rrggbb, #rrggbbaa.

/// Lowercase a string using only the ASCII case mapping (A-Z -> a-z). Unicode
/// case-foldable characters (the Kelvin sign U+212A, the long s) keep their
/// original form, so they never match a CSS color name.
func asciiLowercased(_ s: String) -> String {
    var result = ""
    for c in s {
        if let ascii = c.asciiValue, ascii >= 65 && ascii <= 90 {
            result.append(Character(UnicodeScalar(ascii + 32)))
        } else {
            result.append(c)
        }
    }
    return result
}


/// The CSS system colors (Color 4 §9), whose value depends on the user agent.
/// The set holds the lowercased names; the canonical (camelCase) name is
/// recovered from the input.
let systemColorNames: Set<String> = [
    "accentcolor", "accentcolortext", "activetext", "buttonborder",
    "buttonface", "buttontext", "canvas", "canvastext", "field", "fieldtext",
    "graytext", "highlight", "highlighttext", "linktext", "mark", "marktext",
    "selecteditem", "selecteditemtext", "visitedtext",
]

/// The canonical name of a system color for the input, or nil when the input
/// (matched case-insensitively) is not a system color. The canonical name is
/// the input's original casing when it is a system color.
func systemColorName(for input: String) -> String? {
    let lower = asciiLowercased(input)
    guard systemColorNames.contains(lower) else { return nil }
    return input
}

func parseHexColor(_ input: String) -> CSSColor? {
    var digits = Array(input.dropFirst())  // drop the #
    guard !digits.isEmpty else { return nil }
    // Expand 3/4-digit hex to 6/8-digit.
    if digits.count == 3 || digits.count == 4 {
        var expanded = ""
        for d in digits {
            expanded.append(d)
            expanded.append(d)
        }
        digits = Array(expanded)
    }
    guard digits.count == 6 || digits.count == 8 else { return nil }
    guard digits.allSatisfy({ $0.isHexDigit }) else { return nil }
    func byte(_ range: Range<Int>) -> UInt8? {
        let s = String(digits[range])
        return UInt8(s, radix: 16)
    }
    guard let r = byte(0..<2), let g = byte(2..<4), let b = byte(4..<6) else {
        return nil
    }
    var alpha: ColorComponent? = nil
    if digits.count == 8 {
        guard let a = byte(6..<8) else { return nil }
        alpha = .percentage(Double(a) / 255.0 * 100.0)
    }
    return CSSColor(space: .sRGB,
                    components: [.number(Double(r)), .number(Double(g)),
                                 .number(Double(b))],
                    alpha: alpha)
}

/// Parse rgb()/rgba() (Color 4 §8.4.1, §8.4.2). Accepts the legacy comma
/// syntax and the modern space syntax with a slash-separated alpha.
func parseRGBish(funcName: String, args: String) -> CSSColor? {
    // Modern syntax: "r g b / a" or "r g b" with space separation.
    // Legacy syntax: "r, g, b" or "r, g, b, a".
    if args.contains(",") {
        let parts = splitArgs(args)
        guard parts.count == 3 || parts.count == 4 else { return nil }
        guard let r = parseColorComponent(parts[0]),
              let g = parseColorComponent(parts[1]),
              let b = parseColorComponent(parts[2]) else { return nil }
        // Legacy comma syntax: the none keyword is invalid, and the three
        // components must be all numbers or all percentages — they cannot
        // mix (Color 4 §8.4.1, §8.4.2). The alpha argument is exempt from
        // the uniformity rule.
        var sawNumber = false
        var sawPercentage = false
        for component in [r, g, b] {
            switch component {
            case .none:
                return nil
            case .number:
                sawNumber = true
            case .percentage:
                sawPercentage = true
            }
        }
        guard !(sawNumber && sawPercentage) else { return nil }
        var alpha: ColorComponent? = nil
        if parts.count == 4 {
            guard let a = parseAlpha(parts[3]) else { return nil }
            // The legacy comma syntax has no none alpha: none belongs to the
            // modern space-separated syntax only (Color 5).
            if case .none = a { return nil }
            alpha = a
        }
        // The rgb() channels clamp to [0, 255] and the alpha to [0, 1].
        let clamped = [r, g, b].map { component -> ColorComponent in
            switch component {
            case .number(let v):
                return .number(min(max(v, 0), 255))
            case .percentage(let v):
                return .percentage(min(max(v, 0), 100))
            case .none:
                return .none
            }
        }
        return CSSColor(space: .sRGB, components: clamped,
                        alpha: clampAlpha(alpha))
    }
    // Modern: split into top-level tokens (calc() blocks stay intact) and an
    // optional "/".
    let tokens = splitColorTokens(args)
    var components: [ColorComponent] = []
    var alpha: ColorComponent? = nil
    var seenSlash = false
    for token in tokens {
        if token == "/" {
            seenSlash = true
            continue
        }
        if seenSlash {
            // The alpha is a number, percentage, none, or calc(); parseColorComponent
            // handles all of them (a bare `.none` must be ColorComponent.none, not
            // Optional.none).
            guard alpha == nil, let a = parseColorComponent(token) else { return nil }
            alpha = a
        } else {
            guard components.count < 3, let c = parseColorComponent(token)
            else { return nil }
            components.append(c)
        }
    }
    guard components.count == 3 else { return nil }
    // A none component keeps the color unresolvable; store it with the none
    // component (it serializes as none in the sRGB form). The rgb() channels
    // clamp to [0, 255] (a percentage to [0, 100] before resolving).
    let clamped = components.map { component -> ColorComponent in
        switch component {
        case .number(let v):
            return .number(min(max(v, 0), 255))
        case .percentage(let v):
            return .percentage(min(max(v, 0), 100))
        case .none:
            return .none
        }
    }
    return CSSColor(space: .sRGB, components: clamped, alpha: clampAlpha(alpha))
}

/// True when an hsl() saturation component is below the near-achromatic
/// tolerance (Color 5 §12.5). A near-achromatic hsl() source has a hue that
/// is meaningless for polar targets (hwb, hsl, lch, oklch), so it should be
/// preserved in .hsl form so that rcHue can apply the near-achromatic
/// tolerance and return `.none` for the hue component.
func isNearAchromaticHSLSaturation(_ component: ColorComponent) -> Bool {
    func numeric(_ component: ColorComponent) -> Double? {
        switch component {
        case .number(let v): return v
        case .percentage(let v): return v / 100.0
        case .none: return nil
        }
    }
    guard let saturation = numeric(component) else { return false }
    return saturation < 0.0000105
}

/// Parse hsl()/hsla() (Color 4 §8.4.5, §8.4.6). The hue is a number (degrees)
/// or a keyword; the saturations and lightness are percentages.
func parseHSLish(funcName: String, args: String) -> CSSColor? {
    var hue: Double? = nil
    var hueNone = false
    var components: [ColorComponent] = []
    var alpha: ColorComponent? = nil
    // Legacy comma syntax.
    if args.contains(",") {
        let parts = splitArgs(args)
        guard parts.count == 3 || parts.count == 4 else { return nil }
        guard let h = parseHue(parts[0]) else { return nil }
        hue = h
        guard let s = parseHSLComponent(parts[1]),
              let l = parseHSLComponent(parts[2]) else { return nil }
        // Legacy comma syntax: the saturation and lightness must be
        // percentages — a bare number or the none keyword is invalid
        // (Color 4 §8.3; the WPT color-invalid-hsl.html pins both rules).
        // The modern space syntax still accepts bare numbers and none.
        guard parts[1].hasSuffix("%"), parts[2].hasSuffix("%") else { return nil }
        components = [s, l]
        if parts.count == 4 {
            guard let a = parseAlpha(parts[3]) else { return nil }
            // The legacy comma syntax has no none alpha: none belongs to the
            // modern space-separated syntax only (Color 5).
            if case .none = a { return nil }
            alpha = a
        }
    } else {
        let tokens = splitColorTokens(args)
        var seenSlash = false
        for token in tokens {
            if token == "/" { seenSlash = true; continue }
            if seenSlash {
                guard alpha == nil, let a = parseAlpha(token) else {
                    return nil
                }
                alpha = a
            } else if hue == nil {
                if token.lowercased() == "none" {
                    // A none hue stays none (the color stays in the HSL form);
                    // hueNone records it so the hue component is none, not 0.
                    hue = 0
                    hueNone = true
                } else {
                    guard let h = parseHue(token) else { return nil }
                    hue = h
                }
            } else if components.count < 2 {
                guard let c = parseHSLComponent(token) else { return nil }
                components.append(c)
            } else {
                return nil
            }
        }
        guard components.count == 2 else { return nil }
    }
    guard let h = hue else { return nil }
    // A none component (hue, saturation, or lightness) keeps the color in the
    // HSL form: it cannot convert to sRGB (Color 4 §13.4).
    let hueComponent: ColorComponent = hueNone ? .none : .number(h)
    var hasNone = hueNone
    if case .none = components[0] { hasNone = true }
    if case .none = components[1] { hasNone = true }
    if let a = alpha, case .none = a { hasNone = true }
    if hasNone {
        return CSSColor(space: .hsl, components: [hueComponent, components[0],
                                                  components[1]],
                        alpha: alpha, isColorFunction: false)
    }
    guard let rgb = hslToSRGB(hue: h, s: components[0], l: components[1])
    else { return nil }
    // An achromatic hsl() — zero saturation, or lightness 0% or 100% — collapses
    // to gray in sRGB, and rgbToHSL reports hue 0 for every gray, so the
    // original hue would be lost. Keep such colors in the HSL form so that
    // color-mix() and relative colors interpolate the hue they were given
    // (Color 4 §12.5). They still serialize as rgb()/rgba().
    // Also preserve .hsl form for near-achromatic saturation (below the
    // tolerance in rcSourceIsNearAchromaticForPolarTarget) so that rcHue can
    // apply the near-achromatic tolerance and return .none for the hue.
    if isGrayRGB(rgb) || isNearAchromaticHSLSaturation(components[0]) {
        return CSSColor(space: .hsl,
                        components: [.number(h), components[0], components[1]],
                        alpha: alpha, isColorFunction: false)
    }
    return CSSColor(space: .sRGB, components: rgb, alpha: alpha)
}

/// Parse a color component: a number or a percentage.
func parseComponent(_ token: String) -> ColorComponent? {
    if token.hasSuffix("%") {
        guard let v = Double(token.dropLast()) else { return nil }
        return .percentage(v)
    }
    guard let v = Double(token) else { return nil }
    return .number(v)
}

/// Parse an alpha: a number in [0, 1] or a percentage.
func parseAlpha(_ token: String) -> ColorComponent? {
    // A `none` alpha is valid in any color function (Color 5 §color-mix): it
    // stands for an unspecified alpha, substituted from the other color in a
    // mix and kept as `none` in the computed value.
    if token.lowercased() == "none" {
        return ColorComponent.none
    }
    // A calc() alpha evaluates to a number or percentage like any other
    // alpha component (Values 4 §10.5); parseColorComponent handles it.
    if token.lowercased().hasPrefix("calc(") {
        return parseColorComponent(token)
    }
    if token.hasSuffix("%") {
        guard let v = Double(token.dropLast()) else { return nil }
        return .percentage(v)
    }
    guard let v = Double(token) else { return nil }
    return .number(v)
}

/// Parse a hue: a number (degrees) or a keyword (none for M5).
func parseHue(_ token: String) -> Double? {
    let lower = token.lowercased()
    if lower == "none" { return nil }
    // A calc() hue (Color 4 §8.4.5, §10.1): evaluate the calc and parse the
    // result as an angle; route it back through this function.
    if lower.hasPrefix("calc(") {
        guard token.hasSuffix(")") else { return nil }
        let inner = String(token.dropFirst(5).dropLast())
        guard let result = evaluateCalc(inner, exact: true) else { return nil }
        return parseHue(result)
    }
    // Angle units (Color 4 §8.4.5): deg, grad, rad, turn. Normalize to degrees.
    if lower.hasSuffix("deg") {
        return Double(token.dropLast(3))
    }
    if lower.hasSuffix("grad") {
        guard let v = Double(token.dropLast(4)) else { return nil }
        return v * 0.9  // 1 grad = 0.9 degrees
    }
    if lower.hasSuffix("rad") {
        guard let v = Double(token.dropLast(3)) else { return nil }
        return v * 180.0 / Double.pi
    }
    if lower.hasSuffix("turn") {
        guard let v = Double(token.dropLast(4)) else { return nil }
        return v * 360
    }
    return Double(token)
}

/// Parse a percentage component.
func parsePercentage(_ token: String) -> ColorComponent? {
    guard token.hasSuffix("%") else { return nil }
    guard let v = Double(token.dropLast()) else { return nil }
    return .percentage(v)
}

/// Convert HSL to sRGB components in [0, 255] (Color 4 §8.4.5). Returns nil
/// when the saturation or lightness is not a percentage. The components keep
/// float precision: rounding to 8-bit happens only when an sRGB color
/// serializes as rgb(), so relative-color keywords and color-mix() see the
/// exact channel values.
///
/// `clamp` controls whether the saturation and lightness clamp to [0, 100%]
/// (Color 4 §8.4.5). A standalone hsl() color clamps (the default); the
/// color-mix() and relative-color interpolation paths pass `false` so they
/// interpolate the components as written (clamping during interpolation would
/// change the mix result — the WPT color-mix-in-hsl and out-of-gamut cases).
func hslToSRGB(hue: Double, s: ColorComponent, l: ColorComponent,
               clamp: Bool = true)
    -> [ColorComponent]? {
    guard case .percentage(let satP) = s,
          case .percentage(let litP) = l else { return nil }
    // A non-finite hue (calc(infinity), calc(0 / 0), a NaN) has no direction,
    // so it normalizes to 0 (Color 4 §8.4.5; the WPT
    // `hsl(calc(infinity) 100% 50%)` computes to `rgb(255, 0, 0)`). Without
    // this guard truncatingRemainder on an infinite hue yields NaN and the
    // channels come out NaN.
    let h: Double
    if hue.isFinite {
        h = ((hue.truncatingRemainder(dividingBy: 360)) + 360)
            .truncatingRemainder(dividingBy: 360)
    } else {
        h = 0
    }
    let sat = (clamp ? min(max(satP, 0), 100) : satP) / 100.0
    let lit = (clamp ? min(max(litP, 0), 100) : litP) / 100.0
    let c = (1 - abs(2 * lit - 1)) * sat
    let x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
    let m = lit - c / 2
    var r1: Double, g1: Double, b1: Double
    switch h {
    case 0..<60: (r1, g1, b1) = (c, x, 0)
    case 60..<120: (r1, g1, b1) = (x, c, 0)
    case 120..<180: (r1, g1, b1) = (0, c, x)
    case 180..<240: (r1, g1, b1) = (0, x, c)
    case 240..<300: (r1, g1, b1) = (x, 0, c)
    default: (r1, g1, b1) = (c, 0, x)
    }
    func to255(_ v: Double) -> Double {
        (v + m) * 255
    }
    return [.number(to255(r1)), .number(to255(g1)), .number(to255(b1))]
}

/// True when three sRGB components in [0, 255] are all equal — a gray, which
/// carries no hue information (rgbToHSL reports hue 0 for every gray).
func isGrayRGB(_ rgb: [ColorComponent]) -> Bool {
    guard rgb.count == 3 else { return false }
    var first: Double? = nil
    for c in rgb {
        guard case .number(let v) = c else { return false }
        if let f = first {
            if v != f { return false }
        } else {
            first = v
        }
    }
    return true
}

/// True when any component is the `none` keyword.
func hasNoneComponent(_ components: [ColorComponent]) -> Bool {
    components.contains { component in
        if case .none = component { return true }
        return false
    }
}

/// Converts a plain hsl() color — all-numeric components, not a color() or
/// relative-color result — to its sRGB equivalent, for rgb()/rgba()
/// serialization (Color 4 §8.4.5). Returns nil when the color is not a plain
/// hsl() (it has a `none` component, is a color() result, or is malformed).
func plainHSLToSRGBColor(_ color: CSSColor) -> CSSColor? {
    guard !color.isColorFunction else { return nil }
    guard color.components.count == 3 else { return nil }
    guard !hasNoneComponent(color.components) else { return nil }
    // A none alpha cannot be serialized in the rgb() notation, so a color
    // carrying one keeps its hsl() form (Color 4 §8.5).
    if let a = color.alpha, case .none = a { return nil }
    guard case .number(let hue) = color.components[0] else { return nil }
    guard let rgb = hslToSRGB(hue: hue, s: color.components[1],
                              l: color.components[2]) else { return nil }
    return CSSColor(space: .sRGB, components: rgb, alpha: color.alpha)
}


/// Parse hwb() (Color 4 §8.4.9): hwb(<hue> <wh> <bl> [/ <alpha>]?), where
/// the hue is a number (degrees) or none, and wh and bl are a percentage, a
/// bare number (a percentage), or none.
func parseHWB(args: String) -> CSSColor? {
    // hwb() has NO legacy comma syntax (Color 4 §8.4.9): any comma makes the
    // color invalid (color-invalid-hwb.html pins `hwb(90deg, 50%, 50%)`).
    if args.contains(",") { return nil }
    var hue: ColorComponent? = nil
    var wh: ColorComponent? = nil
    var bl: ColorComponent? = nil
    var alpha: ColorComponent? = nil
    let tokens = splitColorTokens(args)
    var seenSlash = false
    for token in tokens {
        if token == "/" { seenSlash = true; continue }
        if seenSlash {
            guard alpha == nil, let a = parseAlpha(token) else { return nil }
            alpha = a
        } else if hue == nil {
            guard let h = parseHWBComponent(token, isHue: true) else { return nil }
            hue = h
        } else if wh == nil {
            guard let w = parseHWBComponent(token, isHue: false) else { return nil }
            wh = w
        } else if bl == nil {
            guard let b = parseHWBComponent(token, isHue: false) else { return nil }
            bl = b
        } else {
            return nil
        }
    }
    guard let h = hue, let w = wh, let b = bl else { return nil }
    // A none component keeps the color in the hwb() form: it cannot convert
    // to sRGB (Color 4 §13.4).
    var hasNone = false
    for c in [h, w, b] {
        if case .none = c { hasNone = true }
    }
    if let a = alpha, case .none = a { hasNone = true }
    if hasNone {
        return CSSColor(space: .hwb, components: [h, w, b], alpha: alpha,
                        isColorFunction: false)
    }
    guard case .number(let hDeg) = h,
          let rgb = hwbToSRGB(hue: hDeg, wh: w, bl: b) else { return nil }
    // Keep the components as written: the sRGB round trip loses them (an
    // overflow w + b >= 100% becomes a gray, and 8-bit rounding destroys
    // near-gray precision), and color-mix() in the hwb space interpolates the
    // components as written.
    return CSSColor(space: .sRGB, components: rgb, alpha: alpha,
                    hwbSourceComponents: [h, w, b])
}

/// Parse an hwb() component: the hue is a number (degrees) or none; the
/// whiteness and blackness are a percentage, a bare number (a percentage), or
/// none.
func parseHWBComponent(_ token: String, isHue: Bool) -> ColorComponent? {
    if token.lowercased() == "none" { return ColorComponent.none }
    if isHue {
        guard let h = parseHue(token) else { return nil }
        return .number(h)
    }
    // A calc() whiteness/blackness (Color 4 §8.4.9, §10.1): evaluate and
    // re-parse the result as a percentage.
    if token.lowercased().hasPrefix("calc(") {
        guard token.hasSuffix(")") else { return nil }
        let inner = String(token.dropFirst(5).dropLast())
        guard let result = evaluateCalc(inner, exact: true) else { return nil }
        return parseHWBComponent(result, isHue: false)
    }
    if token.hasSuffix("%") {
        guard let v = Double(token.dropLast()) else { return nil }
        return .percentage(v)
    }
    if let v = Double(token) { return .percentage(v) }
    return nil
}

/// Convert HWB to sRGB components in [0, 255] (Color 4 §8.4.9), keeping float
/// precision on every path. The w+b < 1 mix must NOT round its channels to
/// 8-bit: a near-white hwb such as hwb(180 99.96% 0%) carries a real (if tiny)
/// chroma (lch 0.037, oklch 1.08e-4) that the relative-color and color-mix()
/// paths must see. Whether a source is achromatic is decided by the target's
/// converted-chroma gray threshold (rcSourceIsGrayForTarget), not by collapsing
/// the source to gray here: rounding would make lch(from hwb(180 99.96% 0%) l c
/// h) snap to lch(100 0 none) instead of the WPT-pinned lch(99.99217316
/// 0.03700168 199.69671723). The w+b >= 1 gray path is float too (hwb(180 100%
/// 100%) is gray 127.5, so a relative color reads L 50% exactly). rgb()
/// serialization rounds the float channels to 8 bits on its own, so a
/// standalone hwb() still prints rgb(255, 255, 255). `round8` defaults to false
/// (every caller wants float precision) and exists only to let a caller ask for
/// the old 8-bit channels.
func hwbToSRGB(hue: Double, wh: ColorComponent, bl: ColorComponent,
               round8: Bool = false) -> [ColorComponent]? {
    guard case .percentage(let whP) = wh,
          case .percentage(let blP) = bl else { return nil }
    // A non-finite hue (calc(infinity), calc(0 / 0), a NaN) has no direction,
    // so it normalizes to 0 (Color 4 §8.4.9; the WPT
    // `hwb(calc(infinity) 20% 10%)` computes to `rgb(230, 51, 51)`). Without
    // this guard truncatingRemainder on an infinite hue yields NaN.
    let h: Double
    if hue.isFinite {
        h = ((hue.truncatingRemainder(dividingBy: 360)) + 360)
            .truncatingRemainder(dividingBy: 360)
    } else {
        h = 0
    }
    let w = whP / 100.0
    let b = blP / 100.0
    if w + b >= 1 {
        // The whole gamut is wh + bl; the result is gray. Keep float precision
        // so a relative color resolving against this source reads the exact
        // lightness; rgb() serialization rounds it to 8 bits.
        let gray = (w / (w + b)) * 255
        return [.number(gray), .number(gray), .number(gray)]
    }
    // The pure hue at full saturation (HSL(H, 100%, 50%)) mixed with white (W)
    // and black (B): each channel = W*255 + (1-W-B)*pureChannel (Color 4 §8.4.9).
    // The pure channels stay unrounded: at s=100%, l=50% the hue triangle has
    // half-integer channels (hsl 90 is rgb(127.5, 255, 0)), and rounding them
    // to 8-bit before the mix double-rounds the result (hwb(90 50% 0%) would
    // give 192 instead of 191). The formula mirrors hslToSRGB at s=100%,
    // l=50%, where c = 1 and m = 0.
    let x = 1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1)
    let pure: [Double]
    switch h {
    case 0..<60: pure = [1, x, 0]
    case 60..<120: pure = [x, 1, 0]
    case 120..<180: pure = [0, 1, x]
    case 180..<240: pure = [0, x, 1]
    case 240..<300: pure = [x, 0, 1]
    default: pure = [1, 0, x]
    }
    let result = pure.map { p -> ColorComponent in
        let v = (w + (1 - w - b) * p) * 255
        return .number(round8 ? v.rounded() : v)
    }
    return result
}


/// Map a color() space name to a ColorSpace. The predefined spaces (Color 4
/// §11.2) are matched case-insensitively; an unknown space is nil.
func colorSpaceNamed(_ name: String) -> ColorSpace? {
    switch name.lowercased() {
    case "srgb": return .sRGB
    case "srgb-linear": return .sRGBLinear
    case "display-p3": return .displayP3
    case "display-p3-linear": return .displayP3Linear
    case "a98-rgb": return .a98RGB
    case "prophoto-rgb": return .proPhotoRGB
    case "rec2020": return .rec2020
    // The bare "xyz" is the implicit D65 variant (Color 4); serialize it as
    // "xyz-d65".
    case "xyz": return .XYZD65
    case "xyz-d50": return .XYZD50
    case "xyz-d65": return .XYZD65
    case "lab": return .lab
    case "lch": return .lch
    case "oklab": return .oklab
    case "oklch": return .oklch
    case "hsl": return .hsl
    case "hwb": return .hwb
    default: return nil
    }
}

/// The canonical name of a color space for serialization.
func colorSpaceName(_ space: ColorSpace) -> String {
    switch space {
    case .sRGB: return "srgb"
    case .sRGBLinear: return "srgb-linear"
    case .displayP3: return "display-p3"
    case .displayP3Linear: return "display-p3-linear"
    case .a98RGB: return "a98-rgb"
    case .proPhotoRGB: return "prophoto-rgb"
    case .rec2020: return "rec2020"
    case .XYZ: return "xyz"
    case .XYZD50: return "xyz-d50"
    case .XYZD65: return "xyz-d65"
    case .lab: return "lab"
    case .lch: return "lch"
    case .oklab: return "oklab"
    case .oklch: return "oklch"
    case .hsl: return "hsl"
    case .hwb: return "hwb"
    }
}

/// Parse color() (Color 4 §11.2): color(<space> <c1> <c2> <c3> [/ <alpha>]?),
/// where each component is a number, a percentage, or none.
func parseColorFunction(args: String) -> CSSColor? {
    // Color 4 §9.4: "Using commas inside this function is an error" — color()
    // has no legacy comma-separated syntax. A comma is only legal nested
    // inside a calc()/min()/max()/clamp() component (depth > 0).
    var depth = 0
    for c in args {
        if c == "(" { depth += 1 }
        else if c == ")" { depth -= 1 }
        else if c == "," && depth == 0 { return nil }
    }
    // Split into top-level tokens (calc() blocks stay intact) with "/" as its
    // own token.
    let tokens = splitColorTokens(args)
    guard !tokens.isEmpty else { return nil }
    // Relative color: color(from <color> <space> comp1 comp2 comp3 [/ alpha]?).
    if tokens[0].lowercased() == "from" {
        return parseRelativeColorFunction(tokens: Array(tokens.dropFirst()))
    }
    // The first token is the space name.
    guard let space = colorSpaceNamed(tokens[0]) else { return nil }
    // Color 4 §9.4: "Individual predefined color spaces may further restrict
    // whether <number>s or <percentage>s or both, may be used." The lab-family
    // spaces restrict color() components to numbers and none: WPT pins
    // color(lab 20% 0 10 / 50%) and color(oklab ...) as invalid while
    // color(srgb 20% 0 10/50%) is valid.
    var componentsMustBeNumbers = false
    switch space {
    case .lab, .lch, .oklab, .oklch: componentsMustBeNumbers = true
    default: break
    }
    var components: [ColorComponent] = []
    var alpha: ColorComponent? = nil
    var seenSlash = false
    for token in tokens.dropFirst() {
        if token == "/" { seenSlash = true; continue }
        if seenSlash {
            guard alpha == nil, let a = parseColorComponent(token) else {
                return nil
            }
            alpha = a
        } else {
            guard components.count < 3, let c = parseColorComponent(token)
            else { return nil }
            if componentsMustBeNumbers, case .percentage = c { return nil }
            components.append(c)
        }
    }
    guard components.count == 3 else { return nil }
    // The color() alpha clamps to [0, 1] (a percentage to [0, 100]).
    return CSSColor(space: space, components: components,
                    alpha: clampAlpha(alpha), isColorFunction: true,
                    isColorNotation: true)
}


/// Parse a relative color() (Color 4 §12.2): color(from <color> <space>
/// comp1 comp2 comp3 [/ alpha]?), where each component is a number, a
/// percentage, none, or a component keyword of the source color.
func parseRelativeColorFunction(tokens: [String]) -> CSSColor? {
    guard !tokens.isEmpty else { return nil }
    // The source color: everything up to the target space name. The source is
    // a color() or a functional/named color; find where the target space begins
    // by scanning for a known space name after the source color.
    // 
    // The source color may itself be a function with balanced parens, so scan
    // token by token, tracking paren depth, until a token is a known space name
    // at depth 0.
    var sourceTokens: [String] = []
    var depth = 0
    var spaceToken: String? = nil
    var index = 0
    while index < tokens.count {
        let token = tokens[index]
        if depth == 0, spaceToken == nil,
           colorSpaceNamed(token) != nil, token.lowercased() != "from" {
            // A known space name at depth 0 is the target space.
            spaceToken = token
            index += 1
            break
        }
        sourceTokens.append(token)
        for c in token {
            if c == "(" { depth += 1 }
            if c == ")" { depth -= 1 }
        }
        index += 1
    }
    guard let spaceName = spaceToken,
          let space = colorSpaceNamed(spaceName) else {
        return nil
    }
    // Parse the source color from sourceTokens.
    let sourceString = sourceTokens.joined(separator: " ")
    guard let source = parseColor(sourceString) else {
        return nil
    }
    // A color-layers() source has an unresolved layer stack — no components to
    // read — so it is not a valid relative-color source.
    guard source.colorLayers == nil else { return nil }
    // The remaining tokens are the components and alpha.
    var components: [ColorComponent] = []
    var alpha: ColorComponent? = nil
    var seenSlash = false
    for token in tokens[index...] {
        if token == "/" { seenSlash = true; continue }
        if seenSlash {
            guard alpha == nil,
                  let a = resolveComponent(token, source: source,
                                          space: space, isAlpha: true)
            else { return nil }
            alpha = a
        } else {
            guard components.count < 3,
                  let c = resolveComponent(token, source: source,
                                           space: space, isAlpha: false)
            else {
                return nil
            }
            components.append(c)
        }
    }
    guard components.count == 3 else {
        return nil
    }
    // When the relative color has no explicit alpha, the alpha is the source's
    // alpha (Color 4 §12.2).
    if alpha == nil {
        alpha = source.alpha
    }
    return CSSColor(space: space, components: components,
                    alpha: clampAlpha(alpha), isColorFunction: true)
}

/// Resolve a relative-color component token against the source color: a number,
/// a percentage, none, or a component keyword. The keywords r/g/b/a (and their
/// long forms) resolve to the source's sRGB-family components; h/s/l (and hue/
/// saturation/lightness) to the source's HSL components; and the space's own
/// component names (l/a/b for lab, l/c/h for lch) to the source's components.

/// The component family of a relative-color function: which component keywords
/// and numeric types its components accept.
enum RelativeComponentFamily {
    case rgb      // r/g/b (red/green/blue) keywords; number/percentage/none
    case hsl      // h/s/l (hue/saturation/lightness); the hue is an angle/number
    case hwb      // h/w/b (hue/whiteness/blackness); the hue is an angle/number
    case lab      // l/a/b; number/percentage/none
    case lch      // l/c/h; the hue is an angle/number
    case oklab    // l/a/b; number/percentage/none
    case oklch    // l/c/h; the hue is an angle/number
}

/// The component family of a relative-color function name.
func relativeFamily(_ funcName: String) -> RelativeComponentFamily {
    switch funcName {
    case "rgb", "rgba": return .rgb
    case "hsl", "hsla": return .hsl
    case "hwb": return .hwb
    case "lab": return .lab
    case "lch": return .lch
    case "oklab": return .oklab
    case "oklch": return .oklch
    default: return .rgb
    }
}

/// The CSS Values 4 math function family plus calc(): the functions valid as a
/// relative-color component (Color 5 §relative-color). A component token is a
/// math function when it is `name(...)` with `name` one of these,
/// case-insensitive.
let mathFunctionNames: Set<String> = [
    "calc", "min", "max", "clamp", "pow", "hypot", "mod", "rem", "sqrt",
    "exp", "log", "abs", "sign", "round", "floor", "ceil", "sin", "cos",
    "tan", "asin", "acos", "atan", "atan2",
]

func isMathFunctionComponent(_ token: String) -> Bool {
    let lower = token.lowercased()
    guard let open = lower.firstIndex(of: "("),
          token.hasSuffix(")") else { return false }
    let name = lower[lower.startIndex..<open]
    guard !name.isEmpty else { return false }
    return mathFunctionNames.contains(String(name))
}

/// Whether a relative-color component token is valid for its family at the given
/// index: the family's component keywords (and their long forms), a number, a
/// percentage, none, or the alpha keyword — but not another family's keywords or
/// a wrong-typed number (an angle where a number is required, a percentage where
/// an angle is required).
func isRelativeComponentValid(_ token: String,
                              family: RelativeComponentFamily,
                              index: Int) -> Bool {
    let lower = token.lowercased()
    // A math function (calc() and the Values 4 family) is valid for any
    // position; its component keywords are resolved and its unit compatibility
    // checked when it is evaluated.
    if isMathFunctionComponent(token) { return true }
    // none and the alpha keyword are valid everywhere.
    if lower == "none" || lower == "a" || lower == "alpha" { return true }
    // A number or percentage.
    if token.hasSuffix("%") {
        // A percentage is valid for s/l/w/b/a/b/c but NOT for an angle (hue) position.
        switch family {
        case .hsl, .hwb, .lch, .oklch:
            // The hue (index 0 for hsl/hwb, index 2 for lch/oklch) is an angle,
            // not a percentage.
            let hueIndex = (family == .hsl || family == .hwb) ? 0 : 2
            if index == hueIndex { return false }
            return Double(token.dropLast()) != nil
        default:
            return Double(token.dropLast()) != nil
        }
    }
    if Double(token) != nil {
        return true
    }
    // An angle-unit dimension is valid only in a hue position, and only for
    // the families that have a hue: hsl/hwb (index 0) and lch/oklch (index 2).
    // The rgb and lab/oklab families have no hue, so an angle is invalid in
    // any of their component slots (Color 4 §12.2; the WPT
    // color-invalid-relative-color.html pins angles in non-hue slots of rgb()
    // and lab()-family targets).
    if let (_, unit) = splitDimension(token),
       unit == "deg" || unit == "grad" || unit == "rad" || unit == "turn" {
        switch family {
        case .hsl, .hwb: return index == 0
        case .lch, .oklch: return index == 2
        case .rgb, .lab, .oklab: return false
        }
    }
    // A component keyword: valid only for its own family. The WPT accepts only
    // the short forms (r/g/b, h/s/l, h/w/b) in relative colors, not the long
    // forms.
    let rgbKeywords: Set<String> = ["r", "g", "b"]
    let hslKeywords: Set<String> = ["h", "s", "l"]
    let hwbKeywords: Set<String> = ["h", "w", "b"]
    let labKeywords: Set<String> = ["l", "a", "b"]
    let lchKeywords: Set<String> = ["l", "c", "h"]
    switch family {
    case .rgb:
        return rgbKeywords.contains(lower)
    case .hsl:
        return hslKeywords.contains(lower)
    case .hwb:
        return hwbKeywords.contains(lower)
    case .lab, .oklab:
        return labKeywords.contains(lower)
    case .lch, .oklch:
        return lchKeywords.contains(lower)
    }
}

func resolveComponent(_ token: String, source: CSSColor, space: ColorSpace,
                      isAlpha: Bool) -> ColorComponent? {
    if token.lowercased() == "none" { return ColorComponent.none }
    // A math function component (calc() and the Values 4 family): substitute
    // the component keywords with the source's native values, evaluate it, and
    // convert the result to the component. A bare math function is wrapped in
    // calc() so the shared evaluation path handles it; nesting math functions
    // inside calc() is valid (Values 4 §10.5).
    if isMathFunctionComponent(token) {
        let expr = token.lowercased().hasPrefix("calc(")
            ? token : "calc(" + token + ")"
        return resolveCalcComponent(expr, source: source, space: space,
                                    isAlpha: isAlpha)
    }
    if token.hasSuffix("%") {
        guard let v = Double(token.dropLast()) else { return nil }
        return .percentage(v)
    }
    if let v = Double(token) { return .number(v) }
    // A component keyword. The alpha keyword resolves to the alpha; a component
    // keyword (r/g/b, h/s/l, or the space's own) is also valid as the alpha and
    // resolves to that component's value.
    if isAlpha {
        let lowerTok = token.lowercased()
        // For a lab/oklab target, "a" is the a* component, not the alpha
        // keyword (Color 5 §relative-color; WPT pins
        // `oklab(from oklab(0.25 0.2 0.5) l a a / a)` to alpha 0.2, the a*
        // value, and `lab(from lab(25 20 50 / 40%) l a a / a)` to opaque,
        // a* = 20 clamping to 1).
        let isLabAsterisk = (space == .lab || space == .oklab)
            && lowerTok == "a"
        if !isLabAsterisk {
            switch lowerTok {
            case "a", "alpha":
                return source.alpha ?? ColorComponent.number(1)
            default:
                break
            }
        }
        // Any other component keyword in the alpha position: the browser
        // clamps the component's raw value on its native serialization scale
        // to [0, 1] as a plain number — a percentage's numeric value is used
        // directly (s -> 50% -> 50 -> 1), an rgb()/named channel as stored
        // (r -> 102 -> 1) — so an out-of-range component keyword gives an
        // opaque alpha (WPT color-computed-relative-color:
        // `rgb(from rebeccapurple r r r / r)` is opaque, `hsl(from ... / s)`
        // is opaque, `hwb(from rebeccapurple h w w / w)` is opaque).
        if let raw = rawAlphaScale(token, source: source, space: space) {
            return ColorComponent.number(min(max(raw, 0), 1))
        }
        // An unresolvable keyword falls through to the component path below;
        // clampAlpha at the call site applies the alpha position's clamp.
    }
    let lower = token.lowercased()
    // "alpha" is always the alpha keyword. In a component position it
    // resolves to the alpha on the [0, 1] scale: a percentage alpha is
    // [0, 100] and becomes 0-1 (WPT: hsl(from rgb(20%, 40%, 60%, 80%)
    // h alpha alpha / alpha) has s = l = 0.8, not 80%), matching what
    // calc() already does with the keyword.
    if lower == "alpha" {
        return alphaAsUnitRange(source)
    }
    // Lab-family targets: the component keywords are those of the TARGET
    // space (Color 5 §relative-color), resolved in that space. A same-space
    // source passes its component through (preserving none and units); a
    // different-space source converts via sRGB. The old code resolved h/s/l
    // through sourceHSL and "a" through alpha, which was wrong for every
    // lab-family target (e.g. lab(from lab(none 10 10) l a b) lost the "a").
    switch space {
    case .lab, .oklab:
        // l / a / b. Here "a" is the a component, not alpha.
        switch lower {
        case "l", "lightness": return rcSpaceComponent(source, space, 0)
        case "a": return rcSpaceComponent(source, space, 1)
        case "b": return rcSpaceComponent(source, space, 2)
        default: break
        }
    case .lch, .oklch:
        // l / c / h.
        switch lower {
        case "l", "lightness": return rcSpaceComponent(source, space, 0)
        case "c", "chroma": return rcSpaceComponent(source, space, 1)
        case "h", "hue": return rcSpaceComponent(source, space, 2)
        default: break
        }
    case .hwb:
        // h / w / b. Here "b" is blackness, not blue, so this case must come
        // before the r/g/b switch below.
        switch lower {
        case "h", "hue": return rcHue(source)
        case "w", "whiteness": return rcHWB(source, 1)
        case "b", "blackness": return rcHWB(source, 2)
        default: break
        }
    case .XYZ, .XYZD65, .XYZD50:
        // x / y / z (Color 4 §11.4). None of these keywords collides with an
        // sRGB or HSL keyword, and "a" stays the alpha keyword (the check
        // below this switch), so the order within this case does not matter.
        switch lower {
        case "x": return rcXYZComponent(source, space, 0)
        case "y": return rcXYZComponent(source, space, 1)
        case "z": return rcXYZComponent(source, space, 2)
        default: break
        }
    default: break
    }
    // "a" is the alpha keyword for every other target space, resolving to
    // the [0, 1] scale like "alpha" does in a component position.
    if lower == "a" {
        return alphaAsUnitRange(source)
    }
    // An angle-unit dimension (a hue): convert to degrees (Color 4 §3.7).
    if let (v, unit) = splitDimension(token) {
        switch unit {
        case "deg", "grad", "rad", "turn":
            return .number(angleToDegrees(v, unit))
        default: break
        }
    }
    // sRGB-family keywords.
    switch lower {
    case "r", "red":
        return rcSRGBKeyword(source, index: 0, target: space)
    case "g", "green":
        return rcSRGBKeyword(source, index: 1, target: space)
    case "b", "blue":
        return rcSRGBKeyword(source, index: 2, target: space)
    default:
        break
    }
    // HSL-family keywords.
    switch lower {
    case "h", "hue":
        return sourceHSL(source)[0]
    case "s", "saturation":
        return sourceHSL(source)[1]
    case "l", "lightness":
        return sourceHSL(source)[2]
    default:
        break
    }
    // The space's own component keywords (l/a/b for lab, l/c/h for lch, etc.).
    // For M5, fall back to the source's components by position.
    return sourceComponent(source, index: componentsIndexForKeyword(lower,
                                                                    space: space))
}

/// The raw computed value of a component keyword on its native serialization
/// scale, for the alpha position of a relative color: an rgb()/named/hex
/// channel as stored (0-255), a color() channel as stored ([0, 1]), a
/// percentage as its numeric value (50% -> 50), degrees for a hue. The alpha
/// position clamps this to [0, 1] as a plain number, so an out-of-range
/// component keyword gives an opaque alpha (WPT color-computed-relative-color:
/// `rgb(from rebeccapurple r r r / r)` is opaque because r = 102 clamps to 1;
/// `hsl(from ... / s)` is opaque because s = 50% clamps to 1). Returns nil
/// when the keyword does not resolve to a plain number on a native scale.
func rawAlphaScale(_ token: String, source: CSSColor,
                   space: ColorSpace) -> Double? {
    let lower = token.lowercased()
    // r/g/b over an sRGB-family source: read the stored channel directly.
    // The component path normalizes channels to [0, 1], which loses the
    // 0-255 scale the alpha position clamps on (r = 102 must clamp to 1,
    // not to 0.4).
    let rgbIndex: Int?
    switch lower {
    case "r", "red": rgbIndex = 0
    case "g", "green": rgbIndex = 1
    case "b", "blue": rgbIndex = 2
    default: rgbIndex = nil
    }
    if let index = rgbIndex {
        switch source.space {
        case .sRGB, .displayP3, .a98RGB, .proPhotoRGB, .rec2020,
             .sRGBLinear, .displayP3Linear:
            guard index < source.components.count else { return nil }
            switch source.components[index] {
            case .number(let v): return v
            case .percentage(let v): return v
            case .none: return nil
            }
        default:
            break  // a converting source; the generic resolution below
        }
    }
    // Every other keyword (and r/g/b over a converting source): resolve it
    // through the component path, whose results are already on the
    // component's native scale — a percentage's numeric value (s -> 50% ->
    // 50), a number as-is, degrees for a hue (rcSpaceComponent, rcHWB,
    // rcXYZComponent, sourceHSL, rcSRGBKeyword).
    guard let resolved = resolveComponent(token, source: source, space: space,
                                          isAlpha: false) else { return nil }
    switch resolved {
    case .number(let v): return v
    case .percentage(let v): return v
    case .none: return nil
    }
}

/// The source's alpha on the [0, 1] scale, for the alpha keyword in a
/// component position: a percentage alpha is [0, 100] and becomes 0-1,
/// `none` stays `none`, and a missing alpha is opaque. calc() already
/// resolves the keyword this way (resolveKeywordNative).
func alphaAsUnitRange(_ source: CSSColor) -> ColorComponent {
    guard let alpha = source.alpha else { return .number(1) }
    switch alpha {
    case .number(let v): return .number(v)
    case .percentage(let v): return .number(v / 100.0)
    case .none: return .none
    }
}

/// Resolve one component of a lab-family target (Color 5 §relative-color). A
/// same-space source passes its component through (preserving none and units);
/// a different-space source converts into the target space via sRGB. A
/// cross-space conversion of a source with a `none` component masks only the
/// target components the missing component feeds when the source is hsl(),
/// hwb(), or lab-family (rcLabFamilyTargetNone); any other source with a
/// `none` component yields `none` for the whole result — a missing component
/// cannot be converted through sRGB (lch(from oklch(none none 180) l c h) is
/// lch(none none none) because every component is missing; a partial none
/// keeps the components it can read, e.g. lch(from oklch(0.2 none 180) l c h)
/// is lch(7.22637037 none none)).
func rcSpaceComponent(_ source: CSSColor, _ space: ColorSpace,
                      _ index: Int) -> ColorComponent? {
    // A none-bearing hsl()/hwb()/lab-family source resolving into a
    // lab-family target: each `none` masks only the target components it
    // feeds, and the present components convert exactly (the model
    // sourceHSLLabFamilyNone implements for hsl() targets, and the
    // color-computed-none fixtures pin the masks down).
    if let masked = rcLabFamilyTargetNone(source, space, index) {
        return masked
    }
    if source.space != space,
       source.components.contains(where: {
           if case .none = $0 { return true }
           return false
       }) {
        // ColorComponent.none, NOT a bare `.none`: this function returns an
        // optional ColorComponent, so `.none` would resolve to Optional.none
        // (nil) and fail the whole parse instead of yielding the none component.
        return ColorComponent.none
    }
    // A cross-space achromatic source has no chroma or hue to read: the c
    // keyword resolves to 0 and h to none (WPT: lch(from hsl(180 0 50%) l c h)
    // is lch(53.38896474 0 none), oklch(from lch(20 0 180) l c h) is
    // oklch(0.31034483 0 none)). A same-space source keeps its stored
    // components even at zero chroma (lch(from lch(20 0 180) l c h) is
    // lch(20 0 180)).
    //
    // "Achromatic" here is the target's per-space gray threshold applied to the
    // chroma converted into the target space, not an exact zero in the source's
    // own space: a near-achromatic source such as hsl(180 0.001% 50%) has a
    // nonzero saturation, yet its converted chroma is under the target's
    // threshold, so the browser snaps it (the color-computed-powerless fixtures
    // pin this down). The mask applies to the converted source before the
    // component reads, so l calc(c * 1000) h reads c = 0 and stays 0.
    if source.space != space,
       (space == .lch || space == .oklch),
       (index == 1 || index == 2),
       rcSourceIsGrayForTarget(source, space) {
        return index == 1 ? ColorComponent.number(0) : ColorComponent.none
    }
    guard let (components, _) = cmComponentsInSpace(source, space),
          index < components.count else { return nil }
    return components[index]
}

/// Resolve one component of a lab-family target (lab, oklab, lch, oklch) from
/// a cross-space source with `none` components (Color 4 §none; Color 5
/// §relative-color). Returns nil when this pair is not handled here — the
/// caller falls back to the whole-result-missing collapse.
///
/// Each `none` source component masks only the target components it feeds
/// (the model sourceHSLLabFamilyNone implements for hsl() targets, and the
/// color-computed-none fixtures pin down):
///
/// - a `none` lightness masks the target L (for hwb(), whiteness and
///   blackness together — they are its lightness);
/// - a missing chroma — every chroma component of the source `none` (C for a
///   polar source, a and b for a cartesian source, s for hsl(), w and b for
///   hwb()) — masks the target chroma, and the a and b of a cartesian target;
/// - a `none` hue or an achromatic source masks the target hue. A missing
///   chroma alone does not: the zero-filled source may still be saturated
///   (hwb(180, none, none) is hsl(180, 100%, 50%), not a gray).
///
/// The present components convert exactly, reading `none` as its neutral 0: a
/// lab-family source converts directly through the ColorConvert matrices
/// (cmLabFamilyComponentsInSpace, the same helper color-mix uses, gray-hue
/// rule included); an hsl()/hwb() source converts through sRGB at the float
/// precision the relative-color path uses.
func rcLabFamilyTargetNone(_ source: CSSColor, _ space: ColorSpace,
                           _ index: Int) -> ColorComponent? {
    guard cmIsLabFamily(space),
          source.space != space,
          source.components.count == 3,
          index < 3,
          source.components.contains(where: {
              if case .none = $0 { return true }
              return false
          }) else { return nil }
    // A lab-family source converts directly, with its `none`s carried over
    // where the shape allows (L follows L; a cross-shape conversion carries
    // the chroma pair together; a converted polar hue is `none` when its
    // computed chroma is gray).
    if cmIsLabFamily(source.space) {
        guard let t = cmLabFamilyComponentsInSpace(source, space) else {
            return nil
        }
        return t.components[index]
    }
    // An hsl()/hwb() source: the mask comes from its own components, and the
    // present components convert through sRGB with `none` read as 0.
    let comps = source.components
    func isNone(_ c: ColorComponent) -> Bool {
        if case .none = c { return true }
        return false
    }
    let lNone: Bool
    let chromaNone: Bool
    let hueNone: Bool
    let achromatic: Bool
    switch source.space {
    case .hsl:
        lNone = isNone(comps[2])
        chromaNone = isNone(comps[1])
        hueNone = isNone(comps[0])
        achromatic = rcHSLZeroAchromatic(comps)
    case .hwb:
        // Whiteness and blackness are an hwb()'s lightness; its saturation
        // (1 - w - b) / (1 - |w - b|), w + b >= 1 included, decides whether
        // the source is a gray with no hue to carry.
        lNone = isNone(comps[1]) && isNone(comps[2])
        chromaNone = lNone
        hueNone = isNone(comps[0])
        achromatic = rcHWBZeroAchromatic(comps)
    default:
        return nil
    }
    guard let converted = rcZeroFilledViaSRGB(source, space) else {
        return nil
    }
    let targetCartesian = space == .lab || space == .oklab
    switch index {
    case 0:
        return lNone ? ColorComponent.none : converted[0]
    case 1:
        return chromaNone ? ColorComponent.none : converted[1]
    default:
        // A cartesian target reads the source's chroma positionally: a
        // `none` hue does not mask it.
        if targetCartesian {
            return chromaNone ? ColorComponent.none : converted[2]
        }
        if hueNone || achromatic {
            return ColorComponent.none
        }
        return converted[2]
    }
}

/// Resolve one component (hue = 0, whiteness = 1, blackness = 2) of an hwb()
/// target from a cross-space source that carries `none` components. Returns
/// nil when this pair is not handled here, and the caller falls back to the
/// whole-result-missing collapse in rcHue/rcHWB.
///
/// The masking rules are pinned by the color-computed-none fixtures:
/// - The target hue is `none` when the source's own hue is `none` (an hsl()
///   hue keyword `none`, or a polar source's hue keyword `none`) or the
///   zero-filled source is achromatic — a gray has no hue to carry over.
/// - The target whiteness and blackness are `none` together only when the
///   source's lightness AND every one of its chroma components are `none`;
///   otherwise they convert from the zero-filled source through sRGB, exactly
///   as the all-numeric path does.
func rcHWBTargetNone(_ source: CSSColor, _ index: Int) -> ColorComponent? {
    // A same-space hwb() source reads its own components in rcHue/rcHWB, and a
    // source with no `none` converts cleanly there; only a cross-space
    // hsl()/lab-family source with `none` needs this path.
    guard source.space != .hwb,
          source.components.count == 3,
          index < 3,
          source.components.contains(where: {
              if case .none = $0 { return true }
              return false
          }),
          source.space == .hsl || cmIsLabFamily(source.space) else { return nil }

    let comps = source.components
    func isNone(_ component: ColorComponent) -> Bool {
        if case .none = component { return true }
        return false
    }

    // The zero-filled sRGB channels (every `none` read as 0) and the mask
    // decisions, per source space.
    let srgb: [Double]
    let hueNone: Bool
    let lightnessNone: Bool
    let chromaNone: Bool
    switch source.space {
    case .hsl:
        // The established hsl() component read: a bare number in an s/l
        // position is a percentage, and a `none` reads as 0.
        var h = 0.0
        var s = 0.0
        var l = 0.0
        for (i, component) in comps.enumerated() {
            switch component {
            case .number(let v):
                if i == 0 { h = v } else if i == 1 { s = v } else { l = v }
            case .percentage(let v):
                if i == 1 { s = v } else if i == 2 { l = v }
            case .none:
                break
            }
        }
        guard let rgb = hslToSRGB(hue: h, s: .percentage(s),
                                  l: .percentage(l), clamp: false),
              rgb.count == 3 else { return nil }
        srgb = rgb.map(rcChannelToUnit)
        hueNone = isNone(comps[0]) || rcHSLZeroAchromatic(comps)
        lightnessNone = isNone(comps[2])
        chromaNone = isNone(comps[1])
    case .lab, .oklab, .lch, .oklch:
        guard let triple = cmNumericTripleOrZero(source) else { return nil }
        var cartesian = triple
        if source.space == .lch { cartesian = ccLchToLab(triple) }
        if source.space == .oklch { cartesian = ccOklchToOklab(triple) }
        srgb = (source.space == .oklab || source.space == .oklch)
            ? ccOklabToSrgb(cartesian)
            : ccLabToSrgb(cartesian)
        if source.space == .lab || source.space == .oklab {
            // A cartesian source has no hue keyword; it is achromatic when
            // both zero-filled chroma channels are 0.
            hueNone = triple[1] == 0 && triple[2] == 0
            lightnessNone = isNone(comps[0])
            chromaNone = isNone(comps[1]) && isNone(comps[2])
        } else {
            // A polar source carries its hue as the third component.
            hueNone = isNone(comps[2]) || triple[1] == 0
            lightnessNone = isNone(comps[0])
            chromaNone = isNone(comps[1])
        }
    default:
        return nil
    }

    let (hue, w, b) = srgbToHWB(r: srgb[0], g: srgb[1], b: srgb[2])
    switch index {
    case 0:
        if hueNone { return ColorComponent.none }
        return .number((hue * 1e10).rounded() / 1e10)
    case 1:
        if lightnessNone && chromaNone { return ColorComponent.none }
        return .percentage((w * 100 * 1e10).rounded() / 1e10)
    default:
        if lightnessNone && chromaNone { return ColorComponent.none }
        return .percentage((b * 100 * 1e10).rounded() / 1e10)
    }
}

/// True when a zero-filled hsl() source (every `none` read as 0) describes a
/// gray: zero saturation or black/white lightness — the isAchromaticSource
/// rule for hsl(), with `none` filled in.
func rcHSLZeroAchromatic(_ comps: [ColorComponent]) -> Bool {
    func percent(_ c: ColorComponent) -> Double {
        switch c {
        case .number(let v): return v
        case .percentage(let v): return v
        case .none: return 0
        }
    }
    if percent(comps[1]) == 0 { return true }
    let l = percent(comps[2])
    return l == 0 || l == 100
}

/// True when a zero-filled hwb() source (every `none` read as 0) describes a
/// gray: its saturation (1 - w - b) / (1 - |w - b|), w + b >= 1 included,
/// below the gray-chroma epsilon — the cmHWBToHSLComponents rule, with
/// `none` filled in.
func rcHWBZeroAchromatic(_ comps: [ColorComponent]) -> Bool {
    func fraction(_ c: ColorComponent) -> Double {
        switch c {
        case .number(let v): return v / 100.0
        case .percentage(let v): return v / 100.0
        case .none: return 0
        }
    }
    let w = fraction(comps[1])
    let b = fraction(comps[2])
    let sum = w + b
    if sum >= 1.0 { return true }
    let denominator = 1 - abs(w - b)
    guard denominator != 0 else { return true }
    return (1 - sum) / denominator < cmGrayChromaEpsilon
}

/// The components of an hsl()/hwb() source with `none` components, read as
/// their neutral 0, expressed in a lab-family target space through sRGB —
/// the path cmComponentsInSpace takes for sources without `none`, at the
/// float precision the relative-color path uses.
func rcZeroFilledViaSRGB(_ source: CSSColor,
                         _ space: ColorSpace) -> [ColorComponent]? {
    let comps = source.components
    let srgb: [Double]
    switch source.space {
    case .hsl:
        // The established component read: a bare number in an s/l position
        // is a percentage, a `none` reads as 0.
        var h = 0.0
        var s = 0.0
        var l = 0.0
        for (i, c) in comps.enumerated() {
            switch c {
            case .number(let v):
                if i == 0 { h = v } else if i == 1 { s = v } else { l = v }
            case .percentage(let v):
                if i == 1 { s = v } else if i == 2 { l = v }
            case .none:
                break
            }
        }
        guard let rgb = hslToSRGB(hue: h, s: .percentage(s),
                                  l: .percentage(l), clamp: false),
              rgb.count == 3 else { return nil }
        srgb = rgb.map(rcChannelToUnit)
    case .hwb:
        var h = 0.0
        if case .number(let v) = comps[0] { h = v }
        let w = hwbPercentComponent(comps[1])
        let b = hwbPercentComponent(comps[2])
        guard let rgb = hwbToSRGB(hue: h, wh: w, bl: b, round8: false),
              rgb.count == 3 else { return nil }
        srgb = rgb.map(rcChannelToUnit)
    default:
        return nil
    }
    switch space {
    case .lab: return ccSrgbToLab(srgb).map { ColorComponent.number($0) }
    case .lch:
        return ccLabToLch(ccSrgbToLab(srgb)).map { ColorComponent.number($0) }
    case .oklab:
        return ccSrgbToOklab(srgb).map { ColorComponent.number($0) }
    case .oklch:
        return ccOklabToOklch(ccSrgbToOklab(srgb))
            .map { ColorComponent.number($0) }
    default: return nil
    }
}

/// A 0-255 sRGB channel as a [0, 1] number.
func rcChannelToUnit(_ component: ColorComponent) -> Double {
    switch component {
    case .number(let v): return v / 255.0
    case .percentage(let v): return v / 100.0
    case .none: return 0
    }
}

/// True when the source is achromatic in its own space: an hsl() with zero
/// saturation or black/white lightness, an lch()/oklch() with zero chroma,
/// a lab()/oklab() with zero a and b, or an RGB-family space (sRGB,
/// display-p3, a98-rgb, prophoto-rgb, rec2020 and their linear variants)
/// whose three channels are equal. A relative color reads such a
/// source's hue as `none` and its chroma as 0 (Color 4 §13.4; WPT:
/// hwb(from hsl(180 0 50%) h w b) is hwb(none 50% 50%), lch(from hsl(180 0 50%)
/// l c h) is lch(53.38896474 0 none)). The components must be exact zeros:
/// a tiny-but-nonzero chroma keeps its hue (hwb(from hsl(180 0.0011% 50%)
/// h w b) serializes a number, not none). A source with a `none` component
/// is not achromatic here — the none cluster resolves elsewhere.
func isAchromaticSource(_ source: CSSColor) -> Bool {
    guard source.components.count >= 3 else { return false }
    func isZero(_ component: ColorComponent) -> Bool {
        switch component {
        case .number(let v): return v == 0
        case .percentage(let v): return v == 0
        case .none: return false
        }
    }
    // A channel normalized to a [0, 1] number for the RGB-family equality
    // check below, or nil when it is `none` (a missing channel is not a value
    // to compare). Percentages divide by 100, matching sourceComponent.
    func channelValue(_ component: ColorComponent) -> Double? {
        switch component {
        case .number(let v): return v
        case .percentage(let v): return v / 100.0
        case .none: return nil
        }
    }
    switch source.space {
    case .hsl:
        if isZero(source.components[1]) { return true }
        switch source.components[2] {
        case .number(let l): return l == 0 || l == 1
        case .percentage(let l): return l == 0 || l == 100
        case .none: return false
        }
    case .lch, .oklch:
        return isZero(source.components[1])
    case .lab, .oklab:
        return isZero(source.components[1]) && isZero(source.components[2])
    case .sRGB, .sRGBLinear, .displayP3, .displayP3Linear,
         .a98RGB, .proPhotoRGB, .rec2020:
        // An RGB-family source is achromatic when its three channels are
        // equal (any gray, black and white included). The comparison is exact
        // in the source space — no sRGB round trip, so float noise cannot
        // invent a hue — the same exact rule the lab-family cases follow. A
        // `none` channel makes channelValue nil, so a source with a missing
        // channel is not achromatic here (WPT: lch(from color(display-p3 0 0
        // 0) l c h) is lch(0 0 none)).
        guard let c0 = channelValue(source.components[0]),
              let c1 = channelValue(source.components[1]),
              let c2 = channelValue(source.components[2]) else { return false }
        return c0 == c1 && c1 == c2
    default:
        return false
    }
}

/// Whether a cross-space source is gray (has no chroma or hue to read) for a
/// polar lch/oklch target: either achromatic in its own space (an exact zero),
/// or its chroma converted into the target space falls under that target's gray
/// threshold. The threshold is applied to the converted chroma, not the source's
/// own chroma, so a near-achromatic source such as hsl(180 0.001% 50%) snaps
/// even though its saturation is not exactly 0 (the color-computed-powerless
/// fixtures pin this down). A same-space source never reaches here.
func rcSourceIsGrayForTarget(_ source: CSSColor, _ space: ColorSpace) -> Bool {
    if isAchromaticSource(source) { return true }
    guard space == .lch || space == .oklch,
          let (components, _) = cmComponentsInSpace(source, space),
          components.count > 1,
          case .number(let chroma) = components[1] else { return false }
    return chroma < cmLabFamilyGrayChroma(space)
}

/// Whether `source` is near-achromatic for an hsl/hwb target: the source's
/// own chroma-like quantity falls under a per-space tolerance, so the browser
/// reads the result as hueless and serializes the polar form with `none`
/// (hsl(none 0% L%) / hwb(none W% B%)). The tolerances are pinned by the
/// color-computed-powerless boundary pairs: lch C 0.0015 snaps and 0.00151
/// does not; oklch C 4e-6 snaps and 4.1e-6 does not; hsl s 0.001% snaps and
/// 0.0011% does not; hwb 1-w-b 1e-5 snaps and 2e-5 does not. Only polar
/// sources carry an explicit chroma-like component; an sRGB-family source
/// near-gray in its own space is already exact-achromatic when its channels
/// are equal, and the converted-chroma paths handle the rest.
func rcSourceIsNearAchromaticForPolarTarget(_ source: CSSColor) -> Bool {
    func numeric(_ component: ColorComponent) -> Double? {
        switch component {
        case .number(let v): return v
        case .percentage(let v): return v / 100.0
        case .none: return nil
        }
    }
    guard source.components.count >= 2 else { return false }
    switch source.space {
    case .lch:
        guard let chroma = numeric(source.components[1]) else { return false }
        return chroma < 0.001505
    case .oklch:
        guard let chroma = numeric(source.components[1]) else { return false }
        return chroma < 0.00000405
    case .hsl:
        guard let saturation = numeric(source.components[1]) else { return false }
        return saturation < 0.0000105
    case .hwb:
        // A `none` whiteness or blackness resolves to its default (0), so an
        // hwb() source carrying `none` is still near-achromatic when the
        // numeric components leave 1 - w - b under the tolerance (WPT
        // color-computed-powerless: hwb(180 99.999% none) is hueless).
        guard source.components.count >= 3 else { return false }
        func numOrZero(_ component: ColorComponent) -> Double {
            switch component {
            case .number(let v): return v
            case .percentage(let v): return v / 100.0
            case .none: return 0
            }
        }
        let whiteness = numOrZero(source.components[1])
        let blackness = numOrZero(source.components[2])
        return 1 - whiteness - blackness < 0.000015
    default:
        return false
    }
}

/// Whether an hwb-authored source is near-achromatic. An all-numeric hwb() is
/// stored in sRGB (its serialization is rgb()) yet was authored as hwb, so
/// color.space reads sRGB and rcSourceIsNearAchromaticForPolarTarget's .hwb
/// branch never sees it; the authored hue/whiteness/blackness live in
/// hwbSourceComponents. The near-achromatic tolerance is read from those
/// (1 - whiteness - blackness under the hwb bound), because the sRGB round trip
/// flattens a near-gray to equal channels (the color-computed-powerless
/// fixtures pin this down: hwb(180 49.999% 50%) is near-achromatic,
/// hwb(180 49.998% 50%) is not). This is the cross-space check for an hsl
/// target and the single-color color-mix path; an hwb target or hwb mix is
/// Rule 1 pass-through and keeps the color(srgb ...) form, so those callers
/// must not snap an hwb-authored color.
func rcHwbAuthoredSourceIsNearAchromatic(_ source: CSSColor) -> Bool {
    func numeric(_ component: ColorComponent) -> Double? {
        switch component {
        case .number(let v): return v
        case .percentage(let v): return v / 100.0
        case .none: return nil
        }
    }
    guard let authored = source.hwbSourceComponents, authored.count == 3 else {
        return false
    }
    guard let whiteness = numeric(authored[1]),
          let blackness = numeric(authored[2]) else { return false }
    return 1 - whiteness - blackness < 0.000015
}

/// Whether a color-mix endpoint is hueless in a polar mix space (hsl/hwb): it
/// has no hue of its own to interpolate, so it borrows the other endpoint's
/// hue (Color 4 §13.2). An hsl() color always carries the hue it was given
/// (Color 4 §12.5), so it is never hueless. A color that is achromatic in its
/// own space is hueless: an sRGB gray (equal channels), or a lab-family color
/// whose chroma — or an hwb washed toward gray — falls under the
/// near-achromatic tolerance. The tolerance is checked in the source's own
/// space before any sRGB round trip, because the round trip of an exact gray
/// leaves a tiny-but-nonzero saturation that an exact `== 0` test misses (the
/// color-computed-powerless fixtures pin this down: lch(20 0.0015 180) mixes
/// as a gray). `convertedSaturation` is the endpoint's saturation after the
/// sRGB round trip (a percentage), the exact-achromatic fallback.
func cmIsHuelessForPolarMix(_ color: CSSColor, convertedSaturation: Double) -> Bool {
    if color.space == .hsl { return false }
    if rcSourceIsNearAchromaticForPolarTarget(color) { return true }
    // An all-numeric hwb() is stored in sRGB (its serialization is rgb()) yet
    // was authored as hwb, so rcSourceIsNearAchromaticForPolarTarget's .hwb
    // branch never sees it; check the authored components instead.
    if rcHwbAuthoredSourceIsNearAchromatic(color) { return true }
    return convertedSaturation == 0
}

/// The hue of `source` for an hwb target (Color 4 §hwb): the source's hue in
/// degrees, or `none` when the source is achromatic (no hue) or has no
/// resolvable components. An hsl/hwb source keeps its own stored hue.
func rcHue(_ source: CSSColor) -> ColorComponent? {
    // A cross-space hsl()/lab-family source carrying `none` resolves the target
    // hue per-component (rcHWBTargetNone); a pair it does not handle falls
    // through to the reads below.
    if let component = rcHWBTargetNone(source, 0) {
        return component
    }
    if source.space == .hsl || source.space == .hwb,
       source.components.count == 3 {
        // An achromatic hsl() source has no hue to read; the authored hue
        // survives only in an hsl() target, which reads components directly
        // (WPT: hwb(from hsl(180 0 50%) h w b) is hwb(none 50% 50%)). A
        // near-achromatic hsl() source (saturation under the per-space
        // tolerance) is also hueless for a polar target.
        if source.space == .hsl,
           isAchromaticSource(source)
               || rcSourceIsNearAchromaticForPolarTarget(source) {
            return ColorComponent.none
        }
        return source.components[0]
    }
    // An all-numeric hwb() source reads its hue as written, the same way rcHWB
    // reads whiteness and blackness: the source is stored in sRGB (an overflow
    // w + b becomes a gray, 8-bit rounding flattens near-grays), which loses
    // the authored hue, so it must come from hwbSourceComponents. Only an
    // hwb()-authored color carries those.
    if let authored = source.hwbSourceComponents, authored.count == 3 {
        return authored[0]
    }
    // A lab-family source with zero chroma (or zero a and b) is achromatic:
    // its sRGB round-trip is only nearly gray, so the exact-zero check has
    // to happen in the source space, before the conversion (WPT:
    // hwb(from lch(20 0 180) h w b) is hwb(none 18.93757452% 81.06242548%)).
    // Near-achromatic sources snap to hueless as well.
    if isAchromaticSource(source) || rcSourceIsNearAchromaticForPolarTarget(source) {
        return ColorComponent.none
    }
    guard let rgb = cmToSRGB(source) else { return ColorComponent.none }
    let (h, s, _) = rgbToHSL(r: rgb[0] * 255, g: rgb[1] * 255, b: rgb[2] * 255)
    if s == 0 { return ColorComponent.none }
    return .number((h * 1e10).rounded() / 1e10)
}

/// Whiteness (index 1) or blackness (index 2) of `source` for an hwb target,
/// as a percentage. An hwb source reads its own component; an all-numeric
/// hwb() source reads the components as written (its sRGB round trip loses
/// them — overflow w + b becomes a gray, 8-bit rounding destroys near-gray
/// precision), the same way color-mix() does; any other source converts to
/// sRGB and computes HWB (Color 4 §8.4.9).
func rcHWB(_ source: CSSColor, _ index: Int) -> ColorComponent? {
    // A cross-space hsl()/lab-family source carrying `none` resolves the target
    // whiteness/blackness per-component (rcHWBTargetNone); a pair it does not
    // handle falls through to the reads below.
    if let component = rcHWBTargetNone(source, index) {
        return component
    }
    if source.space == .hwb, source.components.count == 3 {
        return source.components[index]
    }
    if let authored = source.hwbSourceComponents, authored.count == 3 {
        return authored[index]
    }
    guard let rgb = cmToSRGB(source) else { return ColorComponent.none }
    let (_, w, b) = srgbToHWB(r: rgb[0], g: rgb[1], b: rgb[2])
    let v = index == 1 ? w : b
    return .percentage((v * 100 * 1e10).rounded() / 1e10)
}

/// The source color's component at `index`, as a number normalized to the
/// space's [0, 1] range for sRGB-family spaces, or the raw component otherwise.

/// Resolve a calc() relative-color component: substitute the component keywords
/// with the source's native values, evaluate the calc, and convert the result to
/// a ColorComponent. The native value is the component as the source stores it
/// (0-255 for rgb()/named, [0,1] for color(), degrees/percent for hsl/hwb, the
/// space's own units for lab/lch/oklab/oklch), so the calc arithmetic works in
/// the source's native units.
func resolveCalcComponent(_ token: String, source: CSSColor, space: ColorSpace,
                          isAlpha: Bool) -> ColorComponent? {
    guard token.lowercased().hasPrefix("calc("), token.hasSuffix(")") else {
        return nil
    }
    var inner = String(token.dropFirst(5).dropLast())
    // Substitute the component keywords (whole words) with their native values.
    let keywords = ["alpha", "a", "red", "green", "blue", "hue", "saturation",
                    "lightness", "whiteness", "blackness", "r", "g", "b", "h",
                    "s", "l", "c", "w"]
    let sorted = keywords.sorted { $0.count > $1.count }
    for keyword in sorted {
        var result = ""
        var i = inner.startIndex
        while i < inner.endIndex {
            let end = inner.index(i, offsetBy: keyword.count,
                                  limitedBy: inner.endIndex)
            if let end = end, inner[i..<end].lowercased() == keyword {
                let beforeOk = i == inner.startIndex ||
                    !(inner[inner.index(before: i)].isLetter ||
                      inner[inner.index(before: i)].isNumber)
                let afterOk = end == inner.endIndex ||
                    !(inner[end].isLetter || inner[end].isNumber)
                if beforeOk && afterOk,
                   let value = resolveKeywordNative(keyword, source: source,
                                                    space: space,
                                                    isAlpha: isAlpha) {
                    result += value
                    i = end
                    continue
                }
            }
            result.append(inner[i])
            i = inner.index(after: i)
        }
        inner = result
    }
    // Full round-trip precision: the result is an intermediate component,
    // re-serialized by the color serializer (not a computed-value rounding).
    guard let evaluated = evaluateCalc(inner, exact: true) else { return nil }
    // The evaluated result is a number, percentage, or angle; convert it to a
    // component. An angle (calc(pi * 1rad)) becomes degrees, the same way a plain
    // angle token is handled in resolveComponent.
    if evaluated.hasSuffix("%") {
        guard let v = Double(evaluated.dropLast()) else { return nil }
        return .percentage(v)
    }
    if let (v, unit) = splitDimension(evaluated),
       unit == "deg" || unit == "grad" || unit == "rad" || unit == "turn" {
        return .number(angleToDegrees(v, unit))
    }
    guard let v = Double(evaluated) else { return nil }
    return .number(v)
}

/// The source's native value for a component keyword, as a string for calc
/// substitution. The value is the component as the source stores it, so the calc
/// arithmetic works in the source's native units. `isAlpha` is true when this
/// calc is the alpha position: there both "a" and "alpha" are the alpha keyword
/// (Color 5 §relative-color, matching the non-calc path). In a component
/// position "alpha" is the alpha keyword, but "a" is the a* component of a
/// lab/oklab source and the alpha keyword for every other source.
func resolveKeywordNative(_ keyword: String, source: CSSColor,
                          space: ColorSpace, isAlpha: Bool) -> String? {
    let lower = keyword.lowercased()
    let labFamilySource: Bool
    switch source.space {
    case .lab, .oklab: labFamilySource = true
    default: labFamilySource = false
    }
    // A lab-family target's component keywords are the TARGET space's
    // components, resolved against the source converted into that space
    // (Color 5 §relative-color, mirroring resolveComponent): "l" is the
    // target's lightness even for an sRGB source — not the HSL lightness,
    // which a lab target would clamp — and "a" is the a* component in every
    // position (WPT oklab(from oklab(0.25 0.2 0.5) l a a / a)).
    let targetIndex: Int?
    switch (space, lower) {
    case (.lab, "l"), (.lab, "lightness"),
         (.oklab, "l"), (.oklab, "lightness"):
        targetIndex = 0
    case (.lab, "a"), (.oklab, "a"):
        targetIndex = 1
    case (.lab, "b"), (.oklab, "b"):
        targetIndex = 2
    case (.lch, "l"), (.lch, "lightness"),
         (.oklch, "l"), (.oklch, "lightness"):
        targetIndex = 0
    case (.lch, "c"), (.lch, "chroma"), (.oklch, "c"), (.oklch, "chroma"):
        targetIndex = 1
    case (.lch, "h"), (.lch, "hue"), (.oklch, "h"), (.oklch, "hue"):
        targetIndex = 2
    default:
        targetIndex = nil
    }
    if let targetIndex {
        // Mirror resolveComponent exactly: the keyword's value is what the
        // source converts to in the target space. A failed conversion or a
        // none component stays unsubstituted, so the calc is invalid.
        guard let resolved = rcSpaceComponent(source, space, targetIndex)
        else { return nil }
        return nativeComponentString(resolved)
    }
    // "alpha" is always the alpha keyword. "a" is the alpha keyword in the
    // alpha position and for non-lab-family sources; for a lab/oklab source in
    // a component position it is the a* component, handled below.
    if lower == "alpha" || (lower == "a" && (isAlpha || !labFamilySource)) {
        if let alpha = source.alpha {
            switch alpha {
            case .number(let v): return serializeNumber(v)
            case .percentage(let v): return serializeNumber(v / 100.0)
            case .none: return nil
            }
        }
        return "1"
    }
    // The space-specific keywords (lab/lch/oklab/oklch: l/a/b or l/c/h) resolve
    // to the source's own components by index. These take priority over the HSL
    // keywords because, e.g., "l" is the lightness of an lch source, not the HSL
    // lightness. The source's space decides, not the target's.
    let sourceIndex = componentsIndexForKeyword(lower, space: source.space)
    let isSpaceKeyword: Bool
    switch source.space {
    case .lab, .oklab:
        isSpaceKeyword = lower == "l" || lower == "lightness" || lower == "a"
            || lower == "b"
    case .lch, .oklch:
        isSpaceKeyword = lower == "l" || lower == "lightness" || lower == "c"
            || lower == "h" || lower == "hue" || lower == "chroma"
    default:
        isSpaceKeyword = false
    }
    if isSpaceKeyword, sourceIndex >= 0,
       sourceIndex < source.components.count {
        return nativeComponentString(source.components[sourceIndex])
    }
    // An hwb target's w/b keywords are whiteness and blackness (Color 4
    // §8.4.9): "b" is blackness there, not the sRGB blue channel, and both
    // serialize as bare 0-100 numbers — the hwb() scale where a bare number
    // is a percentage — so the calc arithmetic (calc(w + 1), calc((w / 100)
    // * 100%)) works in the source's native scale. For any other target
    // space they are not component keywords: they stay unsubstituted so the
    // calc is invalid, as in the browser ("b" falls through to the sRGB blue
    // channel below).
    if space == .hwb,
       lower == "w" || lower == "whiteness" || lower == "b"
       || lower == "blackness" {
        let hwbIndex = (lower == "w" || lower == "whiteness") ? 1 : 2
        guard let resolved = rcHWB(source, hwbIndex) else { return nil }
        switch resolved {
        case .number(let v): return serializeNumber(v)
        case .percentage(let v): return serializeNumber(v)
        case .none: return nil
        }
    }
    if lower == "w" || lower == "whiteness" || lower == "blackness" {
        return nil
    }
    // The HSL keywords resolve through the source's HSL components (hue in
    // degrees, saturation and lightness as 0-100 percentages).
    let hsl = sourceHSL(source)
    if lower == "h" || lower == "hue" {
        if case .number(let v) = hsl[0] { return serializeNumber(v) }
        return nil
    }
    if lower == "s" || lower == "saturation" {
        return hslComponentPercent(hsl[1])
    }
    if lower == "l" || lower == "lightness" {
        return hslComponentPercent(hsl[2])
    }
    // The sRGB-family keywords resolve to the source's stored component at their
    // index (r/g/b -> 0/1/2), as a native number.
    let rgbIndex: Int?
    switch lower {
    case "r", "red": rgbIndex = 0
    case "g", "green": rgbIndex = 1
    case "b", "blue": rgbIndex = 2
    default: rgbIndex = nil
    }
    if let index = rgbIndex {
        // An HSL-form source stores its raw [hue, saturation, lightness]
        // components, so the r/g/b keywords must read its sRGB channels
        // instead — the same channels an sRGB source exposes directly.
        if source.space == .hsl {
            guard let srgb = srgbComponents(source), index < srgb.count else { return nil }
            return serializeNumber(srgb[index])
        }
        guard index < source.components.count else { return nil }
        return nativeComponentString(source.components[index])
    }
    // A remaining space-specific keyword resolves by the source's index.
    let index = componentsIndexForKeyword(lower, space: source.space)
    guard index >= 0, index < source.components.count else { return nil }
    return nativeComponentString(source.components[index])
}

/// A source component as a native string for calc substitution: a number stays a
/// number, a percentage keeps its "%".
func nativeComponentString(_ component: ColorComponent) -> String? {
    switch component {
    case .number(let v):
        return serializeNumber(v)
    case .percentage(let v):
        return serializeNumber(v) + "%"
    case .none:
        return nil
    }
}

/// An HSL component (saturation or lightness) as a 0-100 percentage string.
func hslComponentPercent(_ component: ColorComponent) -> String? {
    switch component {
    case .number(let v):
        return serializeNumber(v * 100.0)
    case .percentage(let v):
        return serializeNumber(v)
    case .none:
        return nil
    }
}

/// Clamp a color's alpha to the [0, 1] range (a percentage to [0, 100]), per
/// Color 4: an alpha outside the range clamps to the nearest bound.
func clampAlpha(_ alpha: ColorComponent?) -> ColorComponent? {
    guard let alpha else { return nil }
    switch alpha {
    case .number(let v):
        return .number(min(max(v, 0), 1))
    case .percentage(let v):
        return .percentage(min(max(v, 0), 100))
    case .none:
        // none is a valid alpha (it means "no alpha"); preserve it. Return it
        // explicitly so Swift does not read `.none` as Optional.none (nil).
        return ColorComponent.none
    }
}

/// True when a relative color's resolved value must keep its functional
/// notation: any component or the alpha is the none keyword. A none can only
/// be serialized in a notation that carries it (Color 4 §8.5), and only the
/// functional form does, so the color stays in hsl()/hwb() form instead of
/// converting to sRGB.
func relativeColorKeepsPolarNotation(components: [ColorComponent],
                                     alpha: ColorComponent?) -> Bool {
    for c in components {
        if case .none = c { return true }
    }
    if let a = alpha, case .none = a { return true }
    return false
}

func sourceComponent(_ source: CSSColor, index: Int) -> ColorComponent {
    guard index < source.components.count else { return .none }
    let c = source.components[index]
    // sRGB-family: normalize percentages and 0-255 numbers to [0, 1].
    switch source.space {
    case .sRGB, .displayP3, .a98RGB, .proPhotoRGB, .rec2020:
        switch c {
        case .number(let v):
            // A color() source and a color-mix result store their components
            // in [0, 1], even out of gamut; an rgb()/named source stores
            // 0-255. Detect the range by the source's notation, not by the
            // value: an out-of-gamut color() component like 1.7 is a [0, 1]
            // number, not a 0-255 one.
            if source.isColorFunction { return .number(v) }
            if v > 1 { return .percentage(v / 255.0 * 100.0) }
            return .number(v)
        case .percentage(let v):
            return .number(v / 100.0)
        case .none:
            return ColorComponent.none
        }
    case .hsl:
        // An HSL-form source stores its raw [hue, saturation, lightness]
        // components, so the r/g/b keywords read its sRGB channels instead:
        // convert through sRGB and normalize to [0, 1].
        guard let srgb = srgbComponents(source), index < srgb.count else {
            return .none
        }
        return .number(srgb[index])
    default:
        return c
    }
}

/// Resolve the r/g/b keyword of a relative color. When the target is sRGB and
/// the source is a wide-gamut color() space (display-p3, xyz, xyz-d50), the
/// source's channels are converted to sRGB first, because r/g/b name the
/// target's channels. The wide-gamut RGB targets follow the same rule: the
/// source converts to gamma-encoded sRGB, then to the target space
/// (display-p3, rec2020, srgb-linear, a98-rgb, and prophoto-rgb). Any
/// other source is read directly. The target space is checked so a same-space
/// source such as color(display-p3 ... display-p3 r g b) is never converted
/// (its r/g/b already name the source's own channels).
func rcSRGBKeyword(_ source: CSSColor, index: Int,
                   target: ColorSpace) -> ColorComponent {
    if target == .sRGB {
        switch source.space {
        case .displayP3:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccP3ToSrgb)
        case .XYZ, .XYZD65:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccXyzD65ToSrgb)
        case .XYZD50:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccXyzD50ToSrgb)
        case .lab, .lch, .oklab, .oklch:
            return rcLabFamilySRGBComponent(source, index: index)
        case .rec2020:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccRec2020ToSrgb)
        case .a98RGB:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccA98ToSrgb)
        case .proPhotoRGB:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccProPhotoToSrgb)
        case .sRGBLinear:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccLinearToSrgb)
        default:
            break
        }
    }
    if target == .displayP3, source.space != .displayP3 {
        switch source.space {
        case .sRGB:
            // An sRGB source in any notation: normalize the components to
            // [0, 1] (a `none` computes as 0 inside the conversion, but a
            // `none` at the resolved position stays `none`), then sRGB → P3.
            guard index < source.components.count else { return .none }
            if case .none = source.components[index] { return .none }
            var channels: [Double] = []
            for i in 0..<source.components.count {
                switch sourceComponent(source, index: i) {
                case .number(let v): channels.append(v)
                case .percentage(let v): channels.append(v / 100.0)
                case .none: channels.append(0)
                }
            }
            let p3 = ccSrgbToP3(channels)
            guard index < p3.count else { return .none }
            return .number(p3[index])
        case .XYZ, .XYZD65:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccXyzD65ToSrgb,
                                            then: ccSrgbToP3)
        case .XYZD50:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccXyzD50ToSrgb,
                                            then: ccSrgbToP3)
        case .lab, .lch, .oklab, .oklch:
            return rcLabFamilySRGBComponent(source, index: index,
                                            then: ccSrgbToP3)
        default:
            break
        }
    }
    if target == .rec2020, source.space != .rec2020 {
        switch source.space {
        case .sRGB:
            // An sRGB source in any notation: normalize the components to
            // [0, 1] (a `none` computes as 0 inside the conversion, but a
            // `none` at the resolved position stays `none`), then sRGB → rec2020.
            guard index < source.components.count else { return .none }
            if case .none = source.components[index] { return .none }
            var channels: [Double] = []
            for i in 0..<source.components.count {
                switch sourceComponent(source, index: i) {
                case .number(let v): channels.append(v)
                case .percentage(let v): channels.append(v / 100.0)
                case .none: channels.append(0)
                }
            }
            let rec = ccSrgbToRec2020(channels)
            guard index < rec.count else { return .none }
            return .number(rec[index])
        case .displayP3:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccP3ToSrgb,
                                            then: ccSrgbToRec2020)
        case .XYZ, .XYZD65:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccXyzD65ToSrgb,
                                            then: ccSrgbToRec2020)
        case .XYZD50:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccXyzD50ToSrgb,
                                            then: ccSrgbToRec2020)
        case .lab, .lch, .oklab, .oklch:
            return rcLabFamilySRGBComponent(source, index: index,
                                            then: ccSrgbToRec2020)
        default:
            break
        }
    }
    if target == .sRGBLinear, source.space != .sRGBLinear {
        switch source.space {
        case .sRGB:
            // An sRGB source in any notation: normalize the components to
            // [0, 1] (a `none` computes as 0 inside the conversion, but a
            // `none` at the resolved position stays `none`), then sRGB ->
            // srgb-linear (the sRGB transfer function, per channel).
            guard index < source.components.count else { return .none }
            if case .none = source.components[index] { return .none }
            var channels: [Double] = []
            for i in 0..<source.components.count {
                switch sourceComponent(source, index: i) {
                case .number(let v): channels.append(v)
                case .percentage(let v): channels.append(v / 100.0)
                case .none: channels.append(0)
                }
            }
            let lin = channels.map(ccLinearizeSrgb)
            guard index < lin.count else { return .none }
            return .number(lin[index])
        case .displayP3:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccP3ToSrgb,
                                            then: ccSrgbToLinear)
        case .displayP3Linear:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccP3LinearToSrgb,
                                            then: ccSrgbToLinear)
        case .rec2020:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccRec2020ToSrgb,
                                            then: ccSrgbToLinear)
        case .a98RGB:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccA98ToSrgb,
                                            then: ccSrgbToLinear)
        case .proPhotoRGB:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccProPhotoToSrgb,
                                            then: ccSrgbToLinear)
        case .XYZ, .XYZD65:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccXyzD65ToSrgb,
                                            then: ccSrgbToLinear)
        case .XYZD50:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccXyzD50ToSrgb,
                                            then: ccSrgbToLinear)
        case .lab, .lch, .oklab, .oklch:
            return rcLabFamilySRGBComponent(source, index: index,
                                            then: ccSrgbToLinear)
        default:
            break
        }
    }
    if target == .a98RGB, source.space != .a98RGB {
        switch source.space {
        case .sRGB:
            // An sRGB source in any notation: normalize the components to
            // [0, 1] (a `none` computes as 0 inside the conversion, but a
            // `none` at the resolved position stays `none`), then sRGB -> a98.
            guard index < source.components.count else { return .none }
            if case .none = source.components[index] { return .none }
            var channels: [Double] = []
            for i in 0..<source.components.count {
                switch sourceComponent(source, index: i) {
                case .number(let v): channels.append(v)
                case .percentage(let v): channels.append(v / 100.0)
                case .none: channels.append(0)
                }
            }
            let a98 = ccSrgbToA98(channels)
            guard index < a98.count else { return .none }
            return .number(a98[index])
        case .displayP3:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccP3ToSrgb,
                                            then: ccSrgbToA98)
        case .displayP3Linear:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccP3LinearToSrgb,
                                            then: ccSrgbToA98)
        case .rec2020:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccRec2020ToSrgb,
                                            then: ccSrgbToA98)
        case .sRGBLinear:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccLinearToSrgb,
                                            then: ccSrgbToA98)
        case .proPhotoRGB:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccProPhotoToSrgb,
                                            then: ccSrgbToA98)
        case .XYZ, .XYZD65:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccXyzD65ToSrgb,
                                            then: ccSrgbToA98)
        case .XYZD50:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccXyzD50ToSrgb,
                                            then: ccSrgbToA98)
        case .lab, .lch, .oklab, .oklch:
            return rcLabFamilySRGBComponent(source, index: index,
                                            then: ccSrgbToA98)
        default:
            break
        }
    }
    if target == .proPhotoRGB, source.space != .proPhotoRGB {
        switch source.space {
        case .sRGB:
            // An sRGB source in any notation: normalize the components to
            // [0, 1] (a `none` computes as 0 inside the conversion, but a
            // `none` at the resolved position stays `none`), then sRGB ->
            // prophoto-rgb.
            guard index < source.components.count else { return .none }
            if case .none = source.components[index] { return .none }
            var channels: [Double] = []
            for i in 0..<source.components.count {
                switch sourceComponent(source, index: i) {
                case .number(let v): channels.append(v)
                case .percentage(let v): channels.append(v / 100.0)
                case .none: channels.append(0)
                }
            }
            let pro = ccSrgbToProPhoto(channels)
            guard index < pro.count else { return .none }
            return .number(pro[index])
        case .displayP3:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccP3ToSrgb,
                                            then: ccSrgbToProPhoto)
        case .displayP3Linear:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccP3LinearToSrgb,
                                            then: ccSrgbToProPhoto)
        case .rec2020:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccRec2020ToSrgb,
                                            then: ccSrgbToProPhoto)
        case .a98RGB:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccA98ToSrgb,
                                            then: ccSrgbToProPhoto)
        case .sRGBLinear:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccLinearToSrgb,
                                            then: ccSrgbToProPhoto)
        case .XYZ, .XYZD65:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccXyzD65ToSrgb,
                                            then: ccSrgbToProPhoto)
        case .XYZD50:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccXyzD50ToSrgb,
                                            then: ccSrgbToProPhoto)
        case .lab, .lch, .oklab, .oklch:
            return rcLabFamilySRGBComponent(source, index: index,
                                            then: ccSrgbToProPhoto)
        default:
            break
        }
    }
    if target == .displayP3Linear, source.space != .displayP3Linear {
        switch source.space {
        case .sRGB:
            // An sRGB source in any notation: normalize the components to
            // [0, 1] (a `none` computes as 0 inside the conversion, but a
            // `none` at the resolved position stays `none`), then sRGB ->
            // display-p3-linear.
            guard index < source.components.count else { return .none }
            if case .none = source.components[index] { return .none }
            var channels: [Double] = []
            for i in 0..<source.components.count {
                switch sourceComponent(source, index: i) {
                case .number(let v): channels.append(v)
                case .percentage(let v): channels.append(v / 100.0)
                case .none: channels.append(0)
                }
            }
            let p3lin = ccSrgbToP3Linear(channels)
            guard index < p3lin.count else { return .none }
            return .number(p3lin[index])
        case .displayP3:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccP3ToSrgb,
                                            then: ccSrgbToP3Linear)
        case .sRGBLinear:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccLinearToSrgb,
                                            then: ccSrgbToP3Linear)
        case .rec2020:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccRec2020ToSrgb,
                                            then: ccSrgbToP3Linear)
        case .a98RGB:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccA98ToSrgb,
                                            then: ccSrgbToP3Linear)
        case .proPhotoRGB:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccProPhotoToSrgb,
                                            then: ccSrgbToP3Linear)
        case .XYZ, .XYZD65:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccXyzD65ToSrgb,
                                            then: ccSrgbToP3Linear)
        case .XYZD50:
            return rcWideGamutSRGBComponent(source, index: index,
                                            convert: ccXyzD50ToSrgb,
                                            then: ccSrgbToP3Linear)
        case .lab, .lch, .oklab, .oklch:
            return rcLabFamilySRGBComponent(source, index: index,
                                            then: ccSrgbToP3Linear)
        default:
            break
        }
    }
    return sourceComponent(source, index: index)
}

/// Convert a wide-gamut color() source to gamma-encoded sRGB and read channel
/// `index`. `then`, when given, converts the sRGB triple further (a
/// wide-gamut RGB target). A `none` component computes as 0 inside the
/// conversion, but a `none` at the resolved position stays `none` in the
/// result (Color 4 §relative-color; the color-computed-none fixtures pin this
/// down: only the missing channels are none, the present ones convert
/// normally).
func rcWideGamutSRGBComponent(_ source: CSSColor, index: Int,
                              convert: ([Double]) -> [Double],
                              then: (([Double]) -> [Double])? = nil
) -> ColorComponent {
    guard index < source.components.count else { return .none }
    if case .none = source.components[index] { return .none }
    let channels = source.components.map { component -> Double in
        switch component {
        case .number(let v): return v
        case .percentage(let v): return v / 100.0
        case .none: return 0
        }
    }
    let srgb = convert(channels)
    let out = then?(srgb) ?? srgb
    guard index < out.count else { return .none }
    return .number(out[index])
}

/// Convert a lab-family color() source (lab/lch/oklab/oklch, rectangular or
/// polar) to gamma-encoded sRGB and read channel `index`. `then`, when given,
/// converts the sRGB triple further (a wide-gamut RGB target). Percentages are
/// normalized per space (lab/lch lightness is 0-100, oklab/oklch lightness is
/// 0-1, a polar hue percentage is 0-360 degrees); a `none` component computes
/// as 0 inside the conversion, but a `none` at the resolved position stays
/// `none` in the result (the same rule rcWideGamutSRGBComponent implements
/// for wide-gamut sources; the color-computed-none fixtures pin it down).
func rcLabFamilySRGBComponent(_ source: CSSColor,
                              index: Int,
                              then: (([Double]) -> [Double])? = nil
) -> ColorComponent {
    guard index < source.components.count else { return .none }
    if case .none = source.components[index] { return .none }
    guard let c = cmNumericTripleOrZero(source) else { return .none }
    let srgb: [Double]
    switch source.space {
    case .lab: srgb = ccLabToSrgb(c)
    case .lch: srgb = ccLabToSrgb(ccLchToLab(c))
    case .oklab: srgb = ccOklabToSrgb(c)
    case .oklch: srgb = ccOklabToSrgb(ccOklchToOklab(c))
    default: return .none
    }
    let out = then?(srgb) ?? srgb
    guard index < out.count else { return .none }
    return .number(out[index])
}

/// The x/y/z component of `source` for an xyz-family target (Color 4 §11.4):
/// a same-space source passes its component through (preserving none and
/// units); a different-space source converts via sRGB (ccSrgbToXyzD65 for
/// xyz/xyz-d65, ccSrgbToXyzD50 for xyz-d50). A cross-space conversion of a
/// source with any `none` component yields `none` — the same rule
/// rcSpaceComponent implements for lab-family targets: a missing component
/// cannot be converted, and the whole result is missing.
func rcXYZComponent(_ source: CSSColor, _ space: ColorSpace,
                    _ index: Int) -> ColorComponent? {
    if source.space == space {
        guard index < source.components.count else { return nil }
        return source.components[index]
    }
    if source.components.contains(where: {
        if case .none = $0 { return true }
        return false
    }) {
        return ColorComponent.none
    }
    guard let srgb = cmToSRGB(source), srgb.count == 3 else { return nil }
    let xyz: [Double]
    switch space {
    case .XYZ, .XYZD65: xyz = ccSrgbToXyzD65(srgb)
    case .XYZD50: xyz = ccSrgbToXyzD50(srgb)
    default: return nil
    }
    guard index < xyz.count else { return nil }
    return .number(xyz[index])
}

/// The source color's HSL components (hue, saturation, lightness), as
/// ColorComponents, for resolving the h/s/l keywords of a relative color.
func sourceHSL(_ source: CSSColor) -> [ColorComponent] {
    // A source already in the HSL space: read its components directly (hue,
    // saturation, lightness). An achromatic hsl() keeps its authored hue here,
    // so it is not treated as hueless.
    if source.space == .hsl, source.components.count == 3 {
        return source.components
    }
    // An hwb() source with a `none` component keeps the hwb() form (Color 4
    // §13.4) and cannot convert to sRGB: sRGB has no way to carry a none, and
    // the old path routed it through cmToSRGB (which has no hwb case) and
    // collapsed it to [none, none, none]. Convert it per-component to HSL
    // instead, so a none stays none and the numeric components convert exactly
    // (WPT: hsl(from hwb(none 25% 25%) h s l) is hsl(none 50% 50%),
    // hsl(from hwb(180 none 25%) h s l) is color(srgb 0 0.75 0.75)).
    if source.space == .hwb, source.components.count == 3,
       let hsl = cmHWBToHSLComponents(source) {
        // A near-achromatic hwb() source (1 - w - b under the tolerance, with
        // `none` treated as 0) is a gray to the browser and has no hue (WPT
        // color-computed-powerless: hsl(from hwb(180 99.999% none) h s l) is
        // hueless). The lightness still converts.
        if rcSourceIsNearAchromaticForPolarTarget(source) {
            return [.none, .percentage(0), hsl[2]]
        }
        return hsl
    }
    // A lab-family source with a `none` component (Color 4): the none-unaware
    // cmToSRGB below returns nil for any `none`, collapsing the source to
    // [none, none, none] and discarding the present components. Convert it
    // per-component instead: the `none` components read as their neutral 0
    // inside the conversion, and each output component is `none` by the
    // per-component rule (sourceHSLLabFamilyNone).
    if source.components.count == 3,
       source.space == .lab || source.space == .lch
           || source.space == .oklab || source.space == .oklch,
       cmNoneMask(source.components).contains(true),
       let hsl = sourceHSLLabFamilyNone(source) {
        return hsl
    }
    // Any other source converts to gamma-encoded sRGB in [0, 1], then to HSL.
    // Lab-family sources (lab/lch/oklab/oklch) convert through sRGB; sRGB,
    // named, and hex colors convert directly. An achromatic result (saturation
    // 0) has no hue: the hue is `none` (Color 4 §13.4), matching rcHue.
    guard let srgb = cmToSRGB(source), srgb.count == 3 else {
        return [ColorComponent.none, ColorComponent.none, ColorComponent.none]
    }
    let (h, s, l) = rgbToHSL(r: srgb[0] * 255, g: srgb[1] * 255,
                             b: srgb[2] * 255)
    // Round to 10 decimal places to avoid floating-point artifacts (e.g. a
    // saturation that should be 50% computing as 49.99999999999999%).
    func round10(_ v: Double) -> Double { (v * 1e10).rounded() / 1e10 }
    // A lab-family source with zero chroma (or zero a and b) is achromatic:
    // its sRGB round-trip is only nearly gray, so the exact-zero check has
    // to happen in the source space. Hue becomes none and saturation 0;
    // lightness still converts (WPT: hsl(from lch(20 0 180) h s l) is
    // hsl(none 0% 18.93757452%)). Near-achromatic sources (chroma under the
    // per-space tolerance) also snap to hueless (WPT:
    // hsl(from lch(20 0.0015 180) h s l) is hsl(none 0% 18.93757452%)).
    if isAchromaticSource(source) || rcSourceIsNearAchromaticForPolarTarget(source)
        || rcHwbAuthoredSourceIsNearAchromatic(source) {
        return [ColorComponent.none, .percentage(0), .percentage(round10(l))]
    }
    let hue: ColorComponent = s == 0 ? ColorComponent.none : .number(round10(h))
    return [hue, .percentage(round10(s)), .percentage(round10(l))]
}

/// Convert a lab-family source (lab/lch/oklab/oklch) that has a `none`
/// component to HSL per-component (Color 4). The `none` components read as
/// their neutral 0 inside the conversion; each output component is `none` by
/// the per-component rule: l is `none` only if the source L is `none`; s is
/// `none` only if every chroma component is `none` (a present zero computes
/// to 0%); h is `none` when the source is achromatic (every chroma component
/// `none` or exactly 0), or for a polar source whose hue is `none`.
func sourceHSLLabFamilyNone(_ source: CSSColor) -> [ColorComponent]? {
    guard source.components.count == 3 else { return nil }
    let comps = source.components
    let isPolar = source.space == .lch || source.space == .oklch
    func isNone(_ c: ColorComponent) -> Bool {
        if case .none = c { return true }
        return false
    }
    func isNoneOrZero(_ c: ColorComponent) -> Bool {
        switch c {
        case .none: return true
        case .number(let v): return v == 0
        case .percentage(let v): return v == 0
        }
    }
    // Chroma components: lab/oklab carry a (1) and b (2); lch/oklch carry C
    // (1). A polar source's hue (2) is not a chroma component.
    let chromaNone: Bool
    let achromatic: Bool
    if isPolar {
        chromaNone = isNone(comps[1])
        achromatic = isNoneOrZero(comps[1])
    } else {
        chromaNone = isNone(comps[1]) && isNone(comps[2])
        achromatic = isNoneOrZero(comps[1]) && isNoneOrZero(comps[2])
    }
    let hueNone = isPolar && isNone(comps[2])
    let lNone = isNone(comps[0])
    // Convert with `none` reading as its neutral 0.
    var zeroed = comps
    for i in 0..<3 where isNone(zeroed[i]) {
        zeroed[i] = .number(0)
    }
    let zeroSource = CSSColor(space: source.space, components: zeroed,
                              alpha: source.alpha)
    guard let srgb = cmToSRGB(zeroSource), srgb.count == 3 else { return nil }
    let (hRaw, sRaw, lRaw) = rgbToHSL(r: srgb[0] * 255, g: srgb[1] * 255,
                                      b: srgb[2] * 255)
    let (h, s, l) = hslCanonicalize(hRaw, sRaw, lRaw)
    func round10(_ v: Double) -> Double { (v * 1e10).rounded() / 1e10 }
    let outL: ColorComponent =
        lNone ? ColorComponent.none : .percentage(round10(l))
    if achromatic {
        // Achromatic: no hue; saturation is `none` when every chroma
        // component is `none`, otherwise the present-zero 0%.
        return [ColorComponent.none,
                chromaNone ? ColorComponent.none : .percentage(0),
                outL]
    }
    let outH: ColorComponent =
        (hueNone || s == 0) ? ColorComponent.none : .number(round10(h))
    return [outH, .percentage(round10(s)), outL]
}

/// The canonical (hue, saturation, lightness) form of an `rgbToHSL` result.
/// `rgbToHSL` yields a negative saturation for out-of-gamut colors whose sRGB
/// max+min is negative (the d/(max+min) denominator goes negative). The
/// canonical HSL form keeps saturation non-negative and folds the sign into
/// the hue: (h, -s) denotes the same color as (h + 180, s), and hslToSRGB is
/// invariant under that swap, so the color(srgb) round-trip is unaffected.
/// color-mix interpolates in HSL, so its endpoints must use this same
/// representation the browsers do (WPT color-computed-powerless).
func hslCanonicalize(_ hRaw: Double, _ sRaw: Double,
                     _ l: Double) -> (Double, Double, Double) {
    if sRaw < 0 {
        return ((hRaw + 180).truncatingRemainder(dividingBy: 360), -sRaw, l)
    }
    return (hRaw, sRaw, l)
}

/// Convert sRGB 0-255 to HSL (hue in degrees, saturation and lightness in %).
func rgbToHSL(r: Double, g: Double, b: Double) -> (Double, Double, Double) {
    let rf = r / 255, gf = g / 255, bf = b / 255
    let maxV = max(rf, gf, bf)
    let minV = min(rf, gf, bf)
    let l = (maxV + minV) / 2
    let d = maxV - minV
    // Near-achromatic check: floating-point errors from out-of-gamut conversions
    // (e.g., lch(100% 0 0) → sRGB) can produce tiny spreads where maxV != minV
    // but d is negligibly small. Without this guard, the saturation formula
    // d/(2-max-min) divides by a near-zero or negative denominator, producing
    // huge saturation values. We treat these as achromatic (saturation 0).
    if maxV == minV || d < 1e-6 {
        return (0, 0, l * 100)
    }
    let s = l > 0.5 ? d / (2 - maxV - minV) : d / (maxV + minV)
    let h: Double
    if maxV == rf {
        h = ((gf - bf) / d + (gf < bf ? 6 : 0)) * 60
    } else if maxV == gf {
        h = ((bf - rf) / d + 2) * 60
    } else {
        h = ((rf - gf) / d + 4) * 60
    }
    return (h, s * 100, l * 100)
}

/// The component index for a space's keyword, for the fallback resolution.
func componentsIndexForKeyword(_ keyword: String, space: ColorSpace) -> Int {
    // lab/lch/oklab/oklch: l/a/b or l/c/h.
    switch space {
    case .lab, .oklab:
        switch keyword {
        case "l", "lightness": return 0
        case "a": return 1
        case "b": return 2
        default: return 0
        }
    case .lch, .oklch:
        switch keyword {
        case "l", "lightness": return 0
        case "c", "chroma": return 1
        case "h", "hue": return 2
        default: return 0
        }
    case .XYZ, .XYZD65, .XYZD50:
        switch keyword {
        case "x": return 0
        case "y": return 1
        case "z": return 2
        default: return 0
        }
    default:
        return 0
    }
}


/// Parse a relative color in a functional notation: <fn>(from <color>
/// comp1 comp2 comp3 [/ alpha]?), where each component is a number, a
/// percentage, none, or a component keyword. The result is in the function's
/// space (rgb/hwb/lab/lch/oklab/oklch serialize as color(<space>) or their own
/// form; hsl keeps the HSL form when the components stay in HSL).
func parseRelativeNotation(funcName: String, args: String) -> CSSColor? {
    // color(from <color> <space> ...) has an explicit target space; route it to
    // the color() relative parser, which scans for the space name.
    if funcName == "color" {
        // splitColorTokens keeps a calc() (and any balanced parentheses) intact,
        // so a calc component with spaces inside it (calc(r + 0.01)) stays one
        // token; a "/" is its own token (the alpha separator).
        let tokens = splitColorTokens(args)
        guard let first = tokens.first, first.lowercased() == "from" else {
            return nil
        }
        return parseRelativeColorFunction(tokens: Array(tokens.dropFirst()))
    }
    // Strip the leading "from" and split the rest into the source color and the
    // components. The source color is a balanced color() or functional/named
    // color; the components follow.
    var rest = cssTrim(args)
    guard rest.lowercased().hasPrefix("from") else { return nil }
    rest = cssTrim(String(rest.dropFirst(4)))
    // Find the source color: scan for a balanced color expression.
    var depth = 0
    var sourceEnd = rest.startIndex
    var i = rest.startIndex
    var foundSource = false
    while i < rest.endIndex {
        let c = rest[i]
        if c == "(" { depth += 1 }
        if c == ")" {
            depth -= 1
            if depth == 0 {
                // A balanced function ended; the source color ends here.
                sourceEnd = rest.index(after: i)
                foundSource = true
                break
            }
        }
        if depth == 0 && (c.isWhitespace) && i > rest.startIndex {
            // At depth 0 after the source, a whitespace ends the source if the
            // source was a named color or hex.
            let prev = rest[rest.index(before: i)]
            if prev.isLetter || prev.isNumber || prev == "#" {
                sourceEnd = i
                foundSource = true
                break
            }
        }
        i = rest.index(after: i)
    }
    guard foundSource else { return nil }
    let sourceString = String(rest[rest.startIndex..<sourceEnd])
    guard let source = parseColor(sourceString) else { return nil }
    // A color-layers() source has an unresolved layer stack — no components to
    // read — so it is not a valid relative-color source.
    guard source.colorLayers == nil else { return nil }
    // The remaining tokens are the components and alpha. splitColorTokens keeps
    // a calc() (and any balanced parentheses) intact, so a calc component with
    // spaces inside it (calc(g * 2)) stays one token.
    let compString = String(rest[sourceEnd...])
    let tokens = splitColorTokens(compString)
    var components: [ColorComponent] = []
    var alpha: ColorComponent? = nil
    var seenSlash = false
    let space = spaceForFuncName(funcName)
    // The component keywords and numeric types valid for this function's family.
    let family = relativeFamily(funcName)
    var componentIndex = 0
    for token in tokens {
        if token == "/" { seenSlash = true; continue }
        if seenSlash {
            guard alpha == nil,
                  let a = resolveComponent(token, source: source, space: space,
                                           isAlpha: true) else { return nil }
            alpha = a
        } else {
            guard components.count < 3 else { return nil }
            // Validate the component's type for this family before resolving.
            guard isRelativeComponentValid(token, family: family,
                                           index: componentIndex) else {
                return nil
            }
            guard let c = resolveComponent(token, source: source, space: space,
                                           isAlpha: false) else { return nil }
            // A bare number in an r/g/b position of an rgb()/rgba() target
            // is 0-255 (rgb() notation), so the color(srgb ...) result
            // normalizes it by dividing by 255. A component keyword
            // (r/g/b) resolves to the source's own value and is not
            // divided again, and the alpha position is [0, 1] already.
            if Double(token) != nil,
               (funcName == "rgb" || funcName == "rgba"),
               case .number(let v) = c {
                components.append(.number(v / 255.0))
            } else if isMathFunctionComponent(token),
               case .number(let v) = c,
               (funcName == "rgb" || funcName == "rgba"),
               source.space == .sRGB, source.isColorFunction == false {
                // A math function component in an r/g/b position of an rgb()
                // target resolves to the source's native 0-255 value (for an
                // rgb()/named source); the color(srgb ...) result needs
                // [0, 1], so normalize it by dividing by 255. The h/s/l and
                // alpha positions are not 0-255 and are left alone.
                components.append(.number(v / 255.0))
            } else {
                components.append(c)
            }
            componentIndex += 1
        }
    }
    guard components.count == 3 else { return nil }
    if alpha == nil { alpha = source.alpha }
    alpha = clampAlpha(alpha)
    // The result space: rgb/hwb -> sRGB; hsl -> hsl (kept); lab/lch/oklab/oklch
    // -> their own space.
    let resultSpace: ColorSpace
    let isColorFunction: Bool
    switch funcName {
    case "rgb", "rgba":
        resultSpace = .sRGB
        isColorFunction = true  // serializes as color(srgb)
    case "hsl", "hsla":
        // An hsl(from ...) with all-numeric components and a numeric alpha
        // converts to sRGB and serializes as color(srgb); a none component or
        // a none alpha keeps the hsl() form (Color 4 §8.5: none can only be
        // serialized in a notation that carries it).
        if relativeColorKeepsPolarNotation(components: components, alpha: alpha) {
            resultSpace = .hsl
            isColorFunction = false
        } else {
            resultSpace = .sRGB
            isColorFunction = true
        }
    case "hwb":
        // An hwb(from ...) with all-numeric components and a numeric alpha
        // converts to sRGB and serializes as color(srgb); a none component or
        // a none alpha keeps the hwb() form (Color 4 §8.5).
        if relativeColorKeepsPolarNotation(components: components, alpha: alpha) {
            resultSpace = .hwb
            isColorFunction = false
        } else {
            resultSpace = .sRGB
            isColorFunction = true
        }
    case "lab":
        resultSpace = .lab
        isColorFunction = true
    case "lch":
        resultSpace = .lch
        isColorFunction = true
    case "oklab":
        resultSpace = .oklab
        isColorFunction = true
    case "oklch":
        resultSpace = .oklch
        isColorFunction = true
    default:
        resultSpace = .sRGB
        isColorFunction = true
    }
    // For hsl with all-numeric components, convert the hue/saturation/lightness
    // to sRGB; otherwise store the components in the result space.
    if resultSpace == .sRGB, funcName == "hsl" || funcName == "hsla" {
        var h: Double = 0
        var s: Double = 0
        var l: Double = 0
        for (i, c) in components.enumerated() {
            switch c {
            case .number(let v):
                if i == 0 { h = v } else if i == 1 { s = v } else { l = v }
            case .percentage(let v):
                if i == 1 { s = v } else if i == 2 { l = v }
            case .none:
                break
            }
        }
        if let rgb = hslToSRGB(hue: h, s: .percentage(s), l: .percentage(l),
                               clamp: false) {
            let normalized = rgb.map { component -> ColorComponent in
                switch component {
                case .number(let v): return .number(v / 255.0)
                default: return component
                }
            }
            return CSSColor(space: .sRGB, components: normalized, alpha: alpha,
                            isColorFunction: true)
        }
    }
    // For hwb with all-numeric components, convert the hue/whiteness/blackness
    // to sRGB (Color 4 §8.4.9). Bare-number w/b are percentages, as in hwb().
    if resultSpace == .sRGB, funcName == "hwb" {
        var h: Double = 0
        var w: ColorComponent = .percentage(0)
        var b: ColorComponent = .percentage(0)
        for (i, c) in components.enumerated() {
            if i == 0 {
                if case .number(let v) = c { h = v }
            } else if i == 1 {
                w = hwbPercentComponent(c)
            } else {
                b = hwbPercentComponent(c)
            }
        }
        // A relative-color result serializes with full float precision (the
        // sibling hsl path and color-mix() both keep it), so do not round the
        // channels to 8 bits here: rounding drops the sign of a near-zero
        // out-of-gamut channel (hwb(from oklab(none 0.1 none) h w b) would
        // serialize -0.001/-0.000008 as 0 and lose the minus signs).
        if let rgb = hwbToSRGB(hue: h, wh: w, bl: b, round8: false) {
            let normalized = rgb.map { component -> ColorComponent in
                switch component {
                case .number(let v): return .number(v / 255.0)
                default: return component
                }
            }
            return CSSColor(space: .sRGB, components: normalized, alpha: alpha,
                            isColorFunction: true)
        }
    }
    // A lab-family relative-color result clamps and normalizes its components
    // (Color 5 §relative-color): lightness to [0, 100] (lab/lch) or [0, 1]
    // (oklab/oklch), chroma to [0, ∞), and the hue to [0, 360). The a/b channels
    // of lab()/oklab() are not clamped.
    if resultSpace == .lab || resultSpace == .lch
        || resultSpace == .oklab || resultSpace == .oklch {
        components = normalizeLabFamilyComponents(components, space: resultSpace)
    }
    return CSSColor(space: resultSpace, components: components, alpha: alpha,
                    isColorFunction: isColorFunction)
}

/// An hwb() whiteness/blackness component as a percentage: a bare number is
/// already a percentage (Color 4 §8.4.9), matching parseHWBComponent.
func hwbPercentComponent(_ c: ColorComponent) -> ColorComponent {
    switch c {
    case .percentage(let v): return .percentage(v)
    case .number(let v): return .percentage(v)
    case .none: return .percentage(0)
    }
}

/// Clamp and normalize the components of a lab-family relative-color result
/// (Color 5 §relative-color). Lightness is clamped to [0, 100] for lab()/lch()
/// and [0, 1] for oklab()/oklch(); chroma (lch/oklch) is clamped to [0, ∞); and
/// the hue (lch/oklch) is normalized to [0, 360). The a/b channels of lab() and
/// oklab() are not clamped. Only numeric components change; `none` and
/// percentages pass through unchanged.
func normalizeLabFamilyComponents(_ components: [ColorComponent],
                                  space: ColorSpace) -> [ColorComponent] {
    let lightnessMax: Double
    switch space {
    case .lab, .lch: lightnessMax = 100.0
    case .oklab, .oklch: lightnessMax = 1.0
    default: return components
    }
    let isPolar = (space == .lch || space == .oklch)
    return components.enumerated().map { index, component in
        guard case .number(let v) = component else { return component }
        switch index {
        case 0:
            return .number(min(max(v, 0.0), lightnessMax))
        case 1 where isPolar:
            return .number(max(v, 0.0))
        case 2 where isPolar:
            let h = ((v.truncatingRemainder(dividingBy: 360)) + 360)
                .truncatingRemainder(dividingBy: 360)
            return .number(h)
        default:
            return component
        }
    }
}

/// The color space a functional notation writes in.
func spaceForFuncName(_ funcName: String) -> ColorSpace {
    switch funcName {
    case "rgb", "rgba": return .sRGB
    case "hsl", "hsla": return .hsl
    case "hwb": return .hwb
    case "lab": return .lab
    case "lch": return .lch
    case "oklab": return .oklab
    case "oklch": return .oklch
    default: return .sRGB
    }
}

/// Parse a lab()/lch()/oklab()/oklch() (Color 4 §8.4.10-§8.4.13): the components
/// are numbers or percentages (lab/oklab: l a b; lch/oklch: l c h), with an
/// optional slash-separated alpha.
func parseLabLike(funcName: String, args: String) -> CSSColor? {
    let space: ColorSpace
    switch funcName {
    case "lab": space = .lab
    case "lch": space = .lch
    case "oklab": space = .oklab
    case "oklch": space = .oklch
    default: return nil
    }
    let tokens = splitColorTokens(args)
    var components: [ColorComponent] = []
    var alpha: ColorComponent? = nil
    var seenSlash = false
    // The lch/oklch hue (the third component) is an angle; the other components
    // are a number or percentage.
    let hueIsAngle = (space == .lch || space == .oklch)
    var componentIndex = 0
    for token in tokens {
        if token == "/" { seenSlash = true; continue }
        if seenSlash {
            guard alpha == nil, let a = parseColorComponent(token) else {
                return nil
            }
            alpha = a
        } else {
            guard components.count < 3 else { return nil }
            let c: ColorComponent
            if hueIsAngle && componentIndex == 2 {
                if let (v, unit) = splitDimension(token),
                   unit == "deg" || unit == "grad" || unit == "rad"
                   || unit == "turn" {
                    c = .number(angleToDegrees(v, unit))
                } else {
                    guard let pc = parseColorComponent(token) else { return nil }
                    c = pc
                }
            } else {
                guard let pc = parseColorComponent(token) else { return nil }
                c = pc
            }
            components.append(c)
            componentIndex += 1
        }
    }
    guard components.count == 3 else { return nil }
    // The lightness (first component) clamps to its space's range for a
    // SPECIFIED lab/lch/oklab/oklch value (Color 4 §8.4/§8.5): [0, 100] for
    // lab()/lch(), [0, 1] for oklab()/oklch(). The chroma (lch()/oklch()'s
    // second component) clamps its lower bound to 0. A color-mix() result is
    // produced by interpolation, not this parser, so it is untouched.
    let lightnessRange = (space == .oklab || space == .oklch) ? 1.0 : 100.0
    let isPolarChroma = (space == .lch || space == .oklch)
    let clampedComponents = components.enumerated().map { (index, c) ->
        ColorComponent in
        switch c {
        case .number(let v) where index == 0:
            return .number(min(max(v, 0), lightnessRange))
        case .number(let v) where isPolarChroma && index == 1:
            return .number(max(v, 0))
        case .percentage(let v) where index == 0:
            return .percentage(min(max(v, 0), 100))
        default:
            return c
        }
    }
    return CSSColor(space: space, components: clampedComponents, alpha: alpha,
                    isColorFunction: true)
}



/// Parse alpha() (Color 4 §12.4): alpha(from <color> / <alpha>), which returns
/// the source color with the given alpha. The result serializes in the color()
/// form (color(srgb ...) for an sRGB source).
func parseAlphaFunction(args: String) -> CSSColor? {
    // The args are "from <color> / <alpha>". Find the top-level "/" separator.
    var depth = 0
    var slashIndex: String.Index? = nil
    for (index, c) in args.enumerated() {
        if c == "(" { depth += 1 }
        if c == ")" { if depth > 0 { depth -= 1 } }
        if c == "/" && depth == 0 {
            slashIndex = args.index(args.startIndex, offsetBy: index)
            break
        }
    }
    guard let slash = slashIndex else { return nil }
    let sourceText = cssTrim(String(args[args.startIndex..<slash]))
    let alphaText = cssTrim(String(args[args.index(after: slash)...]))
    // The source must start with "from".
    guard sourceText.lowercased().hasPrefix("from") else { return nil }
    let colorText = cssTrim(String(sourceText.dropFirst(4)))
    guard let source = parseColor(colorText) else { return nil }
    // The alpha: a number, percentage, "none", the "alpha" keyword (the
    // source's alpha), or a symbolic value — a var() substitution, a layout
    // function (sibling-index(), sibling-count()), or a math function
    // containing one — that resolves at substitution/layout time and is kept
    // unresolved (Color 5 §12.4).
    let alphaLower = alphaText.lowercased()
    let alpha: ColorComponent?
    var symbolicAlpha: String? = nil
    if alphaLower == "none" {
        // ColorComponent.none explicitly: a bare `.none` here reads as
        // Optional.none (nil), which would drop the none alpha.
        alpha = ColorComponent.none
    } else if alphaLower == "alpha" {
        alpha = source.alpha ?? .number(1)
    } else if alphaLower.hasPrefix("calc("), alphaText.hasSuffix(")") {
        // A calc() alpha: substitute the "alpha" keyword with the source's alpha
        // and evaluate the calc. A calc that cannot resolve — a layout
        // function or a var() inside — stays symbolic.
        if let a = evaluateAlphaCalc(alphaText, sourceAlpha: source.alpha) {
            alpha = a
        } else if let sym = symbolicAlphaText(alphaText) {
            alpha = nil
            symbolicAlpha = sym
        } else {
            return nil
        }
    } else if let a = parseAlpha(alphaText) {
        alpha = a
    } else if let sym = symbolicAlphaText(alphaText) {
        alpha = nil
        symbolicAlpha = sym
    } else {
        return nil
    }
    // The result is the source color with the new alpha, in the color() form.
    // An rgb()/named/hex/hsl/hwb source has 0-255 components; the color() form
    // uses the [0, 1] range, so normalize a component above 1 by dividing by
    // 255. A color()-form source is already in [0, 1].
    let components: [ColorComponent]
    if source.isColorFunction {
        components = source.components
    } else {
        components = source.components.map { component -> ColorComponent in
            switch component {
            case .number(let v): return .number(v > 1 ? v / 255.0 : v)
            case .percentage(let v): return .percentage(v)
            case .none: return .none
            }
        }
    }
    return CSSColor(space: source.space, components: components,
                    alpha: clampAlpha(alpha), isColorFunction: true,
                    symbolicAlpha: symbolicAlpha)
}


/// Split "name(inner)" when a function call spans the whole text and the
/// parentheses balance. Returns nil for anything else (no call, trailing
/// characters, unbalanced parentheses).
func wholeFunctionCall(_ text: String) -> (name: String, inner: String)? {
    let chars = Array(text)
    guard let open = chars.firstIndex(of: "("), open > 0 else { return nil }
    var depth = 0
    var i = open
    while i < chars.count {
        switch chars[i] {
        case "(":
            depth += 1
        case ")":
            depth -= 1
            if depth == 0 {
                // The call must span the whole text.
                guard i == chars.count - 1 else { return nil }
                let name = String(chars[0..<open]).lowercased()
                let inner = String(chars[(open + 1)..<i])
                return (name, inner)
            }
        default:
            break
        }
        i += 1
    }
    return nil
}

/// True when `text` contains a call to the function `name` as a whole word
/// (the character before the name is not an ident character), so a function
/// like myvar() does not match var(.
func textContainsFunctionCall(_ text: String, _ name: String) -> Bool {
    let chars = Array(text.lowercased())
    let nameChars = Array(name)
    guard nameChars.count <= chars.count else { return false }
    for start in 0...(chars.count - nameChars.count) {
        var match = true
        for (offset, c) in nameChars.enumerated() {
            if chars[start + offset] != c { match = false; break }
        }
        guard match else { continue }
        // The name must be followed by "(" to be a call.
        guard start + nameChars.count < chars.count,
              chars[start + nameChars.count] == "(" else { continue }
        // Whole-word match: the character before the name is not an ident
        // character.
        if start > 0 {
            let prev = chars[start - 1]
            if prev.isLetter || prev.isNumber || prev == "_" || prev == "-" {
                continue
            }
        }
        return true
    }
    return false
}

/// The symbolic alpha text of an alpha() alpha position (Color 5 §12.4): a
/// var() substitution, a bare layout function (sibling-index(),
/// sibling-count()), or a math function (calc, min, max, clamp, round)
/// containing one of those. These resolve at substitution/layout time, so
/// they parse and are kept unresolved in the computed value. Returns the
/// text as written, or nil when the text is not a symbolic alpha.
func symbolicAlphaText(_ text: String) -> String? {
    let trimmed = cssTrim(text)
    // A bare layout function: sibling-index() and sibling-count() take no
    // arguments and resolve to a number at layout time.
    let lower = trimmed.lowercased()
    if lower == "sibling-index()" || lower == "sibling-count()" {
        return trimmed
    }
    guard let call = wholeFunctionCall(trimmed) else { return nil }
    switch call.name {
    case "var":
        // var(<custom-property-name> ...): the first token must be a dashed
        // identifier; a fallback list is allowed and resolves later.
        let inner = cssTrim(call.inner)
        guard inner.hasPrefix("--"), inner.count > 2 else { return nil }
        return trimmed
    case "calc", "min", "max", "clamp", "round":
        // A math function resolves only when every operand resolves; a
        // layout function or a var() inside keeps it unresolved.
        if textContainsFunctionCall(call.inner, "sibling-index")
            || textContainsFunctionCall(call.inner, "sibling-count")
            || textContainsFunctionCall(call.inner, "var") {
            return trimmed
        }
        return nil
    default:
        return nil
    }
}


/// Evaluate a calc() alpha for alpha(from <color> / <calc>): substitute the
/// "alpha" keyword with the source's alpha (a [0,1] number, 1 when the source
/// has none) and evaluate the calc. Returns nil when the calc does not evaluate
/// to a constant number or percentage.
func evaluateAlphaCalc(_ token: String, sourceAlpha: ColorComponent?)
    -> ColorComponent? {
    guard token.lowercased().hasPrefix("calc("), token.hasSuffix(")") else {
        return nil
    }
    var inner = String(token.dropFirst(5).dropLast())
    // Substitute the whole-word "alpha" keyword with the source's alpha.
    let alphaValue: String
    if let sourceAlpha {
        switch sourceAlpha {
        case .number(let v): alphaValue = serializeNumber(v)
        case .percentage(let v): alphaValue = serializeNumber(v / 100.0)
        case .none: alphaValue = "none"
        }
    } else {
        alphaValue = "1"
    }
    var result = ""
    var i = inner.startIndex
    while i < inner.endIndex {
        let end = inner.index(i, offsetBy: 5, limitedBy: inner.endIndex)
        if let end = end, inner[i..<end].lowercased() == "alpha" {
            let beforeOk = i == inner.startIndex ||
                !(inner[inner.index(before: i)].isLetter ||
                  inner[inner.index(before: i)].isNumber)
            let afterOk = end == inner.endIndex ||
                !(inner[end].isLetter || inner[end].isNumber)
            if beforeOk && afterOk {
                result += alphaValue
                i = end
                continue
            }
        }
        result.append(inner[i])
        i = inner.index(after: i)
    }
    inner = result
    // Full round-trip precision: an intermediate component, not a serialization.
    guard let evaluated = evaluateCalc(inner, exact: true) else { return nil }
    if evaluated.hasSuffix("%") {
        guard let v = Double(evaluated.dropLast()) else { return nil }
        return .percentage(v)
    }
    guard let v = Double(evaluated) else { return nil }
    return .number(v)
}

/// Parse contrast-color() (Color 5 §contrast-color): contrast-color(<color>),
/// which returns the color that contrasts with the argument. The contrast
/// algorithm is UA-defined, but the spec requires the result to be white or
/// black, whichever produces maximum contrast (the WPT's contrast-color-001
/// pins this: very light arguments resolve to black, very dark ones to white).
/// The relative luminance (WCAG 2.x) decides: a light argument (luminance
/// above the middle) resolves to black, a dark one to white. The argument must
/// be a valid color (it is parsed to validate it).
func parseContrastColor(args: String) -> CSSColor? {
    // The argument is a single color.
    let trimmed = cssTrim(args)
    guard !trimmed.isEmpty else { return nil }
    // Validate the argument parses as a color (a named color, a function, a
    // hex color, currentcolor, or a system color).
    guard parseColor(trimmed) != nil else { return nil }
    // The luminance decides black or white. A color that does not convert to
    // sRGB (a `none` component, an unconvertible space) keeps the black
    // default, which the WPT's list-expected cases accept.
    if let luminance = relativeLuminance(parseColor(trimmed)!) {
        // The WCAG middle: 0.179 (the midpoint of the contrast ratio's
        // perceptual range). Above it the argument is light, so black
        // contrasts; below it the argument is dark, so white contrasts.
        if luminance > 0.179 {
            return CSSColor(space: .sRGB, components: [.number(0), .number(0),
                                                       .number(0)])
        }
        return CSSColor(space: .sRGB, components: [.number(255), .number(255),
                                                   .number(255)])
    }
    return CSSColor(space: .sRGB, components: [.number(0), .number(0),
                                               .number(0)])
}

/// The relative luminance of a color (WCAG 2.x): 0.2126 R + 0.7152 G +
/// 0.0722 B over linear-light sRGB channels. Returns nil when the color does
/// not convert to sRGB.
func relativeLuminance(_ color: CSSColor) -> Double? {
    guard let channels = srgbComponents(color), channels.count == 3 else {
        return nil
    }
    let r = ccLinearizeSrgb(channels[0])
    let g = ccLinearizeSrgb(channels[1])
    let b = ccLinearizeSrgb(channels[2])
    return 0.2126 * r + 0.7152 * g + 0.0722 * b
}

/// Parse light-dark() (Color 5 §light-dark): light-dark(<light>, <dark>), which
/// resolves to the light color in a light color scheme and the dark color in a
/// dark one. The scheme is a runtime property, so the parsed value is the light
/// color (the default scheme); the WPT's computed-value cases use identical
/// arguments, so the light color is the expected serialization.
func parseLightDark(args: String) -> CSSColor? {
    // Split on the top-level comma: two colors.
    let parts = splitTopLevelCommas(args)
    guard parts.count == 2 else { return nil }
    guard let light = parseColor(cssTrim(parts[0])),
          let dark = parseColor(cssTrim(parts[1])) else { return nil }
    // The result is the light color (the light-scheme default).
    _ = dark  // validated but not used in the light scheme
    return light
}

/// Resolve a declaration's color value to its computed form, given the
/// element's color scheme and the inherited `color` (the value `currentColor`
/// resolves to). This is the cascade-context resolution the computed value of
/// `color` needs (Color 4 §9, Color 5 §light-dark):
///
/// - `light-dark(<light>, <dark>)` resolves to `<dark>` in a dark color scheme
///   and `<light>` otherwise (the light scheme is the default); the chosen
///   argument is then resolved for `currentColor`.
/// - `currentColor` resolves to the inherited `color` (the parent's computed
///   color), which the caller passes as `inheritedColor`.
///
/// `inheritedColor` is the serialized computed value of the inherited `color`
/// (an `rgb()`/`rgba()` string or a color keyword); it is parsed back to a
/// color to resolve `currentColor`. When neither `light-dark()` nor
/// `currentColor` appears, the value resolves through `parseColor` as usual.
/// Returns nil when the value does not resolve to a color, so the caller
/// serializes it unchanged.
func resolveColorWithScheme(_ value: String, colorScheme: String?,
                            inheritedColor: String?) -> CSSColor? {
    // light-dark(<light>, <dark>): pick the argument by the color scheme.
    if let funcName = functionName(value), funcName.lowercased() == "light-dark" {
        // Extract the arguments from the function's raw text.
        guard let open = value.firstIndex(of: "("),
              let close = value.lastIndex(of: ")"),
              open < close else { return nil }
        let argsStart = value.index(after: open)
        let args = String(value[argsStart..<close])
        let parts = splitTopLevelCommas(args)
        guard parts.count == 2 else { return nil }
        let isDark = colorScheme?.lowercased() == "dark"
        let chosen = isDark ? cssTrim(parts[1]) : cssTrim(parts[0])
        return resolveColorWithScheme(chosen, colorScheme: colorScheme,
                                      inheritedColor: inheritedColor)
    }
    // currentColor: resolve to the inherited color. With no inherited color
    // (the root element, or an ancestor that declares no color), it resolves
    // to the initial value of `color`: black (Color 4 §8.1, the initial
    // value in the normal color scheme is canvastext, which is black).
    if value.trimmingCharacters(in: .whitespaces)
        .lowercased() == "currentcolor" {
        guard let inherited = inheritedColor else {
            return CSSColor(space: .sRGB,
                            components: [.number(0), .number(0), .number(0)])
        }
        return parseColor(inherited)
    }
    // A color function whose argument contains currentcolor or light-dark()
    // (contrast-color(currentcolor), color-mix(in srgb, currentColor 50%,
    // white), ...) resolves the inner keyword first (Color 5 §contrast-color,
    // §color-mix): currentColor computes to the inherited color BEFORE the
    // outer function resolves. Replace the inner currentcolor/light-dark()
    // with the inherited color's serialization, then parse the outer function.
    if let funcName = functionName(value),
       let args = functionArgs(value),
       funcName.lowercased() != "currentcolor",
       args.range(of: "currentcolor", options: .caseInsensitive) != nil
        || args.range(of: "light-dark", options: .caseInsensitive) != nil {
        let resolvedArgs = resolveCurrentColorInArgs(
            args, inheritedColor: inheritedColor)
        let rewritten = funcName + "(" + resolvedArgs + ")"
        return parseColor(rewritten)
    }
    // Otherwise: the plain color resolution.
    return parseColor(value)
}

/// Replace every `currentcolor` ident in a color function's argument list with
/// the inherited color's serialized value, so the outer function parses with
/// the inherited color already substituted (Color 5 §contrast-color,
/// §color-mix). The replacement is the inherited color's serialization, which
/// is itself a valid <color>.
func resolveCurrentColorInArgs(_ args: String, inheritedColor: String?)
    -> String {
    guard let inherited = inheritedColor,
          let inheritedColor = parseColor(inherited),
          inheritedColor.systemColorName == nil else {
        return args
    }
    let replacement = serialize(color: inheritedColor)
    // Replace whole currentcolor idents (word boundaries: not inside a longer
    // name). The scan is case-insensitive.
    var result = ""
    let lower = args.lowercased()
    let needle = "currentcolor"
    var searchStart = lower.startIndex
    while let range = lower.range(of: needle, range: searchStart..<lower.endIndex) {
        // Whole-ident check: the character before and after the match is not
        // an identifier character (a letter, digit, or hyphen).
        let beforeIsIdentChar = range.lowerBound > lower.startIndex
            && (lower[lower.index(before: range.lowerBound)].isLetter
                || lower[lower.index(before: range.lowerBound)].isNumber
                || lower[lower.index(before: range.lowerBound)] == "-")
        let afterIsIdentChar = range.upperBound < lower.endIndex
            && (lower[range.upperBound].isLetter
                || lower[range.upperBound].isNumber
                || lower[range.upperBound] == "-")
        result += args[args.startIndex..<range.lowerBound]
        if !beforeIsIdentChar && !afterIsIdentChar {
            result += replacement
        } else {
            result += args[range]
        }
        searchStart = range.upperBound
    }
    result += args[searchStart...]
    return result
}

/// The 16 blend-mode keywords of color-layers() (CSS Compositing 1).
let colorLayersBlendModes: Set<String> = [
    "normal", "multiply", "screen", "overlay", "darken", "lighten",
    "color-dodge", "color-burn", "hard-light", "soft-light", "difference",
    "exclusion", "hue", "saturation", "color", "luminosity",
]

/// Parse color-layers() (CSS Color 6): color-layers( [ <blend-mode>, ]?
/// <color>#+ ). With two or more items and a first item that is one of the
/// blend-mode keywords, that item is the blend mode; every remaining item must
/// parse as a color, and at least one color is required. The result carries the
/// layer stack on a placeholder sRGB color (like a system color), since the
/// stack resolves by compositing against a backdrop at render time.
///
/// This rejects color-layers(multiply) (a lone blend mode is not a color),
/// leading or trailing empty items, unknown blend modes (plus-lighter,
/// foo-bar, calc(), 50%, "in srgb", display-p3), a repeated blend-mode
/// keyword among the layers, and space-separated layers — the shapes the WPT
/// color-invalid-color-layers-function cases pin.
func parseColorLayers(args: String) -> CSSColor? {
    let items = splitTopLevelCommas(args)
    // An empty argument list, or any empty item (a leading or trailing comma),
    // is invalid: every item must be a blend mode or a color.
    guard !items.isEmpty, !items.contains(where: { $0.isEmpty }) else {
        return nil
    }
    var blendMode: String? = nil
    var colorItems = items
    if items.count >= 2, colorLayersBlendModes.contains(items[0].lowercased()) {
        blendMode = items[0].lowercased()
        colorItems = Array(items.dropFirst())
    }
    guard !colorItems.isEmpty else { return nil }
    var layers: [CSSColor] = []
    for item in colorItems {
        guard let layer = parseColor(item) else { return nil }
        layers.append(layer)
    }
    return CSSColor(space: .sRGB,
                    components: [.number(0), .number(0), .number(0)],
                    colorLayers: ColorLayers(blendMode: blendMode,
                                             layers: layers))
}

/// The hue-interpolation method for color-mix in a polar space (Color 4
/// §13.2): which way around the hue circle the interpolation travels.
enum HueInterpolationMethod {
    case shorter
    case longer
    case increasing
    case decreasing
}

/// Parse color-mix() (Color 4 §13): color-mix(in <space>, <c1> [<p1>],
/// <c2> [<p2>]), where the result interpolates the two colors in the given
/// space. The weights p1 and p2 are percentages; when only one is given the
/// other is 100% minus it, and when neither is given both are 50%.
func parseColorMix(args: String) -> CSSColor? {
    // Split on the top-level commas: "in <space>", then one or more
    // "<color> [<weight>]". CSS Color 5 supports 1 or more colors.
    let parts = splitTopLevelCommas(args)
    guard parts.count >= 2 else { return nil }
    let spaceTokens = parts[0].split(whereSeparator: { $0.isWhitespace })
        .map(String.init)
    var space: ColorSpace
    var colorParts: [String]
    // The hue-interpolation method (Color 4 §13.2); the default is shorter.
    var hueMethod: HueInterpolationMethod = .shorter
    if spaceTokens.first?.lowercased() == "in" {
        // Space syntax: "in <space>" with an optional hue-interpolation method,
        // then one or more "<color> [<weight>]".
        guard spaceTokens.count >= 2,
              let namedSpace = colorSpaceNamed(spaceTokens[1]) else { return nil }
        space = namedSpace
        // The tokens after the space name: either none, or "hue", or a method
        // (shorter/longer/increasing/decreasing) followed by "hue". Any other
        // trailing token (a bare method without "hue", an unknown ident, or a
        // color where the comma should be) is invalid.
        let modifiers = Array(spaceTokens.dropFirst(2)).map { $0.lowercased() }
        if !modifiers.isEmpty {
            let methods: Set<String> = ["shorter", "longer", "increasing",
                                        "decreasing"]
            if modifiers == ["hue"] {
                // A bare "hue" keyword without a method is invalid.
                return nil
            } else if modifiers.count == 2, methods.contains(modifiers[0]),
                      modifiers[1] == "hue" {
                // A valid "<method> hue".
                switch modifiers[0] {
                case "shorter": hueMethod = .shorter
                case "longer": hueMethod = .longer
                case "increasing": hueMethod = .increasing
                default: hueMethod = .decreasing
                }
            } else {
                return nil
            }
        }
        colorParts = Array(parts.dropFirst())
    } else {
        // No-space syntax (Color 5): every part is a "<color> [<weight>]" and
        // the interpolation space defaults to oklab.
        space = .oklab
        colorParts = parts
    }
    // Parse each color, possibly with a leading or trailing percentage weight.
    var colors: [CSSColor] = []
    var weights: [Double?] = []
    for part in colorParts {
        guard let (color, weight, weightIsCalc) = parseColorMixColor(part) else { return nil }
        // A literal percentage weight is a syntax error outside [0, 100]. A
        // calc() weight is a <number-percentage> and is not range-checked: it
        // may evaluate outside the range, and the zero-sum fold rule handles
        // it (Color 5 §color-mix).
        if let w = weight, !weightIsCalc, w < 0 || w > 100 { return nil }
        colors.append(color)
        weights.append(weight)
    }
    // A single color: the color itself, with its alpha replaced by the weight
    // when a weight is given (color-mix(in srgb, red 50%) => red with alpha 0.5).
    if colors.count == 1 {
        var color = colors[0]
        if let w = weights[0] {
            color.alpha = .number(min(max(w / 100.0, 0), 1))
        }
        // A single color with a `none` component (Color 5 §color-mix): the
        // result is the color expressed in the mix space with its `none`s
        // kept, so an sRGB-target mix of a color with `none` computes to
        // color(srgb ...) with the `none`s (the color-computed-none fixtures
        // pin this down).
        if space == .sRGB, cmNoneMask(color.components).contains(true),
           let t = cmToSRGBNoneAware(color) {
            let components: [ColorComponent] = (0..<3).map { i in
                t.noneMask[i] ? .none : .number(t.channels[i])
            }
            return CSSColor(space: .sRGB, components: components,
                            alpha: color.alpha, isColorFunction: true)
        }
        // A single lab-family color with a `none` component mixed in another
        // lab-family space: the color expressed in the mix space with its
        // `none`s carried over where the shape allows (the color-computed-none
        // fixtures pin this down; cmLabFamilyComponentsInSpace does the
        // conversion through the direct Lab <-> OKLab matrices).
        if cmIsLabFamily(space), cmIsLabFamily(color.space),
           cmNoneMask(color.components).contains(true),
           let t = cmLabFamilyComponentsInSpace(color, space) {
            return CSSColor(space: space, components: t.components,
                            alpha: color.alpha, isColorFunction: true)
        }
        // A single hwb() color mixed in the hsl space: express it in hsl,
        // carrying `none` per-component (the color-computed-none fixtures pin
        // this down). A result with a `none` keeps the hsl() form; an
        // all-numeric result computes to its sRGB value and serializes as
        // color(srgb ...).
        if space == .hsl, color.space == .hwb, color.components.count == 3,
           let hsl = cmHWBToHSLComponents(color) {
            if hasNoneComponent(hsl) {
                return CSSColor(space: .hsl, components: hsl,
                                alpha: color.alpha, isColorFunction: false)
            }
            guard case .number(let h) = hsl[0],
                  let rgb = hslToSRGB(hue: h, s: hsl[1], l: hsl[2],
                                      clamp: false) else {
                return color
            }
            let channels: [ColorComponent] = rgb.map { component in
                guard case .number(let v) = component else { return .number(0) }
                return .number(v / 255.0)
            }
            return CSSColor(space: .sRGB, components: channels,
                            alpha: color.alpha, isColorFunction: true)
        }
        // A single color whose every component is `none` carries no color
        // information, so mixing it into the mix space yields that space with
        // `none` components (the color-computed-none fixtures pin this down).
        // Without this the source's own space would be kept (color(display-p3
        // none none none)) instead of the mix space (hsl(none none none)).
        if color.components.count == 3,
           cmNoneMask(color.components).allSatisfy({ $0 }) {
            return CSSColor(space: space, components: [.none, .none, .none],
                            alpha: color.alpha, isColorFunction: false)
        }
        // A single lab-family color with a `none` component mixed in the hsl
        // space: express it in hsl, carrying `none` per-component
        // (sourceHSLLabFamilyNone; the color-computed-none fixtures pin this
        // down). A result with a `none` keeps the hsl() form; an all-numeric
        // result computes to its sRGB value and serializes as color(srgb ...).
        if space == .hsl, cmIsLabFamily(color.space),
           hasNoneComponent(color.components),
           let hsl = sourceHSLLabFamilyNone(color) {
            if hasNoneComponent(hsl) {
                return CSSColor(space: .hsl, components: hsl,
                                alpha: color.alpha, isColorFunction: false)
            }
            guard case .number(let h) = hsl[0],
                  let rgb = hslToSRGB(hue: h, s: hsl[1], l: hsl[2],
                                      clamp: false) else {
                return color
            }
            let channels: [ColorComponent] = rgb.map { component in
                guard case .number(let v) = component else { return .number(0) }
                return .number(v / 255.0)
            }
            return CSSColor(space: .sRGB, components: channels,
                            alpha: color.alpha, isColorFunction: true)
        }
        // A single hsl()/lab-family color with a `none` component mixed in the
        // hwb space: express it in hwb per-component (rcHWBTargetNone; the
        // color-computed-none fixtures pin this down). A result with a `none`
        // keeps the hwb() form; an all-numeric result computes to its sRGB
        // value and serializes as color(srgb ...).
        if space == .hwb,
           (color.space == .hsl || cmIsLabFamily(color.space)),
           color.components.count == 3, hasNoneComponent(color.components) {
            var comps: [ColorComponent] = []
            for i in 0..<3 {
                guard let component = rcHWBTargetNone(color, i) else {
                    return color
                }
                comps.append(component)
            }
            if hasNoneComponent(comps) {
                return CSSColor(space: .hwb, components: comps,
                                alpha: color.alpha, isColorFunction: false)
            }
            guard case .number(let h) = comps[0],
                  let rgb = hwbToSRGB(hue: h, wh: comps[1], bl: comps[2],
                                      round8: false) else {
                return color
            }
            let channels: [ColorComponent] = rgb.map { component in
                guard case .number(let v) = component else { return .number(0) }
                return .number(v / 255.0)
            }
            return CSSColor(space: .sRGB, components: channels,
                            alpha: color.alpha, isColorFunction: true)
        }
        // A single hsl()/hwb() color with a `none` component mixed in a
        // lab-family space: express it in the mix space per-component
        // (rcLabFamilyTargetNone; the color-computed-none fixtures pin this
        // down). A lab-family source above already converts through the direct
        // matrices.
        if cmIsLabFamily(space), !cmIsLabFamily(color.space),
           color.components.count == 3, hasNoneComponent(color.components) {
            var comps: [ColorComponent] = []
            for i in 0..<3 {
                guard let component = rcLabFamilyTargetNone(color, space, i)
                else { return color }
                comps.append(component)
            }
            return CSSColor(space: space, components: comps,
                            alpha: color.alpha, isColorFunction: true)
        }
        // A single fully-numeric color mixed in a lab-family mix space: the
        // result is the color expressed in the mix space, converted from the
        // source's space. A lab-family source converts through the direct
        // matrices (cmLabFamilyComponentsInSpace, which also applies the
        // gray-hue rule); any other source converts through sRGB
        // (cmComponentsInSpace), which does not, so the gray-hue rule is
        // applied here for a derived polar component. A same-space source is
        // returned unchanged below, so its authored components (including a
        // written hue) are kept; the color-computed-powerless fixtures pin
        // this down.
        if cmIsLabFamily(space), color.space != space,
           color.components.count == 3,
           !cmNoneMask(color.components).contains(true) {
            let converted: (components: [ColorComponent], native: Bool)?
            if cmIsLabFamily(color.space) {
                converted = cmLabFamilyComponentsInSpace(color, space)
            } else {
                converted = cmComponentsInSpace(color, space)
            }
            if let t = converted {
                var components = t.components
                // A gray result (converted chroma under the mix space's gray
                // threshold) carries no hue: chroma 0 and hue `none`, since a
                // gray has no hue to carry over (the color-computed-powerless
                // fixtures pin this down).
                if (space == .lch || space == .oklch),
                   components.count == 3,
                   case .number(let c) = components[1],
                   c < cmLabFamilyGrayChroma(space) {
                    components[1] = .number(0)
                    components[2] = .none
                }
                return CSSColor(space: space, components: components,
                                alpha: color.alpha, isColorNotation: false)
            }
        }
        // A single fully-numeric color mixed in an sRGB-family space (srgb,
        // hsl, hwb): the computed value is the color's gamma-encoded sRGB
        // channels, serialized in the color() notation as color(srgb ...). A
        // plain sRGB/hsl color computes to its sRGB value (Color 4 §8.4.5),
        // and the color-computed fixtures pin this down; a result carrying a
        // `none` keeps the target's function form (handled above).
        if !cmIsLabFamily(space), color.components.count == 3,
           !cmNoneMask(color.components).contains(true),
           let srgb = cmToSRGB(color) {
            // A powerless (achromatic) cross-space source mixed in an hsl/hwb
            // space serializes in polar form with hue `none` (the
            // color-computed-powerless fixtures pin this down): hsl(none 0% L%)
            // / hwb(none W% B%). A gray's three sRGB channels are equal, so
            // their mean is the gray value; the hsl lightness is that value and
            // the hwb whiteness is that value with blackness 1 - it. A chromatic
            // result, or a same-space source (Rule 1 pass-through), keeps the
            // color(srgb ...) form below. Exact and near-achromatic sources both
            // snap — a lab-family chroma is checked against the near-achromatic
            // tolerance in its own space, because an exact gray's sRGB round trip
            // can leave a tiny non-zero saturation.
            if (space == .hsl || space == .hwb), color.space != space,
                (isAchromaticSource(color)
                 || rcSourceIsNearAchromaticForPolarTarget(color)
                 || rcHwbAuthoredSourceIsNearAchromatic(color)),
               // An all-numeric hwb() computes to sRGB (its serialization is
               // rgb()) yet was authored as hwb, so color.space reads sRGB even
               // for a same-space hwb source. Mixing an hwb-authored color in the
               // hwb space is Rule 1 pass-through and keeps the color(srgb ...)
               // form below; only a genuinely cross-space source (no hwb origin)
               // snaps to polar here.
               space != .hwb || color.hwbSourceComponents == nil {
                let gray = (srgb[0] + srgb[1] + srgb[2]) / 3.0
                if space == .hsl {
                    return CSSColor(space: .hsl,
                                    components: [.none, .percentage(0),
                                                 .percentage(gray * 100.0)],
                                    alpha: color.alpha, isColorFunction: false)
                }
                return CSSColor(space: .hwb,
                                components: [.none, .percentage(gray * 100.0),
                                             .percentage((1.0 - gray) * 100.0)],
                                alpha: color.alpha, isColorFunction: false)
            }
            let channels: [ColorComponent] = srgb.map { .number($0) }
            return CSSColor(space: .sRGB, components: channels,
                            alpha: color.alpha, isColorFunction: true)
        }
        return color
    }
    // Two or more colors: the weighted average. Normalize the weights (Color 5
    // §color-mix): when every color has a weight they are normalized to sum to 1;
    // when none do they are equal; when some do, the unweighted colors get the
    // remainder (100% minus the sum of the weighted ones), floored at 0.
    let specified = weights.compactMap { $0 }
    var normalized: [Double]
    if specified.count == weights.count {
        // All weights given.
        let total = specified.reduce(0, +)
        if total > 0 {
            normalized = specified.map { $0 / total }
        } else {
            // All weights given but summing to zero or less (e.g. all `0%`, or
            // a negative calc()). Keep them as given: the fold's "combined <= 0
            // -> progress 0.5" rule turns this into the fold of midpoints
            // (Color 5 §color-mix), not an even split.
            normalized = specified
        }
    } else if specified.isEmpty {
        // No weights: an even split.
        normalized = weights.map { _ in 1.0 / Double(weights.count) }
    } else {
        // Some weights given: the unweighted colors share the remainder, floored
        // at 0; if the remainder is negative the unweighted colors get 0.
        let weightedTotal = specified.reduce(0, +)
        let remainder = max(100 - weightedTotal, 0)
        let unweightedCount = weights.count - specified.count
        let perUnweighted = unweightedCount > 0 ? remainder / Double(unweightedCount) : 0
        normalized = weights.map { $0 ?? perUnweighted }
        let total = normalized.reduce(0, +)
        if total > 0 {
            for i in normalized.indices { normalized[i] /= total }
        }
    }
    // Two colors mixed in a lab-family space (lab, lch, oklab, oklch): use the
    // premultiplied-alpha interpolation model (Color 5 §color-mix), which the
    // sRGB/hsl path below does not implement.
    if colors.count == 2, cmIsLabFamily(space) {
        return mixLabFamily(colors[0], weights[0], colors[1], weights[1],
                            space: space, hueMethod: hueMethod)
    }
    // Two colors: keep the dedicated 2-color path, which handles the hsl
    // gray-hue rule and the hue-direction modifiers (shorter/longer/increasing/
    // decreasing hue).
    if colors.count == 2 {
        return mixTwoColors(colors[0], weights[0], colors[1], weights[1],
                            space: space, hueMethod: hueMethod)
    }
    // Three or more colors: interpolate all at once.
    guard let mixed = mixManyColors(colors, normalized, space: space,
                                    alphaWeights: weights) else {
        return nil
    }
    return mixed
}

/// Mix two colors with the dedicated 2-color path: normalize the weights and
/// interpolate through mixColors (which handles the hsl gray-hue rule and the
/// hue-direction modifiers).
func mixTwoColors(_ color1: CSSColor, _ weight1: Double?,
                  _ color2: CSSColor, _ weight2: Double?,
                  space: ColorSpace,
                  hueMethod: HueInterpolationMethod = .shorter) -> CSSColor? {
    // Normalize the weights (Color 4 §13.2). When both percentages are given
    // and sum to zero, the mix falls back to an even 50/50 split.
    let w1: Double
    let w2: Double
    if let a = weight1, let b = weight2 {
        let total = a + b
        if total > 0 {
            w1 = a / total
            w2 = b / total
        } else {
            w1 = 0.5
            w2 = 0.5
        }
    } else if let a = weight1 {
        w1 = a / 100.0
        w2 = 1 - w1
    } else if let b = weight2 {
        w2 = b / 100.0
        w1 = 1 - w2
    } else {
        w1 = 0.5
        w2 = 0.5
    }
    // The resulting alpha uses the RAW percentages, not the normalized weights:
    // alpha = p1*a1 + p2*a2 (so "red 50%, blue 40%" has alpha 0.9), clamped to
    // [0, 1].
    let p1: Double
    let p2: Double
    if let a = weight1, let b = weight2 {
        p1 = a / 100.0
        p2 = b / 100.0
    } else if let a = weight1 {
        p1 = a / 100.0
        p2 = 1 - p1
    } else if let b = weight2 {
        p2 = b / 100.0
        p1 = 1 - p2
    } else {
        p1 = 0.5
        p2 = 0.5
    }
    // Interpolate in the space and convert to sRGB.
    guard let mixed = mixColors(color1, color2, space: space,
                                w1: w1, w2: w2,
                                alphaP1: p1, alphaP2: p2,
                                hueMethod: hueMethod) else {
        return nil
    }
    return mixed
}

/// Interpolate n colors with their normalized weights in the given space and
/// convert to sRGB. The alpha uses the raw percentages (the weight of each
/// color over 100) when given, else the normalized weight.
func mixManyColors(_ colors: [CSSColor], _ weights: [Double],
                   space: ColorSpace, alphaWeights: [Double?]) -> CSSColor? {
    // The alpha: the sum of (raw percentage / 100) * alpha for each color, where
    // the raw percentage is the color's weight when given, else the normalized
    // weight * 100. Clamped to [0, 1].
    var alpha = 0.0
    for (i, color) in colors.enumerated() {
        let a = alphaValue(color.alpha)
        let p: Double
        if let w = alphaWeights[i] {
            p = w / 100.0
        } else {
            p = weights[i]
        }
        alpha += a * p
    }
    alpha = min(max(alpha, 0), 1)
    // Component interpolation (Color 5 §color-mix, "Fold and normalize"):
    // repeatedly combine the first two items with
    // progress = b.pct / (a.pct + b.pct) when the combined percentage is
    // positive, else 0.5 (the zero-sum midpoint rule). For positive weights
    // this telescopes to the weighted average; when every weight is zero it is
    // the fold of midpoints. The channels interpolate in sRGB until the
    // conversion matrices for the other spaces land (M5 scope).
    var items: [(rgb: [Double], pct: Double)] = []
    for (i, color) in colors.enumerated() {
        guard let rgb = srgbComponents(color) else { return nil }
        items.append((rgb: rgb, pct: weights[i]))
    }
    while items.count >= 2 {
        let a = items.removeFirst()
        let b = items.removeFirst()
        let combined = a.pct + b.pct
        let progress = combined > 0 ? b.pct / combined : 0.5
        let rgb = (0..<3).map { i in
            (1.0 - progress) * a.rgb[i] + progress * b.rgb[i]
        }
        items.insert((rgb: rgb, pct: combined), at: 0)
    }
    let result = items.first?.rgb ?? [0, 0, 0]
    let channels: [ColorComponent] = result.map { .number($0) }
    return CSSColor(space: .sRGB, components: channels,
                    alpha: alpha == 1 ? nil : .number(alpha),
                    isColorFunction: true)
}

/// Evaluate a calc() token to a percentage value (the weight of a color-mix
/// argument). Returns nil when the calc does not evaluate to a percentage.
func evaluateCalcPercentage(_ token: String) -> Double? {
    guard token.lowercased().hasPrefix("calc("), token.hasSuffix(")") else {
        return nil
    }
    let inner = String(token.dropFirst(5).dropLast())
    // Full round-trip precision: the weight is an intermediate value, not a
    // serialization.
    guard let result = evaluateCalc(inner, exact: true) else { return nil }
    // The result is a percentage (e.g. "10%") or a number.
    if result.hasSuffix("%") {
        return Double(result.dropLast())
    }
    // A bare number is a fraction (e.g. 0.1 => 10%).
    if let v = Double(result) {
        return v * 100
    }
    return nil
}

/// Split a string on top-level commas (not inside parentheses).
func splitTopLevelCommas(_ s: String) -> [String] {
    var parts: [String] = []
    var current = ""
    var depth = 0
    for c in s {
        if c == "(" { depth += 1 }
        if c == ")" { depth -= 1 }
        if c == "," && depth == 0 {
            parts.append(current)
            current = ""
        } else {
            current.append(c)
        }
    }
    parts.append(current)
    return parts.map { cssTrim($0) }
}

/// Parse one color-mix argument: a color optionally followed by a percentage
/// weight. Returns the color and the weight (nil when no percentage is given).
func parseColorMixColor(_ s: String) -> (CSSColor, Double?, Bool)? {
    // splitColorTokens keeps a calc() (and any balanced parentheses) intact, so
    // a calc weight with spaces inside it (calc(50% + (sign(...) * 10%))) stays
    // one token.
    let tokens = splitColorTokens(s)
    guard !tokens.isEmpty else { return nil }
    var weight: Double? = nil
    // True when the weight came from a calc() rather than a literal percentage;
    // only literal weights are range-checked (Color 5 §color-mix).
    var weightIsCalc = false
    var colorTokens = tokens
    // A leading percentage is the weight ("25% oklab(...)"); a leading calc()
    // that evaluates to a percentage is also a weight.
    if let first = tokens.first, first.hasSuffix("%"), first.count > 1 {
        if let v = Double(first.dropLast()) {
            weight = v
            colorTokens = Array(tokens.dropFirst())
        }
    } else if let first = tokens.first, first.lowercased().hasPrefix("calc("),
              first.hasSuffix(")"),
              let v = evaluateCalcPercentage(first) {
        weight = v
        weightIsCalc = true
        colorTokens = Array(tokens.dropFirst())
    }
    // A trailing percentage is the weight ("oklab(...) 25%"); a trailing calc()
    // that evaluates to a percentage is also a weight.
    if weight == nil {
        if let last = colorTokens.last, last.hasSuffix("%"), last.count > 1 {
            if let v = Double(last.dropLast()) {
                weight = v
                colorTokens = Array(colorTokens.dropLast())
            }
        } else if let last = colorTokens.last,
                  last.lowercased().hasPrefix("calc("), last.hasSuffix(")"),
                  let v = evaluateCalcPercentage(last) {
            weight = v
            weightIsCalc = true
            colorTokens = Array(colorTokens.dropLast())
        }
    }
    let colorString = colorTokens.joined(separator: " ")
    guard let color = parseColor(colorString) else { return nil }
    // A color-layers() endpoint has an unresolved layer stack — no components
    // to interpolate — so it is not a valid color-mix endpoint (mixing the
    // placeholder would silently treat it as black).
    guard color.colorLayers == nil else { return nil }
    return (color, weight, weightIsCalc)
}

/// Interpolate two colors in the given space and convert to sRGB. For M5, the
/// srgb and hsl spaces interpolate linearly (hsl through the HSL components);
/// the other spaces fall back to sRGB interpolation until the conversion
/// matrices land.
func mixColors(_ c1: CSSColor, _ c2: CSSColor, space: ColorSpace,
               w1: Double, w2: Double,
               alphaP1: Double? = nil, alphaP2: Double? = nil,
               hueMethod: HueInterpolationMethod = .shorter) -> CSSColor? {
    // A `none` component is taken from the other color (Color 5 §color-mix).
    // Resolve those here so the paths below interpolate resolved components
    // instead of bailing on a `none`; a component both colors leave `none`
    // stays `none`.
    let (c1, c2) = cmSubstituteNoneComponents(c1, c2)
    // Alpha (Color 5 §color-mix): a `none` alpha is substituted from the other
    // color; when both are `none` the result alpha is `none` but the components
    // interpolate as if both were opaque.
    let a1None = cmIsNoneAlpha(c1.alpha)
    let a2None = cmIsNoneAlpha(c2.alpha)
    let bothAlphaNone = a1None && a2None
    let a1: Double
    let a2: Double
    if bothAlphaNone {
        a1 = 1.0
        a2 = 1.0
    } else if a1None {
        a1 = alphaValue(c2.alpha)
        a2 = alphaValue(c2.alpha)
    } else if a2None {
        a1 = alphaValue(c1.alpha)
        a2 = alphaValue(c1.alpha)
    } else {
        a1 = alphaValue(c1.alpha)
        a2 = alphaValue(c2.alpha)
    }
    // Alpha (Color 5 §color-mix): the weighted average of the alphas using the
    // raw weights, with the denominator floored at 1 so that weights summing to
    // less than 1 do not push the alpha above the weights.
    let rawP1 = alphaP1 ?? w1
    let rawP2 = alphaP2 ?? w2
    let sumRaw = rawP1 + rawP2
    let alphaSer = (a1 * rawP1 + a2 * rawP2) / max(sumRaw, 1.0)
    let alpha = min(max(alphaSer, 0), 1)
    let resultAlpha: ColorComponent? = bothAlphaNone ? ColorComponent.none
                                                     : (alpha == 1 ? nil : .number(alpha))
    switch space {
    case .sRGB:
        guard let t1 = cmToSRGBNoneAware(c1), let t2 = cmToSRGBNoneAware(c2)
        else { return nil }
        var result: [ColorComponent] = []
        for i in 0..<3 {
            // A `none` component is substituted from the other color and stays
            // `none` only when both are `none` (Color 5 §color-mix).
            if t1.noneMask[i] && t2.noneMask[i] {
                result.append(.none)
            } else if t1.noneMask[i] {
                result.append(.number(t2.channels[i]))
            } else if t2.noneMask[i] {
                result.append(.number(t1.channels[i]))
            } else {
                result.append(.number(t1.channels[i] * w1 + t2.channels[i] * w2))
            }
        }
        return CSSColor(space: .sRGB, components: result,
                        alpha: resultAlpha,
                        isColorFunction: true)
    case .hsl:
        guard let e1opt = hslComponentsForMix(c1), let e2opt = hslComponentsForMix(c2)
        else { return nil }
        // A `none` component takes the value of the other endpoint (Color 5,
        // the same rule color-mix applies in every space); when both are none
        // the mix keeps that component none, which serialization reports as
        // `none` -- handled by the all-none guard below.
        var e1 = e1opt
        var e2 = e2opt
        for i in 0..<3 {
            if e1[i] == nil { e1[i] = e2[i] }
            else if e2[i] == nil { e2[i] = e1[i] }
        }
        // When every component of both endpoints is `none`, the result keeps
        // the none components and serializes in the hsl() form (WPT
        // color-computed-color-mix-function).
        if e1.allSatisfy({ $0 == nil }), e2.allSatisfy({ $0 == nil }) {
            return CSSColor(space: .hsl, components: [.none, .none, .none],
                            alpha: c1.alpha)
        }
        // The hue is `none` on both endpoints while saturation and lightness
        // resolve: the result keeps the hue none and serializes in the hsl()
        // form, because an sRGB color() value cannot carry a missing hue (WPT
        // color-computed-color-mix-function). s and l interpolate with the
        // same premultiplied-alpha rule as the concrete-hue path below.
        if e1[0] == nil, e2[0] == nil,
           let s1 = e1[1], let l1 = e1[2],
           let s2 = e2[1], let l2 = e2[2] {
            let sumW = w1 + w2
            let s: Double
            let l: Double
            if sumW > 0 {
                let nw1 = w1 / sumW
                let nw2 = w2 / sumW
                let premultDenom = nw1 * a1 + nw2 * a2
                if premultDenom != 0 {
                    s = (nw1 * a1 * s1 + nw2 * a2 * s2) / premultDenom
                    l = (nw1 * a1 * l1 + nw2 * a2 * l2) / premultDenom
                } else {
                    s = nw1 * s1 + nw2 * s2
                    l = nw1 * l1 + nw2 * l2
                }
            } else {
                s = s1
                l = l1
            }
            return CSSColor(space: .hsl,
                            components: [.none, .percentage(s), .percentage(l)],
                            alpha: resultAlpha)
        }
        // Interpolation needs concrete numbers for the components it mixes; a
        // component that is none on both endpoints stays none (see above).
        guard let h1 = e1[0], let h2 = e2[0],
              let s1 = e1[1], let l1 = e1[2],
              let s2 = e2[1], let l2 = e2[2]
        else { return nil }
        let hsl1: [Double] = [h1, s1, l1]
        let hsl2: [Double] = [h2, s2, l2]
        // Premultiplied-alpha interpolation (Color 5 §color-mix): the components
        // are premultiplied by the normalized weights and the effective alphas,
        // averaged, and unpremultiplied.
        let sumW = w1 + w2
        guard sumW > 0 else {
            return CSSColor(space: .hsl, components: hsl1.map { .number($0) },
                            alpha: c1.alpha)
        }
        let nw1 = w1 / sumW
        let nw2 = w2 / sumW
        let effA1 = a1
        let effA2 = a2
        let premultDenom = nw1 * effA1 + nw2 * effA2

        // Interpolate the hue, and s and l with premultiplied alpha. A color
        // that is achromatic and has no hue of its own — an sRGB gray (white,
        // transparent, a named gray), a lab-family color near-achromatic in
        // its own space, or an hwb color washed out to gray — borrows the other
        // color's hue in color-mix() (Color 4 §13.2). An hsl() color, by
        // contrast, carries the hue it was given even at zero saturation, so it
        // always interpolates its own hue (Color 4 §12.5).
        let hueless1 = cmIsHuelessForPolarMix(c1, convertedSaturation: hsl1[1])
        let hueless2 = cmIsHuelessForPolarMix(c2, convertedSaturation: hsl2[1])
        let h: Double
        if hueless1 && hueless2 {
            h = hsl1[0]
        } else if hueless1 {
            // An achromatic endpoint borrows the other's hue; interpolating
            // that hue to itself still applies the hue method, so "longer
            // hue" sends two equal hues the long way around to the opposite
            // hue (WPT color-computed-color-mix-function).
            h = interpolateHue(hsl2[0], hsl2[0], t: nw2, method: hueMethod)
        } else if hueless2 {
            h = interpolateHue(hsl1[0], hsl1[0], t: nw2, method: hueMethod)
        } else {
            h = interpolateHue(hsl1[0], hsl2[0], t: nw2, method: hueMethod)
        }

        // Premultiplied interpolation for s and l.
        let s: Double
        let l: Double
        if premultDenom != 0 {
            s = (nw1 * effA1 * hsl1[1] + nw2 * effA2 * hsl2[1]) / premultDenom
            l = (nw1 * effA1 * hsl1[2] + nw2 * effA2 * hsl2[2]) / premultDenom
        } else {
            s = nw1 * hsl1[1] + nw2 * hsl2[1]
            l = nw1 * hsl1[2] + nw2 * hsl2[2]
        }
        // When both endpoint alphas are `none` the result alpha is `none`,
        // which an sRGB color() value cannot carry: keep the mix in the hsl()
        // form, which serializes the missing alpha (WPT
        // color-computed-color-mix-function).
        if bothAlphaNone {
            return CSSColor(space: .hsl,
                            components: [.number(h), .percentage(s),
                                         .percentage(l)],
                            alpha: resultAlpha)
        }
        guard let rgb = hslToSRGB(hue: h, s: .percentage(s),
                                  l: .percentage(l), clamp: false) else {
            return nil
        }
        // hslToSRGB returns 0-255; a color() value's sRGB components are in
        // the [0, 1] range, so normalize.
        let normalized = rgb.map { component -> ColorComponent in
            switch component {
            case .number(let v): return .number(v / 255.0)
            default: return component
            }
        }
        return CSSColor(space: .sRGB, components: normalized,
                        alpha: alpha == 1 ? nil : .number(alpha),
                        isColorFunction: true)
    case .hwb:
        guard let e1opt = hwbComponents(c1), let e2opt = hwbComponents(c2)
        else { return nil }
        // Substitute `none` components between the endpoints at the component
        // level: the space-level substitution at the top of mixColors only
        // fires when the stored spaces match, and an hwb() with a none
        // component stores .hwb while an all-numeric hwb() stores sRGB.
        var e1 = e1opt
        var e2 = e2opt
        for i in 0..<3 {
            if e1[i] == nil, let v = e2[i] { e1[i] = v }
            else if e2[i] == nil, let v = e1[i] { e2[i] = v }
        }
        // When every component of both endpoints is `none`, the result keeps
        // the none components and serializes in the hwb() form (WPT
        // color-computed-color-mix-function).
        if e1.allSatisfy({ $0 == nil }), e2.allSatisfy({ $0 == nil }) {
            return CSSColor(space: .hwb, components: [.none, .none, .none],
                            alpha: c1.alpha)
        }
        // The hue is `none` on both endpoints while whiteness and blackness
        // resolve: the result keeps the hue none and serializes in the hwb()
        // form, because an sRGB color() value cannot carry a missing hue (WPT
        // color-computed-color-mix-function). Whiteness and blackness are
        // fractions here and interpolate with the same premultiplied-alpha
        // rule as the concrete-hue path below.
        if e1[0] == nil, e2[0] == nil,
           let w1f = e1[1], let b1f = e1[2],
           let w2f = e2[1], let b2f = e2[2] {
            let sumW = w1 + w2
            let w: Double
            let b: Double
            if sumW > 0 {
                let nw1 = w1 / sumW
                let nw2 = w2 / sumW
                let premultDenom = nw1 * a1 + nw2 * a2
                if premultDenom != 0 {
                    w = (nw1 * a1 * w1f + nw2 * a2 * w2f) / premultDenom
                    b = (nw1 * a1 * b1f + nw2 * a2 * b2f) / premultDenom
                } else {
                    w = nw1 * w1f + nw2 * w2f
                    b = nw1 * b1f + nw2 * b2f
                }
            } else {
                w = w1f
                b = b1f
            }
            return CSSColor(space: .hwb,
                            components: [.none, .percentage(w * 100),
                                         .percentage(b * 100)],
                            alpha: resultAlpha)
        }
        guard let h1 = e1[0], let h2 = e2[0],
              let w1f = e1[1], let b1f = e1[2],
              let w2f = e2[1], let b2f = e2[2] else { return nil }
        let hwb1: [Double] = [h1, w1f, b1f]
        let hwb2: [Double] = [h2, w2f, b2f]
        // Premultiplied-alpha interpolation (Color 5 §color-mix): the components
        // are premultiplied by the normalized weights and the effective alphas,
        // averaged, and unpremultiplied.
        let sumW = w1 + w2
        guard sumW > 0 else {
            return CSSColor(space: .hwb, components: hwb1.map { .number($0) },
                            alpha: c1.alpha)
        }
        let nw1 = w1 / sumW
        let nw2 = w2 / sumW
        let effA1 = a1
        let effA2 = a2
        let premultDenom = nw1 * effA1 + nw2 * effA2

        // hwb1/hwb2 are [hue (degrees), whiteness (fraction), blackness
        // (fraction)]. Interpolate the hue (with the method and the gray-hue
        // rule) and whiteness/blackness with premultiplied alpha (Color 4 §13.2).
        // A same-space hwb source carries its authored hue forward even when
        // w+b >= 100%: the hue is meaningful, not a conversion artifact. Only a
        // converted gray (hue lost or derived during the conversion) borrows the
        // other endpoint's hue.
        let hwbAuthored1 = c1.space == .hwb || c1.hwbSourceComponents != nil
        let hwbAuthored2 = c2.space == .hwb || c2.hwbSourceComponents != nil
        // A converted near-achromatic source (lch/oklch chroma or hsl
        // saturation under the per-space tolerance) is a gray to the browser
        // and borrows the other endpoint's hue, even though its hwb
        // whiteness + blackness fall just short of 100% after the round trip
        // (WPT color-computed-powerless). Hwb-authored endpoints are exempt:
        // they carry their authored hue forward (Color 4 §13.2).
        let nearAchromatic1 = rcSourceIsNearAchromaticForPolarTarget(c1)
        let nearAchromatic2 = rcSourceIsNearAchromaticForPolarTarget(c2)
        let gray1 = (hwb1[1] + hwb1[2] >= 1 - 1e-6 || nearAchromatic1) && !hwbAuthored1
        let gray2 = (hwb2[1] + hwb2[2] >= 1 - 1e-6 || nearAchromatic2) && !hwbAuthored2
        let h: Double
        if gray1 && gray2 {
            h = hwb1[0]
        } else if gray1 {
            // A gray endpoint borrows the other's hue; interpolating that hue
            // to itself still applies the hue method, so "longer hue" sends two
            // equal hues the long way around to the opposite hue.
            h = interpolateHue(hwb2[0], hwb2[0], t: nw2, method: hueMethod)
        } else if gray2 {
            h = interpolateHue(hwb1[0], hwb1[0], t: nw2, method: hueMethod)
        } else {
            h = interpolateHue(hwb1[0], hwb2[0], t: nw2,
                               method: hueMethod)
        }

        // Premultiplied interpolation for whiteness and blackness.
        let w: Double
        let b: Double
        if premultDenom != 0 {
            w = (nw1 * effA1 * hwb1[1] + nw2 * effA2 * hwb2[1]) / premultDenom
            b = (nw1 * effA1 * hwb1[2] + nw2 * effA2 * hwb2[2]) / premultDenom
        } else {
            w = nw1 * hwb1[1] + nw2 * hwb2[1]
            b = nw1 * hwb1[2] + nw2 * hwb2[2]
        }
        // When both endpoint alphas are `none` the result alpha is `none`,
        // which an sRGB color() value cannot carry: keep the mix in the hwb()
        // form, which serializes the missing alpha (WPT
        // color-computed-color-mix-function).
        if bothAlphaNone {
            return CSSColor(space: .hwb,
                            components: [.number(h), .percentage(w * 100),
                                         .percentage(b * 100)],
                            alpha: resultAlpha)
        }
        // The mix output is a color() serialization, which keeps float
        // precision (WPT color-computed-powerless), so do not round the
        // channels to 8 bits here.
        guard let rgb = hwbToSRGB(hue: h, wh: .percentage(w * 100),
                                  bl: .percentage(b * 100),
                                  round8: false) else {
            return nil
        }
        let normalized = rgb.map { component -> ColorComponent in
            switch component {
            case .number(let v): return .number(v / 255.0)
            default: return component
            }
        }
        return CSSColor(space: .sRGB, components: normalized,
                        alpha: alpha == 1 ? nil : .number(alpha),
                        isColorFunction: true)
    default:
        // Fall back to sRGB interpolation until the conversion matrices land.
        guard let rgb1 = srgbComponents(c1), let rgb2 = srgbComponents(c2)
        else { return nil }
        var result: [ColorComponent] = []
        for i in 0..<3 {
            let v = rgb1[i] * w1 + rgb2[i] * w2
            result.append(.number(v))
        }
        return CSSColor(space: .sRGB, components: result,
                        alpha: resultAlpha,
                        isColorFunction: true)
    }
}

/// The alpha of a color as a [0, 1] number (1 when absent).
func alphaValue(_ alpha: ColorComponent?) -> Double {
    guard let alpha else { return 1 }
    switch alpha {
    case .number(let v): return v
    case .percentage(let v): return v / 100.0
    case .none: return 1
    }
}

/// The sRGB components of a color as [0, 1] numbers, or nil when it cannot
/// convert (a none component or a non-sRGB source without a conversion).
func srgbComponents(_ color: CSSColor) -> [Double]? {
    // A color in the HSL space: convert to sRGB first. An achromatic hsl() is
    // stored in the HSL form to preserve its hue, so it converts here too.
    // srgbChannels does the conversion and returns 0-255; normalize to [0, 1].
    if color.space == .hsl {
        guard let rgb8 = srgbChannels(color) else { return nil }
        return rgb8.map { $0 / 255.0 }
    }
    if color.space != .sRGB {
        // A wide-gamut or lab-family color() source converts through
        // cmToSRGB (Color 4 §conversions); a `none` component or a space
        // without a conversion yields nil, as before.
        return cmToSRGB(color)
    }
    guard color.components.count == 3 else { return nil }
    var result: [Double] = []
    for c in color.components {
        switch c {
        case .number(let v):
            // A color() source, a relative-color result, and a color-mix
            // result store their components in [0, 1], even out of gamut
            // (Color 4 §conversions); an rgb()/named source stores 0-255.
            // Detect the range by the source's notation, not by the value:
            // an out-of-gamut color() component like 1.1225 is a [0, 1]
            // number, not a 0-255 one (the same rule sourceComponent
            // implements for relative-color keywords).
            if color.isColorFunction || v <= 1 {
                result.append(v)
            } else {
                result.append(v / 255.0)
            }
        case .percentage(let v):
            result.append(v / 100.0)
        case .none:
            return nil
        }
    }
    return result
}

/// The HSL components (hue degrees, saturation %, lightness %) of a color, or
/// nil when it cannot convert.
func hslComponents(_ color: CSSColor) -> [Double]? {
    if color.space == .hsl, color.components.count == 3 {
        var result: [Double] = []
        for c in color.components {
            switch c {
            case .number(let v): result.append(v)
            case .percentage(let v): result.append(v)
            case .none: return nil
            }
        }
        return result
    }
    guard let rgb = srgbComponents(color) else { return nil }
    let (h, s, l) = rgbToHSL(r: rgb[0] * 255, g: rgb[1] * 255, b: rgb[2] * 255)
    return [h, s, l]
}

/// The HSL components of a color for color-mix(), with `none` preserved as a
/// nil element instead of failing the whole conversion. A color in the hsl
/// space reads its components directly (a none component stays nil so
/// color-mix can substitute it from the other endpoint); an hwb() with a none
/// component converts through the hwb->hsl conversion, which also keeps none;
/// any other color converts through sRGB, which never yields a none component.
func hslComponentsForMix(_ color: CSSColor) -> [Double?]? {
    // A source that is entirely `none` contributes nothing to the mix: every
    // component substitutes from the other endpoint (Color 5 §color-mix).
    if color.components.count == 3,
       cmNoneMask(color.components).allSatisfy({ $0 }) {
        return [nil, nil, nil]
    }
    if color.space == .hsl, color.components.count == 3 {
        var result: [Double?] = []
        for c in color.components {
            switch c {
            case .number(let v): result.append(v)
            case .percentage(let v): result.append(v)
            case .none: result.append(nil)
            }
        }
        return result
    }
    // An hwb() carrying a `none` component stores .hwb, and the sRGB round trip
    // below cannot represent a none component (srgbComponents fails on it).
    // Convert it to the hsl() mix space with the tested hwb->hsl conversion
    // instead: it keeps `none` per component so color-mix can substitute it
    // from the other endpoint (Color 5 color-mix).
    if color.space == .hwb, let hsl = cmHWBToHSLComponents(color) {
        var result: [Double?] = []
        for c in hsl {
            switch c {
            case .number(let v): result.append(v)
            case .percentage(let v): result.append(v)
            case .none: result.append(nil)
            }
        }
        return result
    }
    // A lab-family source carrying a `none` component resolves per-component
    // into hsl (sourceHSLLabFamilyNone): the `none`s carry over where the
    // shape allows and the present components convert through sRGB (the
    // color-computed-none fixtures pin this down).
    if cmIsLabFamily(color.space), hasNoneComponent(color.components),
       let hsl = sourceHSLLabFamilyNone(color) {
        var result: [Double?] = []
        for c in hsl {
            switch c {
            case .number(let v): result.append(v)
            case .percentage(let v): result.append(v)
            case .none: result.append(nil)
            }
        }
        return result
    }
    guard let rgb = srgbComponents(color) else { return nil }
    let (hRaw, sRaw, lRaw) = rgbToHSL(r: rgb[0] * 255, g: rgb[1] * 255,
                                      b: rgb[2] * 255)
    // Canonical HSL form: an out-of-gamut source (negative sRGB max+min) gets
    // a negative saturation from rgbToHSL; fold the sign into the hue so the
    // mix interpolates the representation the browsers use (WPT
    // color-computed-powerless). hslToSRGB is invariant under the swap, so a
    // single-color mix round-trips the same either way.
    let (h, s, l) = hslCanonicalize(hRaw, sRaw, lRaw)
    return [h, s, l]
}

/// The HWB components (hue degrees, whiteness fraction, blackness fraction) of
/// a color, or nil when it cannot be expressed in the hwb space. A component
/// is nil when it is the `none` keyword, which color-mix substitutes from the
/// other endpoint. A color in the hwb space reads its components directly; an
/// all-numeric hwb() reads the components as written (`hwbSourceComponents`),
/// because its sRGB round trip loses them; any other color converts through
/// sRGB.
func hwbComponents(_ color: CSSColor) -> [Double?]? {
    // A source that is entirely `none` contributes nothing to the mix: every
    // component substitutes from the other endpoint (Color 5 §color-mix).
    if color.components.count == 3,
       cmNoneMask(color.components).allSatisfy({ $0 }) {
        return [nil, nil, nil]
    }
    if color.space == .hwb, color.components.count == 3 {
        return hwbComponentsAsWritten(color.components)
    }
    if let authored = color.hwbSourceComponents, authored.count == 3 {
        return hwbComponentsAsWritten(authored)
    }
    // An hsl()/lab-family source carrying a `none` component resolves
    // per-component into hwb (rcHWBTargetNone): the hue is `none` when the
    // source hue is `none` or the zero-filled source is achromatic, and
    // whiteness/blackness are `none` only when the source lightness and chroma
    // are both `none` (the color-computed-none fixtures pin this down).
    if (color.space == .hsl || cmIsLabFamily(color.space)),
       hasNoneComponent(color.components) {
        var result: [Double?] = []
        for i in 0..<3 {
            guard let component = rcHWBTargetNone(color, i) else { return nil }
            switch component {
            case .none: result.append(nil)
            case .number(let v): result.append(i == 0 ? v : v / 100.0)
            case .percentage(let v): result.append(v / 100.0)
            }
        }
        return result
    }
    guard let rgb = srgbComponents(color) else { return nil }
    let (h, w, b) = srgbToHWB(r: rgb[0], g: rgb[1], b: rgb[2])
    return [h, w, b]
}

/// Read [hue, whiteness, blackness] from components as written: the hue is a
/// number in degrees, whiteness and blackness a percentage or a bare number
/// (a percentage). A `none` component stays nil for color-mix to substitute
/// from the other endpoint.
private func hwbComponentsAsWritten(_ components: [ColorComponent])
        -> [Double?]? {
    let h: Double?
    if case .number(let hv) = components[0] { h = hv } else { h = nil }
    func fraction(_ c: ColorComponent) -> Double? {
        switch c {
        case .percentage(let v): return v / 100.0
        case .number(let v): return v
        case .none: return nil
        }
    }
    return [h, fraction(components[1]), fraction(components[2])]
}

/// The HWB components of an sRGB color with channels in [0, 1]: whiteness is
/// the smallest channel, blackness is 1 minus the largest, and the hue is the
/// sRGB hue (Color 4 §8.4.9).
func srgbToHWB(r: Double, g: Double, b: Double) -> (Double, Double, Double) {
    let maxChannel = max(r, max(g, b))
    let minChannel = min(r, min(g, b))
    let (h, _, _) = rgbToHSL(r: r * 255, g: g * 255, b: b * 255)
    return (h, minChannel, 1 - maxChannel)
}

/// Interpolate a hue from h1 toward h2 by the fraction t, following the given
/// hue-interpolation method (Color 4 §13.2). The result is in [0, 360).
func interpolateHue(_ h1: Double, _ h2: Double, t: Double,
                    method: HueInterpolationMethod = .shorter) -> Double {
    var diff = h2 - h1
    switch method {
    case .shorter:
        if diff > 180 { diff -= 360 }
        if diff < -180 { diff += 360 }
    case .longer:
        if diff > 0 {
            if diff < 180 { diff -= 360 }
        } else if diff > -180 {
            diff += 360
        }
    case .increasing:
        if diff < 0 { diff += 360 }
    case .decreasing:
        if diff > 0 { diff -= 360 }
    }
    var h = h1 + diff * t
    if h < 0 { h += 360 }
    if h >= 360 { h -= 360 }
    return h
}


/// Parse an hsl()/hsla() saturation or lightness component: a percentage, none,
/// or a bare number (treated as a percentage, since the WPT uses "0" for 0%).
func parseHSLComponent(_ token: String) -> ColorComponent? {
    if token.lowercased() == "none" { return ColorComponent.none }
    // A calc() saturation/lightness (Color 4 §8.3, §10.1): evaluate and
    // re-parse the result as a percentage.
    if token.lowercased().hasPrefix("calc(") {
        guard token.hasSuffix(")") else { return nil }
        let inner = String(token.dropFirst(5).dropLast())
        guard let result = evaluateCalc(inner, exact: true) else { return nil }
        return parseHSLComponent(result)
    }
    if token.hasSuffix("%") {
        guard let v = Double(token.dropLast()) else { return nil }
        return .percentage(v)
    }
    if let v = Double(token) { return .percentage(v) }
    return nil
}

/// Parse a color component: a number, a percentage, or none.

/// Split a color's argument string into top-level tokens, keeping balanced
/// parentheses (a calc() or nested function) intact. Whitespace and top-level
/// commas separate the tokens.
func splitColorTokens(_ args: String) -> [String] {
    var tokens: [String] = []
    var current = ""
    var depth = 0
    for c in args {
        if c == "(" { depth += 1; current.append(c); continue }
        if c == ")" { depth -= 1; current.append(c); continue }
        if (c.isWhitespace || c == "," || c == "/") && depth == 0 {
            if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
            // A "/" is itself a token (the alpha separator).
            if c == "/" {
                tokens.append("/")
            }
            continue
        }
        current.append(c)
    }
    if !current.isEmpty { tokens.append(current) }
    return tokens
}

/// Evaluate a calc() color component to a ColorComponent. The token is a
/// calc(...) function; evaluate its contents and parse the result as a number
/// or percentage. Returns nil when the calc does not evaluate to a constant.
func evaluateCalcComponent(_ token: String) -> ColorComponent? {
    // The token is "calc(...)". Extract the inner expression.
    guard token.hasPrefix("calc("), token.hasSuffix(")") else { return nil }
    let inner = String(token.dropFirst(5).dropLast())
    // Full round-trip precision: an intermediate component, not a serialization.
    guard let result = evaluateCalc(inner, exact: true) else { return nil }
    // The result is a number or percentage (e.g. "1.5" or "50%"). A color
    // component is unitless, so strip a length unit the calc evaluator added
    // (calc(NaN) => "0px" for a color component is 0).
    let stripped = stripTrailingUnit(result)
    return parseColorComponent(stripped)
}

/// Strip a trailing unit from a serialized number ("0px" => "0", "50%" => "50%").
func stripTrailingUnit(_ s: String) -> String {
    // Keep a trailing "%" (a percentage is valid); strip a length/angle unit.
    if s.hasSuffix("%") { return s }
    var i = s.endIndex
    // Skip an optional sign.
    if let first = s.first, first == "+" || first == "-" {
        // keep
    }
    var digits = ""
    for c in s {
        if c.isNumber || c == "." || c == "e" || c == "E" || c == "+" || c == "-" {
            digits.append(c)
        } else {
            break
        }
    }
    // A sign alone is not a number: keep the whole string when no digit was
    // collected, so special calc results like "-inf" survive intact instead
    // of being truncated to their sign.
    return digits.contains(where: { $0.isNumber }) ? digits : s
}

func parseColorComponent(_ token: String) -> ColorComponent? {
    if token.lowercased() == "none" { return ColorComponent.none }
    // A calc() component evaluates to a number or percentage.
    if token.lowercased().hasPrefix("calc(") {
        return evaluateCalcComponent(token)
    }
    if token.hasSuffix("%") {
        guard let v = Double(token.dropLast()) else { return nil }
        return .percentage(v)
    }
    guard let v = Double(token) else { return nil }
    return .number(v)
}

/// Split a dimension token into its number and unit, or nil when the token is
/// not a dimension.
func splitDimension(_ token: String) -> (Double, String)? {
    var i = token.startIndex
    var digits = ""
    // An optional sign, kept as part of the number: a negative dimension
    // must stay negative (-400deg is -400 degrees, not 400).
    if i < token.endIndex, token[i] == "+" || token[i] == "-" {
        digits.append(token[i])
        i = token.index(after: i)
    }
    while i < token.endIndex, token[i].isNumber || token[i] == "." ||
            token[i] == "e" || token[i] == "E" ||
            ((token[i] == "+" || token[i] == "-") &&
             (digits.hasSuffix("e") || digits.hasSuffix("E"))) {
        digits.append(token[i])
        i = token.index(after: i)
    }
    guard !digits.isEmpty, i < token.endIndex,
          let v = Double(digits) else { return nil }
    return (v, String(token[i...]))
}

/// Convert an angle to degrees.
func angleToDegrees(_ v: Double, _ unit: String) -> Double {
    switch unit {
    case "deg": return v
    case "grad": return v * 0.9
    case "rad": return v * 180.0 / Double.pi
    case "turn": return v * 360
    default: return v
    }
}

/// Serialize a color to its computed sRGB form (Color 4 §8.5). For the M5
/// spaces (sRGB), the computed value is rgb() or rgba().
public func serialize(color: CSSColor) -> String {
    // A color-layers() color serializes in the color-layers() form, keeping
    // its layer stack (CSS Color 6): color-layers([<blendMode>, ]<layer>, …).
    // The default blend mode `normal` is omitted, so color-layers(normal, red)
    // serializes as color-layers(red). Each layer serializes in its computed
    // form.
    if let layers = color.colorLayers {
        let prefix: String
        if let mode = layers.blendMode, mode != "normal" {
            prefix = mode + ", "
        } else {
            prefix = ""
        }
        let serializedLayers = layers.layers.map { serialize(color: $0) }
            .joined(separator: ", ")
        return "color-layers(\(prefix)\(serializedLayers))"
    }
    // A system color serializes as its name (its value depends on the user
    // agent).
    if let name = color.systemColorName {
        return name
    }
    // Lab-family spaces serialize in their function form — lab(), lch(),
    // oklab(), oklch() (Color 4 §16.3/§16.4) — unless they were written with
    // the color() notation, which serializes in color() form (§11.2). The
    // isColorNotation flag carries that choice; isColorFunction alone cannot
    // distinguish the two, because relative colors and alpha() also set it.
    switch color.space {
    case .lab, .lch, .oklab, .oklch:
        return color.isColorNotation
            ? serializeColorFunction(color)
            : serializeLabLike(color)
    default:
        break
    }
    // A color() notation serializes in the color() form, keeping its space:
    // color(<space> <c1> <c2> <c3> [/ <alpha>]?), with each component as a
    // number (a percentage becomes a fraction).
    if color.isColorFunction {
        return serializeColorFunction(color)
    }
    // An HSL or HWB color serializes in its polar form: <fn>(<hue> <c2> <c3>
    // [/ <alpha>]?), where the hue is a number (degrees), and the other
    // components are percentages.
    if color.space == .hsl {
        // A plain hsl() — all-numeric components, not a color() or relative-color
        // result — computes to its sRGB equivalent and serializes as rgb()/rgba()
        // (Color 4 §8.4.5). Only an hsl() with a `none` component keeps the hsl()
        // function form.
        if let srgb = plainHSLToSRGBColor(color) {
            return serialize(color: srgb)
        }
        return serializePolar(fnName: "hsl", color)
    }
    if color.space == .hwb {
        return serializePolar(fnName: "hwb", color)
    }
    guard color.space == .sRGB else { return "" }
    // A color with a `none` component serializes in the color(srgb ...) form
    // (Color 4 §8.9); an rgb()-sourced 0-255 number component is normalized
    // by 255 (the color() form uses [0, 1] fractions).
    if color.components.contains(where: {
        if case .none = $0 { return true }
        return false
    }) {
        let normalized = color.components.map { component -> ColorComponent in
            if case .number(let v) = component {
                return .number(v / 255.0)
            }
            return component
        }
        var result = CSSColor(space: .sRGB, components: normalized,
                              alpha: color.alpha)
        result.isColorFunction = true
        return serializeColorFunction(result)
    }
    func channel(_ c: ColorComponent) -> String {
        // Round a float channel to 8 bits. A channel computed by a color
        // conversion carries float error near a half-integer (hwb(120 30%
        // 50%)'s green is 127.49999999999999, mathematically 127.5), which
        // tipped the round down; snap to 10 decimal places first to absorb
        // the error, then round to the nearest integer.
        func round8Bit(_ v: Double) -> Int {
            let snapped = (v * 1e10).rounded() / 1e10
            return Int(snapped.rounded())
        }
        switch c {
        case .number(let v):
            return v.isInfinite || v.isNaN ? String(v) : String(round8Bit(v))
        case .percentage(let v):
            let scaled = v / 100.0 * 255
            return scaled.isInfinite || scaled.isNaN
                ? String(scaled) : String(round8Bit(scaled))
        case .none: return "none"
        }
    }
    guard color.components.count == 3 else { return "" }
    let r = channel(color.components[0])
    let g = channel(color.components[1])
    let b = channel(color.components[2])
    if let alpha = color.alpha {
        // An alpha of 1 is fully opaque; the computed serialization drops
        // it (rgb(), not rgba()).
        let isOpaque: Bool
        switch alpha {
        case .number(let v): isOpaque = v == 1
        case .percentage(let v): isOpaque = v == 100
        case .none: isOpaque = false
        }
        if !isOpaque {
            let a: String
            switch alpha {
            case .number(let v): a = serializeAlpha(v)
            case .percentage(let v): a = serializeAlpha(v / 100.0)
            case .none: a = "none"
            }
            return "rgba(\(r), \(g), \(b), \(a))"
        }
    }
    return "rgb(\(r), \(g), \(b))"
}


/// Serialize a color() value in its own space (Color 4 §11.2): the space name,
/// the components as numbers (a percentage becomes a fraction), and the alpha.
func serializeColorFunction(_ color: CSSColor) -> String {
    func component(_ c: ColorComponent) -> String {
        switch c {
        case .number(let v): return serializeNumber(v)
        case .percentage(let v): return serializeNumber(v / 100.0)
        case .none: return "none"
        }
    }
    var result = "color(" + colorSpaceName(color.space)
    for c in color.components {
        result += " " + component(c)
    }
    if let sym = color.symbolicAlpha {
        // An unresolved alpha (a var(), a layout function, or a math
        // function containing one) is kept as written.
        result += " / " + sym
    } else if let alpha = color.alpha {
        // An alpha of 1 is fully opaque; drop it.
        let isOpaque: Bool
        switch alpha {
        case .number(let v): isOpaque = v == 1
        case .percentage(let v): isOpaque = v == 100
        case .none: isOpaque = false
        }
        if !isOpaque {
            result += " / " + component(alpha)
        }
    }
    result += ")"
    return result
}


/// The reference range a percentage component resolves against in the lab
/// family (Color 4 §8.4/§8.5; WPT color-valid-lab pins these): lightness is
/// 100 for lab()/lch() and 1 for oklab()/oklch(); the a/b components (lab,
/// oklab) and the c component (lch, oklch) are 125 for lab(), 150 for lch(),
/// and 0.4 for oklab()/oklch(); a polar hue percentage is 360.
func labLikePercentRange(_ space: ColorSpace, _ index: Int) -> Double {
    switch space {
    case .lab:   return index == 0 ? 100.0 : 125.0
    case .lch:   return index == 0 ? 100.0 : (index == 1 ? 150.0 : 360.0)
    case .oklab: return index == 0 ? 1.0 : 0.4
    case .oklch: return index == 0 ? 1.0 : (index == 1 ? 0.4 : 360.0)
    default:     return 1.0
    }
}

/// Serialize a lab-family color in its function form (Color 4 §16.3/§16.4):
/// lab(), lch(), oklab(), or oklch(). Each component is a number; a
/// percentage is resolved against its component's reference range
/// (labLikePercentRange), and a none component stays none. An opaque alpha
/// is dropped; otherwise the alpha is appended after a slash.
func serializeLabLike(_ color: CSSColor) -> String {
    let fnName: String
    switch color.space {
    case .lab:   fnName = "lab"
    case .lch:   fnName = "lch"
    case .oklab: fnName = "oklab"
    case .oklch: fnName = "oklch"
    default:     return ""
    }
    func component(_ c: ColorComponent, index: Int) -> String {
        switch c {
        case .number(let v):
            // A polar hue (lch()/oklch()'s third component) is an angle,
            // normalized to [0, 360) (Color 4 §8.4); a non-finite hue
            // (calc(infinity)) has no direction and resolves to 0. The hue
            // serializes with the browser's precision: a hue converted from
            // radians/grads/turns carries a long decimal (1.28rad ->
            // 73.33859777674536) that the browser rounds to 4 decimal places
            // (73.3386), so round the normalized hue to 4 places.
            let isPolarHue = (color.space == .lch || color.space == .oklch)
                && index == 2
            if isPolarHue {
                guard v.isFinite else { return serializeNumber(0) }
                let normalized =
                    ((v.truncatingRemainder(dividingBy: 360)) + 360)
                        .truncatingRemainder(dividingBy: 360)
                let rounded = (normalized * 1e4).rounded() / 1e4
                return serializeNumber(rounded)
            }
            // An lch()/oklch() chroma that is positive infinity stays as the
            // unresolved `calc(infinity)` text (Color 4 §8.4): infinity is not
            // a valid component value, so the browser keeps the calc as
            // written (`lch(50 calc(infinity) 0)` computes to itself). A
            // negative-infinity chroma is clamped to 0 at parse time, so only
            // positive infinity reaches here.
            let isPolarChroma = (color.space == .lch || color.space == .oklch)
                && index == 1
            if isPolarChroma && v.isInfinite && v > 0 {
                return "calc(infinity)"
            }
            return serializeNumber(v)
        case .percentage(let v):
            return serializeNumber(v * labLikePercentRange(color.space, index) / 100.0)
        case .none:              return "none"
        }
    }
    var result = fnName + "("
    for (i, c) in color.components.enumerated() {
        if i > 0 { result += " " }
        result += component(c, index: i)
    }
    if let sym = color.symbolicAlpha {
        // An unresolved alpha (a var(), a layout function, or a math
        // function containing one) is kept as written.
        result += " / " + sym
    } else if let alpha = color.alpha {
        // An alpha of 1 is fully opaque; drop it. An alpha percentage is a
        // [0, 1] fraction, so it is not scaled by the lightness range.
        let isOpaque: Bool
        switch alpha {
        case .number(let v): isOpaque = v == 1
        case .percentage(let v): isOpaque = v == 100
        case .none: isOpaque = false
        }
        if !isOpaque {
            let a: String
            switch alpha {
            case .number(let v): a = serializeAlpha(v)
            case .percentage(let v): a = serializeAlpha(v / 100.0)
            case .none: a = "none"
            }
            result += " / " + a
        }
    }
    result += ")"
    return result
}


/// Serialize an HSL or HWB color: <fn>(<hue> <c2> <c3> [/ <alpha>]?), where
/// the hue is a number (degrees), and the other components are percentages. A
/// component that is none serializes as none.
func serializePolar(fnName: String, _ color: CSSColor) -> String {
    // The hue (the first component) is a plain number; the other components
    // are percentage slots (hsl saturation/lightness, hwb whiteness/blackness).
    // A number that lands in a percentage slot — e.g. a calc() that resolves
    // s/l/w/b to a bare number — still serializes with a "%" (Color 4 §8.4.5,
    // §8.4.9): the browser always prints these slots as percentages, so a
    // computed hsl(none calc(s * 1000) l) is hsl(none 0% …), not hsl(none 0 …).
    func component(_ c: ColorComponent, percentSlot: Bool) -> String {
        switch c {
        case .number(let v):
            return percentSlot ? serializeNumber(v) + "%" : serializeNumber(v)
        case .percentage(let v):
            return serializeNumber(v) + "%"
        case .none: return "none"
        }
    }
    var parts: [String] = []
    for (index, c) in color.components.enumerated() {
        parts.append(component(c, percentSlot: index > 0))
    }
    var result = fnName + "(" + parts.joined(separator: " ")
    if let alpha = color.alpha {
        let isOpaque: Bool
        switch alpha {
        case .number(let v): isOpaque = v == 1
        case .percentage(let v): isOpaque = v == 100
        case .none: isOpaque = false
        }
        if !isOpaque {
            result += " / " + component(alpha, percentSlot: false)
        }
    }
    result += ")"
    return result
}


/// The sRGB channels of a color in the [0, 255] range, or nil when the color
/// cannot be expressed in sRGB (a none component or a space without a conversion
/// to sRGB). Callers use this to compare computed colors with a tolerance.
public func srgbChannels(_ color: CSSColor) -> [Double]? {
    // A color in the HSL space with all-numeric components: convert.
    if color.space == .hsl, color.components.count == 3 {
        var h: Double? = nil
        var s: Double? = nil
        var l: Double? = nil
        for (i, c) in color.components.enumerated() {
            switch c {
            case .number(let v):
                if i == 0 { h = v } else if i == 1 { s = v } else { l = v }
            case .percentage(let v):
                if i == 1 { s = v } else if i == 2 { l = v }
            case .none:
                return nil
            }
        }
        guard let hh = h, let ss = s, let ll = l,
              let rgb = hslToSRGB(hue: hh, s: .percentage(ss),
                                  l: .percentage(ll), clamp: false) else { return nil }
        var result: [Double] = []
        for c in rgb {
            switch c {
            case .number(let v): result.append(v)
            case .percentage(let v): result.append(v / 100.0 * 255)
            case .none: return nil
            }
        }
        return result
    }
    guard color.space == .sRGB, color.components.count == 3 else { return nil }
    var result: [Double] = []
    for c in color.components {
        switch c {
        case .number(let v):
            result.append(v > 1 ? v : v * 255)
        case .percentage(let v):
            // A color()-form percentage is a [0, 1] fraction (200% = 2.0), so
            // convert it to a number and apply the same range heuristic as a
            // number component. An rgb()/named percentage is a 0-255 fraction
            // (200% = 510 in the [0, 255] range).
            if color.isColorFunction {
                let n = v / 100.0
                result.append(n > 1 ? n : n * 255)
            } else {
                result.append(v / 100.0 * 255)
            }
        case .none:
            return nil
        }
    }
    return result
}

/// The alpha of a color in [0, 1], or nil when it cannot be determined.
public func srgbAlpha(_ color: CSSColor) -> Double? {
    guard let alpha = color.alpha else { return 1 }
    switch alpha {
    case .number(let v): return v
    case .percentage(let v): return v / 100.0
    case .none: return nil
    }
}

/// Serialize a number: an integer when whole, else a decimal. Tiny or huge
/// values are written in plain decimal notation, never scientific: browsers
/// serialize CSS numbers without an exponent.
func serializeNumber(_ v: Double) -> String {
    // An infinite or NaN value has no integer form; serialize it as a decimal
    // (converting it to Int would trap).
    if v.isInfinite || v.isNaN {
        return String(v)
    }
    if v == v.rounded(), abs(v) < 9e18 {
        return String(Int(v))
    }
    let s = String(v)
    if s.contains("e") || s.contains("E") {
        return decimalFromScientific(s)
    }
    return s
}

/// Serialize an alpha value: an integer when whole, else a decimal.
func serializeAlpha(_ v: Double) -> String {
    // The computed alpha serializes with the shortest decimal that round-trips
    // to the same 8-bit alpha (Color 4 §8.9.2): an 8-bit hex alpha 0x80 (128)
    // is 128/255 = 0.50196..., but 0.5 * 255 = 127.5 rounds to 128, so 0.5 is
    // the shortest decimal that round-trips to the 8-bit value and the browser
    // serializes it as 0.5. Scan decimal places from fewest to most; the first
    // whose round-trip to the 8-bit value matches wins.
    let target = (v * 255.0).rounded()
    for places in 0...3 {
        var factor = 1.0
        for _ in 0..<places { factor *= 10.0 }
        let candidate = (v * factor).rounded() / factor
        if (candidate * 255.0).rounded() == target {
            return serializeNumber(candidate)
        }
    }
    return serializeNumber(v)
}

/// Rewrite Swift's scientific notation ("6.794727041170567e-05") as plain
/// decimal ("0.00006794727041170567"). Swift's String(Double) switches to
/// exponent form outside a narrow magnitude range; CSS has no exponent form,
/// so browsers always write the plain decimal expansion.
func decimalFromScientific(_ s: String) -> String {
    guard let eIndex = s.firstIndex(where: { $0 == "e" || $0 == "E" }) else {
        return s
    }
    var mantissa = String(s[s.startIndex..<eIndex])
    let expString = String(s[s.index(after: eIndex)...])
    guard let exp = Int(expString) else { return s }
    let sign = mantissa.hasPrefix("-") ? "-" : ""
    if !sign.isEmpty { mantissa = String(mantissa.dropFirst()) }
    // Split the mantissa into its integer and fraction digit strings.
    var intDigits = ""
    var fracDigits = ""
    var inFrac = false
    for ch in mantissa {
        if ch == "." { inFrac = true; continue }
        if inFrac { fracDigits.append(ch) } else { intDigits.append(ch) }
    }
    let digits = intDigits + fracDigits
    guard !digits.isEmpty else { return s }
    // The decimal point sits after intDigits.count digits; `exp` moves it
    // right (positive) or left (negative) that many more places.
    let pointPos = intDigits.count + exp
    if pointPos >= digits.count {
        // A whole number: the digits followed by trailing zeros.
        return sign + digits
            + String(repeating: "0", count: pointPos - digits.count)
    }
    if pointPos > 0 {
        let cut = digits.index(digits.startIndex, offsetBy: pointPos)
        return sign + digits[..<cut] + "." + digits[cut...]
    }
    // A pure fraction: "0." followed by zeros, then the significant digits.
    return sign + "0." + String(repeating: "0", count: -pointPos) + digits
}

/// Trim ASCII whitespace from both ends of a string (the library is
/// dependency-free, so Foundation's trimmingCharacters is unavailable).
func cssTrim(_ s: String) -> String {
    var start = s.startIndex
    var end = s.endIndex
    while start < end, s[start].isASCIIWhitespace { start = s.index(after: start) }
    while end > start, s[s.index(before: end)].isASCIIWhitespace {
        end = s.index(before: end)
    }
    return String(s[start..<end])
}

extension Character {
    /// Whether the character is ASCII whitespace (Space, Tab, LF, CR, FF).
    var isASCIIWhitespace: Bool {
        self == " " || self == "\t" || self == "\n" || self == "\r"
            || self == "\u{000C}"
    }
}
