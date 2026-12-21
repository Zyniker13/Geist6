// color-mix() in the lab-family spaces (lab, lch, oklab, oklch).
//
// CSS Color 5 §color-mix interpolates these spaces in a premultiplied-alpha
// model that the sRGB/hsl path in Color.swift's mixColors does not implement:
// every color is expressed in the mix space, `none` components are substituted
// from the other color, the components are premultiplied by the normalized
// weights and the alpha, averaged, and the result is built in the mix space's
// own function form. The web-platform-tests pin the model down exactly,
// including the gray-hue rule and the result-alpha formula. parseColorMix
// routes lab-family mixes here.

/// Chroma below this is gray, so a color has no hue to interpolate (Color 5).
let cmGrayChromaEpsilon = 1e-4

/// The chroma below which a converted color counts as gray in the given
/// lab-family mix space, so its hue serializes as `none` and its chroma as 0.
/// The lab and oklab families sit on different chroma scales, and the
/// color-computed-powerless fixtures pin the boundary for each: an lch result
/// is gray while its converted chroma is under about 0.0015, an oklch result
/// while under about 0.0000044. The oklch boundary is the lch one carried onto
/// the oklch chroma scale, which is what the lch-to-oklch fixtures pin.
func cmLabFamilyGrayChroma(_ space: ColorSpace) -> Double {
    switch space {
    case .lch: return 0.001505
    case .oklch: return 0.0000044423
    default: return cmGrayChromaEpsilon
    }
}

/// Whether `space` is one of the four lab-family spaces that color-mix
/// interpolates through the ColorConvert matrices.
func cmIsLabFamily(_ space: ColorSpace) -> Bool {
    space == .lab || space == .lch || space == .oklab || space == .oklch
}

/// A color's three components as plain numbers (each percentage resolved
/// against its component's reference range, see labLikePercentRange), or nil
/// when a component is `none` or the color does not have three components.
func cmNumericTriple(_ color: CSSColor) -> [Double]? {
    guard color.components.count == 3 else { return nil }
    var out: [Double] = []
    for (i, component) in color.components.enumerated() {
        switch component {
        case .number(let v):
            out.append(v)
        case .percentage(let v):
            out.append(v * labLikePercentRange(color.space, i) / 100.0)
        case .none:
            return nil
        }
    }
    return out
}

/// Any color as gamma-encoded sRGB channels in [0, 1], or nil when it cannot be
/// expressed that way. Named colors and hex parse to sRGB, so the sRGB case
/// covers them; the lab-family, linear-space, and wide-gamut RGB cases convert
/// through ColorConvert.
func cmToSRGB(_ color: CSSColor) -> [Double]? {
    switch color.space {
    case .sRGB, .hsl:
        // srgbComponents converts an HSL-form color too (an achromatic hsl() is
        // stored in HSL form to preserve its hue), giving gamma-encoded sRGB.
        return srgbComponents(color)
    case .displayP3:
        guard let c = cmNumericTriple(color) else { return nil }
        return ccP3ToSrgb(c)
    case .XYZ, .XYZD65:
        guard let c = cmNumericTriple(color) else { return nil }
        return ccXyzD65ToSrgb(c)
    case .XYZD50:
        guard let c = cmNumericTriple(color) else { return nil }
        return ccXyzD50ToSrgb(c)
    case .lab:
        guard let c = cmNumericTriple(color) else { return nil }
        return ccLabToSrgb(c)
    case .lch:
        guard let c = cmNumericTriple(color) else { return nil }
        return ccLabToSrgb(ccLchToLab(c))
    case .oklab:
        guard let c = cmNumericTriple(color) else { return nil }
        return ccOklabToSrgb(c)
    case .oklch:
        guard let c = cmNumericTriple(color) else { return nil }
        return ccOklabToSrgb(ccOklchToOklab(c))
    case .rec2020:
        guard let c = cmNumericTriple(color) else { return nil }
        return ccRec2020ToSrgb(c)
    case .sRGBLinear:
        guard let c = cmNumericTriple(color) else { return nil }
        return ccLinearToSrgb(c)
    case .displayP3Linear:
        guard let c = cmNumericTriple(color) else { return nil }
        return ccP3LinearToSrgb(c)
    case .a98RGB:
        guard let c = cmNumericTriple(color) else { return nil }
        return ccA98ToSrgb(c)
    case .proPhotoRGB:
        guard let c = cmNumericTriple(color) else { return nil }
        return ccProPhotoToSrgb(c)
    default:
        return nil
    }
}

