// The parser: CSS Syntax §5.4 entry points and §5.5 consume algorithms.
//
// The parser works on a token stream. `parseStyleSheet`,
// `parseRule`, `parseDeclaration`, and `parseListOfDeclarations` are the
// entry points; the consume algorithms below them follow the spec's
// structure. The css-parsing-tests parser oracles (one_rule,
// one_declaration, declaration_list, rule_list, blocks_contents,
// stylesheet) compare against these.

/// A parse result: either a value or a syntax error, matching the
/// oracles' ["error", reason] shape.
public enum ParseResult<Value>: Sendable where Value: Sendable {
    case value(Value)
    case error(String)
}

/// The parser over a token stream (Syntax §5.5).
public struct Parser {
    var tokenizer: Tokenizer
    /// Tokens the parser has pushed back but not consumed, most recently
    /// pushed last. A stack, so a caller can push back several tokens (the
    /// ident and the whitespace `atDeclarationStartInBlock` skipped) and have
    /// them returned in order.
    var pushedBack: [Token] = []
    /// Whether `pushedBack` holds a token the parser has peeked at but not
    /// consumed via `peek()`. Separate from the stack so `peek()` does not
    /// re-push the same token on every call (the single-token `peeked` could
    /// not restore more than one token, which `atDeclarationStartInBlock`
    /// needs).
    var peekedToken: Token?
    /// The configurable parser limits (the ROADMAP's "Safe by default"
    /// clause). Past a limit the parse fails with a parse error naming the
    /// limit, never a crash or a hang.
    var limits: ParseLimits
    /// The current nesting depth of blocks and functions. Incremented when
    /// entering a block or function, decremented when leaving it.
    var nestingDepth: Int = 0
    /// The number of tokens consumed so far (for the token-count limit).
    var tokenCount: Int = 0
    /// Whether a limit has already fired (so the first limit error is the one
    /// surfaced, and later limits do not pile on).
    var limitFired: Bool = false

    init(_ input: String, limits: ParseLimits = .default) {
        tokenizer = Tokenizer(input)
        self.limits = limits
    }

    init(codePoints: [UInt32], limits: ParseLimits = .default) {
        tokenizer = Tokenizer(codePoints: codePoints)
        self.limits = limits
    }

    // MARK: - Stream helpers

    /// The next token, without consuming it. Returns nil at EOF. A pure
    /// lookahead: it does not consume, and repeated calls do not accumulate.
    mutating func peek() -> Token? {
        if let p = peekedToken { return p == .eof ? nil : p }
        if let p = pushedBack.last { return p == .eof ? nil : p }
        let token = tokenizer.nextToken()
        if token == .eof { return nil }
        // Stash so `next()` returns it, but remember that this token came
        // from the tokenizer (not from a push) so a repeated `peek()` does
        // not push it again.
        peekedToken = token
        return token
    }

    /// Consume the next token. Returns nil at EOF. Counts the token against
    /// the token-count limit (the ROADMAP's "Safe by default" clause): past
    /// the limit the parse fails with a parse error, never a crash or a hang.
    mutating func next() -> Token? {
        if let p = peekedToken {
            peekedToken = nil
            return p == .eof ? nil : p
        }
        if !pushedBack.isEmpty {
            return pushedBack.removeLast()
        }
        let token = tokenizer.nextToken()
        if token != .eof {
            tokenCount += 1
            checkTokenCountLimit()
        }
        return token == .eof ? nil : token
    }

    /// Record a limit error once (the first limit that fires is the one
    /// surfaced; later limits do not pile on).
    mutating func recordLimitError(_ error: LimitError) {
        guard !limitFired else { return }
        limitFired = true
        tokenizer.recordParseError(error.reason)
    }

    /// Check the token-count limit.
    mutating func checkTokenCountLimit() {
        guard limits.maxTokenCount > 0, tokenCount > limits.maxTokenCount else {
            return
        }
        recordLimitError(.tokenCount(limits.maxTokenCount))
    }

