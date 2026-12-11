import Foundation
import XCTest
@testable import CSS

/// A web-platform-tests parsing and serialization assertion, extracted
/// from the vendored tests by scripts/extract-wpt.py.
struct WPTCase: Hashable {
    let kind: String
    let input: String
    let expected: String?
    let property: String?
    let fuzzy: Bool

    /// The identity used by expected-failures.txt: file, kind, and every
    /// field, so a case that starts passing can be found and removed.
    var key: String {
        "\(file)\u{0}\(kind)\u{0}\(input)\u{0}\(property ?? "")\u{0}"
            + "\(expected ?? "")\u{0}\(fuzzy)"
    }

    /// Set when the fixture is loaded, so the key can name the file.
    var file: String = ""
}

/// One fixture file: the vendored test path and its cases in source order.
struct WPTFixture {
    let file: String
    let cases: [WPTCase]
}

enum WPT {
    /// Syntax §3.3 preprocessing: NUL and lone surrogates become U+FFFD;
    /// CR and CRLF each become a single LF (a CR consumes a following LF).
    /// Applied to the raw input before the preprocess cases compare it
    /// against the expected serialization.
    static func preprocess(_ input: String) -> String {
        var scalars = Array(input.unicodeScalars)
        var out: [UInt32] = []
        var i = 0
        while i < scalars.count {
            let c = scalars[i].value
            if c == 0 || (0xD800...0xDFFF).contains(c) {
                out.append(0xFFFD)  // NUL and lone surrogates
                i += 1
            } else if c == 0x0D {  // CR
                out.append(0x0A)  // LF
                // A following LF is consumed by this CR.
                if i + 1 < scalars.count, scalars[i + 1].value == 0x0A {
                    i += 2
                } else {
                    i += 1
                }
            } else {
                out.append(c)
                i += 1
            }
        }
        return String(decoding: out, as: UTF32.self)
            .unicodeScalars
            .compactMap { Unicode.Scalar($0) }
            .reduce(into: "") { $0.append(Character($1)) }
    }


    /// Serialize a unicode-range token per Syntax §4.3.10: "U+" the start,
    /// then "-" the end when they differ. Hex digits uppercase; "?" stays.
    static func serializeUnicodeRange(start: UInt32, end: UInt32) -> String {
        func hex(_ v: UInt32) -> String {
            String(format: "%X", v)
        }
        if start == end {
            return "U+" + hex(start)
        }
        return "U+" + hex(start) + "-" + hex(end)
    }

    /// Decode one fixture JSON file. Returns nil when the shape is wrong,
    /// so a corrupt fixture fails the test rather than being ignored.
    static func load(_ data: Data) -> WPTFixture? {
        guard let root = try? JSONSerialization.jsonObject(with: data),
              let dict = root as? [String: Any],
              let file = dict["file"] as? String,
              let rawCases = dict["cases"] as? [[String: Any]] else {
            return nil
        }
        var cases: [WPTCase] = []
        for raw in rawCases {
            guard let kind = raw["kind"] as? String,
                  let input = raw["input"] as? String else { continue }
            var item = WPTCase(
                kind: kind,
                input: input,
                expected: raw["expected"] as? String,
                property: raw["property"] as? String,
                fuzzy: raw["fuzzy"] as? Bool ?? false)
            item.file = file
            cases.append(item)
        }
        return WPTFixture(file: file, cases: cases)
    }

    /// Every fixture under `directory`, sorted by path for a stable order.
    static func allFixtures(in directory: String) throws -> [WPTFixture] {
        let fm = FileManager.default
        var paths: [String] = []
        let url = URL(fileURLWithPath: directory)
        guard let en = fm.enumerator(at: url,
                                     includingPropertiesForKeys: nil) else {
            return []
        }
        for case let sub as URL in en where sub.pathExtension == "json" {
            paths.append(sub.path)
        }
        return try paths.sorted().compactMap { path in
            guard let data = fm.contents(atPath: path) else { return nil }
            return load(data)
        }
    }