/// A color as gamma-encoded sRGB channels plus a per-channel `none` mask, for
/// the sRGB interpolation space of color-mix(): a `none` component converts
/// as 0 inside the conversion and marks the same-position target channel as
/// `none` (Color 5 §color-mix; the same rule rcWideGamutSRGBComponent
/// implements for relative colors, which the color-computed-none fixtures pin
/// down for both).
func cmToSRGBNoneAware(_ color: CSSColor) -> (channels: [Double], noneMask: [Bool])? {
    switch color.space {
    case .sRGB:
        guard color.components.count == 3 else { return nil }
        var channels: [Double] = []
        var mask: [Bool] = []
        for component in color.components {
            switch component {
            case .number(let v):
                channels.append(v > 1 ? v / 255.0 : v)
                mask.append(false)
            case .percentage(let v):
                channels.append(v / 100.0)
                mask.append(false)
            case .none:
                channels.append(0)
                mask.append(true)
            }
        }
        return (channels, mask)
    case .hsl, .hwb:
        // A `none` component leaves every sRGB channel indeterminate: the hue
        // drives all three channels, and whiteness/blackness shift all three
        // (Color 4 §12.5, §13.2).
        if cmNoneMask(color.components).contains(true) {
            return ([0, 0, 0], [true, true, true])
        }
        guard let ch = cmToSRGB(color), ch.count == 3 else { return nil }
        return (ch, [false, false, false])
    case .displayP3:
        return cmWideGamutNoneAware(color, convert: ccP3ToSrgb)
    case .XYZ, .XYZD65:
        return cmWideGamutNoneAware(color, convert: ccXyzD65ToSrgb)
    case .XYZD50:
        return cmWideGamutNoneAware(color, convert: ccXyzD50ToSrgb)
    case .lab:
        guard let t = cmNumericTripleOrZero(color) else { return nil }
        return (ccLabToSrgb(t), cmNoneMask(color.components))
    case .oklab:
        guard let t = cmNumericTripleOrZero(color) else { return nil }
        return (ccOklabToSrgb(t), cmNoneMask(color.components))
    case .lch:
        // Polar lab-family: convert through the cartesian family. A `none`
        // chroma or hue leaves the channels determined when the lightness fixes
        // them (L=0 or L=1 is black/white for any chroma), and the sRGB channels
        // all depend on every component, so no single-position mask applies; the
        // color-computed-none and color-mix-missing-components fixtures pin the
        // interpolated result.
        guard let t = cmNumericTripleOrZero(color) else { return nil }
        return (ccLabToSrgb(ccLchToLab(t)), [false, false, false])
    case .oklch:
        guard let t = cmNumericTripleOrZero(color) else { return nil }
        return (ccOklabToSrgb(ccOklchToOklab(t)), [false, false, false])
    default:
        return nil
    }
}

/// Whether any of the components is `none`.
func cmNoneMask(_ components: [ColorComponent]) -> [Bool] {
    components.map { component in
        if case .none = component { return true }
        return false
    }
}

