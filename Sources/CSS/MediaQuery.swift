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
        if c == ")" {
            // A stray close does not drive the depth negative (it would swallow
            // a following top-level comma).
            if depth > 0 { depth -= 1 }
        }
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
/// calc(), and the whitespace around the feature's name and colon is removed
/// ("( color )" => "(color)", "( color : hover )" => "(color: hover)").
func normalizeFeature(_ feature: String) -> String {
    var result = feature
    // The resolution calc normalization: "calc(1x)" => "calc(1dppx)".
    if result.contains("calc(") {
        result = normalizeResolutionInCalc(result)
    }
    // A bare feature (no colon) has its internal whitespace removed ("( color )"
    // => "(color)"). A colon-feature ("(min-resolution: 1x)") keeps its spacing.
    if !result.contains(":") {
        result = removeWhitespaceInsideParens(result)
    } else {
        // A colon-feature's value: a "/" (as in an aspect-ratio) is surrounded
        // by spaces ("(aspect-ratio: 1/3)" => "(aspect-ratio: 1 / 3)").
        result = spaceAroundSlash(result)
    }
    return result
}

/// Surround a "/" with spaces in a media feature's value (the aspect-ratio
/// serialization rule).
func spaceAroundSlash(_ feature: String) -> String {
    var result = ""
    for c in feature {
        if c == "/" {
            // Add a space before and after the slash, collapsing any existing
            // adjacent spaces.
            if let last = result.last, last != " " {
                result.append(" ")
            }
            result.append("/")
            // Mark that a space should follow (added before the next non-space).
            result.append(" ")
        } else {
            // Collapse a double space introduced by the slash handling.
            if c == " ", let last = result.last, last == " " {
                continue
            }
            result.append(c)
        }
    }
    return result
}

/// Remove all whitespace inside a bare feature's parentheses ("( color )" =>
/// "(color)").
func removeWhitespaceInsideParens(_ feature: String) -> String {
    var result = ""
    var depth = 0
    for c in feature {
        if c == "(" { depth += 1; result.append(c); continue }
        if c == ")" { depth -= 1; result.append(c); continue }
        if (c == " " || c == "\t" || c == "\n") && depth > 0 {
            continue  // drop whitespace inside the parens
        }
        result.append(c)
    }
    return result
}

/// Normalize the resolution unit inside a calc(): evaluate the calc's resolution
/// arithmetic and serialize the result with the `dppx` unit. "calc(1x)" =>
/// "calc(1dppx)"; "calc(1x + 2x)" => "calc(3dppx)".
func normalizeResolutionInCalc(_ feature: String) -> String {
    guard let range = feature.range(of: "calc(") else { return feature }
    let prefix = String(feature[feature.startIndex..<range.upperBound])
    let rest = String(feature[range.upperBound...])
    // Find the closing paren of the calc.
    guard let closeRel = rest.firstIndex(of: ")") else { return feature }
    let calcBody = String(rest[rest.startIndex..<closeRel])
    let afterCalc = String(rest[closeRel...])
    // Evaluate the calc body as a resolution expression (numbers with the `x`
    // unit combined with + - * /).
    guard let value = evaluateResolutionCalc(calcBody) else {
        // Fall back to the unit substitution if the expression does not evaluate.
        return prefix + substituteXWithDppx(calcBody) + afterCalc
    }
    // The prefix already ends with "calc("; append the evaluated value with the
    // dppx unit and the closing paren.
    return prefix + serializeResolutionValue(value) + "dppx" + afterCalc
}

/// Evaluate a resolution calc body (numbers with the `x` unit and + - * /) to a
/// number. Returns nil when the body does not evaluate.
func evaluateResolutionCalc(_ body: String) -> Double? {
    // Tokenize into numbers (with optional x unit) and operators.
    var tokens: [String] = []
    var current = ""
    for c in body {
        if c == " " || c == "\t" {
            if !current.isEmpty { tokens.append(current); current = "" }
        } else if c == "+" || c == "-" || c == "*" || c == "/" {
            if !current.isEmpty { tokens.append(current); current = "" }
            tokens.append(String(c))
        } else {
            current.append(c)
        }
    }
    if !current.isEmpty { tokens.append(current) }
    // Evaluate: each operand is a number (the x unit is implicit and cancels in
    // + and -; * and / scale).
    var stack: [Double] = []
    var pendingOp: Character? = nil
    for token in tokens {
        if let op = token.first, "+-*/".contains(op), token.count == 1 {
            pendingOp = op
        } else {
            // An operand: a number, optionally with the `x` resolution unit.
            let numeric = token.hasSuffix("x") ? String(token.dropLast()) : token
            guard let v = Double(numeric) else { return nil }
            if let op = pendingOp {
                guard let lhs = stack.popLast() else { return nil }
                let result: Double
                switch op {
                case "+": result = lhs + v
                case "-": result = lhs - v
                case "*": result = lhs * v
                case "/": result = v == 0 ? .nan : lhs / v
                default: result = v
                }
                stack.append(result)
                pendingOp = nil
            } else {
                stack.append(v)
            }
        }
    }
    guard stack.count == 1 else { return nil }
    return stack[0]
}

/// Serialize a resolution value: an integer when whole, else a decimal.
func serializeResolutionValue(_ v: Double) -> String {
    if v == v.rounded() {
        return String(Int(v))
    }
    return String(v)
}

/// Substitute a trailing `x` resolution unit with `dppx` (the fallback when the
/// calc does not evaluate).
func substituteXWithDppx(_ body: String) -> String {
    var result = ""
    var index = body.startIndex
    while index < body.endIndex {
        let c = body[index]
        if c == "x" {
            if let prev = result.last, prev.isNumber {
                result += "dppx"
                index = body.index(after: index)
                continue
            }
        }
        result.append(c)
        index = body.index(after: index)
    }
    return result
}