// Serialization (CSS Syntax §9): turning the tree back into CSS so that
// parsing the result produces the same data structures as parsing the
// original (§9's round-trip requirement).
//
// The spec leaves general CSS serialization to CSSOM and the individual
// feature specs; what it does require is the round-trip, plus three
// concrete rules:
//
//   - A delim token containing U+005C REVERSE SOLIDUS serializes as the
//     backslash followed by a newline.
//   - An "unrestricted" hash token may need less escaping than an "id"
//     hash token with the same value.
//   - A dimension token's unit may need escaping to disambiguate from
//     scientific notation.
//   - A consecutive token pair listed in the §9 table must be separated by
//     a comment (an empty comment, /**/, when the tokenizer did not
//     preserve the original one).

/// Serialize a whole stylesheet (a list of rules) back to CSS.
public func serialize(rules: [Rule]) -> String {
    rules.map { serialize(rule: $0) }.joined(separator: "")
}

/// Serialize one rule.
func serialize(rule: Rule) -> String {
    switch rule {
    case .qualified(let q):
        return serialize(prelude: q.prelude)
            + "{"
            + serialize(declarations: q.declarations)
            + q.childRules.map { serialize(rule: $0) }.joined(separator: "")
            + "}"
    case .at(let a):
        var result = "@" + serializeIdent(a.name)
        if !a.prelude.isEmpty {
            result += serialize(prelude: a.prelude)
        }
        if let block = a.block {
            result += "{" + serialize(blockContents: block) + "}"
        } else {
            result += ";"
        }
        return result
    }
}

/// Serialize a list of declarations.
func serialize(declarations: [Declaration]) -> String {
    declarations.map { serialize(declaration: $0) }.joined(separator: "")
}

/// Serialize one declaration.
func serialize(declaration: Declaration) -> String {
    var result = serializeIdent(declaration.name) + ":"
    result += serialize(componentValues: declaration.value)
    if declaration.important {
        result += "!important"
    }
    result += ";"
    return result
}

/// Serialize a block's contents.
func serialize(blockContents: [BlockContent]) -> String {
    blockContents.map { content in
        switch content {
        case .rule(let rule):
            return serialize(rule: rule)
        case .declarations(let decls):
            return serialize(declarations: decls)
        }
    }.joined(separator: "")
}

/// Serialize a list of component values (a prelude or a declaration
/// value).
func serialize(componentValues: [ComponentValue]) -> String {
    var result = ""
    var previous: ComponentValue? = nil
    for value in componentValues {
        if let previous, needsComment(between: previous, second: value) {
            result += "/**/"
        }
        result += serialize(componentValue: value)
        previous = value
    }
    return result
}

/// Serialize one component value.
func serialize(componentValue: ComponentValue) -> String {
    switch componentValue {
    case .token(let token):
        return serialize(token: token)
    case .block(let block):
        return serialize(simpleBlock: block)
    case .function(let function):
        return serialize(function: function)
    case .error:
        // An error component value has no serialization; emit nothing.
        return ""
    }
}

/// Serialize a simple block.
func serialize(simpleBlock: SimpleBlock) -> String {
    let open: String
    let close: String
    let contents: [ComponentValue]
    switch simpleBlock {
    case .brace(let c): open = "{"; close = "}"; contents = c
    case .bracket(let c): open = "["; close = "]"; contents = c
    case .paren(let c): open = "("; close = ")"; contents = c
    }
    return open + serialize(componentValues: contents) + close
}

/// Serialize a function.
func serialize(function: Function) -> String {
    serializeIdent(function.name) + "("
        + serialize(componentValues: function.value) + ")"
}

/// Serialize one token.
func serialize(token: Token) -> String {
    switch token {
    case .ident(let v):
        return serializeIdent(v)
    case .function(let v):
        return serializeIdent(v) + "("
    case .atKeyword(let v):
        return "@" + serializeIdent(v)
    case .hash(let v, let type):
        return "#" + serializeHash(v, type: type)
    case .string(let v):
        return "\"" + serializeString(v) + "\""
    case .badString:
        return ""
    case .url(let v):
        return "url(\"" + serializeString(v) + "\")"
    case .badUrl:
        return ""
    case .number(let repr, _, _, _):
        return repr
    case .percentage(let repr, _, _, _):
        // The percentage token's repr is the number without the "%" (the "%"
        // is consumed separately by the tokenizer), so it is appended here.
        return repr + "%"
    case .dimension(let repr, _, _, _, let unit):
        return repr + serializeDimensionUnit(unit)
    case .unicodeRange(let start, let end):
        return serializeUnicodeRange(start: start, end: end)
    case .delim(let c):
        // §9: a backslash delim serializes as a backslash followed by a
        // newline.
        if c == "\\" { return "\\\n" }
        return String(c)
    case .whitespace:
        return " "
    case .cdo:
        return "<!--"
    case .cdc:
        return "-->"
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
    case .eof:
        return ""
    }
}

