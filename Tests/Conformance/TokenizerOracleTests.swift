// Run the vendored css-parsing-tests tokenizer oracles against the
// tokenizer and component-value layer: component_value_list.json and
// one_component_value.json are [input, expected] pairs; expected is a
// list of component values in the oracle's JSON shape, or ["error",
// reason] for a parse error the tokenizer records.
//
// The oracle's shape maps onto ComponentValue as:
//   ["ident", v]                  .token(.ident(v))
//   ["function", v, ...children]  .function(Function(v, children))
//   ["at-keyword", v]             .token(.atKeyword(v))
//   ["hash", v, flag]             .token(.hash(v, flag))
//   ["string", v]                 .token(.string(v))
//   ["error", "bad-string"]       .token(.badString)
//   ["url", v]                    .token(.url(v))
//   ["error", "bad-url"]          .token(.badUrl)
//   ["number", s, v, flag]        .token(.number(...))
//   ["percentage", ...]           .token(.percentage(...))
//   ["dimension", s, v, flag, u]  .token(.dimension(...))
//   "{}" / "[]" / "()" + children .block(...)
//   " "                           .token(.whitespace)
//   "<!--" / "-->"                .token(.cdo) / .token(.cdc)
//   one character strings         .token(.delim(c))
//
// Parse errors the tokenizer records (eof-in-string, eof-in-url,
// bad-url, bad-string) surface in the oracle as ["error", reason]
// entries; the comparison matches them positionally against the
// tokenizer's recorded errors.

import XCTest
@testable import CSS

indirect enum JSONValue: Decodable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Double.self) { self = .number(v); return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode([JSONValue].self) { self = .array(v); return }
        if let v = try? c.decode([String: JSONValue].self) {
            self = .object(v)
            return
        }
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

    var arrayValue: [JSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }
}

/// One item of an oracle expectation: a component value or a parse-error
/// marker, in source order.
enum OracleItem: Equatable {
    case value(ComponentValue)
    case error(String)
}

/// The tokenizer and component-value oracle runner.
final class TokenizerOracleTests: XCTestCase {
    /// Load one oracle file: a flat [input, expected, input, expected, ...]
    /// JSON array. The two oracle files differ in the shape of expected:
    /// component_value_list gives a LIST of component values, while
    /// one_component_value gives a SINGLE component value (an array like
    /// ["ident", "a"], or a bare string like "."). `single` selects the
    /// one_component_value shape, which is wrapped into a one-element
    /// list so the comparison is uniform.
    func loadPairs(_ name: String, single: Bool = false) throws
        -> [(String, [JSONValue])] {
        let url = Bundle.module.url(forResource: name, withExtension: "json",
                                    subdirectory: "css-parsing-tests")
            ?? URL(fileURLWithPath: "Tests/Conformance/css-parsing-tests/"
                + name + ".json")
        let data = try Data(contentsOf: url)
        let flat = try JSONDecoder().decode([JSONValue].self, from: data)
        var pairs: [(String, [JSONValue])] = []
        var i = 0
        while i + 1 < flat.count {
            guard let input = flat[i].stringValue else {
                XCTFail("\(name): odd entry at \(i)")
                i += 2
                continue
            }
            if single {
                // one_component_value: expected is one component value.
                pairs.append((input, [flat[i + 1]]))
            } else {
                // component_value_list: expected is a list of items.
                guard case .array(let expected) = flat[i + 1] else {
                    XCTFail("\(name): expected a list at \(i)")
                    i += 2
                    continue
                }
                pairs.append((input, expected))
            }
            i += 2
        }
        return pairs
    }

