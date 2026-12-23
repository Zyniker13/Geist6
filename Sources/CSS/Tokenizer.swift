// The tokenizer: CSS Syntax §4, implemented step for step.
//
// Every algorithm below is named after its spec section: consume a token
// (§4.3.1), consume comments (§4.3.2), consume a numeric token (§4.3.3),
// consume an ident-like token (§4.3.4), consume a string token (§4.3.5),
// consume a url token (§4.3.6), consume an escaped code point (§4.3.7),
// the check algorithms (§4.3.8-§4.3.11), consume an ident sequence
// (§4.3.12), consume a number (§4.3.13), consume a unicode-range token
// (§4.3.14), and consume the remnants of a bad url (§4.3.15). Input
// preprocessing is §3.3.
//
// The input is held as [UInt32] code points (the spec's "stream of code
// points"); `Tokenizer.next()` is consume a token.

/// Preprocess the input stream (Syntax §3.3): CR, FF, and CRLF become a
/// single LF; NUL and surrogates become U+FFFD. Swift strings cannot hold
/// unpaired surrogates, so the surrogate rule only matters for input that
/// arrives as code points; it is applied for completeness.
func preprocess(_ input: String) -> [UInt32] {
    var out: [UInt32] = []
    out.reserveCapacity(input.unicodeScalars.count)
    var iter = input.unicodeScalars.makeIterator()
    var pending: Unicode.Scalar?
    while true {
        let s: Unicode.Scalar
        if let p = pending {
            s = p
            pending = nil
        } else if let n = iter.next() {
            s = n
        } else {
            break
        }
        let v = s.value
        if v == 0x0D {  // CR
            // CR LF becomes one LF; a lone CR becomes one LF. When the
            // next code point is an LF, the pair collapses to one LF and
            // the LF is consumed; otherwise the next code point is held
            // and processed on the next pass, so a following CR is
            // handled as a CR.
            if let next = iter.next() {
                if next.value == 0x0A {
                    out.append(0x0A)  // CRLF: one LF, the LF is consumed.
                    continue
                }
                pending = next
            }
            out.append(0x0A)
            continue
        }
        if v == 0x0C {  // FF becomes one LF.
            out.append(0x0A)
            continue
        }
        appendScalar(s, to: &out)
    }
    return out
}

private func appendScalar(_ s: Unicode.Scalar, to out: inout [UInt32]) {
    let v = s.value
    if v == 0x00 || (0xD800...0xDFFF).contains(v) {
        out.append(0xFFFD)
    } else {
        out.append(v)
    }
}

/// Code point classes (Syntax §4.2).
enum CodePointClass {
    static func isDigit(_ c: UInt32) -> Bool { (0x30...0x39).contains(c) }

    static func isHexDigit(_ c: UInt32) -> Bool {
        (0x30...0x39).contains(c) || (0x41...0x46).contains(c)
            || (0x61...0x66).contains(c)
    }

    static func isLetter(_ c: UInt32) -> Bool {
        (0x41...0x5A).contains(c) || (0x61...0x7A).contains(c)
    }

    /// The non-ASCII ident code point ranges, Syntax §4.2.
    static func isNonASCIIIdentCodePoint(_ c: UInt32) -> Bool {
        c == 0x00B7
            || (0x00C0...0x00D6).contains(c)
            || (0x00D8...0x00F6).contains(c)
            || (0x00F8...0x037D).contains(c)
            || (0x037F...0x1FFF).contains(c)
            || c == 0x200C || c == 0x200D
            || c == 0x203F || c == 0x2040
            || (0x2070...0x218F).contains(c)
            || (0x2C00...0x2FEF).contains(c)
            || (0x3001...0xD7FF).contains(c)
            || (0xF900...0xFDCF).contains(c)
            || (0xFDF0...0xFFFD).contains(c)
            || c >= 0x10000
    }

    static func isIdentStart(_ c: UInt32) -> Bool {
        isLetter(c) || isNonASCIIIdentCodePoint(c) || c == 0x5F
    }

    static func isIdentCodePoint(_ c: UInt32) -> Bool {
        isIdentStart(c) || isDigit(c) || c == 0x2D
    }