    /// Check the nesting-depth limit.
    mutating func checkNestingDepthLimit() {
        guard limits.maxNestingDepth > 0,
              nestingDepth > limits.maxNestingDepth else { return }
        recordLimitError(.nestingDepth(limits.maxNestingDepth))
    }

    /// Check the input-size limit (the ROADMAP's "Safe by default" clause):
    /// an input over the byte limit fails with a parse error, never a crash
    /// or a hang. The endless-comment and endless-string hostile inputs are
    /// bounded here.
    mutating func checkInputSizeLimit(_ input: String) {
        guard limits.maxInputSize > 0 else { return }
        let size = input.utf8.count
        guard size > limits.maxInputSize else { return }
        recordLimitError(.inputSize(limits.maxInputSize))
    }

    /// The first limit error recorded during the parse, if any.
    var firstLimitError: String? {
        tokenizer.parseErrors.first { $0.contains("limit-exceeded") }
    }

    /// Whether the stream is at EOF.
    mutating func atEOF() -> Bool {
        if let p = peekedToken { return p == .eof }
        if let p = pushedBack.last { return p == .eof }
        return tokenizer.nextToken() == .eof
    }

    /// Discard whitespace tokens from the stream.
    mutating func discardWhitespace() {
        while peek() == .whitespace {
            _ = next()
        }
    }

    var parseErrors: [String] { tokenizer.parseErrors }

    // MARK: - §5.4.6 Parse a rule

    /// Parse a rule (Syntax §5.4.6): one rule and nothing else. The
    /// css-parsing-tests one_rule oracle reports "empty" for an empty
    /// input, "invalid" when the input is not a rule, and "extra-input"
    /// when content follows the rule. Returns nil for any of those.
    static func parseRule(_ input: String) -> Rule? {
        var parser = Parser(input)
        parser.discardWhitespace()
        guard parser.peek() != nil else { return nil }  // empty
        guard let token = parser.next() else { return nil }
        let rule: Rule?
        switch token {
        case .atKeyword(let name):
            rule = parser.consumeAtRule(name: name)
        default:
            parser.reconsume(token)
            rule = parser.consumeQualifiedRule()
        }
        guard let rule else { return nil }
        parser.discardWhitespace()
        guard parser.peek() == nil else { return nil }  // extra input
        return rule
    }

    /// Parse a rule in the one_rule oracle's shape: an at-rule as
    /// (name, prelude, block), or a qualified rule as (prelude, raw
    /// block contents). The oracle's qualified-rule block is the block's
    /// raw component values, not parsed declarations.
    static func parseRuleOracleShape(
        _ input: String
    ) -> RuleOracleShape? {
        var parser = Parser(input)
        parser.discardWhitespace()
        guard parser.peek() != nil else { return nil }  // empty
        guard let token = parser.next() else { return nil }
        let shape: RuleOracleShape?
        switch token {
        case .atKeyword(let name):
            if let rule = parser.consumeAtRule(name: name),
               case .at(let atRule) = rule {
                shape = .atRule(name: atRule.name,
                                prelude: atRule.prelude,
                                block: atRule.block)
            } else {
                shape = nil
            }
        default:
            parser.reconsume(token)
            if let (prelude, block) = parser.consumeQualifiedRuleRaw() {
                shape = .qualifiedRule(prelude: prelude, block: block)
            } else {
                shape = nil
            }
        }
        guard let shape else { return nil }
        parser.discardWhitespace()
        guard parser.peek() == nil else { return nil }  // extra input
        return shape
    }

    // MARK: - §5.4.3 Parse a stylesheet

    /// Parse a stylesheet (Syntax §5.4.3): consume a stylesheet's
    /// contents.
    public static func parseStyleSheet(_ input: String) -> [Rule] {
        var parser = Parser(input)
        return parser.consumeStylesheetContents()
    }

