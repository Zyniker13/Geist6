// The §9 round-trip requirement: parsing a stylesheet must produce the
// same data structures as parsing, serializing, and parsing again, except
// for consecutive whitespace tokens, which may be collapsed into one.
//
// This test exercises the serializer against the css-parsing-tests
// stylesheet oracle's inputs: parse each input, serialize the tree, parse
// the serialization, and compare the two trees (with whitespace runs
// collapsed).

import XCTest
@testable import CSS

final class SerializerRoundTripTests: XCTestCase {
    /// Parse a stylesheet, serialize it, parse again, and compare the two
    /// trees with whitespace runs collapsed.
    func testStylesheetRoundTrip() throws {
        let inputs = try loadPairs("stylesheet")
        XCTAssertFalse(inputs.isEmpty)
        for input in inputs {
            assertRoundTrip(input)
        }
    }

    func assertRoundTrip(_ input: String,
                         file: StaticString = #filePath,
                         line: UInt = #line) {
        let first = Parser.parseStyleSheet(input)
        let serialized = serialize(rules: first)
        let second = Parser.parseStyleSheet(serialized)
        XCTAssertEqual(collapseWhitespace(first), collapseWhitespace(second),
                       "\(input) -> \(serialized): round-trip",
                       file: file, line: line)
    }

    /// Collapse consecutive whitespace tokens in a tree so the comparison
    /// matches §9's "consecutive whitespace may be collapsed" exception.
    func collapseWhitespace(_ rules: [Rule]) -> [Rule] {
        rules.map { collapseRule($0) }
    }

    func collapseRule(_ rule: Rule) -> Rule {
        switch rule {
        case .qualified(let q):
            return .qualified(QualifiedRule(
                prelude: collapseValues(q.prelude),
                declarations: q.declarations.map { collapseDeclaration($0) },
                childRules: q.childRules.map { collapseRule($0) }))
        case .at(let a):
            return .at(AtRule(
                name: a.name,
                prelude: collapseValues(a.prelude),
                block: a.block?.map { collapseBlockContent($0) }))
        }
    }

    func collapseBlockContent(_ content: BlockContent) -> BlockContent {
        switch content {
        case .rule(let rule): return .rule(collapseRule(rule))
        case .declarations(let decls):
            return .declarations(decls.map { collapseDeclaration($0) })
        }
    }

    func collapseDeclaration(_ decl: Declaration) -> Declaration {
        Declaration(name: decl.name,
                    value: collapseValues(decl.value),
                    important: decl.important)
    }

    func collapseValues(_ values: [ComponentValue]) -> [ComponentValue] {
        var result: [ComponentValue] = []
        var lastWasWhitespace = false
        for value in values {
            if case .token(.whitespace) = value {
                if lastWasWhitespace { continue }
                lastWasWhitespace = true
            } else {
                lastWasWhitespace = false
            }
            result.append(value)
        }
        return result
    }

    /// Load one oracle file's inputs: a flat
    /// [input, expected, input, expected, ...] JSON array. The round-trip
    /// test only needs the inputs.
    func loadPairs(_ name: String) throws -> [String] {
        let path = "Tests/Conformance/css-parsing-tests/" + name + ".json"
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let flat = try JSONSerialization.jsonObject(with: data)
        guard let array = flat as? [Any] else { return [] }
        var inputs: [String] = []
        var i = 0
        while i + 1 < array.count {
            if let input = array[i] as? String {
                inputs.append(input)
            }
            i += 2
        }
        return inputs
    }
}