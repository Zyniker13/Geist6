// Media Queries 4 evaluation (MQ4 §4-§5, §10-§12): a parsed media query list
// is matched against a MediaEnvironment — the device the query is evaluated
// against. This is an additive surface next to the parsing/serialization path
// in MediaQuery.swift, which it does not touch: it reuses that file's
// top-level tokenizer (tokenizeMediaQuery) and comma splitter
// (splitMediaQueryList), then parses each query into a small AST and evaluates
// it.
//
// A query list is a comma- or `or`-separated list of queries (OR); each query
// is an optional `not`, an optional ignored `only`, an optional media type,
// and `and`-joined feature constraints. A feature is a boolean `(color)`, a
// colon form `(min-width: 800px)` (the `min-`/`max-` prefixes are the `>=`/
// `<=` range operators), or a range form `(width >= 800px)`. Unknown media
// features never match (MQ4: an unknown feature evaluates to false).
//
// Units resolve against the environment: lengths against the font size for
// em/rem, resolutions to dppx, ratios as width/height. Percentages in
// width/height resolve against the environment's own dimension.

/// The device a media query is evaluated against (MQ4 §4.1: the media
/// environment). Every feature compares against a field of this value; the
/// defaults describe a screen device at 1x with no user preferences.
public struct MediaEnvironment: Sendable {
    /// The media type of the environment: "screen" or "print".
    public var mediaType: String
    /// The viewport width in CSS pixels.
    public var width: Double
    /// The viewport height in CSS pixels.
    public var height: Double
    /// The font size em/rem feature values resolve against, in CSS pixels.
    public var fontSize: Double
    /// The screen resolution in dppx (device pixels per CSS pixel).
    public var resolution: Double
    /// The scanning process: "progressive" or "interlace".
    public var scan: String
    /// Whether the output device can handle color.
    public var color: Bool
    /// The hover capability: "hover" or "none".
    public var hover: String
    /// The primary pointing device: "fine", "coarse", or "none".
    public var pointer: String
    /// The display mode: "browser", "minimal-ui", "standalone", or
    /// "fullscreen".
    public var displayMode: String
    /// The color scheme preference: "light", "dark", or "no-preference".
    public var prefersColorScheme: String
    /// The reduced-motion preference: "no-preference" or "reduce".
    public var prefersReducedMotion: String
    /// The contrast preference: "no-preference", "more", "less", or
    /// "custom" (the legacy "standard"/"higher"/"lower" normalize to these).
    public var prefersContrast: String
    /// The reduced-transparency preference: "no-preference" or "reduce".
    public var prefersReducedTransparency: String
    /// The reduced-data preference: "no-preference" or "reduce".
    public var prefersReducedData: String

    public init(mediaType: String = "screen",
                width: Double = 1024,
                height: Double = 768,
                fontSize: Double = 16,
                resolution: Double = 1,
                scan: String = "progressive",
                color: Bool = true,
                hover: String = "hover",
                pointer: String = "fine",
                displayMode: String = "browser",
                prefersColorScheme: String = "no-preference",
                prefersReducedMotion: String = "no-preference",
                prefersContrast: String = "no-preference",
                prefersReducedTransparency: String = "no-preference",
                prefersReducedData: String = "no-preference") {
        self.mediaType = mediaType
        self.width = width
        self.height = height
        self.fontSize = fontSize
        self.resolution = resolution
        self.scan = scan
        self.color = color
        self.hover = hover
        self.pointer = pointer
        self.displayMode = displayMode
        self.prefersColorScheme = prefersColorScheme
        self.prefersReducedMotion = prefersReducedMotion
        self.prefersContrast = prefersContrast
        self.prefersReducedTransparency = prefersReducedTransparency
        self.prefersReducedData = prefersReducedData
    }

    /// The viewport's aspect ratio (width / height), or NaN when the height
    /// is zero.
    public var aspectRatio: Double {
        height == 0 ? .nan : width / height
    }
}