    static func isNonPrintable(_ c: UInt32) -> Bool {
        (0x00...0x08).contains(c) || c == 0x0B
            || (0x0E...0x1F).contains(c) || c == 0x7F
    }

    /// Newline is U+000A only; CR and FF were normalized in preprocessing.
    static func isNewline(_ c: UInt32) -> Bool { c == 0x0A }

    static func isWhitespace(_ c: UInt32) -> Bool {
        isNewline(c) || c == 0x09 || c == 0x0C || c == 0x20
    }

    static let maximumAllowedCodePoint: UInt32 = 0x10FFFF
}

/// The tokenizer over one preprocessed input (Syntax §4.3).
public struct Tokenizer {
    /// The preprocessed input as code points. `feed` appends to it.
    var input: [UInt32]
    /// The next input code point's index, or nil at EOF.
    var index: Int = 0
    /// The current input code point, or nil at EOF.
    var current: UInt32?
    /// Set when consume a token saw a parse error; recorded for the test
    /// suite (every parse error in Syntax §4 is exercised there).
    public private(set) var parseErrors: [String] = []
    /// A CR fed at the end of a chunk: its LF is held until the next
    /// chunk decides whether it is a CRLF pair (Syntax §3.3).
    var pendingCR = false

    /// Record a parse error. Public so the component-value layer, which
    /// takes the tokenizer as inout but appends errors from a free
    /// function, can record them too.
    public mutating func recordParseError(_ error: String) {
        parseErrors.append(error)
    }

    /// Drop the parse errors recorded at or after `count`, so each error
    /// is surfaced once by the component-value layer.
    public mutating func truncateParseErrors(after count: Int) {
        if parseErrors.count > count {
            parseErrors.removeSubrange(count...)
        }
    }

    public init(_ input: String) {
        self.input = preprocess(input)
    }

    init(codePoints: [UInt32]) {
        self.input = codePoints
    }

    /// Feed a chunk of input (Syntax §3.3 preprocessing applied with the
    /// chunk boundary in mind). A CR at the end of a chunk is held as
    /// `pendingCR` until the next chunk decides whether it pairs with a
    /// following LF; an LF that pairs with it is dropped, and a lone CR
    /// becomes one LF. `finish` flushes any held CR. This is what makes
    /// the tokenizer safe to drive incrementally: the token stream is the
    /// same as one-shot tokenization of the concatenated input, for any
    /// chunking.
    public mutating func feed(_ chunk: String) {
        var iter = chunk.unicodeScalars.makeIterator()
        var pending: Unicode.Scalar?
        // A CR held at the end of a previous chunk: its LF is already
        // appended. If this chunk starts with an LF, that LF pairs with
        // the held CR and is dropped (one LF total); otherwise the held
        // CR was a lone CR and its LF stands.
        if pendingCR {
            pendingCR = false
            if let first = iter.next() {
                if first.value == 0x0A {
                    // Pairs with the held CR: drop this LF.
                } else {
                    pending = first
                }
            }
        }
        while true {
            let s: Unicode.Scalar
            if let p = pending {
                s = p
                pending = nil
            } else if let n = iter.next() {
                s = n
            } else {
                break
            }
            let v = s.value
            if v == 0x0D {  // CR
                // CR LF becomes one LF; a lone CR becomes one LF. A CR
                // at the chunk end is held as pendingCR for the next
                // chunk; its LF is appended here, and pendingCR only
                // marks that a CR was the last code point of the chunk.
                if let next = iter.next() {
                    if next.value == 0x0A {
                        input.append(0x0A)  // CRLF: one LF.
                        continue
                    }
                    input.append(0x0A)  // lone CR: one LF.
                    pending = next
                    continue
                }
                pendingCR = true
                input.append(0x0A)
                continue
            }
            // A code point that is not a CR resolves any held CR from a
            // previous chunk: its LF is already in the input, so the
            // hold is cleared. (An LF that pairs with a held CR was
            // handled when that CR was seen.)
            pendingCR = false
            if v == 0x0C {  // FF: one LF.
                input.append(0x0A)
                continue
            }
            appendScalar(s, to: &input)
        }
    }