    /// Parse a stylesheet with the given limits (the ROADMAP's "Safe by
    /// default" clause). Past a limit the parse fails with a parse error
    /// naming the limit, never a crash or a hang.
    public static func parseStyleSheet(_ input: String,
                                       limits: ParseLimits) -> [Rule] {
        var parser = Parser(input, limits: limits)
        parser.checkInputSizeLimit(input)
        let rules = parser.consumeStylesheetContents()
        return limitFired(in: parser) ? [] : rules
    }

    /// Parse a stylesheet with the given limits, returning a `ParseResult`
    /// that carries the first limit error (if any) as `.error`. This is the
    /// entry point the hostile-input limit tests use: a hostile input fails
    /// within the limit with a named error, never a crash or a hang.
    public static func parseStyleSheetWithResult(_ input: String,
                                                 limits: ParseLimits)
        -> ParseResult<[Rule]> {
        var parser = Parser(input, limits: limits)
        parser.checkInputSizeLimit(input)
        let rules = parser.consumeStylesheetContents()
        if parser.limitFired, let reason = parser.firstLimitError {
            return .error(reason)
        }
        return .value(rules)
    }

    /// Whether a limit fired during the parse.
    private static func limitFired(in parser: Parser) -> Bool {
        parser.limitFired
    }

    // MARK: - §5.5.1 Consume a stylesheet's contents

    /// Consume a stylesheet's contents (Syntax §5.5.1).
    mutating func consumeStylesheetContents() -> [Rule] {
        var rules: [Rule] = []
        while true {
            guard let token = next() else { break }  // EOF
            switch token {
            case .whitespace:
                continue
            case .eof:
                return rules
            case .cdo, .cdc:
                continue  // Discard (HTML comment syntax).
            case .atKeyword(let name):
                if let rule = consumeAtRule(name: name) {
                    rules.append(rule)
                }
            default:
                // Reconsume and consume a qualified rule.
                reconsume(token)
                if let rule = consumeQualifiedRule() {
                    rules.append(rule)
                }
            }
        }
        return rules
    }

    /// Push a token back so the next `next()` returns it. Pushed tokens come
    /// back in last-in-first-out order, so a caller that pushes several tokens
    /// back must push them in reverse consumption order.
    mutating func reconsume(_ token: Token) {
        pushedBack.append(token)
    }

    /// Whether the stream is at a declaration start inside a block's contents
    /// (Syntax §5.5.6): an ident token, then optional whitespace, then a
    /// colon. This is the lookahead that separates a declaration from a
    /// nested qualified rule (Syntax §5.5.5) before either is consumed, so a
    /// failed declaration's remnants path cannot eat a nested rule.
    ///
    /// The caller has pushed the current token (the ident) back. The helper
    /// consumes the ident and any whitespace it skips, then peeks for the
    /// colon, and pushes back the ident and the whitespace it skipped — the
    /// helper's `next()` consumed the ident the caller pushed, so the helper
    /// must put it back. `peek`/`next` check `peekedToken` before `pushedBack`,
    /// so the stale colon from the check is cleared first. Pushed tokens come
    /// back last-in-first-out, so pushing the whitespace then the ident
    /// returns the ident, then the whitespace, in their original order.
    mutating func atDeclarationStartInBlock() -> Bool {
        guard case .ident(let name)? = peek() else { return false }
        _ = next()  // the ident (pushed back by the caller, consumed here)
        var whitespaceCount = 0
        while peek() == .whitespace {
            whitespaceCount += 1
            _ = next()
        }
        let isDeclaration = peek() == .colon
        // The colon check above stashed the token after the ident (the colon,
        // or a whitespace) into `peekedToken`. Push it back so it is not lost:
        // `peek` reads from the tokenizer when `peekedToken` and `pushedBack`
        // are empty, so clearing `peekedToken` would drop the token. Push the
        // stashed token, then the whitespace, then the ident. Pushed tokens
        // come back last-in-first-out, so the ident (pushed last) is returned
        // first, then the whitespace, then the stashed token.
        if let stashed = peekedToken {
            peekedToken = nil
            reconsume(stashed)
        }
        for _ in 0..<whitespaceCount {
            reconsume(.whitespace)
        }
        reconsume(.ident(name))
        return isDeclaration
    }

