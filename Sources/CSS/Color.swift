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

/// A color: a space, its components, and an optional alpha (Color 4).
public struct CSSColor: Sendable, Equatable, Hashable {
    public var space: ColorSpace
    public var components: [ColorComponent]
    public var alpha: ColorComponent?
    /// Whether the color was written with the color() notation. A color()
    /// value serializes in the color() form (keeping its space); a color from
    /// rgb(), a named color, hex, hsl(), or hwb() serializes as rgb()/rgba().
    public var isColorFunction: Bool

    public init(space: ColorSpace, components: [ColorComponent],
                alpha: ColorComponent? = nil,
                isColorFunction: Bool = false) {
        self.space = space
        self.components = components
        self.alpha = alpha
        self.isColorFunction = isColorFunction
    }
}

/// Parse a color from a string (Color 4 §8.3 and §9). Returns nil when the
/// input is not a valid color.
///
/// M5 implements the hex colors, the rgb()/rgba() and hsl()/hsla() families,
/// and the sRGB serialization of the computed value. The named colors, the
/// other spaces (lab, lch, oklab, oklch, hwb, color()), the conversions,
/// gamut mapping, and color-mix() land with the milestone's steps.
public func parseColor(_ input: String) -> CSSColor? {
    let trimmed = cssTrim(input)
    if trimmed.isEmpty { return nil }
    // Hex color.
    if trimmed.hasPrefix("#") {
        return parseHexColor(trimmed)
    }
    // Named colors (Color 4 §8.2), case-insensitive. transparent is
    // rgba(0, 0, 0, 0); currentcolor is not a parseable color (it depends on
    // the element), so it is not handled here.
    let lower = trimmed.lowercased()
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
    // Functional notations: rgb(), rgba(), hsl(), hsla().
    if let funcName = functionName(trimmed),
       let args = functionArgs(trimmed) {
        switch funcName.lowercased() {
        case "rgb", "rgba":
            return parseRGBish(funcName: funcName, args: args)
        case "hsl", "hsla":
            return parseHSLish(funcName: funcName, args: args)
        case "hwb":
            return parseHWB(args: args)
        case "color":
            return parseColorFunction(args: args)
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
        guard let r = parseComponent(parts[0]),
              let g = parseComponent(parts[1]),
              let b = parseComponent(parts[2]) else { return nil }
        var alpha: ColorComponent? = nil
        if parts.count == 4 {
            guard let a = parseAlpha(parts[3]) else { return nil }
            alpha = a
        }
        return CSSColor(space: .sRGB, components: [r, g, b], alpha: alpha)
    }
    // Modern: split on whitespace and an optional "/".
    let tokens = args.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    var components: [ColorComponent] = []
    var alpha: ColorComponent? = nil
    var seenSlash = false
    for token in tokens {
        if token == "/" {
            seenSlash = true
            continue
        }
        if seenSlash {
            guard alpha == nil, let a = parseAlpha(token) else { return nil }
            alpha = a
        } else {
            guard components.count < 3, let c = parseComponent(token) else {
                return nil
            }
            components.append(c)
        }
    }
    guard components.count == 3 else { return nil }
    return CSSColor(space: .sRGB, components: components, alpha: alpha)
}

/// Parse hsl()/hsla() (Color 4 §8.4.5, §8.4.6). The hue is a number (degrees)
/// or a keyword; the saturations and lightness are percentages.
func parseHSLish(funcName: String, args: String) -> CSSColor? {
    var hue: Double? = nil
    var components: [ColorComponent] = []
    var alpha: ColorComponent? = nil
    // Legacy comma syntax.
    if args.contains(",") {
        let parts = splitArgs(args)
        guard parts.count == 3 || parts.count == 4 else { return nil }
        guard let h = parseHue(parts[0]) else { return nil }
        hue = h
        guard let s = parsePercentage(parts[1]),
              let l = parsePercentage(parts[2]) else { return nil }
        components = [s, l]
        if parts.count == 4 {
            guard let a = parseAlpha(parts[3]) else { return nil }
            alpha = a
        }
    } else {
        let tokens = args.split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        var seenSlash = false
        for token in tokens {
            if token == "/" { seenSlash = true; continue }
            if seenSlash {
                guard alpha == nil, let a = parseAlpha(token) else {
                    return nil
                }
                alpha = a
            } else if hue == nil {
                guard let h = parseHue(token) else { return nil }
                hue = h
            } else if components.count < 2 {
                guard let c = parsePercentage(token) else { return nil }
                components.append(c)
            } else {
                return nil
            }
        }
        guard components.count == 2 else { return nil }
    }
    guard let h = hue else { return nil }
    // Store as sRGB after conversion; the computed value is sRGB.
    guard let rgb = hslToSRGB(hue: h, s: components[0], l: components[1])
    else { return nil }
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
    if token.hasSuffix("%") {
        guard let v = Double(token.dropLast()) else { return nil }
        return .percentage(v)
    }
    guard let v = Double(token) else { return nil }
    return .number(v)
}

/// Parse a hue: a number (degrees) or a keyword (none for M5).
func parseHue(_ token: String) -> Double? {
    if token.lowercased() == "none" { return nil }
    return Double(token)
}

/// Parse a percentage component.
func parsePercentage(_ token: String) -> ColorComponent? {
    guard token.hasSuffix("%") else { return nil }
    guard let v = Double(token.dropLast()) else { return nil }
    return .percentage(v)
}

/// Convert HSL to sRGB components in [0, 255] (Color 4 §8.4.5). Returns nil
/// when the saturation or lightness is not a percentage.
func hslToSRGB(hue: Double, s: ColorComponent, l: ColorComponent)
    -> [ColorComponent]? {
    guard case .percentage(let satP) = s,
          case .percentage(let litP) = l else { return nil }
    let h = ((hue.truncatingRemainder(dividingBy: 360)) + 360)
        .truncatingRemainder(dividingBy: 360)
    let sat = satP / 100.0
    let lit = litP / 100.0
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
        ((v + m) * 255).rounded()
    }
    return [.number(to255(r1)), .number(to255(g1)), .number(to255(b1))]
}