    /// Flush the input: a held CR becomes one LF, and the stream is at
    /// EOF. Call after the last `feed`.
    public mutating func finish() {
        if pendingCR {
            input.append(0x0A)
            pendingCR = false
        }
    }

    // MARK: - Stream helpers (Syntax §4.2 definitions)

    /// The next input code point, or nil for EOF. A held CR (pendingCR)
    /// counts as one available code point (an LF), so tokenizing can
    /// proceed before finish() is called. Does not consume.
    var next: UInt32? {
        if index < input.count { return input[index] }
        return pendingCR ? 0x0A : nil
    }

    /// The code point two ahead, or nil for EOF. Does not consume.
    var nextNext: UInt32? {
        if index + 1 < input.count { return input[index + 1] }
        if index + 1 == input.count { return pendingCR ? 0x0A : nil }
        return nil
    }

    /// Build a Character from a code point, U+FFFD for scalars Swift
    /// cannot represent.
    static func character(_ c: UInt32) -> Character {
        if let s = Unicode.Scalar(c) { return Character(s) }
        return "\u{FFFD}"
    }

    /// Consume the next input code point. Returns nil at EOF. A held CR
    /// is flushed here if the input is exhausted, so it is treated as one
    /// LF.
    mutating func consume() -> UInt32? {
        if index < input.count {
            current = input[index]
            index += 1
            return current
        }
        if pendingCR {
            pendingCR = false
            current = 0x0A
            index += 1  // past the end; next/nextNext see EOF
            return current
        }
        return nil
    }

    /// Consume without using the result.
    mutating func consumeDiscard() {
        _ = consume()
    }

    /// Reconsume the current input code point: the next consume returns
    /// it again. Safe to call repeatedly.
    mutating func reconsume() {
        if index > 0 { index -= 1 }
    }

    /// Whether the current and next code points are a valid escape
    /// (Syntax §4.3.8): the current code point is the REVERSE SOLIDUS
    /// (already consumed) and the next is not a newline. EOF is not a
    /// newline, so it is a valid escape (yielding U+FFFD, §4.3.7). Does
    /// not consume.
    mutating func startsWithValidEscape() -> Bool {
        guard current == 0x5C else { return false }
        if let d = next, CodePointClass.isNewline(d) { return false }
        return true
    }

    /// Whether the next two code points (neither consumed yet) are a
    /// valid escape: a REVERSE SOLIDUS followed by a non-newline. EOF is
    /// not a newline, so `\` at EOF is a valid escape.
    mutating func nextTwoAreValidEscape() -> Bool {
        guard let a = next, a == 0x5C else { return false }
        if let b = nextNext, CodePointClass.isNewline(b) { return false }
        return true
    }

    /// Would the next three code points (none consumed yet) start an
    /// ident sequence (Syntax §4.3.9, "the next three input code points"
    /// form used by the COMMERCIAL AT step of §4.3.1 and the unit step of
    /// §4.3.3)? Does not consume.
    mutating func wouldStartAnIdentifier() -> Bool {
        guard let a = next else { return false }
        let b = nextNext
        if a == 0x2D {  // HYPHEN-MINUS
            if let b, CodePointClass.isIdentStart(b) || b == 0x2D {
                return true
            }
            // Second and third code points are a valid escape: \, then
            // non-newline.
            if let b, b == 0x5C, let c = thirdCodePoint(),
               !CodePointClass.isNewline(c) {
                return true
            }
            return false
        }
        if CodePointClass.isIdentStart(a) { return true }
        if a == 0x5C {  // REVERSE SOLIDUS
            if let b, !CodePointClass.isNewline(b) { return true }
            return false
        }
        return false
    }

    /// Would the current input code point and the next two start an
    /// ident sequence (Syntax §4.3.9, called on the input stream in the
    /// HYPHEN-MINUS step of §4.3.1)? The current code point is the one
    /// already consumed (the HYPHEN-MINUS), so it is the first of the
    /// three and the check looks at the next two as the second and
    /// third. Does not consume.
    mutating func currentWouldStartAnIdentifier() -> Bool {
        // The current code point is U+002D HYPHEN-MINUS at this call
        // site: true when the next code point is an ident-start code
        // point or a HYPHEN-MINUS (so "--" and "--0" are idents), or
        // when the next two are a valid escape.
        guard current == 0x2D else { return false }
        if let b = next, CodePointClass.isIdentStart(b) || b == 0x2D {
            return true
        }
        return nextTwoAreValidEscape()
    }