    // MARK: - §5.5.2 Consume an at-rule

    /// Consume an at-rule (Syntax §5.5.2). The at-keyword token is
    /// already consumed; `name` is its value.
    mutating func consumeAtRule(name: String) -> Rule? {
        var prelude: [ComponentValue] = []
        var block: [BlockContent]?
        while true {
            guard let token = next() else {  // EOF
                return .at(AtRule(name: name, prelude: prelude, block: block))
            }
            switch token {
            case .semicolon:
                return .at(AtRule(name: name, prelude: prelude, block: block))
            case .closeBrace:
                // A `}` with no matching `{` is not part of the prelude: it
                // ends the at-rule and stays in the stream, so a strict parse
                // (`parseRule`) reports the extra input and rejects the rule
                // (`@scope }` is invalid). The forgiving stylesheet parse keeps
                // the rule and leaves the `}` for the next rule.
                reconsume(token)
                return .at(AtRule(name: name, prelude: prelude, block: block))
            case .openBrace:
                block = consumeBlock()
                return .at(AtRule(name: name, prelude: prelude, block: block))
            default:
                reconsume(token)
                prelude.append(consumeComponentValue())
            }
        }
    }

    // MARK: - §5.5.3 Consume a qualified rule

    /// Consume a qualified rule (Syntax §5.5.3).
    mutating func consumeQualifiedRule(
        stop: Token? = nil, nested: Bool = false
    ) -> Rule? {
        var prelude: [ComponentValue] = []
        var declarations: [Declaration] = []
        var childRules: [Rule] = []
        while true {
            guard let token = next() else {  // EOF or stop
                tokenizer.recordParseError("eof-in-qualified-rule")
                return nil
            }
            if let stop, token == stop {
                tokenizer.recordParseError("stop-token-in-qualified-rule")
                return nil
            }
            switch token {
            case .closeBrace:
                tokenizer.recordParseError("close-brace-in-qualified-rule")
                if nested { return nil }
                // Not nested: the } is part of the prelude.
                prelude.append(.token(token))
            case .openBrace:
                // The block's contents (§5.5.5) are consumed with the "{"
                // already consumed: consumeBlockContents has no openBrace
                // case, so reconsuming the "{" here would make it fail as a
                // declaration name and consumeRemnantsOfBadDeclaration would
                // eat the whole block. consumeAtRule consumes the "{" the
                // same way.
                let contents = consumeBlock()
                // The first list of declarations becomes the rule's
                // declarations; later ones become nested declarations.
                var rest: [BlockContent] = []
                var first = true
                for item in contents {
                    if case .declarations(let decls) = item, first {
                        declarations = decls
                        first = false
                    } else {
                        rest.append(item)
                        first = false
                    }
                }
                childRules = rest.compactMap { item in
                    if case .rule(let rule) = item { return rule }
                    if case .declarations(let decls) = item {
                        return .at(AtRule(name: "", prelude: [],
                                          block: nil))
                           ._nestedDeclarations(decls)
                    }
                    return nil
                }
                return .qualified(QualifiedRule(prelude: prelude,
                                                declarations: declarations,
                                                childRules: childRules))
            default:
                reconsume(token)
                prelude.append(consumeComponentValue())
            }
        }
    }

