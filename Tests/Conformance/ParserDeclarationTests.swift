import XCTest
@testable import CSS

/// The declaration names, for readable assertions.
private func names(_ q: QualifiedRule) -> [String] { q.declarations.map { $0.name } }

/// The parser gap fix: `Parser.parseStyleSheet` must keep a qualified
/// rule's declarations. Before the fix, `a { color: red; }` parsed to
/// `QualifiedRule(prelude: ["a", " "], declarations: [], childRules: [])`
/// because `consumeQualifiedRule` reconsumed the `{` before calling
/// `consumeBlock`, and `consumeBlockContents` (§5.5.5) expects the `{` to be
/// already consumed — the reconsumed `{` failed as a declaration name and
/// `consumeRemnantsOfBadDeclaration` ate the block.
final class ParserDeclarationTests: XCTestCase {

    func testParseStyleSheetKeepsDeclarations() {
        let rules = Parser.parseStyleSheet("a { color: red; }")
        XCTAssertEqual(rules.count, 1)
        guard case .qualified(let q) = rules.first! else {
            return XCTFail("expected a qualified rule")
        }
        XCTAssertEqual(q.declarations.count, 1)
        XCTAssertEqual(names(q), ["color"])
        XCTAssertEqual(componentRawText(q.declarations[0].value.last!), "red")
    }

    func testParseStyleSheetKeepsMultipleDeclarations() {
        let rules = Parser.parseStyleSheet("a { color: red; background: blue; }")
        guard case .qualified(let q) = rules.first! else {
            return XCTFail("expected a qualified rule")
        }
        XCTAssertEqual(names(q), ["color", "background"])
    }

    func testParseStyleSheetKeepsImportant() {
        let rules = Parser.parseStyleSheet("a { color: red !important; }")
        guard case .qualified(let q) = rules.first! else {
            return XCTFail("expected a qualified rule")
        }
        XCTAssertEqual(q.declarations.count, 1)
        XCTAssertTrue(q.declarations[0].important)
    }

    func testParseStyleSheetNestedRuleKeepsBoth() {
        // The outer rule's declarations and the inner rule both survive.
        let rules = Parser.parseStyleSheet("a { color: red; b { color: blue; } }")
        guard case .qualified(let outer) = rules.first! else {
            return XCTFail("expected a qualified rule")
        }
        XCTAssertEqual(names(outer), ["color"])
        XCTAssertEqual(outer.childRules.count, 1)
        guard case .qualified(let inner) = outer.childRules.first! else {
            return XCTFail("expected a nested qualified rule")
        }
        XCTAssertEqual(names(inner), ["color"])
    }

    func testParseStyleSheetAtRuleBlockKeepsDeclarations() {
        // @media blocks keep their declarations too (consumeAtRule was already
        // correct; this pins it).
        let rules = Parser.parseStyleSheet("@media screen { a { color: red; } }")
        guard case .at(let at) = rules.first! else {
            return XCTFail("expected an at-rule")
        }
        XCTAssertEqual(at.name, "media")
        let contents = at.block ?? []
        var found = false
        for content in contents {
            if case .rule(let r) = content, case .qualified(let q) = r {
                if names(q) == ["color"] { found = true }
            }
        }
        XCTAssertTrue(found, "@media block should keep the declaration")
    }
}
