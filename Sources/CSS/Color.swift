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
    case displayP3
    case a98RGB
    case proPhotoRGB
    case rec2020
    case XYZ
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

    public init(space: ColorSpace, components: [ColorComponent],
                alpha: ColorComponent? = nil) {
        self.space = space
        self.components = components
        self.alpha = alpha
    }
}

/// Parse a color from a string (Color 4 §8.3 and §9). Returns nil when the
/// input is not a valid color.
///
/// M5 starts with the hex and named colors and the rgb()/hsl() families;
/// the other spaces, the conversions, gamut mapping, and color-mix() land
/// with the milestone's steps.
public func parseColor(_ input: String) -> CSSColor? {
    return nil
}