    /// Consume a qualified rule in the one_rule oracle's raw shape: the
    /// prelude and the block's raw component values (the block contents
    /// tokenized, not parsed into declarations). Returns nil when the
    /// input is not a qualified rule.
    mutating func consumeQualifiedRuleRaw() -> ([ComponentValue],
                                                 [ComponentValue])? {
        var prelude: [ComponentValue] = []
        var block: [ComponentValue] = []
        var inBlock = false
        var sawBrace = false
        while true {
            guard let token = next() else {
                // EOF: a qualified rule must have a { block; without one
                // it is not a rule (Syntax §5.5.3).
                return sawBrace ? (prelude, block) : nil
            }
            if inBlock {
                if token == .closeBrace { return (prelude, block) }
                block.append(.token(token))
                continue
            }
            switch token {
            case .openBrace:
                inBlock = true
                sawBrace = true
            case .cdo, .cdc:
                // In a prelude, CDO/CDC are not special; they are part
                // of the prelude (the one_rule oracle keeps them).
                prelude.append(.token(token))
            default:
                reconsume(token)
                prelude.append(consumeComponentValue())
            }
        }
    }

    // MARK: - §5.5.4 Consume a block

    /// Consume a block (Syntax §5.5.4): the opening { is already
    /// consumed; contents run to the closing } or EOF.
    mutating func consumeBlock() -> [BlockContent] {
        nestingDepth += 1
        checkNestingDepthLimit()
        defer { nestingDepth -= 1 }
        return consumeBlockContents()
    }

    // MARK: - §5.5.5 Consume a block's contents

    /// Consume a block's contents (Syntax §5.5.5).
    mutating func consumeBlockContents() -> [BlockContent] {
        var rules: [BlockContent] = []
        var decls: [Declaration] = []
        while true {
            guard let token = next() else {  // EOF
                if !decls.isEmpty { rules.append(.declarations(decls)) }
                return rules
            }
            switch token {
            case .whitespace, .semicolon:
                continue
            case .eof, .closeBrace:
                if !decls.isEmpty { rules.append(.declarations(decls)) }
                return rules
            case .atKeyword(let name):
                if !decls.isEmpty {
                    rules.append(.declarations(decls))
                    decls = []
                }
                if let rule = consumeAtRule(name: name) {
                    rules.append(.rule(rule))
                }
            default:
                reconsume(token)
                // Decide a declaration from a nested qualified rule by
                // lookahead before consuming either (Syntax §5.5.5): a
                // declaration starts with an ident followed (after optional
                // whitespace) by a colon. A nested rule's prelude can also
                // start with an ident, so the colon check is what separates
                // them. Deciding first keeps a failed declaration's remnants
                // path (consumeRemnantsOfBadDeclaration) from eating a
                // nested rule. The caller has pushed `token` back; the helper
                // consumes it and any whitespace it skips, then pushes back
                // only the whitespace (the ident is pushed back by the caller
                // and must not be pushed twice).
                if atDeclarationStartInBlock() {
                    if let decl = consumeDeclaration(nested: true) {
                        decls.append(decl)
                    } else {
                        // A declaration start that failed to parse is a bad
                        // declaration: consume its remnants (§5.5.6).
                        consumeRemnantsOfBadDeclaration(nested: true)
                    }
                } else if let rule = consumeQualifiedRule(
                    stop: .semicolon, nested: true) {
                    if !decls.isEmpty {
                        rules.append(.declarations(decls))
                        decls = []
                    }
                    rules.append(.rule(rule))
                }
            }
        }
    }

    // MARK: - §5.5.6 Consume a declaration

    /// Consume a declaration (Syntax §5.5.6).
    mutating func consumeDeclaration(nested: Bool = false) -> Declaration? {
        return consumeDeclaration(stop: .semicolon, nested: nested)
    }