/// A single hwb() color expressed in the hsl mix space, carrying `none`
/// per-component (Color 5 §color-mix; the color-computed-none fixtures pin this
/// down). Returns the hsl components (hue in degrees, saturation and lightness
/// as percentages) with `none` where the conversion leaves a component
/// undefined.
///
/// The lightness of a gray (whiteness + blackness >= 1) is w / (w + b); below
/// that it is 0.5 * (1 + w - b), with a `none` whiteness or blackness read as 0.
/// The saturation is (1 - w - b) / (1 - |w - b|), or 0 for a gray. The hue
/// carries over unless it is `none` or the result is a gray (a gray has no hue
/// to carry). When both whiteness and blackness are `none`, saturation and
/// lightness are `none` and the hue carries over.
func cmHWBToHSLComponents(_ color: CSSColor) -> [ColorComponent]? {
    guard color.space == .hwb, color.components.count == 3 else { return nil }
    let mask = cmNoneMask(color.components)
    func fraction(_ component: ColorComponent) -> Double {
        switch component {
        case .number(let v): return v / 100.0
        case .percentage(let v): return v / 100.0
        case .none: return 0
        }
    }
    // When both whiteness and blackness are `none`, saturation and lightness
    // are `none` and the hue carries over.
    if mask[1] && mask[2] {
        return [color.components[0], .none, .none]
    }
    let w = fraction(color.components[1])
    let b = fraction(color.components[2])
    let sum = w + b
    let lightness: Double
    let saturation: Double
    if sum >= 1.0 {
        // A gray: the lightness is the share of whiteness, saturation 0.
        lightness = sum > 0 ? w / sum : 0
        saturation = 0
    } else {
        lightness = 0.5 * (1 + w - b)
        let denominator = 1 - abs(w - b)
        saturation = denominator != 0 ? (1 - sum) / denominator : 0
    }
    // The hue carries over unless it is `none` or the result is a gray.
    let gray = saturation < cmGrayChromaEpsilon
    let hue: ColorComponent = (mask[0] || gray) ? .none : color.components[0]
    return [hue, .percentage(saturation * 100), .percentage(lightness * 100)]
}

/// A wide-gamut color() as gamma-encoded sRGB channels plus a `none` mask,
/// with `none` components computed as 0 inside the conversion (the
/// rcWideGamutSRGBComponent rule).
func cmWideGamutNoneAware(_ color: CSSColor,
                          convert: ([Double]) -> [Double]
) -> (channels: [Double], noneMask: [Bool])? {
    guard color.components.count == 3 else { return nil }
    let channels = color.components.map { component -> Double in
        switch component {
        case .number(let v): return v
        case .percentage(let v): return v / 100.0
        case .none: return 0
        }
    }
    return (convert(channels), cmNoneMask(color.components))
}

/// The color's three components as plain numbers with `none` counted as 0
/// (percentages resolve against each component's reference range, see
/// labLikePercentRange, like cmNumericTriple).
func cmNumericTripleOrZero(_ color: CSSColor) -> [Double]? {
    guard color.components.count == 3 else { return nil }
    var out: [Double] = []
    for (i, component) in color.components.enumerated() {
        switch component {
        case .number(let v): out.append(v)
        case .percentage(let v):
            out.append(v * labLikePercentRange(color.space, i) / 100.0)
        case .none: out.append(0)
        }
    }
    return out
}

/// A lab-family color expressed in another lab-family space, converting
/// directly (Lab <-> OKLab through the ColorConvert matrices, no sRGB round
/// trip) so an out-of-gamut color keeps its exact components. `none` components
/// count as 0 inside the conversion and mark target components `none` where the
/// shape allows it (the color-computed-none fixtures pin the model down); a
/// converted polar hue is additionally `none` when its computed chroma is gray
/// (the gray-hue rule), since a gray has no hue to carry over. `native` is
/// false: the components are derived, and the hue markers include the gray
/// rule.
func cmLabFamilyComponentsInSpace(_ color: CSSColor, _ space: ColorSpace)
        -> (components: [ColorComponent], native: Bool)? {
    guard cmIsLabFamily(color.space), cmIsLabFamily(space),
          color.components.count == 3 else { return nil }
    if color.space == space {
        return (color.components, true)
    }
    guard let triple = cmNumericTripleOrZero(color) else { return nil }
    // The source in its cartesian family (L and a/b) with `none` counted as 0.
    let sourceOk = color.space == .oklab || color.space == .oklch
    var cartesian: [Double]
    switch color.space {
    case .lab: cartesian = triple
    case .lch: cartesian = ccLchToLab(triple)
    case .oklab: cartesian = triple
    case .oklch: cartesian = ccOklchToOklab(triple)
    default: return nil
    }
    let targetOk = space == .oklab || space == .oklch
    if sourceOk != targetOk {
        cartesian = sourceOk ? ccOklabToLab(cartesian) : ccLabToOklab(cartesian)
    }
    // The target's form: cartesian as-is, or polar (L, C, hue).
    var target: [Double]
    switch space {
    case .lch: target = ccLabToLch(cartesian)
    case .oklch: target = ccOklabToOklch(cartesian)
    default: target = cartesian
    }
    // The `none` markers. A target component is `none` when every source
    // component that determines it is `none`; otherwise it is computed with
    // `none` counting as 0. L follows L in every shape. In a polar target C
    // and the hue follow a and b together, and in a cartesian target a and b
    // follow C and the hue together, so a single cartesian `none` leaves them
    // computable from the other component (lab(50 none 10) mixed in lch is
    // lch(50 10 90)) while two do not (lab(50 none none) is lch(50 none
    // none)). Same-shape conversions carry all three positionally.
    let mask = cmNoneMask(color.components)
    let sourcePolar = color.space == .lch || color.space == .oklch
    let targetPolar = space == .lch || space == .oklch
    let pairNone = mask[1] && mask[2]
    let marked: [Bool] = sourcePolar == targetPolar
        ? mask
        : [mask[0], pairNone, pairNone]
    // A converted polar hue is additionally `none` when its computed chroma
    // is gray (the gray-hue rule), since a gray has no hue to carry over.
    let hueNone = targetPolar
        && (marked[2] || target[1] < cmLabFamilyGrayChroma(space))
    let components: [ColorComponent] = (0..<3).map { i in
        if targetPolar && i == 2 && hueNone { return .none }
        return marked[i] ? .none : .number(target[i])
    }
    return (components, false)
}