/// The relational operator of a feature constraint.
enum MediaFeatureOp: Sendable {
    /// The boolean form, `(color)`: the feature is supported.
    case boolean
    /// The colon form without a prefix, `(width: 800px)`: equality.
    case exact
    case greater
    case greaterEqual
    case less
    case lessEqual
}

/// A feature constraint's value, in the unit its feature compares in.
enum MediaFeatureValue: Sendable {
    /// A length resolved to CSS pixels.
    case length(Double)
    /// A length relative to the font size (em/rem), resolved at match time
    /// against the environment's font size.
    case relativeLength(Double)
    /// A percentage of the compared dimension (resolved at match time).
    case percent(Double)
    /// A ratio (width / height).
    case ratio(Double)
    /// A resolution in dppx.
    case resolution(Double)
    /// A lower-cased ident ("landscape", "reduce", …).
    case ident(String)
    /// A unitless number (the numeric `(color: 1)` form).
    case number(Double)
}

/// One parsed feature constraint: a base feature name (min-/max- stripped),
/// its operator, and its value (nil for the boolean form).
struct MediaFeatureConstraint: Sendable {
    var name: String
    var op: MediaFeatureOp
    var value: MediaFeatureValue?
}

/// One parsed query: an optional `not`, an optional media type (nil is `all`),
/// and the `and`-joined feature constraints. A `true`/`false` query carries a
/// constant instead.
struct MediaQueryQuery: Sendable {
    var negated: Bool
    var mediaType: String?
    var features: [MediaFeatureConstraint]
    var constant: Bool?
}

/// Whether a media query list matches the environment. A list that does not
/// parse (or is empty) matches nothing: MQ4's error recovery turns a malformed
/// query into `not all`, which never matches, and a list whose queries all
/// fail to parse therefore matches nothing.
public func mediaQueryMatches(_ input: String,
                              environment: MediaEnvironment) -> Bool {
    let queries = parseMediaQueryList(input)
    guard !queries.isEmpty else { return false }
    for query in queries {
        if mediaQuery(query, matches: environment) { return true }
    }
    return false
}

/// The value set of an ident-valued feature: the idents MQ4 (and the
/// tentative features the WPT tests) define for it. A query whose feature
/// value is not in the feature's value set is not a known query (the WPT's
/// query_is_known/query_is_unknown distinguish them). Returns nil for a
/// feature with no fixed value set (a numeric or length feature), whose value
/// is checked by its type instead.
func mediaFeatureValueSet(_ name: String) -> Set<String>? {
    switch name {
    case "orientation": return ["landscape", "portrait"]
    case "scan": return ["progressive", "interlace"]
    case "hover": return ["hover", "none"]
    case "pointer": return ["none", "coarse", "fine"]
    case "display-mode":
        return ["browser", "minimal-ui", "standalone", "fullscreen",
                "picture-in-picture", "application", "unframed",
                "window-controls-overlay"]
    case "prefers-color-scheme": return ["light", "dark"]
    case "prefers-reduced-motion": return ["no-preference", "reduce"]
    case "prefers-contrast":
        // The MQ4 values plus the legacy spellings (normalized by mediaIdent).
        return ["no-preference", "more", "less", "custom",
                "standard", "higher", "lower"]
    case "prefers-reduced-transparency": return ["no-preference", "reduce"]
    case "prefers-reduced-data": return ["no-preference", "reduce"]
    case "update": return ["none", "slow", "fast"]
    case "overflow-block", "overflow-inline":
        return ["none", "optional", "scroll", "paged"]
    case "dynamic-range", "video-dynamic-range":
        return ["standard", "high"]
    case "scripting": return ["none", "initial-only", "enabled"]
    case "forced-colors": return ["none", "active"]
    case "inverted-colors": return ["none", "inverted"]
    case "display-state":
        return ["normal", "minimized", "maximized", "fullscreen"]
    case "navigation-controls":
        return ["none", "back-button", "forward-button", "reload-button",
                "stop-button", "home-button", "next-button", "previous-button",
                "bookmarks-button", "open-search-button", "settings-button",
                "close-button"]
    case "resizable": return ["true", "false"]
    case "prefers-bold-text": return ["no-preference", "bold"]
    default: return nil
    }
}

