// Component values: CSS Syntax §5.5.7-§5.5.10.
//
// A component value is a token, a simple block, or a function with its
// parsed contents. The css-parsing-tests component-value oracles compare
// against `parseComponentValueList`, which is the tokenizer-facing entry
// point: it tokenizes and consumes component values in one pass.

/// A simple block: a {-token>, <[-token>, or <(-token> with its contents
/// as component values (Syntax §5.5.9).
public enum SimpleBlock: Sendable, Equatable, Hashable {
    case brace([ComponentValue])
    case bracket([ComponentValue])
    case paren([ComponentValue])
}

/// A function token with its parsed contents (Syntax §5.5.10).
public struct Function: Sendable, Equatable, Hashable {
    public var name: String
    public var value: [ComponentValue]

    public init(name: String, value: [ComponentValue]) {
        self.name = name
        self.value = value
    }
}

/// A component value: a token, a simple block, a function with its
/// contents, or a parse-error marker (Syntax §5.5.8). The oracle records
/// a stray close bracket inside a block as ["error", char] in the block's
/// contents; that is surfaced as .error.
public indirect enum ComponentValue: Sendable, Equatable, Hashable {
    case token(Token)
    case block(SimpleBlock)
    case function(Function)
    case error(String)
}

/// Consume a list of component values (Syntax §5.5.7): every component
/// value until EOF, a stop token, or (when nested) a close brace.
///
/// This is the tokenizer-facing entry point the css-parsing-tests
/// component-value oracles compare against.
public func parseComponentValueList(_ input: String,
                                    stop: Token? = nil,
                                    nested: Bool = false)
    -> [ComponentValue] {
    var tokenizer = Tokenizer(input)
    var values: [ComponentValue] = []
    var guardCount = 0
    while true {
        guardCount += 1
        if guardCount > 1_000_000 { break }  // A runaway input must not spin.
        let token = tokenizer.nextToken()
        if token == .eof { break }
        if token == stop { break }
        if token == .closeBrace {
            if nested { break }
            // A stray close brace at the top level is a parse error; the
            // token itself is consumed and dropped (Syntax §5.5.7).
            continue
        }
        values.append(componentValue(token, &tokenizer))
    }
    return values
}

/// Consume a component value (Syntax §5.5.8): a simple block, a function,
/// or a single token. The first token is already consumed.
func componentValue(_ first: Token, _ tokenizer: inout Tokenizer)
    -> ComponentValue {
    switch first {
    case .openBrace, .openBracket, .openParen:
        return .block(simpleBlock(first, &tokenizer))
    case .function(let name):
        return .function(consumeFunction(name, &tokenizer))
    default:
        return .token(first)
    }
}

/// Consume a simple block (Syntax §5.5.9): the opening token is already
/// consumed; contents run to the mirror token or EOF. A close token that
/// does not match the opening (a stray `]` inside `(...)`) is a parse
/// error: the css-parsing-tests oracle records it as ["error", char] in
/// the block's contents, so the tokenizer records it and the contents
/// skip it.
func simpleBlock(_ opening: Token, _ tokenizer: inout Tokenizer)
    -> SimpleBlock {
    let ending: Token
    switch opening {
    case .openBrace: ending = .closeBrace
    case .openBracket: ending = .closeBracket
    default: ending = .closeParen
    }
    var values: [ComponentValue] = []
    var guardCount = 0
    while true {
        guardCount += 1
        if guardCount > 1_000_000 { break }
        let token = tokenizer.nextToken()
        if token == .eof || token == ending { break }
        // A close token that is not this block's ending is a parse
        // error; the oracle records it as ["error", char] inside the
        // block's contents, so it is surfaced as an error component
        // value (Syntax §5.5.9).
        if token == .closeBracket || token == .closeParen
            || token == .closeBrace {
            tokenizer.recordParseError("unexpected-close-"
                + closeName(token))
            values.append(.error(closeName(token)))
            continue
        }
        let before = tokenizer.parseErrors.count
        values.append(componentValue(token, &tokenizer))
        appendErrorsRecorded(&tokenizer, from: before, to: &values)
    }
    switch opening {
    case .openBrace: return .brace(values)
    case .openBracket: return .bracket(values)
    default: return .paren(values)
    }
}

/// The name of a close token, for the parse-error record.
func closeName(_ token: Token) -> String {
    switch token {
    case .closeBracket: return "]"
    case .closeParen: return ")"
    case .closeBrace: return "}"
    default: return "?"
    }
}

/// Consume a function (Syntax §5.5.10): the function token is already
/// consumed; contents run to the close paren or EOF. A parse error
/// recorded while consuming the contents (eof-in-string, eof-in-url) is
/// surfaced as an .error component value in the contents, where the
/// css-parsing-tests oracle places it. The error is surfaced once, at
/// the innermost level that recorded it.
func consumeFunction(_ name: String, _ tokenizer: inout Tokenizer)
    -> Function {
    var values: [ComponentValue] = []
    var guardCount = 0
    while true {
        guardCount += 1
        if guardCount > 1_000_000 { break }
        let before = tokenizer.parseErrors.count
        let token = tokenizer.nextToken()
        if token == .eof || token == .closeParen { break }
        values.append(componentValue(token, &tokenizer))
        appendErrorsRecorded(&tokenizer, from: before, to: &values)
    }
    return Function(name: name, value: values)
}

/// Append the parse errors recorded between two counts as .error
/// component values, then truncate the tokenizer's record to `before` so
/// each error is surfaced once, at the innermost level that recorded it.
/// bad-url and bad-string are already surfaced by the badUrl and
/// badString tokens; errors the oracle does not track are dropped here,
/// and the tokenizer still records them for its own tests.
func appendErrorsRecorded(_ tokenizer: inout Tokenizer, from before: Int,
                          to values: inout [ComponentValue]) {
    let skip: Set<String> = ["bad-url", "bad-string", "delim-after-escape",
                             "eof-after-escape", "eof-in-comment"]
    guard tokenizer.parseErrors.count > before else { return }
    for error in tokenizer.parseErrors[before...]
    where !skip.contains(error)
        && !error.hasPrefix("unexpected-close-") {
        values.append(.error(error))
    }
    tokenizer.truncateParseErrors(after: before)
}

/// Tokenize a whole string (Syntax §4.3.1 until EOF), for tests.
public func tokenizeAll(_ input: String) -> [Token] {
    var tokenizer = Tokenizer(input)
    var tokens: [Token] = []
    while true {
        let token = tokenizer.nextToken()
        if token == .eof { break }
        tokens.append(token)
    }
    return tokens
}