    /// The code point two ahead of the next (the third unconsumed), or
    /// nil for EOF.
    mutating func thirdCodePoint() -> UInt32? {
        index + 2 < input.count ? input[index + 2] : nil
    }

    /// Would the current input code point and the next two start a
    /// number (Syntax §4.3.10, called on the input stream)? The current
    /// code point is the one already consumed (a PLUS SIGN,
    /// HYPHEN-MINUS, or FULL STOP in the §4.3.1 step), so it is the
    /// first of the three. Does not consume.
    mutating func startsWithANumber() -> Bool {
        guard let first = current else { return false }
        if CodePointClass.isDigit(first) { return true }
        if first == 0x2B || first == 0x2D {  // PLUS SIGN or HYPHEN-MINUS
            if let second = next, CodePointClass.isDigit(second) {
                return true
            }
            if let second = next, second == 0x2E,
               let third = nextNext, CodePointClass.isDigit(third) {
                return true
            }
            return false
        }
        if first == 0x2E {  // FULL STOP
            if let second = next, CodePointClass.isDigit(second) {
                return true
            }
            return false
        }
        return false
    }

    /// Would the current code point and the next two start a
    /// unicode-range (Syntax §4.3.11)? Does not consume.

    /// Consume comments until the next code point is not a comment start
    /// (Syntax §5.5.11 allows comments between the U, the +, and the hex
    /// digits, but NOT whitespace).
    mutating func skipUnicodeRangeSeparators() {
        while next == 0x2F, nextNext == 0x2A {  // /*
            consumeComments()
        }
    }

    mutating func startsAUnicodeRange() -> Bool {
        guard let a = current, a == 0x55 || a == 0x75 else {
            return false  // U or u
        }
        // Comments may appear between the U, the +, and the first hex
        // digit or ? (Syntax §5.5.11). Peek past them.
        var i = index
        func peekScalar() -> UInt32? {
            i < input.count ? input[i] : nil
        }
        func skipCommentsAndWhitespace() {
            while true {
                let c = peekScalar()
                if c == 0x2F, input.count > i + 1,
                   input[i + 1] == 0x2A {  // /*
                    i += 2
                    var closed = false
                    while i < input.count {
                        let d = input[i]
                        i += 1
                        if d == 0x2A, i < input.count,
                           input[i] == 0x2F {
                            i += 1
                            closed = true
                            break
                        }
                    }
                    if !closed { break }
                    continue
                }
                break
            }
        }
        skipCommentsAndWhitespace()
        guard let b = peekScalar(), b == 0x2B else { return false }  // +
        i += 1
        skipCommentsAndWhitespace()
        guard let c = peekScalar() else { return false }
        return c == 0x3F || CodePointClass.isHexDigit(c)  // ? or hex digit
    }

    // MARK: - Consume a token (Syntax §4.3.1)

