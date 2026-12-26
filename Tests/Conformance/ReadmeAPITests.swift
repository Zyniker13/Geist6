import XCTest
@testable import CSS

/// M10 README API-guide verification: the ROADMAP's M10 requires "A README API
/// guide with examples verified against the real API by a test." This test
/// pins every example the README's API guide shows, so a README example that
/// drifts from the real API fails the build. Each assertion mirrors an example
/// in `README.md`'s "API guide" section.
final class ReadmeAPITests: XCTestCase {

    // MARK: - Colors

    func testReadmeColorExamples() {
        // README: parseColor + serialize(color:)
        XCTAssertEqual(serialize(color: parseColor("rgb(255, 0, 0)")!),
                       "rgb(255, 0, 0)")
        XCTAssertEqual(serialize(color: parseColor("#ff0000")!),
                       "rgb(255, 0, 0)")
        XCTAssertEqual(serialize(color: parseColor("red")!),
                       "rgb(255, 0, 0)")
    }

    // MARK: - Tokenizer

    func testReadmeTokenizerExample() {
        // README: tokenizeAll
        XCTAssertEqual(tokenizeAll("a { color: red; }").count, 11)
    }

    // MARK: - Parser + serializer

    func testReadmeParserExamples() {
        // README: Parser.parseStyleSheet + serialize(rules:)
        let rules = Parser.parseStyleSheet("a { color: red; }")
        XCTAssertEqual(rules.count, 1)
        XCTAssertEqual(serialize(rules: rules), "a {color: red;}")
    }

    // MARK: - Selectors + specificity

    func testReadmeSelectorExamples() {
        // README: parseSelector + Specificity.of
        let selector = parseSelector("div > p#id")!
        XCTAssertEqual(Specificity.of(selector), Specificity(a: 1, b: 0, c: 2))
    }

    // MARK: - Values + calc()

    func testReadmeValueExamples() {
        // README: parseValue + evaluateValue
        XCTAssertEqual(evaluateValue(parseValue("calc(1px + 2px)")!), "3px")
    }

    // MARK: - Media queries

    func testReadmeMediaQueryExamples() {
        // README: mediaQueryMatches
        XCTAssertTrue(mediaQueryMatches("(min-width: 100px)",
                                        environment: MediaEnvironment(width: 800)))
        XCTAssertFalse(mediaQueryMatches("(min-width: 1000px)",
                                         environment: MediaEnvironment(width: 800)))
    }
}
