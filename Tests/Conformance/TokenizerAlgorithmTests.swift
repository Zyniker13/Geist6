import XCTest
@testable import CSS

/// Every Syntax §4 algorithm has a test named after it, per the M1
/// "done when" line. These are focused unit tests of each algorithm's
/// behaviour, independent of the oracles.
final class TokenizerAlgorithmTests: XCTestCase {
    // §4.3.1 Consume a token.
    func testConsumeAToken() {
        var tokenizer = Tokenizer("a")
        XCTAssertEqual(tokenizer.nextToken(), .ident("a"))
        XCTAssertEqual(tokenizer.nextToken(), .eof)
    }

    // §4.2 Whitespace: the code points the WPT whitespace.html test
    // checks. 0x9, 0xa, 0xc, 0xd, 0x20 are CSS whitespace; the listed
    // Unicode whitespace code points are not.
    func testWhitespaceCodePoints() {
        // CSS whitespace (Syntax §4.2). CR (0xd) is normalized to LF in
        // preprocessing, so the tokenizer never sees a raw CR; FF (0xc) is
        // also normalized but the tokenizer still classifies it as a
        // defensive measure. Check the code points the tokenizer sees.
        for c: UInt32 in [0x9, 0xa, 0xc, 0x20] {
            XCTAssertTrue(CodePointClass.isWhitespace(c),
                          "U+\(String(c, radix: 16)) should be whitespace")
        }
        // CR is whitespace in the spec but is normalized to LF before the
        // tokenizer sees it, so the tokenizer's isWhitespace does not
        // list it; preprocessing turns it into LF (0xa), which is.
        XCTAssertFalse(CodePointClass.isWhitespace(0xd))
        XCTAssertEqual(preprocess("\r").first, 0xa)
        // Unicode whitespace that is NOT CSS whitespace.
        let notWhitespace: [UInt32] = [
            0xb, 0x85, 0xa0, 0x1680, 0x2000, 0x2001, 0x2002, 0x2003,
            0x2004, 0x2005, 0x2006, 0x2007, 0x2008, 0x2009, 0x200a,
            0x2928, 0x2029, 0x202f, 0x205f, 0x3000, 0x180e, 0x200b,
            0x200c, 0x200d, 0x2060, 0xfeff,
        ]
        for c in notWhitespace {
            XCTAssertFalse(CodePointClass.isWhitespace(c),
                           "U+\(String(c, radix: 16)) should NOT be whitespace")
        }
    }

    // §4.3.1 The HYPHEN-MINUS step: "-->" is a CDC token, and the ident
    // step must not swallow it. The WPT cdc-vs-ident-tokens.html checks
    // that a "-->" followed by "--foo" tokenizes the "--foo" as an ident.
    func testCDCVersusIdentTokens() {
        var tokenizer = Tokenizer("-->")
        XCTAssertEqual(tokenizer.nextToken(), .cdc)
        XCTAssertEqual(tokenizer.nextToken(), .eof)
        // "--foo" is an ident, not a CDC.
        var t2 = Tokenizer("--foo")
        XCTAssertEqual(t2.nextToken(), .ident("--foo"))
        XCTAssertEqual(t2.nextToken(), .eof)
        // "--" followed by ">" is a CDC; the ident step does not consume
        // the "--" when a CDC follows.
        var t3 = Tokenizer("-->x")
        XCTAssertEqual(t3.nextToken(), .cdc)
        XCTAssertEqual(t3.nextToken(), .ident("x"))
        XCTAssertEqual(t3.nextToken(), .eof)
        // "<!--" is a CDO.
        var t4 = Tokenizer("<!--")
        XCTAssertEqual(t4.nextToken(), .cdo)
        XCTAssertEqual(t4.nextToken(), .eof)
    }