    /// Consume a token, optionally allowing unicode ranges (the
    /// unicode-range descriptor special case, Syntax §5.5.11).
    public mutating func nextToken(unicodeRangesAllowed: Bool = false) -> Token {
        consumeComments()
        guard let c = consume() else { return .eof }  // EOF
        current = c
        switch c {
        case 0x09, 0x0A, 0x0C, 0x20:  // whitespace (FF is preprocessed to
                                       // LF, but a raw FF reaching the
                                       // tokenizer is whitespace too)
            reconsume()
            return consumeWhitespace()
        case 0x22:  // QUOTATION MARK
            return consumeString()
        case 0x23:  // NUMBER SIGN
            if CodePointClass.isIdentCodePoint(next ?? 0)
                || nextTwoAreValidEscape() {
                var type: HashType = .unrestricted
                if wouldStartAnIdentifier() { type = .id }
                let value = consumeIdentSequence()
                return .hash(value, type)
            }
            return .delim(Tokenizer.character(c))
        case 0x27:  // APOSTROPHE
            return consumeString()
        case 0x28:  // LEFT PARENTHESIS
            return .openParen
        case 0x29:  // RIGHT PARENTHESIS
            return .closeParen
        case 0x2B, 0x2D, 0x2E:  // + - .
            if startsWithANumber() {
                reconsume()
                return consumeNumericToken()
            }
            if c == 0x2D {  // HYPHEN-MINUS
                // The next 2 code points are HYPHEN-MINUS GREATER-THAN:
                // a CDC token (Syntax §4.3.1).
                if next == 0x2D, nextNext == 0x3E {
                    consumeDiscard()
                    consumeDiscard()
                    return .cdc
                }
                if currentWouldStartAnIdentifier() {
                    reconsume()
                    return consumeIdentLikeToken()
                }
            }
            return .delim(Tokenizer.character(c))
        case 0x2C:  // COMMA
            return .comma
        case 0x3A:  // COLON
            return .colon
        case 0x3B:  // SEMICOLON
            return .semicolon
        case 0x3C:  // LESS-THAN SIGN
            // The current code point is "<"; the next three are "!--".
            if next == 0x21, nextNext == 0x2D, thirdCodePoint() == 0x2D {
                consumeDiscard()  // !
                consumeDiscard()  // -
                consumeDiscard()  // -
                return .cdo
            }
            return .delim(Tokenizer.character(c))
        case 0x40:  // COMMERCIAL AT
            if wouldStartAnIdentifier() {
                return .atKeyword(consumeIdentSequence())
            }
            return .delim(Tokenizer.character(c))
        case 0x5B:  // LEFT SQUARE BRACKET
            return .openBracket
        case 0x5C:  // REVERSE SOLIDUS
            if startsWithValidEscape() {
                // The spec reconsumes the backslash and consumes an
                // ident-like token, which starts by consuming an ident
                // sequence; the sequence must handle the escape itself.
                reconsume()
                return consumeIdentLikeToken()
            }
            parseErrors.append("delim-after-escape")
            return .delim(Tokenizer.character(c))
        case 0x5D:  // RIGHT SQUARE BRACKET
            return .closeBracket
        case 0x7B:  // LEFT CURLY BRACKET
            return .openBrace
        case 0x7D:  // RIGHT CURLY BRACKET
            return .closeBrace
        default:
            if CodePointClass.isDigit(c) {
                reconsume()
                return consumeNumericToken()
            }
            if c == 0x55 || c == 0x75 {  // U or u
                if unicodeRangesAllowed, startsAUnicodeRange() {
                    // startsAUnicodeRange checked current (U), a + (possibly
                    // after comments and whitespace), and a hex digit or ?
                    // after that. Consume the comments, whitespace, and the
                    // + so the range starts at the hex digits.
                    skipUnicodeRangeSeparators()
                    consumeDiscard()  // +
                    return consumeUnicodeRangeToken()
                }
                reconsume()
                return consumeIdentLikeToken()
            }
            if CodePointClass.isIdentStart(c) {
                reconsume()
                return consumeIdentLikeToken()
            }
            return .delim(Tokenizer.character(c))
        }
    }

    // MARK: - Consume comments (Syntax §4.3.2)

    mutating func consumeComments() {
        while next == 0x2F, nextNext == 0x2A {  // /*
            consume()
            consume()
            var closed = false
            while let c = consume() {
                if c == 0x2A, next == 0x2F {  // */
                    consume()
                    closed = true
                    break
                }
            }
            if !closed {
                // Syntax §4.3.2: an unterminated comment at EOF is a
                // parse error. The css-parsing-tests oracles do not
                // track this error, so the oracle test tolerates it as
                // an extra; the library records it because the spec
                // requires it.
                parseErrors.append("eof-in-comment")
            }
        }
    }

    // MARK: - Consume a numeric token (Syntax §4.3.3)

    mutating func consumeNumericToken() -> Token {
        let (value, type, sign, string) = consumeNumber()
        if wouldStartAnIdentifier() {
            let unit = consumeIdentSequence()
            return .dimension(string, value, type, sign, unit)
        }
        if next == 0x25 {  // PERCENTAGE SIGN
            consume()
            return .percentage(string, value, type, sign)
        }
        return .number(string, value, type, sign)
    }