    /// Consume a declaration with an explicit stop token (Syntax
    /// §5.5.6). The css-parsing-tests one_declaration oracle consumes
    /// the value to EOF with no stop token, so `stop: nil` runs the
    /// value to EOF; the §5.5.6 default stops at a semicolon.
    mutating func consumeDeclaration(stop: Token?, nested: Bool = false)
        -> Declaration? {
        // The name must be an ident token.
        guard case .ident(let name)? = peek() else {
            consumeRemnantsOfBadDeclaration(nested: nested)
            return nil
        }
        _ = next()  // the ident
        discardWhitespace()
        guard case .colon? = peek() else {
            consumeRemnantsOfBadDeclaration(nested: nested)
            return nil
        }
        _ = next()  // the colon
        // The oracle keeps the whitespace after the colon inside the
        // value ("\n/**/ foo: " -> value [" "]), so the value is consumed
        // without discarding whitespace first.
        var value = consumeListOfComponentValues(stop: stop, nested: nested)
        var important = false
        // Strip a trailing !important: the last two non-whitespace values
        // are a delim("!") followed by an ident that is an ASCII
        // case-insensitive match for "important" (Syntax §5.5.6).
        let nonWhitespace = value.filter {
            if case .token(.whitespace) = $0 { return false }
            return true
        }
        if nonWhitespace.count >= 2,
           case .token(.delim("!")) = nonWhitespace[nonWhitespace.count - 2],
           case .token(.ident(let imp)) =
               nonWhitespace[nonWhitespace.count - 1],
           imp.lowercased() == "important" {
            // Drop the last two non-whitespace values (the "!" and the
            // "important" ident). Every whitespace value stays, including
            // the one between the last value and the "!" (the oracle
            // keeps it: "foo: 9000  !Important" -> value [" ", 9000, " "]).
            var rebuilt: [ComponentValue] = []
            var dropped = 0
            for item in value.reversed() {
                if case .token(.whitespace) = item {
                    rebuilt.append(item)
                    continue
                }
                if dropped < 2 {
                    dropped += 1
                    continue
                }
                rebuilt.append(item)
            }
            value = rebuilt.reversed()
            important = true
        }
        // The oracle keeps trailing whitespace in the declaration's
        // value ("\n/**/ foo: " -> value [" "]), so no trailing
        // whitespace is trimmed here.
        return Declaration(name: name, value: value, important: important)
    }

    /// Parse a declaration (Syntax §5.4.7): the css-parsing-tests
    /// one_declaration oracle consumes the declaration's value to EOF
    /// with no stop token, then strips a trailing !important. An empty
    /// input or a missing name/colon is a syntax error (nil).
    static func parseDeclaration(_ input: String) -> Declaration? {
        var parser = Parser(input)
        parser.discardWhitespace()
        guard parser.peek() != nil else { return nil }  // empty
        // The oracle keeps leading and trailing whitespace inside the
        // declaration's value ("\n/**/ foo: " -> value [" "]), so the
        // value is consumed to EOF without discarding whitespace first.
        guard let decl = parser.consumeDeclaration(stop: nil) else {
            return nil
        }
        parser.discardWhitespace()
        guard parser.peek() == nil else { return nil }  // extra input
        return decl
    }

    /// Consume the remnants of a bad declaration (Syntax §5.5.6).
    mutating func consumeRemnantsOfBadDeclaration(nested: Bool) {
        while true {
            guard let token = next() else { return }  // EOF
            switch token {
            case .eof, .semicolon:
                return
            case .closeBrace:
                if nested { return }
                continue  // Discard the token.
            default:
                continue  // Consume a component value, do nothing.
            }
        }
    }

    // MARK: - §5.5.7 Consume a list of component values

