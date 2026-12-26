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

    func testNestedFunctionArgumentsArePreserved() {
        // A functional pseudo-class's argument list is consumed in stream order:
        // consumeFunction must consume each already-consumed token as the
        // component value it is, not call the no-argument consumeComponentValue()
        // (which would consume a SECOND token and discard the first, skipping
        // every other token in the argument list). A nested :is() with
        // combinators must round-trip through the stylesheet parser intact.
        let rules = Parser.parseStyleSheet(".e:is(.b+.f, .c>.e) { color: red; }")
        guard case .qualified(let q) = rules.first! else {
            return XCTFail("expected a qualified rule")
        }
        // The prelude's :is() function must carry its full argument list.
        var isFunction: Function? = nil
        for cv in q.prelude {
            if case .function(let f) = cv, f.name == "is" { isFunction = f }
        }
        guard let isFunc = isFunction else {
            return XCTFail("expected an :is() function in the prelude")
        }
        // The argument list is `.b+.f, .c>.e`: delim(.), ident(b), delim(+),
        // delim(.), ident(f), comma, whitespace, delim(.), ident(c), delim(>),
        // delim(.), ident(e). Before the fix, consumeFunction skipped every
        // other token, so the list was corrupted.
        let serialized = serialize(componentValues: isFunc.value)
            .trimmingCharacters(in: .whitespaces)
        XCTAssertEqual(serialized, ".b+.f, .c>.e")
        // And the rule's selector must re-parse from the serialized prelude
        // (the round-trip the cascade harness depends on).
        let selectorText = serialize(componentValues: q.prelude)
        XCTAssertNotNil(parseSelector(selectorText),
                        "the :is() prelude must re-parse: \(selectorText)")
    }
}