/// Whether a media query list is "known" (the WPT's query_is_known): every
/// query in the list parses and every feature it names is a feature MQ4 (or
/// the tentative features) defines, with a value the feature accepts. A query
/// that names an unknown feature, or whose feature value is not valid for its
/// feature, is not known. The answer follows from the query alone — no device
/// is consulted — so it is a grammar assertion the parser answers.
public func mediaQueryKnown(_ input: String) -> Bool {
    let trimmed = input.trimmingCharacters(in: .whitespaces)
    if trimmed.isEmpty { return false }
    var sawQuery = false
    for part in splitMediaQueryList(trimmed) {
        for sub in splitOnOrKeyword(part) {
            guard let query = parseMediaQuery(sub) else { return false }
            // A constant query (true/false) is known.
            if query.constant != nil {
                sawQuery = true
                continue
            }
            // The media type must be a known type (or `all`/omitted).
            if let mediaType = query.mediaType,
               mediaType != "all",
               mediaType != "screen", mediaType != "print",
               mediaType != "tty", mediaType != "tv",
               mediaType != "embossed", mediaType != "braille",
               mediaType != "touch", mediaType != "projection",
               mediaType != "handheld", mediaType != "speech" {
                return false
            }
            for feature in query.features {
                guard mediaFeatureKnown(feature) else { return false }
            }
            sawQuery = true
        }
    }
    return sawQuery
}

/// Whether one feature constraint names a feature MQ4 (or the tentative
/// features) defines, with a value the feature accepts.
func mediaFeatureKnown(_ feature: MediaFeatureConstraint) -> Bool {
    // The feature name must be one the parser or the evaluator knows.
    let knownNames: Set<String> = [
        "width", "height", "device-width", "device-height", "aspect-ratio",
        "device-aspect-ratio", "color", "color-index", "monochrome",
        "resolution", "scan", "grid", "orientation", "hover", "pointer",
        "any-hover", "any-pointer", "display-mode", "prefers-color-scheme",
        "prefers-reduced-motion", "prefers-reduced-transparency",
        "prefers-reduced-data", "prefers-contrast", "update", "overflow-block",
        "overflow-inline", "dynamic-range", "video-dynamic-range", "scripting",
        "forced-colors", "inverted-colors", "display-state",
        "navigation-controls", "resizable", "prefers-bold-text",
    ]
    guard knownNames.contains(feature.name) else { return false }
    // An ident-valued feature takes only the boolean or colon form: the range
    // operators (>=, <=, >, <) and the `=`/`!=` spellings are for numeric and
    // length features, so an ident feature with a range operator is unknown
    // (the WPT's prefers-bold-text and prefers-contrast files pin this).
    if feature.op != .boolean && feature.op != .exact,
       mediaFeatureValueSet(feature.name) != nil {
        return false
    }
    // The value, when the feature takes one, must be valid for the feature.
    if let value = feature.value {
        switch value {
        case .ident(let ident):
            // An ident feature: the ident must be in the feature's value set.
            if let valueSet = mediaFeatureValueSet(feature.name) {
                guard valueSet.contains(mediaIdent(feature.name, ident))
                    || valueSet.contains(ident) else {
                    return false
                }
            }
        case .number:
            // A numeric feature (color, color-index, monochrome, grid,
            // aspect-ratio): any number is a valid value shape.
            break
        case .length, .relativeLength, .percent, .ratio, .resolution:
            // A length/ratio/resolution feature: the type was validated at
            // parse time (parseMediaFeatureValue returned nil otherwise).
            break
        }
    }
    return true
}

