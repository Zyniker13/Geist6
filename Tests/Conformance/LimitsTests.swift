import XCTest
@testable import CSS

/// M9 limits tests: the parser has configurable limits on input size, nesting
/// depth, token count, and selector-list length (the ROADMAP's "Safe by
/// default" clause). Past each limit comes a parse error, never a crash or a
/// hang. These tests pin the limits API and the hostile-input behaviour for
/// each limit.
final class LimitsTests: XCTestCase {

    // MARK: - Defaults are safe

    func testDefaultLimitsAreNotNil() {
        // The default limits are present and positive (a safe default), so a
        // caller that does not configure limits still gets bounded parsing.
        let limits = ParseLimits.default
        XCTAssertGreaterThan(limits.maxNestingDepth, 0)
        XCTAssertGreaterThan(limits.maxTokenCount, 0)
        XCTAssertGreaterThan(limits.maxInputSize, 0)
        XCTAssertGreaterThan(limits.maxSelectorListLength, 0)
    }

    // MARK: - Nesting depth

    func testDeepNestingWithinLimitParses() {
        // Nesting well within the default limit parses without error.
        let depth = min(ParseLimits.default.maxNestingDepth / 2, 100)
        let css = String(repeating: "a {", count: depth)
            + String(repeating: "}", count: depth)
        let rules = Parser.parseStyleSheet(css, limits: .default)
        XCTAssertFalse(rules.isEmpty)
    }

    func testDeepNestingPastLimitFailsWithError() {
        // Nesting past the limit fails with a parse error, not a crash or a
        // hang. A small limit makes the hostile input cheap.
        let limits = ParseLimits(maxNestingDepth: 8,
                                 maxTokenCount: 1_000_000,
                                 maxInputSize: 10_000_000,
                                 maxSelectorListLength: 1_000)
        let depth = limits.maxNestingDepth + 4
        let css = String(repeating: "a {", count: depth)
            + String(repeating: "}", count: depth)
        let result = Parser.parseStyleSheetWithResult(css, limits: limits)
        if case .error(let reason) = result {
            XCTAssertTrue(reason.contains("nesting"),
                          "expected a nesting-depth error, got \(reason)")
        } else {
            XCTFail("expected a nesting-depth error, got \(result)")
        }
    }

    // MARK: - Endless comment / string (input size)

    func testEndlessCommentFailsWithinLimit() {
        // An endless comment fails within the input-size limit, not a hang.
        let limits = ParseLimits(maxNestingDepth: 1_000,
                                 maxTokenCount: 1_000_000,
                                 maxInputSize: 1_000,
                                 maxSelectorListLength: 1_000)
        let css = "/*" + String(repeating: "x", count: 100_000)
        let result = Parser.parseStyleSheetWithResult(css, limits: limits)
        if case .error(let reason) = result {
            XCTAssertTrue(reason.contains("input") || reason.contains("size"),
                          "expected an input-size error, got \(reason)")
        } else {
            XCTFail("expected an input-size error, got \(result)")
        }
    }

    // MARK: - Token count

    func testHugeTokenCountFailsWithinLimit() {
        // A huge number of tokens fails within the token-count limit, not a
        // hang.
        let limits = ParseLimits(maxNestingDepth: 1_000,
                                 maxTokenCount: 100,
                                 maxInputSize: 10_000_000,
                                 maxSelectorListLength: 1_000)
        // Many small rules: each rule is several tokens, so this blows past
        // the token limit quickly.
        let css = String(repeating: "a { color: red; } ", count: 1000)
        let result = Parser.parseStyleSheetWithResult(css, limits: limits)
        if case .error(let reason) = result {
            XCTAssertTrue(reason.contains("token"),
                          "expected a token-count error, got \(reason)")
        } else {
            XCTFail("expected a token-count error, got \(result)")
        }
    }

    // MARK: - Selector list length

    func testHugeSelectorListFailsWithinLimit() {
        // A huge selector list fails within the selector-list-length limit,
        // not a hang.
        let limits = ParseLimits(maxNestingDepth: 1_000,
                                 maxTokenCount: 10_000_000,
                                 maxInputSize: 10_000_000,
                                 maxSelectorListLength: 10)
        let selectors = (0..<100).map { "s\($0)" }.joined(separator: ", ")
        let css = "\(selectors) { color: red; }"
        let result = parseSelectorListWithResult(css, limits: limits)
        if case .error(let reason) = result {
            XCTAssertTrue(reason.contains("selector"),
                          "expected a selector-list error, got \(reason)")
        } else {
            XCTFail("expected a selector-list error, got \(result)")
        }
    }

    // MARK: - No limit means no error for benign input

    func testBenignInputParsesWithDefaultLimits() {
        // Ordinary input parses with the default limits, no error.
        let css = "a { color: red; } b > c { margin: 0; }"
        let result = Parser.parseStyleSheetWithResult(css, limits: .default)
        if case .error(let reason) = result {
            XCTFail("benign input should parse, got error \(reason)")
        }
    }
}