    // MARK: - Consume an ident-like token (Syntax §4.3.4)

    mutating func consumeIdentLikeToken() -> Token {
        let string = consumeIdentSequence()
        if string.lowercased() == "url", next == 0x28 {  // (
            consume()
            // While the next two code points are whitespace, consume the
            // next code point.
            while next != nil, nextNext != nil,
                  CodePointClass.isWhitespace(next!),
                  CodePointClass.isWhitespace(nextNext!) {
                consume()
            }
            // One or two code points that are " or ', or whitespace
            // followed by " or ': a function token.
            if let a = next, (a == 0x22 || a == 0x27) {
                return .function(string)
            }
            if let a = next, CodePointClass.isWhitespace(a),
               let b = nextNext, b == 0x22 || b == 0x27 {
                return .function(string)
            }
            return consumeURLToken()
        }
        if next == 0x28 {  // (
            consume()
            return .function(string)
        }
        return .ident(string)
    }

    // MARK: - Consume a string token (Syntax §4.3.5)

    /// Consume a string token; `ending` is the code point that ends the
    /// string (nil means the current code point, set by the caller).
    mutating func consumeString(ending: UInt32? = nil) -> Token {
        var value: [UInt32] = []
        let end = ending ?? current ?? 0
        while true {
            guard let c = consume() else {
                // EOF: a parse error, and the string token consumed so
                // far is returned (Syntax §4.3.5).
                parseErrors.append("eof-in-string")
                return .string(scalarString(value))
            }
            if c == end { return .string(scalarString(value)) }
            if CodePointClass.isNewline(c) {
                parseErrors.append("bad-string")
                reconsume()
                return .badString
            }
            if c == 0x5C {  // REVERSE SOLIDUS
                if next == nil {
                    continue  // EOF after \: do nothing.
                }
                if CodePointClass.isNewline(next!) {
                    consume()  // Escaped newline: nothing.
                    continue
                }
                value.append(consumeEscapedCodePoint())
                continue
            }
            value.append(c)
        }
    }

    // MARK: - Consume a url token (Syntax §4.3.6)

    /// Consume a url token. The initial "url(" is already consumed.
    mutating func consumeURLToken() -> Token {
        var value: [UInt32] = []
        consumeWhitespaceRun()
        while true {
            guard let c = consume() else {
                parseErrors.append("eof-in-url")
                return .url(scalarString(value))
            }
            if c == 0x29 {  // )
                return .url(scalarString(value))
            }
            if CodePointClass.isWhitespace(c) {
                consumeWhitespaceRun()
                if let n = next, n == 0x29 {  // )
                    consume()
                    return .url(scalarString(value))
                }
                if next == nil {
                    parseErrors.append("eof-in-url")
                    return .url(scalarString(value))
                }
                // Whitespace followed by anything but ) or EOF: a bad
                // url. The remnants are consumed, then tokenizing
                // continues from the recovery point.
                consumeRemnantsOfBadURL()
                return .badUrl
            }
            if c == 0x22 || c == 0x27 || c == 0x28
                || CodePointClass.isNonPrintable(c) {
                // " ' ( and non-printables are parse errors in a url
                // token (Syntax §4.3.6); the remnants are consumed and
                // a bad-url-token is returned.
                parseErrors.append("bad-url")
                consumeRemnantsOfBadURL()
                return .badUrl
            }
            if c == 0x5C {  // REVERSE SOLIDUS
                // The backslash is the current code point. A newline
                // after it is an invalid escape: a parse error and a
                // bad-url. EOF is not a newline, so the escape is valid
                // and yields U+FFFD (Syntax §4.3.7); the url then ends
                // at EOF with eof-in-url.
                if let n = next {
                    if CodePointClass.isNewline(n) {
                        parseErrors.append("bad-url")
                        consumeRemnantsOfBadURL()
                        return .badUrl
                    }
                    value.append(consumeEscapedCodePoint())
                    continue
                }
                // EOF after the backslash: U+FFFD, then eof-in-url.
                value.append(0xFFFD)
                parseErrors.append("eof-in-url")
                return .url(scalarString(value))
            }
            value.append(c)
        }
    }