    // §4.3.9/§4.3.10 in the HYPHEN-MINUS step: the ident and number
    // checks see the current code point (the HYPHEN-MINUS) plus the next
    // two, so "--" and "--0" start ident sequences and are idents, while
    // "-0" and "-.5" are still numbers. The WPT parse-part fixture
    // requires ::part(--) and ::part(--0) to parse.
    func testDashedIdentsVersusNumbers() {
        XCTAssertEqual(tokenizeAll("--"), [.ident("--")])
        XCTAssertEqual(tokenizeAll("--0"), [.ident("--0")])
        XCTAssertEqual(tokenizeAll("--foo"), [.ident("--foo")])
        XCTAssertEqual(tokenizeAll("--:x"), [.ident("--"), .colon, .ident("x")])
        XCTAssertEqual(tokenizeAll("--.5"),
                       [.ident("--"), .number(".5", 0.5, .number, nil)])
        // A valid escape after the HYPHEN-MINUS still starts an ident.
        XCTAssertEqual(tokenizeAll("-\\0041"), [.ident("-A")])
        // Single-sign numbers are unaffected.
        XCTAssertEqual(tokenizeAll("-0"), [.number("-0", -0.0, .integer, .minus)])
        XCTAssertEqual(tokenizeAll("-.5"), [.number("-.5", -0.5, .number, .minus)])
        XCTAssertEqual(tokenizeAll("+5"), [.number("+5", 5, .integer, .plus)])
        XCTAssertEqual(tokenizeAll(".5"), [.number(".5", 0.5, .number, nil)])
        // A lone sign or full stop is a delim.
        XCTAssertEqual(tokenizeAll("-"), [.delim("-")])
        XCTAssertEqual(tokenizeAll("+"), [.delim("+")])
        XCTAssertEqual(tokenizeAll("."), [.delim(".")])
    }

    // §4.3.2 Consume comments.
    func testConsumeComments() {
        XCTAssertEqual(tokenizeAll("/* x */a"), [.ident("a")])
        XCTAssertEqual(tokenizeAll("a/* x */b"), [.ident("a"), .ident("b")])
        // An unterminated comment consumes to EOF.
        XCTAssertEqual(tokenizeAll("a/* x"), [.ident("a")])
    }

    // §4.3.3 Consume a numeric token.
    func testConsumeANumericToken() {
        XCTAssertEqual(tokenizeAll("42"), [.number("42", 42, .integer, nil)])
        XCTAssertEqual(tokenizeAll("42%"),
                       [.percentage("42", 42, .integer, nil)])
        XCTAssertEqual(tokenizeAll("42px"),
                       [.dimension("42", 42, .integer, nil, "px")])
        XCTAssertEqual(tokenizeAll("-4.5e2"),
                       [.number("-4.5e2", -450, .number, .minus)])
    }

    // §4.3.4 Consume an ident-like token.
    func testConsumeAnIdentLikeToken() {
        XCTAssertEqual(tokenizeAll("a"), [.ident("a")])
        XCTAssertEqual(tokenizeAll("a("), [.function("a")])
        XCTAssertEqual(tokenizeAll("url(a)"), [.url("a")])
        XCTAssertEqual(tokenizeAll("URL(a)"), [.url("a")])
        XCTAssertEqual(tokenizeAll("url('a')"),
                       [.function("url"), .string("a"), .closeParen])
    }

    // §4.3.5 Consume a string token.
    func testConsumeAStringToken() {
        XCTAssertEqual(tokenizeAll("\"ab\""), [.string("ab")])
        XCTAssertEqual(tokenizeAll("'ab'"), [.string("ab")])
        // A raw newline ends the string badly; the newline is reconsumed
        // and tokenized on (Syntax §4.3.5). The trailing quote opens a
        // new string that runs to EOF.
        XCTAssertEqual(tokenizeAll("\"a\nb\""), [.badString, .whitespace,
                                                 .ident("b"), .string("")])
        // An escaped newline is a line continuation.
        XCTAssertEqual(tokenizeAll("\"a\\\nb\""), [.string("ab")])
        // EOF in a string: the partial string plus a parse error.
        var tokenizer = Tokenizer("\"ab")
        XCTAssertEqual(tokenizer.nextToken(), .string("ab"))
        XCTAssertTrue(tokenizer.parseErrors.contains("eof-in-string"))
    }

    // §4.3.6 Consume a url token.
    func testConsumeAURLToken() {
        XCTAssertEqual(tokenizeAll("url(a)"), [.url("a")])
        XCTAssertEqual(tokenizeAll("url( a )"), [.url("a")])
        // A quote or paren inside an unquoted url is a bad url.
        XCTAssertEqual(tokenizeAll("url(a(b)"), [.badUrl])
        // EOF in a url: the partial url plus a parse error.
        var tokenizer = Tokenizer("url(a")
        XCTAssertEqual(tokenizer.nextToken(), .url("a"))
        XCTAssertTrue(tokenizer.parseErrors.contains("eof-in-url"))
    }

