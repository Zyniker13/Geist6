// The M9 benchmark (ROADMAP: "tokenize and parse 50 MB of real-world-shaped
// CSS, then match 10,000 selectors against a 100,000-element tree"). It runs
// in quick mode from `scripts/check.sh`, with the numbers in `docs/PERF.md`,
// measured in a release build.
//
// The benchmark is a program, not a test: it generates a large, real-world-
// shaped CSS input, tokenizes and parses it, builds a large element tree, and
// matches a large selector list against it, timing each phase. It writes the
// numbers to `docs/PERF.md` (appended, RECORD_PERF-style) so the tracked file
// carries the release-build numbers.
//
// "Real-world-shaped" CSS: a stylesheet of many qualified rules with common
// properties and selectors, the shape a bundler or a large site emits. The
// generator is deterministic (a seeded LCG) so the numbers are reproducible.

import Foundation
import CSS

// MARK: - Deterministic pseudo-random generator (a seeded LCG)

/// A seeded linear congruential generator, so the benchmark's input is
/// deterministic and the numbers reproducible.
struct LCG {
    var state: UInt64

    init(seed: UInt64) {
        // A large prime multiplier and increment (the Numerical Recipes LCG).
        state = seed
    }

    /// The next pseudo-random UInt64.
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }

    /// A pseudo-random Int in 0..<bound.
    mutating func next(intBound bound: Int) -> Int {
        guard bound > 0 else { return 0 }
        return Int(next() % UInt64(bound))
    }
}

// MARK: - Real-world-shaped CSS generation

/// The class names, ids, and selectors a real stylesheet uses.
private let classNames = ["container", "wrapper", "item", "button", "link",
                          "card", "header", "footer", "nav", "menu", "icon",
                          "text", "title", "subtitle", "badge", "label",
                          "input", "field", "row", "col", "grid", "flex",
                          "block", "inline", "hidden", "visible", "active",
                          "disabled", "primary", "secondary", "large", "small"]
private let typeNames = ["div", "span", "p", "a", "ul", "li", "section",
                         "article", "header", "footer", "nav", "button",
                         "input", "label", "h1", "h2", "h3", "img"]
private let properties = ["color", "background", "margin", "padding", "border",
                          "font-size", "font-weight", "display", "width",
                          "height", "opacity", "transform", "transition",
                          "box-shadow", "border-radius", "text-align",
                          "line-height", "letter-spacing", "position", "top",
                          "left", "right", "bottom", "z-index", "overflow"]
private let values = ["red", "blue", "green", "black", "white", "#fff", "#000",
                      "1px", "2px", "4px", "8px", "16px", "100%", "50%",
                      "auto", "none", "solid", "bold", "center", "hidden",
                      "0", "1", "2", "inherit", "initial", "unset"]

/// Generate `targetBytes` of real-world-shaped CSS. The output is a
/// deterministic stylesheet of many qualified rules with common properties
/// and selectors — the shape a bundler or a large site emits.
func generateCSS(targetBytes: Int, seed: UInt64) -> String {
    var rng = LCG(seed: seed)
    var out = ""
    out.reserveCapacity(targetBytes)
    var ruleIndex = 0
    while out.utf8.count < targetBytes {
        // A selector: a type, optionally with a class and/or id, optionally
        // combined with another selector.
        var selector = typeNames[rng.next(intBound: typeNames.count)]
        if rng.next(intBound: 2) == 0 {
            selector += "." + classNames[rng.next(intBound: classNames.count)]
        }
        if rng.next(intBound: 4) == 0 {
            selector += "#id\(ruleIndex)"
        }
        // A declaration block with a few declarations.
        out += selector + " {\n"
        let declCount = 1 + rng.next(intBound: 6)
        for _ in 0..<declCount {
            let prop = properties[rng.next(intBound: properties.count)]
            let value = values[rng.next(intBound: values.count)]
            out += "  " + prop + ": " + value + ";\n"
        }
        out += "}\n"
        ruleIndex += 1
    }
    return out
}