/// Parse hwb() (Color 4 §8.4.9): hwb(<hue> <wh> <bl> [/ <alpha>]?), where
/// wh and bl are percentages.
func parseHWB(args: String) -> CSSColor? {
    var hue: Double? = nil
    var wh: ColorComponent? = nil
    var bl: ColorComponent? = nil
    var alpha: ColorComponent? = nil
    let tokens = args.split(whereSeparator: { $0.isWhitespace })
        .map(String.init)
    var seenSlash = false
    for token in tokens {
        if token == "/" { seenSlash = true; continue }
        if seenSlash {
            guard alpha == nil, let a = parseAlpha(token) else { return nil }
            alpha = a
        } else if hue == nil {
            guard let h = parseHue(token) else { return nil }
            hue = h
        } else if wh == nil {
            guard let w = parsePercentage(token) else { return nil }
            wh = w
        } else if bl == nil {
            guard let b = parsePercentage(token) else { return nil }
            bl = b
        } else {
            return nil
        }
    }
    guard let h = hue, let w = wh, let b = bl else { return nil }
    guard let rgb = hwbToSRGB(hue: h, wh: w, bl: b) else { return nil }
    return CSSColor(space: .sRGB, components: rgb, alpha: alpha)
}

/// Convert HWB to sRGB components in [0, 255] (Color 4 §8.4.9).
func hwbToSRGB(hue: Double, wh: ColorComponent, bl: ColorComponent)
    -> [ColorComponent]? {
    guard case .percentage(let whP) = wh,
          case .percentage(let blP) = bl else { return nil }
    let h = ((hue.truncatingRemainder(dividingBy: 360)) + 360)
        .truncatingRemainder(dividingBy: 360)
    let w = whP / 100.0
    let b = blP / 100.0
    if w + b >= 1 {
        // The whole gamut is wh + bl; the result is gray.
        let gray = (w / (w + b)) * 255
        return [.number(gray.rounded()), .number(gray.rounded()),
                .number(gray.rounded())]
    }
    // Convert HWB to HSL first, then to sRGB.
    let l = (b + (1 - b - w) / 2) * 100
    let s = l == 0 || l == 100 ? 0 : ((1 - b - w) /
        min(l, 100 - l)) * 100
    guard let rgb = hslToSRGB(hue: h, s: .percentage(s),
                              l: .percentage(l)) else { return nil }
    return rgb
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
    case "xyz": return .XYZ
    case "xyz-d50": return .XYZD50
    case "xyz-d65": return .XYZD65
    case "lab": return .lab
    case "lch": return .lch
    case "oklab": return .oklab
    case "oklch": return .oklch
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
    // Insert spaces around "/" so a slash attached to a number ("10/0.5")
    // splits into its own token (the library is dependency-free, so a manual
    // replace stands in for Foundation's replacingOccurrences).
    var spaced = ""
    for c in args {
        if c == "/" {
            spaced += " / "
        } else {
            spaced.append(c)
        }
    }
    let tokens = spaced.split(whereSeparator: { $0.isWhitespace })
        .map(String.init)
    guard !tokens.isEmpty else { return nil }
    // The first token is the space name.
    guard let space = colorSpaceNamed(tokens[0]) else { return nil }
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
            components.append(c)
        }
    }
    guard components.count == 3 else { return nil }
    return CSSColor(space: space, components: components, alpha: alpha,
                    isColorFunction: true)
}

/// Parse a color component: a number, a percentage, or none.
func parseColorComponent(_ token: String) -> ColorComponent? {
    if token.lowercased() == "none" { return .none }
    if token.hasSuffix("%") {
        guard let v = Double(token.dropLast()) else { return nil }
        return .percentage(v)
    }
    guard let v = Double(token) else { return nil }
    return .number(v)
}

/// Serialize a color to its computed sRGB form (Color 4 §8.5). For the M5
/// spaces (sRGB), the computed value is rgb() or rgba().
public func serialize(color: CSSColor) -> String {
    // A color() notation serializes in the color() form, keeping its space:
    // color(<space> <c1> <c2> <c3> [/ <alpha>]?), with each component as a
    // number (a percentage becomes a fraction).
    if color.isColorFunction {
        return serializeColorFunction(color)
    }
    guard color.space == .sRGB else { return "" }
    func channel(_ c: ColorComponent) -> String {
        switch c {
        case .number(let v): return String(Int(v.rounded()))
        case .percentage(let v):
            return String(Int((v / 100.0 * 255).rounded()))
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
    if let alpha = color.alpha {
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

/// Serialize a number: an integer when whole, else a decimal.
func serializeNumber(_ v: Double) -> String {
    if v == v.rounded() {
        return String(Int(v))
    }
    return String(v)
}

/// Serialize an alpha value: an integer when whole, else a decimal.
func serializeAlpha(_ v: Double) -> String {
    if v == v.rounded() {
        return String(Int(v))
    }
    return String(v)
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