    // §4.3.7 Consume an escaped code point.
    func testConsumeAnEscapedCodePoint() {
        XCTAssertEqual(tokenizeAll("\\43"), [.ident("C")])
        XCTAssertEqual(tokenizeAll("\\(a"), [.ident("(a")])
        // A hex escape consumes one optional trailing whitespace, so
        // \41 b is the ident "Ab" (Syntax §4.3.7).
        XCTAssertEqual(tokenizeAll("\\41 b"), [.ident("Ab")])
        // Out of range and surrogate escapes become U+FFFD.
        XCTAssertEqual(tokenizeAll("\\110000"), [.ident("\u{FFFD}")])
        // EOF after the backslash: U+FFFD.
        var tokenizer = Tokenizer("\\")
        XCTAssertEqual(tokenizer.nextToken(), .ident("\u{FFFD}"))
    }

    // §4.3.8 Check if two code points are a valid escape.
    func testCheckIfTwoCodePointsAreAValidEscape() {
        var tokenizer = Tokenizer("\\a")
        _ = tokenizer.consume()  // the backslash
        XCTAssertTrue(tokenizer.startsWithValidEscape())
        var t2 = Tokenizer("\\\na")
        _ = t2.consume()
        XCTAssertFalse(t2.startsWithValidEscape())  // newline
        var t3 = Tokenizer("\\")
        _ = t3.consume()
        XCTAssertTrue(t3.startsWithValidEscape())  // EOF is not a newline
    }

    // §4.3.9 Check if three code points would start an ident sequence.
    func testCheckIfThreeCodePointsWouldStartAnIdentSequence() {
        var tokenizer = Tokenizer("a")
        XCTAssertTrue(tokenizer.wouldStartAnIdentifier())
        var t2 = Tokenizer("-a")
        XCTAssertTrue(t2.wouldStartAnIdentifier())
        var t3 = Tokenizer("-")
        XCTAssertFalse(t3.wouldStartAnIdentifier())
        var t4 = Tokenizer("\\a")
        XCTAssertTrue(t4.wouldStartAnIdentifier())
        var t5 = Tokenizer("1")
        XCTAssertFalse(t5.wouldStartAnIdentifier())
    }

    // §4.3.10 Check if three code points would start a number. Called on
    // the input stream, the three code points are the current (already
    // consumed) code point plus the next two, so the check is made after
    // consuming the sign or full stop, as the HYPHEN-MINUS/PLUS/FULL STOP
    // step of §4.3.1 does.
    func testCheckIfThreeCodePointsWouldStartANumber() {
        var tokenizer = Tokenizer("1")
        _ = tokenizer.consume()
        XCTAssertTrue(tokenizer.startsWithANumber())
        var t2 = Tokenizer(".5")
        _ = t2.consume()
        XCTAssertTrue(t2.startsWithANumber())
        var t3 = Tokenizer("+.5")
        _ = t3.consume()
        XCTAssertTrue(t3.startsWithANumber())
        var t4 = Tokenizer("-a")
        _ = t4.consume()
        XCTAssertFalse(t4.startsWithANumber())
        var t5 = Tokenizer(".")
        _ = t5.consume()
        XCTAssertFalse(t5.startsWithANumber())
        // "--0" does not start a number: the second code point is neither
        // an ASCII digit nor a full stop, so §4.3.9 routes it to an ident.
        var t6 = Tokenizer("--0")
        _ = t6.consume()
        XCTAssertFalse(t6.startsWithANumber())
    }

    // §4.3.9 on the input stream in the HYPHEN-MINUS step: the current
    // (already consumed) HYPHEN-MINUS plus the next two.
    func testCurrentWouldStartAnIdentifierHyphenStep() {
        var t1 = Tokenizer("--0")
        _ = t1.consume()
        XCTAssertTrue(t1.currentWouldStartAnIdentifier())
        var t2 = Tokenizer("-0")
        _ = t2.consume()
        XCTAssertFalse(t2.currentWouldStartAnIdentifier())  // a number
        var t3 = Tokenizer("-")
        _ = t3.consume()
        XCTAssertFalse(t3.currentWouldStartAnIdentifier())  // EOF
        var t4 = Tokenizer("-\\0041")
        _ = t4.consume()
        XCTAssertTrue(t4.currentWouldStartAnIdentifier())  // valid escape
        var t5 = Tokenizer("-")
        XCTAssertFalse(t5.currentWouldStartAnIdentifier())  // not consumed
    }