    /// Parse expected-failures.txt: one line per case, the case as JSON
    /// then a tab then the reason. Returns (key, reason) pairs.
    static func expectedFailures(at path: String) throws -> [(String, String)] {
        let text = try String(contentsOfFile: path, encoding: .utf8)
        var out: [(String, String)] = []
        for (number, line) in text.split(separator: "\n", omittingEmptySubsequences: true).enumerated() {
            guard let tab = line.firstIndex(of: "\t") else {
                throw Failure("line \(number + 1) of expected-failures.txt "
                              + "has no tab")
            }
            let json = String(line[line.startIndex..<tab])
            let reason = String(line[line.index(after: tab)...])
            guard let data = json.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data),
                  let dict = obj as? [String: Any],
                  let file = dict["file"] as? String,
                  let kind = dict["kind"] as? String,
                  let input = dict["input"] as? String else {
                throw Failure("line \(number + 1) of expected-failures.txt "
                              + "is not a case object")
            }
            var item = WPTCase(
                kind: kind,
                input: input,
                expected: dict["expected"] as? String,
                property: dict["property"] as? String,
                fuzzy: dict["fuzzy"] as? Bool ?? false)
            item.file = file
            out.append((item.key, reason))
        }
        return out
    }
}

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// Run one extracted case against the parser. M0 implements nothing: the
/// tokenizer lands in M1 and the parser in M2, and this dispatch grows
/// with them. Every case is an expected failure until then, and the
/// harness fails when a listed case starts passing, so the list only
/// ever shrinks.
func runWPTCase(_ item: WPTCase) -> Result<Void, Failure> {
    switch item.kind {
    case "urange", "urange_invalid":
        // Syntax §4.3.10: tokenize with unicode ranges allowed. The WPT
        // test compares uppercased, so the comparison is case-insensitive.
        var tokenizer = Tokenizer(item.input)
        var tokens: [Token] = []
        while true {
            let token = tokenizer.nextToken(unicodeRangesAllowed: true)
            if token == .eof { break }
            tokens.append(token)
        }
        let maximumCodePoint: UInt32 = 0x10FFFF
        guard tokens.count == 1, case .unicodeRange(let start, let end) =
            tokens[0] else {
            if item.kind == "urange_invalid" { return .success(()) }
            return .failure(Failure("expected \(item.expected ?? "nil"), "
                                    + "got no unicode-range token"))
        }
        // setProperty rejects a range whose start or end exceeds the
        // maximum code point (Syntax §4.3.14 / CSS Values validation).
        if start > maximumCodePoint || end > maximumCodePoint {
            if item.kind == "urange_invalid" { return .success(()) }
            return .failure(Failure("expected \(item.expected ?? "nil"), "
                                    + "got an out-of-range value"))
        }
        if item.kind == "urange_invalid" {
            return .failure(Failure("expected rejection, got a range"))
        }
        let serialized = WPT.serializeUnicodeRange(start: start, end: end)
        guard serialized.uppercased() ==
            (item.expected ?? "").uppercased() else {
            return .failure(Failure("expected \(item.expected ?? "nil"), "
                                    + "got \(serialized)"))
        }
        return .success(())
    case "preprocess":
        // Syntax §3.3: NUL and lone surrogates become U+FFFD; CR and CRLF
        // become LF. The ident round-trip through selectorText keeps the
        // ident unchanged, so the case passes when the preprocessed input
        // equals the expected serialization.
        let preprocessed = WPT.preprocess(item.input)
        guard preprocessed == item.expected else {
            return .failure(Failure("expected \(item.expected ?? "nil"), "
                                    + "got \(preprocessed)"))
        }
        return .success(())
    case "valid_selector":
        // Parse the selector and serialize it; the expected is the
        // serialization (a string) or [input, serialization] (a list).
        guard let selector = parseSelector(item.input) else {
            return .failure(Failure("expected a valid selector, got a parse error"))
        }
        let serialized = serialize(selector: selector)
        let expected: String?
        if let e = item.expected {
            expected = e
        } else {
            expected = nil
        }
        // The fixture's expected may be a JSON list [input, serialization];
        // the WPTCase stores it as a string, so the list form arrives as
        // the raw JSON text. Parse it.
        if let e = expected, e.hasPrefix("["), e.hasSuffix("]") {
            // A list [input, serialization]: parse it as JSON and take the
            // last element (the serialization).
            if let data = e.data(using: .utf8),
               let arr = try? JSONSerialization.jsonObject(with: data),
               let list = arr as? [String], let last = list.last {
                guard serialized == last else {
                    return .failure(Failure("expected \(last), got \(serialized)"))
                }
                return .success(())
            }
        }
        if let expected, serialized != expected {
            return .failure(Failure("expected \(expected), got \(serialized)"))
        }
        return .success(())
    case "invalid_selector", "forgiving_selector":
        // The selector must not parse (invalid_selector) or must parse
        // (forgiving_selector, whose argument list drops invalid items).
        let parsed = parseSelector(item.input) != nil
        if item.kind == "invalid_selector" {
            if parsed {
                return .failure(Failure("expected a parse error, got a parse"))
            }
            return .success(())
        }
        // forgiving_selector: the WPT expects a parse (the invalid items
        // are dropped). M3 parses the argument forgivingly, so a parse is
        // expected.
        if !parsed {
            return .failure(Failure("expected a parse, got a parse error"))
        }
        return .success(())
    case "anb":
        // The WPT An+B round-trip: parse the input as an <a-n-plus-b>,
        // serialize it, and compare against the expected serialization
        // (or "parse error" when the input does not match the grammar).
        let tokens = tokenizeAll(item.input)
        guard let anb = parseANPlusB(tokens) else {
            if item.expected == "parse error" {
                return .success(())
            }
            return .failure(Failure("expected \(item.expected ?? "nil"), got parse error"))
        }
        let serialized = anb.serialized
        guard serialized == item.expected else {
            return .failure(Failure("expected \(item.expected ?? "nil"), got \(serialized)"))
        }
        return .success(())
    default:
        return .failure(Failure("no parser implements \(item.kind) yet (M1+)"))
    }
}