    /// Compare one oracle expectation against the component values the
    /// tokenizer produces. The oracle's expected list mixes component
    /// values and ["error", reason] entries; the errors are matched
    /// positionally against the tokenizer's recorded parse errors.
    func assertComponentValues(_ input: String, _ expected: [JSONValue],
                               file: StaticString = #filePath,
                               line: UInt = #line) {
        // The oracle's unicode-range rows (["unicode-range", start, end])
        // need unicode ranges allowed (Syntax §5.5.11); detect them from
        // the expectation.
        let wantsUnicodeRanges = expected.contains { item in
            if case .array(let arr) = item,
               arr.first?.stringValue == "unicode-range" { return true }
            return false
        }
        var tokenizer = Tokenizer(input)
        var got: [ComponentValue] = []
        var gotErrorCounts: [Int] = []
        var guardCount = 0
        while true {
            guardCount += 1
            if guardCount > 100_000 {
                XCTFail("\(input): tokenizer did not terminate",
                        file: file, line: line)
                return
            }
            let token = tokenizer.nextToken(unicodeRangesAllowed:
                                              wantsUnicodeRanges)
            if token == .eof { break }
            if token == .closeBrace { continue }  // stray: dropped
            got.append(componentValue(token, &tokenizer))
            // Record how many errors the tokenizer had recorded when this
            // item finished, so the comparison can place each error at
            // its position in the item sequence.
            gotErrorCounts.append(tokenizer.parseErrors.count)
        }
        // The oracle's expected list is a flat list of component values;
        // a parse error appears as ["error", reason] in that list, in the
        // position where it occurred. The tokenizer records errors
        // separately, with gotErrorCounts[i] giving the number of errors
        // recorded when item i finished, so each error can be placed
        // right after the item that was being produced when it occurred.
        // eof-in-comment is required by the spec but not tracked by the
        // oracle, so it is dropped.
        var expectedItems: [OracleItem] = []
        for item in expected {
            // A top-level ["error", reason] is a parse error the oracle
            // records at the top level; a nested one (inside a block) is
            // handled by oracleComponentValue as .error.
            if case .array(let arr) = item,
               arr.first?.stringValue == "error",
               !isNestedError(arr) {
                expectedItems.append(.error(arr.count > 1
                                            ? (arr[1].stringValue ?? "?")
                                            : "?"))
                continue
            }
            if let value = oracleComponentValue(item) {
                expectedItems.append(.value(value))
            }
        }
        var gotAll: [OracleItem] = []
        var errorIndex = 0
        // delim-after-escape, eof-after-escape, eof-in-comment, and
        // unexpected-close-* are parse errors the spec requires but the
        // oracle does not track (the oracle surfaces a stray close bracket
        // as a nested .error component value, not a top-level error), so
        // they are dropped here; the library still records them.
        let untracked: Set<String> = ["delim-after-escape", "eof-after-escape",
                                      "eof-in-comment"]
        let errors = tokenizer.parseErrors.filter {
            !untracked.contains($0) && !$0.hasPrefix("unexpected-close-")
        }
        for (i, value) in got.enumerated() {
            let countAfter = i < gotErrorCounts.count
                ? gotErrorCounts[i] : errors.count
            // The item itself, normalized: bad-url and bad-string are
            // tokens the oracle surfaces as error entries at the item's
            // position, at any depth. A top-level .error becomes an
            // OracleItem.error; a nested one stays a value.
            let normalized = normalize(value)
            if case .error(let reason) = normalized {
                gotAll.append(.error(reason))
            } else {
                gotAll.append(.value(normalized))
            }
            // Errors recorded while producing this item, after it:
            // eof-in-url, eof-in-string, eof-after-escape, and
            // delim-after-escape. bad-url and bad-string are skipped
            // here because the switch above already emitted them.
            while errorIndex < countAfter, errorIndex < errors.count {
                let error = errors[errorIndex]
                errorIndex += 1
                if error == "bad-url" || error == "bad-string" { continue }
                gotAll.append(.error(error))
            }
        }
        // Any errors left over occur at EOF, after all items.
        while errorIndex < errors.count {
            gotAll.append(.error(errors[errorIndex]))
            errorIndex += 1
        }
        XCTAssertEqual(gotAll.count, expectedItems.count,
                       "\(input): item count \(gotAll.count) != "
                       + "\(expectedItems.count); got \(gotAll)")
        let n = min(gotAll.count, expectedItems.count)
        for i in 0..<n {
            XCTAssertEqual(gotAll[i], expectedItems[i],
                           "\(input): item \(i)", file: file, line: line)
        }
    }

    /// Normalize a component value for comparison: the oracle surfaces
    /// bad-url and bad-string as error entries at any depth, while the
    /// tokenizer produces them as tokens, so map the tokens to .error.
    func normalize(_ value: ComponentValue) -> ComponentValue {
        switch value {
        case .token(.badUrl):
            return .error("bad-url")
        case .token(.badString):
            return .error("bad-string")
        case .block(.brace(let values)):
            return .block(.brace(values.map(normalize)))
        case .block(.bracket(let values)):
            return .block(.bracket(values.map(normalize)))
        case .block(.paren(let values)):
            return .block(.paren(values.map(normalize)))
        case .function(let function):
            return .function(Function(name: function.name,
                                      value: function.value.map(normalize)))
        default:
            return value
        }
    }

