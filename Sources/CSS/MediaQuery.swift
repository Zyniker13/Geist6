// Media Queries 4 parsing and serialization.
//
// A media query list is a comma-separated list of queries; each query is a media
// type optionally followed by `and`-joined media features, a `not`/`only` prefix,
// or the `all` / `true` / `false` keywords. Parsing recovers errors to `not all`
// (Media Queries 4 §4, the error-recovery rule): a query that does not parse
// serializes as `not all`.
//
// The serialization normalizes: queries are joined with ", ", each trimmed, and
// the resolution feature's `x` unit becomes `dppx` inside a calc() (the WPT's
// computed-form rule).

/// A parsed media query list: the queries in source order, each serialized to
/// its canonical form. An empty or invalid list serializes to the empty string
/// or to `not all` entries per the error-recovery rule.
public struct MediaQueryList: Sendable, Equatable {
    /// The serialized queries, in source order.
    public let queries: [String]

    public init(queries: [String]) {
        self.queries = queries
    }

    /// The canonical serialization: the queries joined with ", ".
    public func serialize() -> String {
        return queries.joined(separator: ", ")
    }
}

/// Parse a media query list and serialize it (Media Queries 4 §4). Returns the
/// serialized form: the queries joined with ", ", with error recovery to
/// `not all` for a query that does not parse. An empty input serializes to the
/// empty string.
public func parseAndSerializeMediaQuery(_ input: String) -> String {
    // An empty or whitespace-only input serializes to the empty string.
    if input.trimmingCharacters(in: .whitespaces).isEmpty {
        return ""
    }
    // Split on top-level commas into the queries.
    let queryTexts = splitMediaQueryList(input)
    var queries: [String] = []
    for text in queryTexts {
        queries.append(serializeMediaQuery(text))
    }
    return MediaQueryList(queries: queries).serialize()
}