/// A color's components expressed in the mix space `space`, converting through
/// sRGB when the color is not already in `space`. `native` is true when the
/// color was already in `space`: a native color keeps its authored components
/// (so a `none` is meaningful and a numeric hue is an explicit hue), while a
/// converted color has all-numeric components and its hue is derived (so a
/// near-zero chroma means it has no hue).
func cmComponentsInSpace(_ color: CSSColor, _ space: ColorSpace)
        -> (components: [ColorComponent], native: Bool)? {
    if color.space == space, color.components.count == 3 {
        return (color.components, true)
    }
    guard let srgb = cmToSRGB(color) else { return nil }
    switch space {
    case .lab:
        return (ccSrgbToLab(srgb).map { ColorComponent.number($0) }, false)
    case .oklab:
        return (ccSrgbToOklab(srgb).map { ColorComponent.number($0) }, false)
    case .lch:
        return (ccLabToLch(ccSrgbToLab(srgb)).map { ColorComponent.number($0) },
                false)
    case .oklch:
        return (ccOklabToOklch(ccSrgbToOklab(srgb))
            .map { ColorComponent.number($0) }, false)
    default:
        return nil
    }
}

/// Resolve one component to a number, or nil when it is `none`. A percentage
/// resolves against the component's reference range (see labLikePercentRange).
func cmResolve(_ component: ColorComponent, space: ColorSpace, index: Int)
        -> Double? {
    switch component {
    case .number(let v):
        return v
    case .percentage(let v):
        return v * labLikePercentRange(space, index) / 100.0
    case .none:
        return nil
    }
}

/// Whether a color-mix alpha component is the `none` keyword.
func cmIsNoneAlpha(_ alpha: ColorComponent?) -> Bool {
    if case .some(.none) = alpha { return true }
    return false
}

/// Whether a component is the `none` keyword.
func cmIsNoneComponent(_ component: ColorComponent) -> Bool {
    if case .none = component { return true }
    return false
}

/// Substitute each `none` component with the other color's corresponding
/// component when both colors are in the same space (Color 5 §color-mix: a
/// `none` component is taken from the other color, and stays `none` only when
/// both are `none`). Colors in different spaces, or with differing component
/// counts, are returned unchanged — the mix paths convert those instead.
func cmSubstituteNoneComponents(_ a: CSSColor, _ b: CSSColor)
        -> (CSSColor, CSSColor) {
    guard a.space == b.space,
          a.components.count == b.components.count else {
        return (a, b)
    }
    func substituting(_ color: CSSColor, from other: CSSColor) -> CSSColor {
        var components = color.components
        for i in components.indices where i < other.components.count {
            if case .none = components[i] {
                components[i] = other.components[i]
            }
        }
        return CSSColor(space: color.space, components: components,
                        alpha: color.alpha,
                        isColorFunction: color.isColorFunction,
                        isColorNotation: color.isColorNotation,
                        systemColorName: color.systemColorName,
                        hwbSourceComponents: color.hwbSourceComponents)
    }
    return (substituting(a, from: b), substituting(b, from: a))
}