/// Parse a media query list into its queries. Commas and the `or` keyword
/// separate queries (they have the same precedence); each query is parsed on
/// its own, and a query that does not parse is dropped (it contributes no
/// match, the `not all` recovery). An empty or whitespace-only input yields no
/// queries.
func parseMediaQueryList(_ input: String) -> [MediaQueryQuery] {
    let trimmed = input.trimmingCharacters(in: .whitespaces)
    if trimmed.isEmpty { return [] }
    var queries: [MediaQueryQuery] = []
    for part in splitMediaQueryList(trimmed) {
        for sub in splitOnOrKeyword(part) {
            guard let query = parseMediaQuery(sub) else { continue }
            queries.append(query)
        }
    }
    return queries
}

/// Split a query-list part on the standalone `or` keyword (case-insensitive,
/// at word boundaries, outside parentheses). `or` separates queries exactly
/// like a comma.
func splitOnOrKeyword(_ text: String) -> [String] {
    let chars = Array(text)
    var parts: [String] = []
    var current = ""
    var depth = 0
    var i = 0
    func isIdentChar(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "-" || c == "_"
    }
    while i < chars.count {
        let c = chars[i]
        if c == "(" { depth += 1 }
        if c == ")" { depth -= 1 }
        let isOr = depth == 0
            && (c == "o" || c == "O")
            && i + 1 < chars.count
            && (chars[i + 1] == "r" || chars[i + 1] == "R")
            && (i == 0 || !isIdentChar(chars[i - 1]))
            && (i + 2 >= chars.count || !isIdentChar(chars[i + 2]))
        if isOr {
            if !current.trimmingCharacters(in: .whitespaces).isEmpty {
                parts.append(current)
            }
            current = ""
            i += 2
            continue
        }
        current.append(c)
        i += 1
    }
    if !current.trimmingCharacters(in: .whitespaces).isEmpty {
        parts.append(current)
    }
    return parts.map { $0.trimmingCharacters(in: .whitespaces) }
}

/// Parse one query: an optional `not`, an optional ignored `only`, a `true` /
/// `false` constant or a media type, then `and`-joined feature constraints.
/// Returns nil when the query does not parse.
func parseMediaQuery(_ text: String) -> MediaQueryQuery? {
    let tokens = tokenizeMediaQuery(text)
    guard !tokens.isEmpty else { return nil }
    var index = 0
    var negated = false
    // The leading `not` / `only` keywords.
    while index < tokens.count {
        let lower = tokens[index].lowercased()
        if lower == "not" { negated = true; index += 1; continue }
        if lower == "only" { index += 1; continue }
        break
    }
    guard index < tokens.count else { return nil }  // "not" alone is malformed
    var constant: Bool? = nil
    var mediaType: String? = nil
    let first = tokens[index]
    if first.hasPrefix("(") {
        // A feature-only query: no media type.
    } else {
        let lower = first.lowercased()
        if lower == "true" || lower == "false" {
            // The constant must be the whole query.
            guard tokens.count == 1 else { return nil }
            constant = (lower == "true")
            index += 1
        } else {
            mediaType = lower
            index += 1
        }
    }
    var features: [MediaFeatureConstraint] = []
    var afterFeature = false
    while index < tokens.count {
        let token = tokens[index]
        if token.hasPrefix("(") {
            // A feature must follow the type or an `and`.
            guard !afterFeature else { return nil }
            guard let feature = parseMediaFeature(token) else { return nil }
            features.append(feature)
            afterFeature = true
            index += 1
        } else if token.lowercased() == "and" {
            // `and` joins the type to the first feature, or feature to feature.
            index += 1
            guard index < tokens.count, tokens[index].hasPrefix("(") else {
                return nil
            }
            afterFeature = false
        } else {
            return nil  // an unexpected token: the query does not parse
        }
    }
    return MediaQueryQuery(negated: negated, mediaType: mediaType,
                           features: features, constant: constant)
}