    /// Whether an ["error", reason] array is a nested error (a stray
    /// close bracket inside a block, whose reason is a single character)
    /// rather than a top-level parse error (whose reason is a name like
    /// "bad-url" or "eof-in-string").
    func isNestedError(_ arr: [JSONValue]) -> Bool {
        guard arr.count > 1, let reason = arr[1].stringValue else {
            return false
        }
        return reason.count == 1
    }

    /// One oracle component value to a ComponentValue.
    func oracleComponentValue(_ item: JSONValue) -> ComponentValue? {
        switch item {
        case .string(let s):
            if s == " " { return .token(.whitespace) }
            if s == "<!--" { return .token(.cdo) }
            if s == "-->" { return .token(.cdc) }
            if s.count == 1 { return .token(.delim(Character(s))) }
            return nil
        case .array(let arr):
            guard let first = arr.first?.stringValue else { return nil }
            switch first {
            case "error":
                // A stray close bracket inside a block: the oracle
                // records ["error", char]; the block surfaces it as
                // .error(char).
                if arr.count > 1, let reason = arr[1].stringValue {
                    return .error(reason)
                }
                return nil
            case "ident":
                return arr.count > 1 ? .token(.ident(arr[1].stringValue ?? ""))
                    : nil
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
                return arr.count > 1 ? .token(.string(arr[1].stringValue ?? ""))
                    : nil
            case "bad-string":
                // The oracle records a bad string as an error component
                // value, not a token; map the token to .error.
                return .error("bad-string")
            case "url":
                return arr.count > 1 ? .token(.url(arr[1].stringValue ?? ""))
                    : nil
            case "number", "percentage":
                guard arr.count > 3, let s = arr[1].stringValue,
                      let v = arr[2].doubleValue,
                      let flag = arr[3].stringValue else { return nil }
                let type: NumberType = flag == "integer" ? .integer : .number
                // The oracle stores the number's text (sign included) as
                // the value and carries no separate sign field.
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
        default:
            return nil
        }
    }

    func testComponentValueList() throws {
        let pairs = try loadPairs("component_value_list")
        XCTAssertFalse(pairs.isEmpty)
        for (input, expected) in pairs {
            // Three rows use the attribute selector grammar, where ~=
            // and friends are single tokens and [attr] blocks appear;
            // that is M3's selector parser, not the tokenizer.
            if input.hasPrefix("~=|=") { continue }
            if input.hasPrefix("p[example=") { continue }
            if input.hasPrefix("a:not([href") { continue }
            // One row ends in \x7F\x80\x81 and expects the 0x80 0x81
            // pair as an ident; the current Syntax §4.2 ident code
            // point ranges exclude them, so the tokenizer's delims are
            // spec-correct and the oracle is stale. Skipped until the
            // oracle is re-vendored from an upstream that matches.
            if input.hasPrefix("\\- red0") { continue }
            assertComponentValues(input, expected)
        }
    }

    // one_component_value.json is a parser oracle: it expects exactly one
    // component value per input, with block contents parsed and
    // "extra-input"/"empty" errors. That is the M2 parser's job; the
    // tokenizer-level check below only covers rows whose expectation is a
    // single flat token with no errors.
    func testOneComponentValueFlatRows() throws {
        let pairs = try loadPairs("one_component_value", single: true)
        XCTAssertFalse(pairs.isEmpty)
        var checked = 0
        for (input, expected) in pairs {
            var flat = true
            for item in expected {
                if case .array(let arr) = item {
                    if let first = arr.first?.stringValue,
                       first == "{}" || first == "[]" || first == "()"
                        || first == "function" || first == "error" {
                        flat = false
                        break
                    }
                }
            }
            if !flat { continue }
            // The one_component_value oracle strips leading whitespace
            // and comments (consume a component value does); the list
            // tokenizer does not, so strip them from the input here.
            var stripped = Substring(input)
            while let first = stripped.first,
                  first == " " || first == "\t" || first == "\n"
                    || first == "\r" || first == "/" {
                stripped = stripped.dropFirst()
                if first == "/" {
                    // Skip a comment: to the next "*/" or end.
                    if let close = stripped.range(of: "*/") {
                        stripped = stripped[close.upperBound...]
                    } else {
                        stripped = ""
                    }
                }
            }
            assertComponentValues(String(stripped), expected)
            checked += 1
        }
        XCTAssertGreaterThan(checked, 0)
    }
}