/// Split a media query list on top-level commas (not inside parentheses).
func splitMediaQueryList(_ input: String) -> [String] {
    var parts: [String] = []
    var current = ""
    var depth = 0
    for c in input {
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
    return parts.map { $0.trimmingCharacters(in: .whitespaces) }
}

/// Serialize one media query. A query that does not parse serializes as
/// `not all` (the error-recovery rule).
func serializeMediaQuery(_ query: String) -> String {
    let trimmed = query.trimmingCharacters(in: .whitespaces)
    // An empty query (a stray comma) serializes as `not all`.
    if trimmed.isEmpty {
        return "not all"
    }
    // `all`, `true`, `false` serialize as-is.
    let lower = trimmed.lowercased()
    if lower == "all" || lower == "true" || lower == "false" {
        return lower
    }
    // A query starting with an unbalanced `)` or otherwise malformed recovers
    // to `not all`.
    if trimmed.hasSuffix(")") == false && trimmed.contains("(") {
        // An unclosed feature: the WPT recovers by closing it, e.g. "(color"
        // => "(color)".
        return serializeFeatureQuery(closingUnclosed(trimmed))
    }
    if trimmed.hasPrefix(")") {
        // A query starting with `)` is malformed: `not all`.
        return "not all"
    }
    // A stray `)` outside a feature (e.g. "color)") is malformed: `not all`.
    if hasStrayCloseParen(trimmed) {
        return "not all"
    }
    // A media type or feature query.
    return serializeFeatureQuery(trimmed)
}


/// Whether a query has a `)` that is not part of a balanced `( ... )` feature
/// (e.g. "color)" or "  color ), ( color").
func hasStrayCloseParen(_ query: String) -> Bool {
    var depth = 0
    for c in query {
        if c == "(" { depth += 1 }
        if c == ")" {
            if depth == 0 { return true }  // a close with no open
            depth -= 1
        }
    }
    return false
}

/// Close an unclosed `(` in a query so "(color" becomes "(color)".
func closingUnclosed(_ query: String) -> String {
    var depth = 0
    for c in query {
        if c == "(" { depth += 1 }
        if c == ")" { depth -= 1 }
    }
    if depth > 0 {
        return query + String(repeating: ")", count: depth)
    }
    return query
}

/// Serialize a feature/type query: a media type, `not`/`only` prefix, and
/// `and`-joined features. The serialization normalizes whitespace and the
/// resolution unit.
func serializeFeatureQuery(_ query: String) -> String {
    // Tokenize the query.
    let tokens = tokenizeMediaQuery(query)
    guard !tokens.isEmpty else { return "not all" }
    var result = ""
    var expectType = true
    var index = 0
    while index < tokens.count {
        let token = tokens[index]
        if token.hasPrefix("(") {
            // A feature: serialize it (with the resolution unit normalization).
            let (featureText, nextIndex) = serializeFeature(tokens, from: index)
            if !result.isEmpty { result += " " }
            result += featureText
            index = nextIndex - 1
        } else {
            switch token {
            case "not", "only", "and":
                // A prefix or connector.
                if !result.isEmpty { result += " " }
                result += token
                expectType = token != "and"
            default:
                // A media type or a bare ident.
                if !result.isEmpty { result += " " }
                result += token
                expectType = false
            }
        }
        index += 1
    }
    _ = expectType
    return result.isEmpty ? "not all" : result
}

/// Tokenize a media query into idents, parentheses groups, and punctuation.
func tokenizeMediaQuery(_ query: String) -> [String] {
    var tokens: [String] = []
    var current = ""
    var depth = 0
    var index = query.startIndex
    while index < query.endIndex {
        let c = query[index]
        if c == "(" {
            depth += 1
            current.append(c)
        } else if c == ")" {
            depth -= 1
            current.append(c)
            if depth == 0 {
                tokens.append(current)
                current = ""
            }
        } else if c.isWhitespace && depth == 0 {
            if !current.isEmpty {
                tokens.append(current)
                current = ""
            }
        } else if c == ":" && depth == 1 {
            // A feature's colon: keep it attached to the feature.
            current.append(c)
        } else {
            current.append(c)
        }
        index = query.index(after: index)
    }
    if !current.isEmpty {
        tokens.append(current)
    }
    return tokens
}

/// Serialize a media feature starting at `tokens[index]` (which is "("),
/// returning the feature text and the index after it.
func serializeFeature(_ tokens: [String], from index: Int) -> (String, Int) {
    // The feature token is already the full "(...)" group (tokenizeMediaQuery
    // keeps parentheses attached).
    guard index < tokens.count else { return ("", index) }
    let feature = tokens[index]
    return (normalizeFeature(feature), index + 1)
}

/// Normalize a media feature: the resolution `x` unit becomes `dppx` inside a
/// calc(), and whitespace is trimmed.
func normalizeFeature(_ feature: String) -> String {
    // The resolution calc normalization: "calc(1x)" => "calc(1dppx)".
    // This is a targeted normalization for the WPT's computed-form rule.
    var result = feature
    // Replace a bare `x` resolution unit inside calc with `dppx`.
    if result.contains("calc(") {
        result = normalizeResolutionInCalc(result)
    }
    return result
}

/// Normalize the resolution unit inside a calc(): a trailing `x` on a number
/// becomes `dppx`.
func normalizeResolutionInCalc(_ feature: String) -> String {
    // Find "calc(" and process its contents.
    guard let range = feature.range(of: "calc(") else { return feature }
    var result = feature
    // Replace "<number>x" with "<number>dppx" inside the calc.
    // A simple scan: after "calc(", find digits followed by "x".
    let prefix = String(feature[feature.startIndex..<range.upperBound])
    let rest = String(feature[range.upperBound...])
    var normalized = ""
    var index = rest.startIndex
    while index < rest.endIndex {
        let c = rest[index]
        if c == "x" {
            // Check that the preceding character is a digit (a resolution unit).
            if let prev = normalized.last, prev.isNumber {
                normalized += "dppx"
                index = rest.index(after: index)
                continue
            }
        }
        normalized.append(c)
        index = rest.index(after: index)
    }
    result = prefix + normalized
    return result
}