/// Parse one feature constraint from its "(...)" token. The colon form takes
/// an optional `min-`/`max-` prefix (the `>=`/`<=` range operators); the range
/// form spells the operator out; the bare form is boolean.
func parseMediaFeature(_ token: String) -> MediaFeatureConstraint? {
    guard token.hasPrefix("("), token.hasSuffix(")") else { return nil }
    let inner = String(token.dropFirst().dropLast())
        .trimmingCharacters(in: .whitespaces)
    if inner.isEmpty { return nil }
    // The range form: a relational operator between the name and the value.
    // Check the two-character operators first.
    let rangeOps: [(String, MediaFeatureOp)] = [
        (">=", .greaterEqual), ("<=", .lessEqual),
        (">", .greater), ("<", .less),
    ]
    for (opText, op) in rangeOps {
        guard let range = inner.range(of: opText) else { continue }
        let name = String(inner[inner.startIndex..<range.lowerBound])
            .trimmingCharacters(in: .whitespaces).lowercased()
        let valueText = String(inner[range.upperBound...])
            .trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !valueText.isEmpty else { return nil }
        let (base, prefixOp) = stripMediaFeaturePrefix(name)
        // A min-/max- prefix combined with a range operator is malformed.
        guard prefixOp == nil else { return nil }
        guard let value = parseMediaFeatureValue(base, valueText) else {
            return nil
        }
        return MediaFeatureConstraint(name: base, op: op, value: value)
    }
    // The colon form: a name and a value.
    if let colon = inner.firstIndex(of: ":") {
        let name = String(inner[inner.startIndex..<colon])
            .trimmingCharacters(in: .whitespaces).lowercased()
        let valueText = String(inner[inner.index(after: colon)...])
            .trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        let (base, prefixOp) = stripMediaFeaturePrefix(name)
        let op = prefixOp ?? .exact
        guard let value = parseMediaFeatureValue(base, valueText) else {
            return nil
        }
        return MediaFeatureConstraint(name: base, op: op, value: value)
    }
    // The boolean form.
    let name = inner.trimmingCharacters(in: .whitespaces).lowercased()
    guard !name.isEmpty else { return nil }
    let (base, prefixOp) = stripMediaFeaturePrefix(name)
    // min-/max- require a value: "(min-width)" is malformed.
    guard prefixOp == nil else { return nil }
    return MediaFeatureConstraint(name: base, op: .boolean, value: nil)
}

/// Split a feature name into its base and the operator its `min-`/`max-`
/// prefix stands for.
func stripMediaFeaturePrefix(_ name: String) -> (base: String, op: MediaFeatureOp?) {
    if name.hasPrefix("min-") {
        return (String(name.dropFirst(4)), .greaterEqual)
    }
    if name.hasPrefix("max-") {
        return (String(name.dropFirst(4)), .lessEqual)
    }
    return (name, nil)
}

/// Parse a feature value in the unit its (base) feature compares in. Returns
/// nil when the value does not parse for the feature.
func parseMediaFeatureValue(_ name: String, _ raw: String) -> MediaFeatureValue? {
    let text = raw.trimmingCharacters(in: .whitespaces).lowercased()
    if text.isEmpty { return nil }
    switch name {
    case "width", "height":
        guard let value = parseMediaLengthValue(text) else { return nil }
        return value
    case "aspect-ratio":
        guard let ratio = mediaRatio(text) else { return nil }
        return .ratio(ratio)
    case "resolution":
        guard let dppx = mediaResolutionToDppx(text) else { return nil }
        return .resolution(dppx)
    case "color":
        guard let v = Double(text) else { return nil }
        return .number(v)
    default:
        // The ident features (orientation, scan, hover, pointer,
        // display-mode, prefers-*): the value is a lower-cased ident.
        return .ident(text)
    }
}