    // MARK: - Consume an escaped code point (Syntax §4.3.7)

    /// The REVERSE SOLIDUS is already consumed and the next code point is
    /// verified to be part of a valid escape.
    mutating func consumeEscapedCodePoint() -> UInt32 {
        guard let c = consume() else {
            parseErrors.append("eof-after-escape")
            return 0xFFFD
        }
        if CodePointClass.isHexDigit(c) {
            var digits = [c]
            while digits.count < 6, let d = next,
                  CodePointClass.isHexDigit(d) {
                consume()
                digits.append(d)
            }
            // One whitespace code point after the digits is consumed.
            if let w = next, CodePointClass.isWhitespace(w) {
                consume()
            }
            var value: UInt32 = 0
            for d in digits {
                let digit: UInt32
                if d <= 0x39 { digit = d - 0x30 }
                else if d <= 0x46 { digit = d - 0x41 + 10 }
                else { digit = d - 0x61 + 10 }
                value = value &* 16 &+ digit
            }
            if value == 0 || (0xD800...0xDFFF).contains(value)
                || value > CodePointClass.maximumAllowedCodePoint {
                return 0xFFFD
            }
            return value
        }
        return c
    }

    // MARK: - Consume an ident sequence (Syntax §4.3.12)

    mutating func consumeIdentSequence() -> String {
        var result: [UInt32] = []
        while true {
            if let c = next, CodePointClass.isIdentCodePoint(c) {
                consume()
                result.append(c)
                continue
            }
            if nextTwoAreValidEscape() {
                consume()  // the REVERSE SOLIDUS
                result.append(consumeEscapedCodePoint())
                continue
            }
            break
        }
        return scalarString(result)
    }

    // MARK: - Consume a number (Syntax §4.3.13)

    /// Returns (value, type, sign, string). The string is the consumed
    /// text with sign and digits, exactly as the oracle records it.
    mutating func consumeNumber() -> (Double, NumberType, Sign?, String) {
        var type: NumberType = .integer
        var numberPart = ""
        var sign: Sign?
        if let c = next, c == 0x2B || c == 0x2D {
            consume()
            numberPart.append(Tokenizer.character(c))
            sign = c == 0x2B ? .plus : .minus
        }
        while let d = next, CodePointClass.isDigit(d) {
            consume()
            numberPart.append(Tokenizer.character(d))
        }
        if next == 0x2E, let d = nextNext, CodePointClass.isDigit(d) {
            consume()
            numberPart.append(".")
            type = .number
            while let d = next, CodePointClass.isDigit(d) {
                consume()
                numberPart.append(Tokenizer.character(d))
            }
        }
        if let e = next, e == 0x45 || e == 0x65 {  // E or e
            var hasExponent = false
            if nextNext == 0x2B || nextNext == 0x2D {
                if let d = codePoint(at: index + 2), CodePointClass.isDigit(d) {
                    hasExponent = true
                }
            } else if let d = nextNext, CodePointClass.isDigit(d) {
                hasExponent = true
            }
            if hasExponent {
                consume()
                numberPart.append(e == 0x45 ? "E" : "e")
                if let s = next, s == 0x2B || s == 0x2D {
                    consume()
                    numberPart.append(Tokenizer.character(s))
                }
                while let d = next, CodePointClass.isDigit(d) {
                    consume()
                    numberPart.append(Tokenizer.character(d))
                }
                type = .number
            }
        }
        let value = Double(numberPart) ?? 0
        return (value, type, sign, numberPart)
    }

    /// The code point at an absolute index, or nil.
    func codePoint(at i: Int) -> UInt32? {
        i < input.count ? input[i] : nil
    }

    // MARK: - Consume a unicode-range token (Syntax §4.3.14)

