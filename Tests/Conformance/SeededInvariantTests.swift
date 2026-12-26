import XCTest
@testable import CSS

/// M9 seeded-input invariants: the ROADMAP's M9 "Done when" requires "the
/// invariants hold for 10,000 seeded inputs". This test generates 10,000
/// deterministic, real-world-shaped CSS inputs from a seeded generator and
/// checks the library's core invariant on each: parsing a stylesheet,
/// serializing it, and parsing the serialization again produces the same tree
/// (the §9 round-trip requirement, with consecutive whitespace collapsed).
///
/// The generator is deterministic (a seeded LCG), so the 10,000 inputs are
/// reproducible and a failure names the exact input. The invariant is the
/// strongest the library guarantees: a parse/serialize/parse round-trip is
/// stable for any input the parser accepts, so a violation is a real bug.
final class SeededInvariantTests: XCTestCase {

    /// A seeded linear congruential generator, so the 10,000 inputs are
    /// deterministic and reproducible.
    struct LCG {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
        mutating func next(intBound bound: Int) -> Int {
            guard bound > 0 else { return 0 }
            return Int(next() % UInt64(bound))
        }
    }

    /// The class names, type names, properties, and values a real stylesheet
    /// uses (the same vocabulary the benchmark generates from).
    private let classNames = ["container", "wrapper", "item", "button", "link",
                              "card", "header", "footer", "nav", "menu", "icon",
                              "text", "title", "subtitle", "badge", "label"]
    private let typeNames = ["div", "span", "p", "a", "ul", "li", "section",
                             "article", "header", "footer", "nav", "button",
                             "input", "label", "h1", "h2", "h3", "img"]
    private let properties = ["color", "background", "margin", "padding",
                              "border", "font-size", "font-weight", "display",
                              "width", "height", "opacity", "position", "top",
                              "left", "z-index", "overflow"]
    private let values = ["red", "blue", "green", "black", "white", "#fff",
                          "#000", "1px", "2px", "4px", "8px", "16px", "100%",
                          "50%", "auto", "none", "solid", "bold", "center",
                          "hidden", "0", "1", "2", "inherit", "initial", "unset"]

    /// Generate one deterministic, real-world-shaped CSS input.
    private func generateInput(seed: UInt64) -> String {
        var rng = LCG(seed: seed)
        var out = ""
        let ruleCount = 1 + rng.next(intBound: 8)
        for _ in 0..<ruleCount {
            var selector = typeNames[rng.next(intBound: typeNames.count)]
            if rng.next(intBound: 2) == 0 {
                selector += "." + classNames[rng.next(intBound: classNames.count)]
            }
            if rng.next(intBound: 4) == 0 {
                selector += "#id" + String(rng.next(intBound: 1000))
            }
            out += selector + " {\n"
            let declCount = 1 + rng.next(intBound: 5)
            for _ in 0..<declCount {
                let prop = properties[rng.next(intBound: properties.count)]
                let value = values[rng.next(intBound: values.count)]
                out += "  " + prop + ": " + value + ";\n"
            }
            out += "}\n"
        }
        return out
    }

    /// Collapse consecutive whitespace tokens in a tree so the comparison
    /// matches §9's "consecutive whitespace may be collapsed" exception (the
    /// same collapse the serializer round-trip test uses).
    private func collapseWhitespace(_ rules: [Rule]) -> [Rule] {
        rules.map { collapseRule($0) }
    }

    private func collapseRule(_ rule: Rule) -> Rule {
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

    private func collapseBlockContent(_ content: BlockContent) -> BlockContent {
        switch content {
        case .rule(let rule): return .rule(collapseRule(rule))
        case .declarations(let decls):
            return .declarations(decls.map { collapseDeclaration($0) })
        }
    }

    private func collapseDeclaration(_ decl: Declaration) -> Declaration {
        Declaration(name: decl.name, value: collapseValues(decl.value),
                    important: decl.important)
    }

    private func collapseValues(_ values: [ComponentValue]) -> [ComponentValue] {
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

    /// The round-trip invariant: parse, serialize, parse again, and compare
    /// the two trees with whitespace runs collapsed.
    private func assertRoundTrip(_ input: String,
                                 file: StaticString = #filePath,
                                 line: UInt = #line) {
        let first = Parser.parseStyleSheet(input)
        let serialized = serialize(rules: first)
        let second = Parser.parseStyleSheet(serialized)
        XCTAssertEqual(collapseWhitespace(first), collapseWhitespace(second),
                       "seeded input round-trip: \(input.debugDescription) "
                       + "-> \(serialized.debugDescription)",
                       file: file, line: line)
    }

    /// The ROADMAP's M9 "Done when": the invariants hold for 10,000 seeded
    /// inputs. The round-trip invariant is checked on each.
    func testInvariantsHoldFor10000SeededInputs() {
        let count = 10_000
        var failures = 0
        for seed in 0..<UInt64(count) {
            let input = generateInput(seed: seed)
            let first = Parser.parseStyleSheet(input)
            let serialized = serialize(rules: first)
            let second = Parser.parseStyleSheet(serialized)
            if collapseWhitespace(first) != collapseWhitespace(second) {
                failures += 1
                if failures <= 3 {
                    XCTFail("seeded input \(seed) round-trip failed: "
                        + "\(input.debugDescription) -> "
                        + "\(serialized.debugDescription)")
                }
            }
        }
        XCTAssertEqual(failures, 0,
                       "\(failures) of \(count) seeded inputs failed the "
                       + "round-trip invariant")
    }
}
