// Map the css-parsing-tests parser oracles' rule and declaration shapes
// onto the CSS tree, and run the parser against them.
//
// The oracle's shapes:
//   ["at-rule", name, prelude, block]   AtRule, block null or a list of
//                                       block contents
//   ["qualified rule", prelude, decls]  QualifiedRule, decls a list of
//                                       declaration lists (one list here)
//   ["declaration", name, value, imp]   Declaration
//   ["error", reason]                   a syntax error
//   a component-value array             a ComponentValue (inside preludes,
//                                       values, and blocks)

import XCTest
@testable import CSS

indirect enum OracleJSON: Decodable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
    case array([OracleJSON])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Double.self) { self = .number(v); return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode([OracleJSON].self) { self = .array(v); return }
        throw DecodingError.dataCorrupted(
            DecodingError.Context(codingPath: decoder.codingPath,
                                  debugDescription: "not a JSON value"))
    }

    var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    var doubleValue: Double? {
        if case .number(let d) = self { return d }
        return nil
    }

    var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    var arrayValue: [OracleJSON]? {
        if case .array(let a) = self { return a }
        return nil
    }

    var isNull: Bool {
        if case .null = self { return true }
        return false
    }
}

/// Run the css-parsing-tests parser oracles against the parser.
final class ParserOracleTests: XCTestCase {
    /// Load one oracle file: a flat [input, expected, input, expected, ...]
    /// JSON array.
    func loadPairs(_ name: String) throws -> [(String, OracleJSON)] {
        let path = "Tests/Conformance/css-parsing-tests/" + name + ".json"
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let flat = try JSONDecoder().decode([OracleJSON].self, from: data)
        var pairs: [(String, OracleJSON)] = []
        var i = 0
        while i + 1 < flat.count {
            guard let input = flat[i].stringValue else {
                XCTFail("\(name): odd entry at \(i)")
                i += 2
                continue
            }
            pairs.append((input, flat[i + 1]))
            i += 2
        }
        return pairs
    }

    // MARK: - Oracle JSON to tree

    /// Map an oracle component-value array to a ComponentValue.
    func oracleComponentValue(_ item: OracleJSON) -> ComponentValue? {
        guard case .array(let arr) = item,
              let first = arr.first?.stringValue else { return nil }
        switch first {
        case "ident":
            return arr.count > 1
                ? .token(.ident(arr[1].stringValue ?? "")) : nil
        case "function":
            guard arr.count > 1 else { return nil }
            let children = arr.dropFirst(2).compactMap {
                oracleComponentValue($0) }
            return .function(Function(name: arr[1].stringValue ?? "",
                                      value: Array(children)))
        case "at-keyword":
            return arr.count > 1
                ? .token(.atKeyword(arr[1].stringValue ?? "")) : nil
        case "hash":
            guard arr.count > 2, let v = arr[1].stringValue,
                  let flag = arr[2].stringValue else { return nil }
            return .token(.hash(v, flag == "id" ? .id : .unrestricted))
        case "string":
            return arr.count > 1
                ? .token(.string(arr[1].stringValue ?? "")) : nil
        case "url":
            return arr.count > 1 ? .token(.url(arr[1].stringValue ?? ""))
                : nil
        case "number", "percentage":
            guard arr.count > 3, let s = arr[1].stringValue,
                  let v = arr[2].doubleValue,
                  let flag = arr[3].stringValue else { return nil }
            let type: NumberType = flag == "integer" ? .integer : .number
            let sign: Sign? = s.hasPrefix("-") ? .minus
                : (s.hasPrefix("+") ? .plus : nil)
            if first == "number" {
                return .token(.number(s, v, type, sign))
            }
            return .token(.percentage(s, v, type, sign))
        case "dimension":
            guard arr.count > 4, let s = arr[1].stringValue,
                  let v = arr[2].doubleValue,
                  let flag = arr[3].stringValue,
                  let unit = arr[4].stringValue else { return nil }
            let type: NumberType = flag == "integer" ? .integer : .number
            let sign: Sign? = s.hasPrefix("-") ? .minus
                : (s.hasPrefix("+") ? .plus : nil)
            return .token(.dimension(s, v, type, sign, unit))
        case "unicode-range":
            guard arr.count > 2, let start = arr[1].doubleValue,
                  let end = arr[2].doubleValue else { return nil }
            return .token(.unicodeRange(start: UInt32(start),
                                        end: UInt32(end)))
        case "{}":
            let children = arr.dropFirst(1).compactMap {
                oracleComponentValue($0) }
            return .block(.brace(Array(children)))
        case "[]":
            let children = arr.dropFirst(1).compactMap {
                oracleComponentValue($0) }
            return .block(.bracket(Array(children)))
        case "()":
            let children = arr.dropFirst(1).compactMap {
                oracleComponentValue($0) }
            return .block(.paren(Array(children)))
        default:
            return nil
        }
    }

