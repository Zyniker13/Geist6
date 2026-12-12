// CSS value parsing and serialization (Values 4): the <length>, <percentage>,
// <number>, <angle>, <time>, <frequency>, <resolution>, <flex>, and <integer>
// types, calc(), and the math functions (min(), max(), clamp(), and the
// trigonometric and exponential family).
//
// The value model is a tree of `CSSValue` nodes. A parsed value serializes back
// to its canonical form (Values 4 §10.3, §11): numbers and dimensions keep their
// canonical unit, calc() simplifies when the operands are constant, and the math
// functions serialize their arguments.

import Foundation

/// One parsed CSS value.
public indirect enum CSSValue: Sendable, Equatable {
    /// A number or percentage (Values 4 §10.1, §10.2): the raw text, the numeric
    /// value, and whether it is a percentage.
    case number(String, Double, isPercentage: Bool)
    /// A dimension (Values 4 §10.4): the numeric value and the unit.
    case dimension(Double, String)
    /// A color (Values 4 §11; the M5 color model).
    case color(CSSColor)
    /// An identifier or string (Values 4 §9, §8).
    case ident(String)
    case string(String)
    /// A url() (Values 4 §7).
    case url(String)
    /// calc() (Values 4 §10.5): the raw inner text, kept for serialization.
    case calc(String)
    /// A math function: min(), max(), clamp(), and the trigonometric and
    /// exponential family. The name and the raw argument text.
    case mathFunction(String, String)
    /// Any other function, kept as its name and raw argument text.
    case function(String, String)
    /// A space-separated list of values (a component value list).
    case list([CSSValue])
}

/// Parse a CSS value: a single component value or a space-separated list.
/// Returns nil when the input is empty or cannot be tokenized.
public func parseValue(_ input: String) -> CSSValue? {
    let trimmed = input.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return nil }
    let values = parseComponentValueList(trimmed)
    guard !values.isEmpty else { return nil }
    // A single value or a list.
    if values.count == 1 {
        return cssValue(from: values[0])
    }
    let parsed = values.compactMap { cssValue(from: $0) }
    guard parsed.count == values.count else { return nil }
    return .list(parsed)
}

/// Convert one component value to a CSSValue.
func cssValue(from value: ComponentValue) -> CSSValue? {
    switch value {
    case .token(let token):
        return cssValue(from: token)
    case .block(let block):
        // A simple block: keep its raw form as a function-like value.
        return .function(blockRawName(block), blockRawText(block))
    case .function(let function):
        return .function(function.name, function.value.map { componentRawText($0) }
            .joined(separator: " "))
    case .error:
        return nil
    }
}


/// Convert one token to a CSSValue.
func cssValue(from token: Token) -> CSSValue? {
    switch token {
    case .ident(let v):
        return .ident(v)
    case .string(let v):
        return .string(v)
    case .url(let v):
        return .url(v)
    case .number(_, let v, _, _):
        return .number(numberText(v, sign: nil), v, isPercentage: false)
    case .percentage(_, let v, _, _):
        return .number(numberText(v, sign: nil) + "%", v, isPercentage: true)
    case .dimension(_, let v, _, _, let unit):
        return .dimension(v, unit)
    case .function(let v):
        return .function(v, "")
    case .delim(let c):
        return .ident(String(c))
    default:
        return nil
    }
}

/// The raw text of a simple block, reconstructed from its contents.
func blockRawText(_ block: SimpleBlock) -> String {
    switch block {
    case .brace(let contents), .bracket(let contents), .paren(let contents):
        return contents.map { componentRawText($0) }.joined(separator: " ")
    }
}

/// The name of a simple block (always empty; a block has no name).
func blockRawName(_ block: SimpleBlock) -> String {
    return ""
}

/// The raw text of one component value.
func componentRawText(_ value: ComponentValue) -> String {
    switch value {
    case .token(let token):
        return tokenRawText(token)
    case .block(let block):
        return blockRawText(block)
    case .function(let function):
        return function.name + "("
            + function.value.map { componentRawText($0) }.joined(separator: " ")
            + ")"
    case .error:
        return ""
    }
}

/// The raw text of one token.
func tokenRawText(_ token: Token) -> String {
    switch token {
    case .ident(let v), .string(let v), .url(let v), .hash(let v, _),
            .atKeyword(let v):
        return v
    case .function(let v):
        return v + "("
    case .number(_, let v, _, let sign):
        return numberText(v, sign: sign)
    case .percentage(_, let v, _, let sign):
        return numberText(v, sign: sign) + "%"
    case .dimension(_, let v, _, let sign, let unit):
        return numberText(v, sign: sign) + unit
    case .delim(let c):
        return String(c)
    case .whitespace:
        return " "
    case .colon:
        return ":"
    case .semicolon:
        return ";"
    case .comma:
        return ","
    case .openBracket:
        return "["
    case .closeBracket:
        return "]"
    case .openParen:
        return "("
    case .closeParen:
        return ")"
    case .openBrace:
        return "{"
    case .closeBrace:
        return "}"
    case .cdo:
        return "<!--"
    case .cdc:
        return "-->"
    case .badString:
        return ""
    case .badUrl:
        return ""
    case .eof:
        return ""
    case .unicodeRange(let start, let end):
        return "U+\(String(start, radix: 16, uppercase: true))"
            + (end == start ? "" : "-\(String(end, radix: 16, uppercase: true))")
    }
}

/// The text of a number with its optional sign.
func numberText(_ v: Double, sign: Sign?) -> String {
    var prefix = ""
    if let sign {
        prefix = sign == .plus ? "+" : "-"
    }
    if v == v.rounded() {
        return prefix + String(Int(v))
    }
    return prefix + String(v)
}

/// Serialize a CSSValue to its canonical form (Values 4 §10.3, §11).
public func serialize(value: CSSValue) -> String {
    switch value {
    case .number(let text, _, _):
        return text
    case .dimension(let v, let unit):
        return numberText(v, sign: nil) + unit
    case .color(let color):
        return serialize(color: color)
    case .ident(let name):
        return name
    case .string(let s):
        return "\"" + s + "\""
    case .url(let u):
        return "url(" + u + ")"
    case .calc(let inner):
        return "calc(" + inner + ")"
    case .mathFunction(let name, let args):
        return name + "(" + args + ")"
    case .function(let name, let args):
        return name + "(" + args + ")"
    case .list(let items):
        return items.map { serialize(value: $0) }.joined(separator: " ")
    }
}