    // §4.3.11 Check if three code points would start a unicode-range.
    // §4.2 Non-ASCII ident code points: the ranges the WPT
    // non-ascii-codepoints.html test checks.
    func testNonASCIIIdentCodePointRanges() {
        // Valid ranges from the WPT test.
        let validRanges: [(UInt32, UInt32)] = [
            (0x00B7, 0x00B7), (0x00C0, 0x00D6), (0x00D8, 0x00F6),
            (0x00F8, 0x037D), (0x037F, 0x1FFF), (0x200C, 0x200D),
            (0x203F, 0x2040), (0x2070, 0x218F), (0x2C00, 0x2FEF),
            (0x3001, 0xD7FF), (0xF900, 0xFDCF), (0xFDF0, 0xFFFD),
        ]
        for (start, end) in validRanges {
            var c = start
            while c <= end {
                XCTAssertTrue(CodePointClass.isNonASCIIIdentCodePoint(c),
                              "U+\(String(c, radix: 16)) should be valid")
                c += 1
            }
        }
        // Code points >= 0x10000 are valid (the spec does not cap them).
        XCTAssertTrue(CodePointClass.isNonASCIIIdentCodePoint(0x10000))
        XCTAssertTrue(CodePointClass.isNonASCIIIdentCodePoint(0x1F600))
        // Gaps between the ranges are invalid.
        XCTAssertFalse(CodePointClass.isNonASCIIIdentCodePoint(0x00D7))
        XCTAssertFalse(CodePointClass.isNonASCIIIdentCodePoint(0x00F7))
        XCTAssertFalse(CodePointClass.isNonASCIIIdentCodePoint(0x037E))
        XCTAssertFalse(CodePointClass.isNonASCIIIdentCodePoint(0x037F - 1))
        XCTAssertFalse(CodePointClass.isNonASCIIIdentCodePoint(0x2000))
        XCTAssertFalse(CodePointClass.isNonASCIIIdentCodePoint(0x2FEF + 1))
        XCTAssertFalse(CodePointClass.isNonASCIIIdentCodePoint(0xD7FF + 1))
        XCTAssertFalse(CodePointClass.isNonASCIIIdentCodePoint(0xFDCF + 1))
        XCTAssertFalse(CodePointClass.isNonASCIIIdentCodePoint(0xFDDF))
        XCTAssertFalse(CodePointClass.isNonASCIIIdentCodePoint(0xFFFE))
        // ASCII code points are not non-ASCII.
        XCTAssertFalse(CodePointClass.isNonASCIIIdentCodePoint(0x7F))
    }

    func testCheckIfThreeCodePointsWouldStartAUnicodeRange() {
        // The check looks at the current code point (u) and the next two
        // (+ and the first hex digit or ?).
        var tokenizer = Tokenizer("u+1")
        _ = tokenizer.consume()  // u is current
        XCTAssertTrue(tokenizer.startsAUnicodeRange())
        var t2 = Tokenizer("U+?")
        _ = t2.consume()
        XCTAssertTrue(t2.startsAUnicodeRange())
        var t3 = Tokenizer("u+g")
        _ = t3.consume()
        XCTAssertFalse(t3.startsAUnicodeRange())  // g is not a hex digit
        var t4 = Tokenizer("a+1")
        _ = t4.consume()
        XCTAssertFalse(t4.startsAUnicodeRange())  // a is not U or u
    }

    // §4.3.12 Consume an ident sequence.
    func testConsumeAnIdentSequence() {
        var tokenizer = Tokenizer("abc-def")
        XCTAssertEqual(tokenizer.consumeIdentSequence(), "abc-def")
        // \bb is the escaped code point U+0062 (b), then b: "bb".
        var t2 = Tokenizer("\\62 b")
        XCTAssertEqual(t2.consumeIdentSequence(), "bb")
    }

    // §4.3.13 Consume a number.
    func testConsumeANumber() {
        var tokenizer = Tokenizer("42")
        let (value, type, sign, string) = tokenizer.consumeNumber()
        XCTAssertEqual(value, 42)
        XCTAssertEqual(type, .integer)
        XCTAssertNil(sign)
        XCTAssertEqual(string, "42")
        var t2 = Tokenizer("-4.5e2")
        let (v2, type2, sign2, string2) = t2.consumeNumber()
        XCTAssertEqual(v2, -450)
        XCTAssertEqual(type2, .number)
        XCTAssertEqual(sign2, .minus)
        XCTAssertEqual(string2, "-4.5e2")
    }

