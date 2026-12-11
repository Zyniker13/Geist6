// CSS tokens: the Syntax §4.1 railroad diagram as a Swift type.
//
// Every token the tokenizer can produce, with the fields the spec gives
// it. `TokenStream` is the spec's stream of tokens; this file is only the
// vocabulary.

/// A hash token's type flag (Syntax §4.1): "id" when the value is an
/// ident sequence, "unrestricted" otherwise.
public enum HashType: Sendable, Equatable, Hashable {
    case id
    case unrestricted
}

/// A number token's type flag: "integer" when no fraction or exponent was
/// present, "number" otherwise.
public enum NumberType: Sendable, Equatable, Hashable {
    case integer
    case number
}

/// A number token's optional sign character.
public enum Sign: Sendable, Equatable, Hashable {
    case plus
    case minus
}

/// One token of the input stream (Syntax §4.1).
public enum Token: Sendable, Equatable, Hashable {
    case ident(String)
    case function(String)
    case atKeyword(String)
    case hash(String, HashType)
    case string(String)
    case badString
    case url(String)
    case badUrl
    case number(String, Double, NumberType, Sign?)
    case percentage(String, Double, NumberType, Sign?)
    case dimension(String, Double, NumberType, Sign?, String)
    case unicodeRange(start: UInt32, end: UInt32)
    case delim(Character)
    case whitespace
    case cdo
    case cdc
    case colon
    case semicolon
    case comma
    case openBracket
    case closeBracket
    case openParen
    case closeParen
    case openBrace
    case closeBrace
    case eof

    /// A token's value where the spec says a token "has a value"
    /// (ident-like, string, url, delim, number-with-string).
    public var value: String? {
        switch self {
        case .ident(let v), .function(let v), .atKeyword(let v),
                .hash(let v, _), .string(let v), .url(let v),
                .number(let v, _, _, _), .percentage(let v, _, _, _),
                .dimension(let v, _, _, _, _):
            return v
        case .delim(let c):
            return String(c)
        default:
            return nil
        }
    }
}