    mutating func consumeUnicodeRangeToken() -> Token {
        // The U and + are already consumed by the caller. Comments and
        // whitespace may appear before the hex digits and between the
        // segments (Syntax §5.5.11).
        skipUnicodeRangeSeparators()
        var first = ""
        while first.count < 6, let d = next, CodePointClass.isHexDigit(d) {
            consume()
            first.append(Tokenizer.character(d))
            skipUnicodeRangeSeparators()
        }
        skipUnicodeRangeSeparators()
        while first.count < 6, let q = next, q == 0x3F {
            consume()
            first.append("?")
            skipUnicodeRangeSeparators()
        }
        let hasQuestionMark = first.contains("?")
        let start = hexValue(withQuestionMarks: first, replacement: "0")
        if hasQuestionMark {
            let end = hexValue(withQuestionMarks: first, replacement: "F")
            return .unicodeRange(start: start, end: end)
        }
        skipUnicodeRangeSeparators()
        if next == 0x2D, let d = nextNext, CodePointClass.isHexDigit(d) {
            consume()  // -
            skipUnicodeRangeSeparators()
            var second = ""
            while second.count < 6, let d = next,
                  CodePointClass.isHexDigit(d) {
                consume()
                second.append(Tokenizer.character(d))
                skipUnicodeRangeSeparators()
            }
            return .unicodeRange(start: start, end: hexValue(second))
        }
        return .unicodeRange(start: start, end: start)
    }

    private func hexValue(_ s: String) -> UInt32 {
        var value: UInt32 = 0
        for c in s {
            let d: UInt32
            switch c {
            case "0"..."9": d = UInt32(c.asciiValue! - 48)
            case "a"..."f": d = UInt32(c.asciiValue! - 97) + 10
            case "A"..."F": d = UInt32(c.asciiValue! - 65) + 10
            default: d = 0
            }
            value = value &* 16 &+ d
        }
        return value
    }

    /// The hex value of a unicode-range segment with its question marks
    /// replaced (Syntax §4.3.14: "0" for the start, "F" for the end).
    private func hexValue(withQuestionMarks s: String,
                          replacement: Character) -> UInt32 {
        var value: UInt32 = 0
        for c in s {
            let d: UInt32
            if c == "?" {
                d = replacement == "0" ? 0 : 15
            } else {
                switch c {
                case "0"..."9": d = UInt32(c.asciiValue! - 48)
                case "a"..."f": d = UInt32(c.asciiValue! - 97) + 10
                case "A"..."F": d = UInt32(c.asciiValue! - 65) + 10
                default: d = 0
                }
            }
            value = value &* 16 &+ d
        }
        return value
    }

    // MARK: - Consume the remnants of a bad url (Syntax §4.3.15)

    mutating func consumeRemnantsOfBadURL() {
        while true {
            guard let c = consume() else { return }  // ) or EOF: return.
            if c == 0x29 { return }
            if c == 0x5C, startsWithValidEscape() {
                consumeEscapedCodePoint()
                continue
            }
            // Anything else: do nothing.
        }
    }

    // MARK: - Whitespace (Syntax §4.3.1, first branch)

    mutating func consumeWhitespace() -> Token {
        while let c = next, CodePointClass.isWhitespace(c) {
            consume()
        }
        return .whitespace
    }

    mutating func consumeWhitespaceRun() {
        while let c = next, CodePointClass.isWhitespace(c) {
            consume()
        }
    }

    // MARK: - Helpers

    /// Build a Swift string from code points, replacing unpaired
    /// surrogates the way the spec's U+FFFD rule would.
    func scalarString(_ codePoints: [UInt32]) -> String {
        var scalars = String.UnicodeScalarView()
        for c in codePoints {
            if c == 0xFFFD || !(0xD800...0xDFFF).contains(c) {
                if let s = Unicode.Scalar(c) {
                    scalars.append(s)
                } else {
                    scalars.append(Unicode.Scalar(0xFFFD)!)
                }
            } else {
                scalars.append(Unicode.Scalar(0xFFFD)!)
            }
        }
        return String(scalars)
    }
}

/// Tokenize a whole string (Syntax §4.3.1 until EOF), for tests and the
/// oracles.
public func tokenize(_ input: String) -> [Token] {
    var tokenizer = Tokenizer(input)
    var tokens: [Token] = []
    while true {
        let token = tokenizer.nextToken()
        if token == .eof { break }
        tokens.append(token)
    }
    return tokens
}