import XCTest
@testable import CSS

/// Unit tests for random-item() (Values 5): a `fixed <number>` key selects
/// the item at floor(fixed * count), clamped to the last item; the other
/// keys (auto, <custom-ident>, element-scoped, property-scoped) are
/// non-deterministic and this evaluator picks the first item, which the WPT
/// accepts (its expected value is a list of serializations).
final class RandomItemTests: XCTestCase {
    /// parseValue then evaluateValue, the shape the WPT harness uses.
    private func topLevel(_ input: String) -> String? {
        guard let value = parseValue(input) else { return nil }
        return evaluateValue(value)
    }

    func testFixedKeySelectsDeterministically() {
        let items = "rgb(1, 0, 0), rgb(0, 1, 0), rgb(0, 0, 1)"
        // floor(0 * 3) = 0, floor(0.5 * 3) = 1, floor(0.999 * 3) = 2.
        XCTAssertEqual(topLevel("random-item(fixed 0, " + items + ")"),
                       "rgb(1, 0, 0)")
        XCTAssertEqual(topLevel("random-item(fixed 0.5, " + items + ")"),
                       "rgb(0, 1, 0)")
        XCTAssertEqual(topLevel("random-item(fixed 0.999, " + items + ")"),
                       "rgb(0, 0, 1)")
        // fixed 1 scales to the count and clamps to the last item.
        XCTAssertEqual(topLevel("random-item(fixed 1, " + items + ")"),
                       "rgb(0, 0, 1)")
        // A negative key clamps to the first item.
        XCTAssertEqual(topLevel("random-item(fixed -0.5, " + items + ")"),
                       "rgb(1, 0, 0)")
    }

    func testFixedKeySingleItem() {
        // With one item every key selects it.
        XCTAssertEqual(topLevel("random-item(fixed 1, rgb(1, 0, 0))"),
                       "rgb(1, 0, 0)")
        XCTAssertEqual(topLevel("random-item(auto, rgb(1, 0, 0))"),
                       "rgb(1, 0, 0)")
    }

    func testFixedKeyWithCalc() {
        let items = "rgb(1, 0, 0), rgb(0, 1, 0), rgb(0, 0, 1)"
        // calc(0.5) => 0.5 => the middle item; calc(1 / 4) => 0.25 => the
        // first item (floor(0.25 * 3) = 0).
        XCTAssertEqual(
            topLevel("random-item(fixed calc(0.5), " + items + ")"),
            "rgb(0, 1, 0)")
        XCTAssertEqual(
            topLevel("random-item(fixed calc(1 / 4), " + items + ")"),
            "rgb(1, 0, 0)")
    }

    func testFontListItems() {
        // A brace-enclosed font list item serializes as its trimmed
        // contents, without the braces.
        XCTAssertEqual(
            topLevel("random-item(fixed 0, {Times, serif}, {Arial, sans-serif})"),
            "Times, serif")
        XCTAssertEqual(
            topLevel("random-item(fixed 0.999, {Times, serif}, {Arial, sans-serif})"),
            "Arial, sans-serif")
        XCTAssertEqual(
            topLevel("random-item(fixed 0, { Times, serif }, { Arial, sans-serif })"),
            "Times, serif")
        XCTAssertEqual(
            topLevel("random-item(fixed 0.999, { Times, serif }, { Arial, sans-serif })"),
            "Arial, sans-serif")
    }

    func testNonDeterministicKeysSelectFirstItem() {
        // The WPT accepts any item for these keys; this evaluator picks the
        // first, which is one of the accepted serializations.
        let items = "rgb(1, 0, 0), rgb(0, 1, 0), rgb(0, 0, 1)"
        XCTAssertEqual(topLevel("random-item(auto, " + items + ")"),
                       "rgb(1, 0, 0)")
        XCTAssertEqual(topLevel("random-item(--key, " + items + ")"),
                       "rgb(1, 0, 0)")
        XCTAssertEqual(topLevel("random-item(element-scoped, " + items + ")"),
                       "rgb(1, 0, 0)")
        XCTAssertEqual(topLevel("random-item(--key element-scoped, " + items + ")"),
                       "rgb(1, 0, 0)")
        XCTAssertEqual(topLevel("random-item(element-scoped --key, " + items + ")"),
                       "rgb(1, 0, 0)")
        XCTAssertEqual(topLevel("random-item(--, " + items + ")"),
                       "rgb(1, 0, 0)")
    }

    func testInvalidArguments() {
        // No items.
        XCTAssertNil(topLevel("random-item(auto, )"))
        // No comma: no item list.
        XCTAssertNil(topLevel("random-item(rgb(1, 0, 0))"))
        // A malformed fixed key.
        XCTAssertNil(topLevel("random-item(fixed abc, rgb(1, 0, 0))"))
        XCTAssertNil(topLevel("random-item(fixed, rgb(1, 0, 0))"))
        XCTAssertNil(topLevel("random-item(fixed 0 1, rgb(1, 0, 0))"))
    }
}