/// Serialize a prelude (a list of component values) with the §9 comment
/// rule applied between consecutive tokens.
func serialize(prelude: [ComponentValue]) -> String {
    serialize(componentValues: prelude)
}

/// Serialize an identifier, escaping the characters that need it. An empty
/// string serializes as nothing (the caller handles the empty case).
func serializeIdent(_ value: String) -> String {
    if value.isEmpty { return "" }
    let escapeFirst = needsIdentEscapeFirst(value)
    var result = ""
    for (index, character) in value.enumerated() {
        if index == 0 {
            if escapeFirst {
                result += escape(character)
            } else {
                result.append(character)
            }
        } else if needsIdentEscape(character) {
            result += escape(character)
        } else {
            result.append(character)
        }
    }
    return result
}

/// Whether the first character of an ident needs escaping. A leading
/// digit needs escaping. A leading "-" needs escaping only when the
/// second character is a digit: "-foo" and "--foo" re-tokenize as
/// idents, but "-0foo" would re-tokenize as a dimension, and a lone
/// "-" is a valid ident (CSS Syntax §9 round-trip).
func needsIdentEscapeFirst(_ value: String) -> Bool {
    guard let first = value.first else { return false }
    if first.isNumber { return true }
    if first == "-" {
        guard value.count > 1 else { return false }
        let second = value[value.index(after: value.startIndex)]
        return second.isNumber
    }
    return needsIdentEscape(first)
}

/// Whether a character inside an ident needs escaping.
func needsIdentEscape(_ c: Character) -> Bool {
    let scalar = c.unicodeScalars.first!.value
    // Non-ASCII, non-printable, or code points that are not ident code
    // points need escaping.
    if scalar > 0x7E { return true }
    if scalar < 0x20 { return true }
    switch c {
    case "\"", "\\", "'":
        return true
    default:
        return false
    }
}

/// Escape one character in an ident: a backslash followed by the
/// character, or a backslash-hex for non-printable code points.
func escape(_ c: Character) -> String {
    let scalar = c.unicodeScalars.first!.value
    if scalar < 0x20 || scalar == 0x7F {
        // A non-printable code point: a backslash, up to six hex digits,
        // and a space terminator.
        let hex = String(scalar, radix: 16)
        return "\\\\" + hex + " "
    }
    return "\\\\" + String(c)
}

/// Serialize a hash token's value. A hash value is NOT an identifier: the `#`
/// that precedes it delimits it, so a leading digit or `-` needs no escape
/// (`#000` serializes as `#000`, not `#\000`). Only characters that would
/// break re-tokenization — a space, quote, backslash, or non-printable code
/// point — are escaped (the same set `needsIdentEscape` covers, minus the
/// leading-digit rule that applies to identifiers but not hash values).
func serializeHash(_ value: String, type: HashType) -> String {
    if value.isEmpty { return "" }
    var result = ""
    for character in value {
        if needsIdentEscape(character) {
            result += escape(character)
        } else {
            result.append(character)
        }
    }
    return result
}

/// Serialize a string token's value (inside the quotes).
func serializeString(_ value: String) -> String {
    var result = ""
    for character in value {
        switch character {
        case "\"", "\\":
            result += "\\\(character)"
        case "\n":
            result += "\\\n"
        default:
            result.append(character)
        }
    }
    return result
}

/// Serialize a dimension token's unit, escaping it to disambiguate from
/// scientific notation (§9) and for any character that needs it.
func serializeDimensionUnit(_ unit: String) -> String {
    if unit.isEmpty { return "" }
    // A unit that starts with a digit or "e"/"E" followed by a sign or
    // digit could be read as scientific notation; escape the first
    // character.
    var result = ""
    for (index, character) in unit.enumerated() {
        if index == 0 {
            if character == "e" || character == "E" || character.isNumber {
                result += escape(character)
            } else if needsIdentEscape(character) {
                result += escape(character)
            } else {
                result.append(character)
            }
        } else if needsIdentEscape(character) {
            result += escape(character)
        } else {
            result.append(character)
        }
    }
    return result
}

