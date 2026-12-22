import XCTest
@testable import CSS

/// Unit tests for url() with request modifiers (Values 4 §7): a quoted URL
/// followed by zero or more of cross-origin(), integrity(), and
/// referrer-policy(). The computed serialization lists the modifiers in the
/// canonical order cross-origin, integrity, referrer-policy.
final class URLValueTests: XCTestCase {
    /// parseValue then evaluateValue, the shape the WPT harness uses.
    private func topLevel(_ input: String) -> String? {
        guard let value = parseValue(input) else { return nil }
        return evaluateValue(value)
    }

    func testPlainURL() {
        XCTAssertEqual(topLevel("url(\"http://example.com/1x1-green.png\")"),
                       "url(\"http://example.com/1x1-green.png\")")
    }

    func testSingleModifiers() {
        XCTAssertEqual(
            topLevel("url(\"http://example.com/a.png\" cross-origin(anonymous))"),
            "url(\"http://example.com/a.png\" cross-origin(anonymous))")
        XCTAssertEqual(
            topLevel("url(\"http://example.com/a.png\" cross-origin(use-credentials))"),
            "url(\"http://example.com/a.png\" cross-origin(use-credentials))")
        XCTAssertEqual(
            topLevel("url(\"http://example.com/a.png\" integrity(\"sha384-foobar\"))"),
            "url(\"http://example.com/a.png\" integrity(\"sha384-foobar\"))")
        // An empty integrity string is valid.
        XCTAssertEqual(
            topLevel("url(\"http://example.com/a.png\" integrity(\"\"))"),
            "url(\"http://example.com/a.png\" integrity(\"\"))")
        XCTAssertEqual(
            topLevel("url(\"http://example.com/a.png\" referrer-policy(no-referrer))"),
            "url(\"http://example.com/a.png\" referrer-policy(no-referrer))")
    }

    func testCanonicalModifierOrder() {
        // The input order does not matter; the serialization is canonical.
        XCTAssertEqual(
            topLevel("url(\"http://example.com/a.png\" referrer-policy(origin)"
                + " integrity(\"x\") cross-origin(anonymous))"),
            "url(\"http://example.com/a.png\" cross-origin(anonymous)"
                + " integrity(\"x\") referrer-policy(origin))")
    }

    func testAllReferrerPolicies() {
        let policies = ["no-referrer", "no-referrer-when-downgrade", "origin",
                        "origin-when-cross-origin", "same-origin", "strict-origin",
                        "strict-origin-when-cross-origin", "unsafe-url"]
        for policy in policies {
            XCTAssertEqual(
                topLevel("url(\"http://example.com/a.png\" referrer-policy(" + policy + "))"),
                "url(\"http://example.com/a.png\" referrer-policy(" + policy + "))")
        }
    }

    func testInvalidModifiers() {
        // Unknown or malformed modifier names and values.
        XCTAssertNil(topLevel("url(\"http://example.com/a.png\" cross-origin(bogus))"))
        XCTAssertNil(topLevel("url(\"http://example.com/a.png\" referrer-policy(bogus))"))
        XCTAssertNil(topLevel("url(\"http://example.com/a.png\" crossorigin(anonymous))"))
        XCTAssertNil(topLevel("url(\"http://example.com/a.png\" cross-origin())"))
        XCTAssertNil(topLevel("url(\"http://example.com/a.png\" integrity(anonymous))"))
        // Wrong argument shapes.
        XCTAssertNil(topLevel("url(\"http://example.com/a.png\" cross-origin(anonymous anonymous))"))
        // A repeated modifier is invalid.
        XCTAssertNil(topLevel("url(\"http://example.com/a.png\""
            + " cross-origin(anonymous) cross-origin(anonymous))"))
    }
}