    /// Map an oracle component-value list (strings for whitespace, CDO,
    /// CDC, and single-char delims; arrays for tokens) to component
    /// values.
    func oracleComponentValues(_ items: [OracleJSON]) -> [ComponentValue] {
        items.compactMap { item in
            if case .string(let s) = item {
                if s == " " { return .token(.whitespace) }
                if s == "<!--" { return .token(.cdo) }
                if s == "-->" { return .token(.cdc) }
                if s.count == 1 { return .token(.delim(Character(s))) }
                return nil
            }
            return oracleComponentValue(item)
        }
    }

    /// Map an oracle declaration to a Declaration.
    func oracleDeclaration(_ item: OracleJSON) -> Declaration? {
        guard case .array(let arr) = item,
              arr.first?.stringValue == "declaration",
              arr.count > 1, let name = arr[1].stringValue else { return nil }
        let value = arr.count > 2
            ? oracleComponentValues(arr[2].arrayValue ?? []) : []
        let important = arr.count > 3 ? (arr[3].boolValue ?? false) : false
        return Declaration(name: name, value: value, important: important)
    }

    /// Map an oracle at-rule to a Rule.
    func oracleAtRule(_ item: OracleJSON) -> Rule? {
        guard case .array(let arr) = item,
              arr.first?.stringValue == "at-rule",
              arr.count > 1, let name = arr[1].stringValue else { return nil }
        let prelude = arr.count > 2
            ? oracleComponentValues(arr[2].arrayValue ?? []) : []
        var block: [BlockContent]?
        if arr.count > 3, !arr[3].isNull,
           let blockItems = arr[3].arrayValue {
            block = blockItems.compactMap { oracleBlockContent($0) }
        }
        return .at(AtRule(name: name, prelude: prelude, block: block))
    }

    /// Map an oracle qualified rule to a Rule.
    func oracleQualifiedRule(_ item: OracleJSON) -> Rule? {
        guard case .array(let arr) = item,
              arr.first?.stringValue == "qualified rule",
              arr.count > 1 else { return nil }
        let prelude = oracleComponentValues(arr[1].arrayValue ?? [])
        var declarations: [Declaration] = []
        if arr.count > 2, let declLists = arr[2].arrayValue {
            for list in declLists {
                if let decl = oracleDeclaration(list) {
                    declarations.append(decl)
                }
            }
        }
        return .qualified(QualifiedRule(prelude: prelude,
                                        declarations: declarations,
                                        childRules: []))
    }

    /// Map an oracle block content to a BlockContent.
    func oracleBlockContent(_ item: OracleJSON) -> BlockContent? {
        if case .array(let arr) = item,
           let first = arr.first?.stringValue {
            switch first {
            case "declaration":
                if let decl = oracleDeclaration(item) {
                    return .declarations([decl])
                }
            case "at-rule", "qualified rule":
                if let rule = oracleAtRule(item) ?? oracleQualifiedRule(item) {
                    return .rule(rule)
                }
            default:
                break
            }
        }
        return nil
    }

    // MARK: - Tests