// MARK: - A large element tree

/// A minimal DOM-like element for the benchmark tree.
final class BenchElement: SelectorElement {
    var typeName: String?
    var classNames: [String]
    var identifier: String?
    var attributes: [String: String]
    weak var parent: BenchElement?
    var childElements: [BenchElement] = []

    init(typeName: String? = nil, classes: [String] = [],
         identifier: String? = nil, attributes: [String: String] = [:]) {
        self.typeName = typeName
        self.classNames = classes
        self.identifier = identifier
        self.attributes = attributes
    }

    func add(_ child: BenchElement) {
        child.parent = self
        childElements.append(child)
    }

    var children: [SelectorElement] { childElements }
    var parentElement: SelectorElement? { parent }
    var previousElementSibling: SelectorElement? { nil }
    var nextElementSibling: SelectorElement? { nil }
    func matchesPseudoClass(_ name: String) -> Bool { false }
}

/// Build a tree of `count` elements with common type names, classes, and ids —
/// the shape a real page has. Deterministic (a seeded LCG). The tree is built
/// breadth-first with an explicit queue, so a 100,000-element tree does not
/// overflow the call stack (a recursive build would).
func generateTree(count: Int, seed: UInt64) -> BenchElement {
    var rng = LCG(seed: seed)
    let root = BenchElement(typeName: "html")
    var created = 1
    // A breadth-first queue of elements still to give children. Each element
    // gets a few children, so the tree is broad (the shape a real page has)
    // rather than a deep chain.
    var queue: [BenchElement] = [root]
    var queueIndex = 0
    while queueIndex < queue.count && created < count {
        let parent = queue[queueIndex]
        queueIndex += 1
        let childCount = 1 + rng.next(intBound: 5)
        for _ in 0..<childCount {
            guard created < count else { break }
            let type = typeNames[rng.next(intBound: typeNames.count)]
            var classes: [String] = []
            if rng.next(intBound: 2) == 0 {
                classes.append(classNames[rng.next(intBound: classNames.count)])
            }
            var identifier: String? = nil
            if rng.next(intBound: 5) == 0 {
                identifier = "id\(created)"
            }
            let child = BenchElement(typeName: type, classes: classes,
                                     identifier: identifier)
            parent.add(child)
            queue.append(child)
            created += 1
        }
    }
    return root
}

// MARK: - Selector list generation

/// Generate `count` real-world-shaped selectors. Deterministic (a seeded LCG).
func generateSelectors(count: Int, seed: UInt64) -> [String] {
    var rng = LCG(seed: seed)
    var selectors: [String] = []
    selectors.reserveCapacity(count)
    for i in 0..<count {
        var selector = typeNames[rng.next(intBound: typeNames.count)]
        if rng.next(intBound: 2) == 0 {
            selector += "." + classNames[rng.next(intBound: classNames.count)]
        }
        if rng.next(intBound: 4) == 0 {
            selector += "#id\(i)"
        }
        selectors.append(selector)
    }
    return selectors
}

// MARK: - The benchmark

/// Time `body` and return the elapsed seconds.
func timed(_ body: () -> Void) -> Double {
    let start = Date()
    body()
    return Date().timeIntervalSince(start)
}