/// Serialize a unicode-range token (§4.3.14): "U+" the start, then "-" the
/// end when they differ.
func serializeUnicodeRange(start: UInt32, end: UInt32) -> String {
    if start == end {
        return "U+" + hexUpper(start)
    }
    return "U+" + hexUpper(start) + "-" + hexUpper(end)
}

/// Uppercase hexadecimal, without Foundation's String(format:).
func hexUpper(_ v: UInt32) -> String {
    let digits: [Character] = ["0","1","2","3","4","5","6","7","8","9",
                               "A","B","C","D","E","F"]
    if v == 0 { return "0" }
    var remaining = v
    var result = [Character]()
    while remaining > 0 {
        result.append(digits[Int(remaining % 16)])
        remaining /= 16
    }
    return String(result.reversed())
}

/// Whether a comment (/**/) must be inserted between two consecutive
/// component values, per the §9 table. The table's row and column headings
/// are token kinds and single-character delims; a ✗ in the cell means the
/// pair must be separated by a comment.
func needsComment(between first: ComponentValue, second: ComponentValue) -> Bool {
    let firstKind = tokenPairKind(first)
    let secondKind = tokenPairKind(second)
    guard let firstKind, let secondKind else { return false }
    return pairTable[firstKind]?.contains(secondKind) ?? false
}

/// The §9 pair-table row/column key for a component value.
func tokenPairKind(_ value: ComponentValue) -> String? {
    switch value {
    case .token(let token):
        return tokenPairKey(token)
    case .block, .function, .error:
        return nil
    }
}

/// The §9 pair-table row/column key for a token.
func tokenPairKey(_ token: Token) -> String? {
    switch token {
    case .ident: return "ident"
    case .function: return "function"
    case .url: return "url"
    case .badUrl: return "badurl"
    case .number, .percentage: return "number"
    case .dimension: return "dimension"
    case .cdo: return "cdc"
    case .atKeyword: return "at-keyword"
    case .hash: return "hash"
    case .delim(let c):
        // Single characters represent a delim token; "(" represents a
        // (-token.
        return String(c)
    default:
        return nil
    }
}

/// The §9 pair table: for each row key, the set of column keys that require
/// a comment between the pair. Built from the spec's table.
let pairTable: [String: Set<String>] = [
    // ident row: ✗ against function, url, bad url, -, number, percentage,
    // dimension, CDC, (, *, %.
    "ident": ["function", "url", "badurl", "-", "number", "percentage",
              "dimension", "cdc", "(", "*", "%"],
    // at-keyword row: ✗ against function, url, bad url, -, number,
    // percentage, dimension, CDC, (, *, %.
    "at-keyword": ["function", "url", "badurl", "-", "number", "percentage",
                   "dimension", "cdc", "(", "*", "%"],
    // hash row: ✗ against function, url, bad url, -, number, percentage,
    // dimension, CDC, (, *, %.
    "hash": ["function", "url", "badurl", "-", "number", "percentage",
             "dimension", "cdc", "(", "*", "%"],
    // dimension row: ✗ against function, url, bad url, -, number,
    // percentage, dimension, CDC, (, *, %.
    "dimension": ["function", "url", "badurl", "-", "number", "percentage",
                  "dimension", "cdc", "(", "*", "%"],
    // "#" row: ✗ against function, url, bad url, -, number, percentage,
    // dimension, CDC, (, *, %.
    "#": ["function", "url", "badurl", "-", "number", "percentage",
          "dimension", "cdc", "(", "*", "%"],
    // "-" row: ✗ against function, url, bad url, -, number, percentage,
    // dimension, CDC, (, *, %.
    "-": ["function", "url", "badurl", "-", "number", "percentage",
          "dimension", "cdc", "(", "*", "%"],
    // number row: ✗ against function, url, bad url, -, number, percentage,
    // dimension, CDC, (, and * (but not %).
    "number": ["function", "url", "badurl", "-", "number", "percentage",
               "dimension", "cdc", "(", "*"],
    // "@" row: ✗ against function, url, bad url, -, (, and *.
    "@": ["function", "url", "badurl", "-", "(", "*"],
    // "." row: ✗ against number, percentage, dimension.
    ".": ["number", "percentage", "dimension"],
    // "+" row: ✗ against number, percentage, dimension.
    "+": ["number", "percentage", "dimension"],
    // "/" row: ✗ against *.
    "/": ["*"],
]