    func testOneRule() throws {
        let pairs = try loadPairs("one_rule")
        XCTAssertFalse(pairs.isEmpty)
        for (input, expected) in pairs {
            assertRule(input, expected)
        }
    }

    func testOneDeclaration() throws {
        let pairs = try loadPairs("one_declaration")
        XCTAssertFalse(pairs.isEmpty)
        for (input, expected) in pairs {
            assertDeclaration(input, expected)
        }
    }

    func testRuleList() throws {
        let pairs = try loadPairs("rule_list")
        XCTAssertFalse(pairs.isEmpty)
        for (input, expected) in pairs {
            assertRuleList(input, expected)
        }
    }

    // MARK: - Assertions

    /// Parse a rule and compare against the oracle's expected rule or
    /// error.
    func assertRule(_ input: String, _ expected: OracleJSON,
                    file: StaticString = #filePath,
                    line: UInt = #line) {
        // The oracle's expected is ["error", reason] or a rule array.
        if case .array(let arr) = expected,
           arr.first?.stringValue == "error" {
            let reason = arr.count > 1 ? (arr[1].stringValue ?? "?") : "?"
            let rules = Parser.parseStyleSheet(input)
            // An error expectation: the parser must produce no valid rule
            // (or the input is not a single rule). For "empty" and
            // "invalid", the stylesheet is empty or has no rule.
            XCTAssertTrue(rules.isEmpty,
                          "\(input): expected error \(reason), got \(rules)",
                          file: file, line: line)
            return
        }
        if case .array(let arr) = expected,
           let first = arr.first?.stringValue,
           first == "at-rule" || first == "qualified rule" {
            let expectedRule = oracleAtRule(expected) ?? oracleQualifiedRule(expected)
            let rules = Parser.parseStyleSheet(input)
            XCTAssertEqual(rules.count, 1,
                           "\(input): expected one rule, got \(rules.count)",
                           file: file, line: line)
            if let expectedRule, let got = rules.first {
                XCTAssertEqual(got, expectedRule,
                               "\(input): rule", file: file, line: line)
            }
            return
        }
        XCTFail("\(input): unexpected expected \(expected)",
                file: file, line: line)
    }

    /// Parse a declaration and compare against the oracle's expected
    /// declaration or error.
    func assertDeclaration(_ input: String, _ expected: OracleJSON,
                           file: StaticString = #filePath,
                           line: UInt = #line) {
        if case .array(let arr) = expected,
           arr.first?.stringValue == "error" {
            let rules = Parser.parseStyleSheet(input)
            XCTAssertTrue(rules.isEmpty,
                          "\(input): expected error, got \(rules)",
                          file: file, line: line)
            return
        }
        if case .array(let arr) = expected,
           arr.first?.stringValue == "declaration" {
            let expectedDecl = oracleDeclaration(expected)
            // A declaration parsed as a stylesheet: the input "foo: bar"
            // is not a rule, so parse it as a declaration list.
            var parser = Parser(input)
            let decl = parser.consumeDeclaration()
            XCTAssertEqual(decl, expectedDecl,
                           "\(input): declaration", file: file, line: line)
            return
        }
        XCTFail("\(input): unexpected expected \(expected)",
                file: file, line: line)
    }

    /// Parse a rule list and compare against the oracle's expected list.
    func assertRuleList(_ input: String, _ expected: OracleJSON,
                        file: StaticString = #filePath,
                        line: UInt = #line) {
        guard case .array(let expectedItems) = expected else {
            XCTFail("\(input): expected a list", file: file, line: line)
            return
        }
        let rules = Parser.parseStyleSheet(input)
        var expectedRules: [Rule] = []
        for item in expectedItems {
            if case .array(let arr) = item,
               arr.first?.stringValue == "error" {
                continue  // errors in a list are skipped by the parser
            }
            if let rule = oracleAtRule(item) ?? oracleQualifiedRule(item) {
                expectedRules.append(rule)
            }
        }
        XCTAssertEqual(rules, expectedRules,
                       "\(input): rule list", file: file, line: line)
    }
}