/// Split a leading number and its unit ("800px" -> (800, "px"), "2rem" ->
/// (2, "rem")). Returns nil when there is no number. The unit is lower-cased.
func splitMediaNumberAndUnit(_ text: String) -> (Double, String)? {
    var i = text.startIndex
    if i < text.endIndex, text[i] == "+" || text[i] == "-" {
        i = text.index(after: i)
    }
    var sawDigit = false
    while i < text.endIndex, text[i].isNumber || text[i] == "." {
        sawDigit = true
        i = text.index(after: i)
    }
    guard sawDigit else { return nil }
    let numberText = String(text[text.startIndex..<i])
    guard let value = Double(numberText) else { return nil }
    let unit = String(text[i...]).lowercased()
    return (value, unit)
}

/// Parse a width/height feature value: a percentage, an em/rem (kept relative
/// to the font size, resolved at match time), or an absolute length.
func parseMediaLengthValue(_ text: String) -> MediaFeatureValue? {
    if text.hasSuffix("%") {
        guard let v = Double(text.dropLast()) else { return nil }
        return .percent(v / 100)
    }
    guard let (value, unit) = splitMediaNumberAndUnit(text) else { return nil }
    switch unit {
    case "em", "rem":
        return .relativeLength(value)
    case "px", "cm", "mm", "q", "in", "pc", "pt":
        return .length(value * mediaUnitToPixels(unit))
    default:
        return nil
    }
}

/// The pixels one CSS unit of `unit` is (em/rem are relative and resolved
/// elsewhere). The CSS inch is 96px.
func mediaUnitToPixels(_ unit: String) -> Double {
    switch unit {
    case "px": return 1
    case "cm": return 96 / 2.54
    case "mm": return 96 / 25.4
    case "q": return 96 / 25.4 / 4  // a quarter of a millimetre
    case "in": return 96
    case "pc": return 16
    case "pt": return 96 / 72
    default: return 1
    }
}

/// Resolve a resolution to dppx. The `x` unit is dppx; dpcm is dots per
/// centimetre and dpi dots per inch (96dpi = 1dppx, 1dpcm = 2.54/96 dppx).
func mediaResolutionToDppx(_ text: String) -> Double? {
    guard let (value, unit) = splitMediaNumberAndUnit(text) else { return nil }
    switch unit {
    case "dppx", "x": return value
    case "dpcm": return value * 2.54 / 96
    case "dpi": return value / 96
    default: return nil
    }
}

/// Parse a ratio: "a/b" or a bare number. Returns nil when either side is
/// missing or the denominator is zero.
func mediaRatio(_ text: String) -> Double? {
    if let slash = text.firstIndex(of: "/") {
        let numerator = Double(text[text.startIndex..<slash]
            .trimmingCharacters(in: .whitespaces))
        let denominator = Double(text[text.index(after: slash)...]
            .trimmingCharacters(in: .whitespaces))
        guard let numerator, let denominator, denominator != 0 else {
            return nil
        }
        return numerator / denominator
    }
    return Double(text)
}

/// Whether one parsed query matches the environment. A `true`/`false` constant
/// query is its constant; otherwise the media type must match (an omitted type
/// or `all` matches any), every feature constraint must match, and `not`
/// negates the whole query.
func mediaQuery(_ query: MediaQueryQuery, matches env: MediaEnvironment) -> Bool {
    if let constant = query.constant { return constant }
    var typeMatches = true
    if let mediaType = query.mediaType {
        typeMatches = mediaType == "all" || mediaType == env.mediaType
    }
    var matches = typeMatches
    if matches {
        for feature in query.features {
            if !mediaFeature(feature, matches: env) {
                matches = false
                break
            }
        }
    }
    return query.negated ? !matches : matches
}