    // §4.3.14 Consume a unicode-range token.
    func testConsumeAUnicodeRangeToken() {
        // The caller consumes the U and + first (nextToken does).
        var tokenizer = Tokenizer("u+1-2")
        _ = tokenizer.consume()  // u
        _ = tokenizer.consume()  // +
        XCTAssertEqual(tokenizer.consumeUnicodeRangeToken(),
                       .unicodeRange(start: 1, end: 2))
        var t2 = Tokenizer("u+1?")
        _ = t2.consume()  // u
        _ = t2.consume()  // +
        // The ? widens the range: start is the digits with ? as 0, end
        // with ? as F (Syntax §4.3.14): 1 -> 16, 1? -> 31.
        XCTAssertEqual(t2.consumeUnicodeRangeToken(),
                       .unicodeRange(start: 16, end: 31))
        var t3 = Tokenizer("u+10")
        _ = t3.consume()
        _ = t3.consume()
        XCTAssertEqual(t3.consumeUnicodeRangeToken(),
                       .unicodeRange(start: 16, end: 16))
    }

    // §4.3.15 Consume the remnants of a bad url.
    func testConsumeTheRemnantsOfABadURL() {
        var tokenizer = Tokenizer("url(a(b) x")
        _ = tokenizer.nextToken()  // the bad url consumes to the )
        let next = tokenizer.nextToken()
        XCTAssertEqual(next, .whitespace)
    }

    // §3.3 Preprocessing the input stream.
    func testPreprocessingTheInputStream() {
        // CR, FF, and CRLF become a single LF, which is whitespace.
        XCTAssertEqual(tokenizeAll("a\rb"), [.ident("a"), .whitespace,
                                             .ident("b")])
        XCTAssertEqual(tokenizeAll("a\r\nb"), [.ident("a"), .whitespace,
                                               .ident("b")])
        XCTAssertEqual(tokenizeAll("a\u{0C}b"), [.ident("a"), .whitespace,
                                             .ident("b")])
        // NUL becomes U+FFFD, which is inside the inclusive
        // (0xFDF0...0xFFFD) ident code point range (Syntax §4.2), so it
        // joins the surrounding idents into one.
        XCTAssertEqual(tokenizeAll("a\u{0}b"), [.ident("a\u{FFFD}b")])
    }

    // The split-anywhere invariant: the tokenizer can be driven
    // incrementally. Feeding the input in arbitrary chunks, with state
    // persisting across chunks, must produce the same token stream as
    // one-shot tokenization of the whole input, for any chunking. This
    // is what makes the tokenizer safe for a streaming parser, and it
    // exercises the chunk-boundary cases of §3.3 preprocessing (a CR at
    // the end of one chunk pairing with an LF at the start of the next).
    func testSplitAnywhereInvariant() {
        let inputs = [
            "a", "ab", "a b", "  a  ", "42", "42px", "42%", "-4.5e2",
            "+.5", ".5", "1e3", "\"ab\"", "'ab'", "\"a\nb\"", "\"a\\\nb\"",
            "url(a)", "url( a )", "url('a')", "url(a(b)", "url(",
            "a(", "url(a", "/* x */a", "a/* x */b", "a/* x",
            "\\43", "\\(a", "\\41 b", "\\110000", "\\",
            "u+1", "u+?", "u+1?", "u+1-2", "u+10", "U+100000",
            "#red", "#0red", "@media", "<!--", "-->", "->", "a-->b",
            "a,b;c:d", "[a]", "(a)", "{a}", "a\u{0}b", "a\u{0C}b",
            "rgba(1,2,3)", "calc(1px + 2px)", ":is(a, b)",
            // Chunk-boundary preprocessing cases.
            "a\rb", "a\r\nb", "a\r\r\nb", "a\r\n\rb", "\r", "\r\n",
            "a\u{0C}\rb",
        ]
        for input in inputs {
            let whole = tokenizeAll(input)
            // Every chunking: one code point per chunk, and a few fixed
            // splits. The chunks are fed to one tokenizer, which keeps
            // its state across feeds.
            for chunkSize in [1, 2, 3, input.count] where chunkSize > 0 {
                var tokenizer = Tokenizer("")
                var stride = 0
                while stride < input.count {
                    let end = Swift.min(stride + chunkSize, input.count)
                    let start = input.index(input.startIndex, offsetBy: stride)
                    let stop = input.index(input.startIndex, offsetBy: end)
                    tokenizer.feed(String(input[start..<stop]))
                    stride = end
                }
                tokenizer.finish()
                var got: [Token] = []
                while true {
                    let token = tokenizer.nextToken()
                    if token == .eof { break }
                    got.append(token)
                }
                XCTAssertEqual(got, whole,
                               "chunk size \(chunkSize) of "
                               + "\(input.debugDescription): \(got) != \(whole)")
            }
        }
    }
}