/// Append the benchmark numbers to `docs/PERF.md` (the tracked file). The
/// benchmark runs in quick mode from `scripts/check.sh`; the numbers are the
/// release-build numbers the ROADMAP wants in `docs/PERF.md`.
func recordBenchmark(toFile path: String, tokenizeSeconds: Double,
                     parseSeconds: Double, matchSeconds: Double,
                     cssBytes: Int, treeElements: Int,
                     selectorCount: Int) {
    var lines: [String] = []
    if let existing = try? String(contentsOfFile: path, encoding: .utf8) {
        lines = existing.split(separator: "\n",
                              omittingEmptySubsequences: false).map(String.init)
    } else {
        lines = ["# Performance", ""]
    }
    // Replace any previous benchmark line so the file does not grow without
    // bound across runs.
    lines.removeAll { $0.hasPrefix("- M9 benchmark:") }
    var entry = "- M9 benchmark: "
    entry += "tokenize \(String(format: "%.3f", tokenizeSeconds))s; "
    entry += "parse \(String(format: "%.3f", parseSeconds))s; "
    entry += "match \(String(format: "%.3f", matchSeconds))s; "
    entry += "(\(cssBytes / 1_000_000) MB CSS, \(treeElements) elements, "
    entry += "\(selectorCount) selectors)"
    // Insert before the trailing blank line, if any.
    lines.append(entry)
    try? lines.joined(separator: "\n").write(
        toFile: path, atomically: true, encoding: .utf8)
}

/// Run the benchmark. The sizes are the ROADMAP's: 50 MB of CSS, a
/// 100,000-element tree, 10,000 selectors.
///
/// Quick mode (`CSS_BENCH_QUICK=1`, the mode `scripts/check.sh` runs) uses a
/// reduced size that completes in seconds, so the gate stays quick; the
/// full-size numbers are recorded in `docs/PERF.md` by a full run
/// (`CSS_BENCH_QUICK` unset). The reduced size scales the three phases down
/// proportionally so the per-byte and per-element costs are representative.
func runBenchmark() {
    let quick = ProcessInfo.processInfo.environment["CSS_BENCH_QUICK"] != nil
    let cssBytes = quick ? 1_000_000 : 50 * 1_000_000
    let treeElements = quick ? 2_000 : 100_000
    let selectorCount = quick ? 200 : 10_000
    let mode = quick ? "quick" : "full"

    print("M9 benchmark (\(mode)): generating \(cssBytes / 1_000_000) MB of CSS ...")
    let css = generateCSS(targetBytes: cssBytes, seed: 0xC55 ^ 0x5EED)
    print("M9 benchmark: generated \(css.utf8.count) bytes "
          + "(\(css.utf8.count * 100 / cssBytes)% of target)")

    print("M9 benchmark: tokenizing ...")
    let tokenizeSeconds = timed {
        _ = tokenize(css)
    }
    print("M9 benchmark: tokenize \(String(format: "%.3f", tokenizeSeconds))s")

    print("M9 benchmark: parsing ...")
    let parseSeconds = timed {
        _ = Parser.parseStyleSheet(css)
    }
    print("M9 benchmark: parse \(String(format: "%.3f", parseSeconds))s")

    print("M9 benchmark: building a \(treeElements)-element tree ...")
    let tree = generateTree(count: treeElements, seed: 0x7EE5)
    print("M9 benchmark: tree built")

    print("M9 benchmark: matching \(selectorCount) selectors ...")
    let selectors = generateSelectors(count: selectorCount, seed: 0x5EED)
    let matchSeconds = timed {
        for selectorText in selectors {
            guard let selector = parseSelector(selectorText) else { continue }
            _ = querySelectorAll(selector, from: tree)
        }
    }
    print("M9 benchmark: match \(String(format: "%.3f", matchSeconds))s")

    // Only the full run records the numbers: the quick mode is the check.sh
    // gate (it must stay quick and must not overwrite the recorded full-size
    // numbers with reduced-size ones).
    if !quick {
        recordBenchmark(toFile: "docs/PERF.md", tokenizeSeconds: tokenizeSeconds,
                        parseSeconds: parseSeconds, matchSeconds: matchSeconds,
                        cssBytes: css.utf8.count, treeElements: treeElements,
                        selectorCount: selectorCount)
        print("M9 benchmark: wrote docs/PERF.md")
    } else {
        print("M9 benchmark: quick mode, docs/PERF.md not written")
    }
}

runBenchmark()