/// Whether one feature constraint matches the environment. Unknown features
/// never match (MQ4: an unknown feature evaluates to false).
func mediaFeature(_ feature: MediaFeatureConstraint,
                  matches env: MediaEnvironment) -> Bool {
    // The boolean form: the feature is supported.
    if feature.op == .boolean {
        switch feature.name {
        case "color": return env.color
        case "hover": return env.hover == "hover"
        case "pointer": return env.pointer != "none"
        default: return false
        }
    }
    guard let value = feature.value else { return false }
    switch feature.name {
    case "width", "height":
        // The actual is the environment's own dimension; the constraint is the
        // feature value resolved against that dimension (a percentage resolves
        // against it, a length is itself).
        let dimension = feature.name == "width" ? env.width : env.height
        let expected = constraintDouble(value, dimension: dimension, env: env)
        return mediaCompare(dimension, feature.op, expected)
    case "aspect-ratio":
        guard case .ratio(let expected) = value else { return false }
        return mediaCompare(env.aspectRatio, feature.op, expected)
    case "resolution":
        guard case .resolution(let expected) = value else { return false }
        return mediaCompare(env.resolution, feature.op, expected)
    case "color":
        guard case .number(let expected) = value else { return false }
        return mediaCompare(env.color ? 1 : 0, feature.op, expected)
    case "orientation", "scan", "hover", "pointer", "display-mode",
            "prefers-color-scheme", "prefers-reduced-motion",
            "prefers-contrast", "prefers-reduced-transparency",
            "prefers-reduced-data":
        guard case .ident(let expected) = value else { return false }
        return mediaIdent(feature.name, expected) ==
            mediaEnvironmentIdent(feature.name, env)
    default:
        // An unknown feature never matches.
        return false
    }
}

/// The constraint's value as the number to compare a width/height feature
/// against: a length is itself, an em/rem is the font size times its number, a
/// percentage is its fraction of the dimension.
func constraintDouble(_ value: MediaFeatureValue, dimension: Double,
                      env: MediaEnvironment) -> Double {
    switch value {
    case .length(let px): return px
    case .relativeLength(let em): return em * env.fontSize
    case .percent(let fraction): return fraction * dimension
    default: return 0
    }
}

/// Compare two numbers with the constraint's operator. Equality uses a small
/// relative tolerance so a ratio computed as a division matches the same ratio
/// written as "a/b".
func mediaCompare(_ actual: Double, _ op: MediaFeatureOp,
                  _ expected: Double) -> Bool {
    switch op {
    case .exact:
        let scale = max(1, abs(actual), abs(expected))
        return abs(actual - expected) <= 1e-9 * scale
    case .greater: return actual > expected
    case .greaterEqual: return actual >= expected
    case .less: return actual < expected
    case .lessEqual: return actual <= expected
    case .boolean: return false
    }
}

/// The environment's value for an ident feature, lower-cased. Orientation is
/// derived from the viewport: landscape when the width exceeds the height.
func mediaEnvironmentIdent(_ name: String, _ env: MediaEnvironment) -> String {
    switch name {
    case "orientation":
        return env.width > env.height ? "landscape" : "portrait"
    case "scan": return env.scan
    case "hover": return env.hover
    case "pointer": return env.pointer
    case "display-mode": return env.displayMode
    case "prefers-color-scheme": return env.prefersColorScheme
    case "prefers-reduced-motion": return env.prefersReducedMotion
    case "prefers-contrast": return env.prefersContrast
    case "prefers-reduced-transparency":
        return env.prefersReducedTransparency
    case "prefers-reduced-data": return env.prefersReducedData
    default: return ""
    }
}

/// Normalize an ident for comparison: the legacy prefers-contrast values map
/// onto the MQ4 ones ("standard" -> "no-preference", "higher" -> "more",
/// "lower" -> "less").
func mediaIdent(_ name: String, _ ident: String) -> String {
    let lower = ident.lowercased()
    switch name {
    case "prefers-contrast":
        switch lower {
        case "standard": return "no-preference"
        case "higher": return "more"
        case "lower": return "less"
        default: return lower
        }
    default:
        return lower
    }
}