/// Mix two colors in a lab-family space using the premultiplied-alpha model
/// (Color 5 §color-mix). Returns nil when a color cannot be expressed in
/// `space`.
func mixLabFamily(_ color1: CSSColor, _ weight1: Double?,
                  _ color2: CSSColor, _ weight2: Double?,
                  space: ColorSpace,
                  hueMethod: HueInterpolationMethod) -> CSSColor? {
    guard cmIsLabFamily(space) else { return nil }
    // A lab-family source converts directly to the target space (no sRGB round
    // trip, so an out-of-gamut color keeps its components); any other source
    // converts through sRGB.
    func componentsInMixSpace(_ color: CSSColor)
            -> (components: [ColorComponent], native: Bool)? {
        func resolve() -> (components: [ColorComponent], native: Bool)? {
            if cmIsLabFamily(color.space) {
                return cmLabFamilyComponentsInSpace(color, space)
            }
            // A source that is entirely `none` contributes nothing to the mix:
            // every component substitutes from the other endpoint (Color 5
            // §color-mix).
            if color.components.count == 3,
               cmNoneMask(color.components).allSatisfy({ $0 }) {
                return ([.none, .none, .none], false)
            }
            // An hsl()/hwb() source carrying a `none` component resolves
            // per-component into the target's shape (rcLabFamilyTargetNone): each
            // `none` masks only the target components it feeds, and the present
            // components convert through sRGB at the float precision the
            // relative-color path uses (the color-computed-none fixtures pin this
            // down).
            if color.space == .hsl || color.space == .hwb,
               hasNoneComponent(color.components) {
                var resolved: [ColorComponent] = []
                for i in 0..<3 {
                    guard let component = rcLabFamilyTargetNone(color, space, i)
                    else { return nil }
                    resolved.append(component)
                }
                return (resolved, false)
            }
            return cmComponentsInSpace(color, space)
        }
        guard let t = resolve() else { return nil }
        // A converted color whose chroma is a known gray carries no hue: chroma
        // 0 and hue `none`, since a gray has no hue to carry over (the same
        // gray-out the single-color path applies; the color-computed-powerless
        // fixtures pin this down). A native color keeps its authored components.
        if !t.native, space == .lch || space == .oklch,
           t.components.count == 3,
           case .number(let c) = t.components[1],
           c < cmLabFamilyGrayChroma(space) {
            var components = t.components
            components[1] = .number(0)
            components[2] = .none
            return (components, t.native)
        }
        return t
    }
    guard let c1 = componentsInMixSpace(color1),
          let c2 = componentsInMixSpace(color2) else { return nil }

    // Raw weight fractions (un-normalized): a weight is a percentage, so
    // rawP = pct / 100. When one weight is given the other shares the remainder;
    // when none is given the split is even.
    let rawP1: Double
    let rawP2: Double
    if let w1 = weight1, let w2 = weight2 {
        rawP1 = w1 / 100.0
        rawP2 = w2 / 100.0
    } else if let w1 = weight1 {
        rawP1 = w1 / 100.0
        rawP2 = max(1.0 - rawP1, 0.0)
    } else if let w2 = weight2 {
        rawP2 = w2 / 100.0
        rawP1 = max(1.0 - rawP2, 0.0)
    } else {
        rawP1 = 0.5
        rawP2 = 0.5
    }
    let sumRaw = rawP1 + rawP2
    // Normalized weights (the components interpolate with these).
    let nw1: Double
    let nw2: Double
    if sumRaw > 0 {
        nw1 = rawP1 / sumRaw
        nw2 = rawP2 / sumRaw
    } else {
        nw1 = 0.5
        nw2 = 0.5
    }

    // Alpha: a `none` alpha is substituted from the other color; when both are
    // `none` the result alpha is `none` but the components premultiply as if
    // both were opaque.
    let a1None = cmIsNoneAlpha(color1.alpha)
    let a2None = cmIsNoneAlpha(color2.alpha)
    let a1Val = alphaValue(color1.alpha)
    let a2Val = alphaValue(color2.alpha)
    let bothAlphaNone = a1None && a2None
    let effA1: Double
    let effA2: Double
    if bothAlphaNone {
        effA1 = 1.0
        effA2 = 1.0
    } else if a1None {
        effA1 = a2Val
        effA2 = a2Val
    } else if a2None {
        effA1 = a1Val
        effA2 = a1Val
    } else {
        effA1 = a1Val
        effA2 = a2Val
    }

    // The result alpha (Color 5 §color-mix): the weighted average of the alphas
    // using the raw weights, with the denominator floored at 1 so that weights
    // summing to less than 1 do not push the alpha above the weights.
    let alphaSer = min(max((rawP1 * effA1 + rawP2 * effA2) / max(sumRaw, 1.0),
                           0.0), 1.0)
    let resultAlpha: ColorComponent? = bothAlphaNone ? ColorComponent.none
                                                     : .number(alphaSer)

    let polar = space == .lch || space == .oklch
    let premultDenom = nw1 * effA1 + nw2 * effA2

    // Interpolate one component: substitute a `none` from the other color, then
    // premultiply by the normalized weight and the alpha, average, and
    // unpremultiply. When the total premultiplied alpha is zero (both colors
    // fully transparent) fall back to the unpremultiplied weighted average.
    func interpolateComponent(_ v1: Double?, _ v2: Double?) -> ColorComponent {
        var e1: Double?
        var e2: Double?
        if let v1 = v1, let v2 = v2 {
            e1 = v1
            e2 = v2
        } else if let v2 = v2 {
            e1 = v2
            e2 = v2
        } else if let v1 = v1 {
            e1 = v1
            e2 = v1
        }
        guard let e1 = e1, let e2 = e2 else { return .none }
        if premultDenom != 0 {
            let p1 = nw1 * effA1 * e1
            let p2 = nw2 * effA2 * e2
            return .number((p1 + p2) / premultDenom)
        }
        return .number(nw1 * e1 + nw2 * e2)
    }

    var resultComponents: [ColorComponent] = []
    // L and the second component (chroma, or a/b in a cartesian space).
    for i in 0..<2 {
        resultComponents.append(interpolateComponent(
            cmResolve(c1.components[i], space: space, index: i),
            cmResolve(c2.components[i], space: space, index: i)))
    }

    if polar {
        // The hue. A color converted from another space has a derived hue that
        // is `none` when it was written as `none` (the lab-family conversion
        // carries the marker over, gray included) or when its chroma is a
        // known gray; a native color's hue is `none` only when it was written
        // as `none`. A `none` chroma is indeterminate, not a known gray: a
        // source like hwb(180, none, none) keeps its (converted) hue even
        // though its chroma masks out. A `none` hue is substituted from the
        // other color; the hue is never premultiplied (Color 5).
        let chroma1 = cmResolve(c1.components[1], space: space, index: 1)
        let chroma2 = cmResolve(c2.components[1], space: space, index: 1)
        let hue1None = c1.native
            ? cmIsNoneComponent(c1.components[2])
            : cmIsNoneComponent(c1.components[2])
                || (chroma1.map { $0 < cmLabFamilyGrayChroma(space) } ?? false)
        let hue2None = c2.native
            ? cmIsNoneComponent(c2.components[2])
            : cmIsNoneComponent(c2.components[2])
                || (chroma2.map { $0 < cmLabFamilyGrayChroma(space) } ?? false)
        var h1: Double?
        var h2: Double?
        if hue1None && !hue2None {
            h1 = cmResolve(c2.components[2], space: space, index: 2)
            h2 = h1
        } else if hue2None && !hue1None {
            h2 = cmResolve(c1.components[2], space: space, index: 2)
            h1 = h2
        } else if !hue1None && !hue2None {
            h1 = cmResolve(c1.components[2], space: space, index: 2)
            h2 = cmResolve(c2.components[2], space: space, index: 2)
        }
        if let h1 = h1, let h2 = h2 {
            let t = (nw1 + nw2) != 0 ? nw2 / (nw1 + nw2) : 0.5
            resultComponents.append(
                .number(interpolateHue(h1, h2, t: t, method: hueMethod)))
        } else {
            resultComponents.append(.none)
        }
    } else {
        // The cartesian b component.
        resultComponents.append(interpolateComponent(
            cmResolve(c1.components[2], space: space, index: 2),
            cmResolve(c2.components[2], space: space, index: 2)))
    }

    return CSSColor(space: space, components: resultComponents,
                    alpha: resultAlpha)
}