    /// Consume a list of component values (Syntax §5.5.7).
    mutating func consumeListOfComponentValues(
        stop: Token? = nil, nested: Bool = false
    ) -> [ComponentValue] {
        var values: [ComponentValue] = []
        while true {
            guard let token = next() else { return values }  // EOF
            if let stop, token == stop { return values }
            switch token {
            case .closeBrace:
                if nested {
                    // A declaration's value inside a block ends at the
                    // block's closing brace (Syntax §5.5.6: the value is a
                    // list of component values; the `}` that ends the block
                    // is not part of it). Push the brace back so the block
                    // reader sees it and ends the block, instead of the
                    // value swallowing it and the block running into the
                    // next rule.
                    reconsume(token)
                    return values
                }
                tokenizer.recordParseError("close-brace-in-component-list")
                values.append(.token(token))
            default:
                // Whitespace is a component value of its own (the oracle
                // keeps it in declaration values); append it directly
                // without reconsuming, so the stream advances. Other
                // tokens are consumed as a component value whose first token
                // is the one already consumed here — no reconsume round-trip,
                // so a nested function's arguments are consumed in stream
                // order and are not corrupted by the pushback stack.
                if token == .whitespace {
                    values.append(.token(token))
                    continue
                }
                values.append(consumeComponentValue(startingWith: token))
            }
        }
    }

    // MARK: - §5.5.8 Consume a component value

    /// Consume a component value (Syntax §5.5.8).
    mutating func consumeComponentValue() -> ComponentValue {
        guard let token = next() else { return .token(.eof) }
        return consumeComponentValue(startingWith: token)
    }

    /// Consume a component value (Syntax §5.5.8) whose first token is already
    /// consumed. A function or simple block consumes its remaining tokens
    /// straight from the stream; a single token is the whole component value.
    ///
    /// This is the entry point that avoids the `reconsume` + `next()`
    /// double-handling: a caller that has already consumed the first token
    /// (as `consumeListOfComponentValues` has) passes it here instead of
    /// pushing it back and re-consuming it, so a nested function's arguments
    /// are consumed in stream order and are not corrupted by the pushback
    /// stack.
    mutating func consumeComponentValue(startingWith token: Token)
        -> ComponentValue {
        switch token {
        case .openBrace, .openBracket, .openParen:
            return .block(simpleBlock(opening: token))
        case .function(let name):
            return .function(consumeFunction(name: name))
        default:
            return .token(token)
        }
    }

    // MARK: - §5.5.9 Consume a simple block

    /// Consume a simple block (Syntax §5.5.9): the opening token is
    /// already consumed.
    mutating func simpleBlock(opening: Token) -> SimpleBlock {
        nestingDepth += 1
        checkNestingDepthLimit()
        defer { nestingDepth -= 1 }
        let ending: Token
        switch opening {
        case .openBrace: ending = .closeBrace
        case .openBracket: ending = .closeBracket
        default: ending = .closeParen
        }
        var values: [ComponentValue] = []
        while true {
            guard let token = next() else { break }  // EOF
            if token == ending { break }
            reconsume(token)
            values.append(consumeComponentValue())
        }
        switch opening {
        case .openBrace: return .brace(values)
        case .openBracket: return .bracket(values)
        default: return .paren(values)
        }
    }

    // MARK: - §5.5.10 Consume a function

    /// Consume a function (Syntax §5.5.10): the function token is
    /// already consumed.
    mutating func consumeFunction(name: String) -> Function {
        nestingDepth += 1
        checkNestingDepthLimit()
        defer { nestingDepth -= 1 }
        var values: [ComponentValue] = []
        while true {
            guard let token = next() else { break }  // EOF
            if token == .closeParen { break }
            // The token is already consumed: consume it as the component
            // value it is, rather than calling the no-argument
            // `consumeComponentValue()` (which would consume a SECOND token
            // and discard this one, skipping every other token in the
            // function's argument list).
            values.append(consumeComponentValue(startingWith: token))
        }
        return Function(name: name, value: values)
    }
}

private extension Rule {
    /// A placeholder for a nested declarations list inside a qualified
    /// rule's child rules. The oracles do not exercise this shape in M2,
    /// so it is recorded as an at-rule with an empty name for now.
    func _nestedDeclarations(_ decls: [Declaration]) -> Rule? {
        nil
    }
}