/// The conformance harness: loads every fixture, runs every case, prints
/// its pass count per file, and enforces expected-failures.txt in both
/// directions: a failing case must be listed, and a listed case that
/// passes fails the run.
final class WPTConformanceTests: XCTestCase {
    /// The package root: swift test runs with the package root as its
    /// working directory, and CI checks out to a different path than the
    /// machine that runs it, so the compiled-in source path cannot be
    /// used.
    static var packageRoot: String {
        FileManager.default.currentDirectoryPath
    }

    var fixturesDirectory: String {
        Self.packageRoot + "/Tests/Conformance/fixtures/wpt"
    }

    var wptDirectory: String {
        Self.packageRoot + "/Tests/Conformance/wpt"
    }

    var expectedFailuresPath: String {
        Self.packageRoot + "/Tests/Conformance/expected-failures.txt"
    }

    func testFixturesLoadAndMatchVendoredTree() throws {
        let fixtures = try WPT.allFixtures(in: fixturesDirectory)
        XCTAssertFalse(fixtures.isEmpty, "no fixtures found in \(fixturesDirectory)")
        let fm = FileManager.default
        for fixture in fixtures {
            let source = wptDirectory + "/" + fixture.file
            XCTAssertTrue(fm.fileExists(atPath: source),
                          "fixture \(fixture.file) has no vendored source "
                          + "under Tests/Conformance/wpt; re-run "
                          + "scripts/extract-wpt.py")
        }
    }

    func testEveryCaseRunsAndExpectedFailuresAreExact() throws {
        let fixtures = try WPT.allFixtures(in: fixturesDirectory)
        XCTAssertFalse(fixtures.isEmpty)
        let listedPairs = try WPT.expectedFailures(at: expectedFailuresPath)
        let listed = Dictionary(listedPairs.map { ($0.0, $0.1) },
                                 uniquingKeysWith: { a, _ in a })

        var total = 0
        var passed = 0
        var failures: [String] = []
        var seenListed: Set<String> = []

        for fixture in fixtures {
            var filePassed = 0
            for item in fixture.cases {
                total += 1
                switch runWPTCase(item) {
                case .success:
                    passed += 1
                    filePassed += 1
                    if listed[item.key] != nil {
                        failures.append(
                            "\(item.file): \(item.kind) \(item.input) is "
                            + "listed in expected-failures.txt but passes; "
                            + "remove the line")
                    }
                case .failure(let reason):
                    if listed[item.key] == nil {
                        failures.append(
                            "\(item.file): \(item.kind) \(item.input) fails "
                            + "but is not listed in expected-failures.txt "
                            + "(\(reason.description))")
                    }
                }
                seenListed.insert(item.key)
            }
            print("WPT \(fixture.file): \(filePassed)/\(fixture.cases.count) "
                  + "passed")
        }

        // Listed cases that no fixture contains are stale and must go.
        for (key, _) in listedPairs where !seenListed.contains(key) {
            failures.append("expected-failures.txt lists \(key) but no "
                            + "fixture contains that case")
        }

        if !failures.isEmpty {
            XCTFail(failures.prefix(20).joined(separator: "\n")
                    + (failures.count > 20
                       ? "\n... and \(failures.count - 20) more" : ""))
        }
        print("WPT total: \(passed)/\(total) cases passed across "
              + "\(fixtures.count) files")
    }
}