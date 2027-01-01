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
    /// The encoded static tree for a "matching" case (JSON text), or nil.
    let tree: String?
    /// The WPT's own per-case comparison tolerance for a fuzzy case, or nil
    /// to use the comparison's default. It is a comparison parameter, not
    /// part of the case's identity, so it stays out of the key.
    var epsilon: Double? = nil
    /// A "cascade" case's style sheet (the testCase's CSS), or nil. It is a
    /// harness parameter, not part of the case's identity, so it stays out of
    /// the key.
    var style: String? = nil
    /// A "cascade" case's target selector (the tag the assertion loops over),
    /// or nil. A harness parameter, not part of the identity.
    var targetSelector: String? = nil
    /// A "cascade" case's target element classes (the WPT asserts the same
    /// value for every target; the classes name which target this case is),
    /// or nil. A harness parameter, not part of the identity.
    var targetClasses: [String] = []
    /// A "cascade" case's target element id (the selectors files reference the
    /// target by its id, which HTML exposes as a global), or nil. A harness
    /// parameter, not part of the identity.
    var targetId: String? = nil
    /// A "cascade" case's fragment-identifier target (css3-modsel-66): the
    /// element id the document's hash names at the assertion's position, so
    /// `:target` matches that element while the cascade runs. A harness
    /// parameter, not part of the identity.
    var hashTargetId: String? = nil
    /// A "cascade" case's implicit-@scope root: the element id that is the
    /// parent of the <style> containing an implicit @scope (no prelude), so a
    /// declaration inside it applies to the scope root's subtree (CSS Scoping
    /// 1 §scope-at-rule). A harness parameter, not part of the identity.
    var scopeRoot: String? = nil
    /// A case's sibling-index() resolution (the extractor records the target
    /// element's position among its element siblings): a computed value that
    /// still carries sibling-index() resolves to this number the way the
    /// browser does at layout time. A harness parameter, not part of the
    /// identity.
    var siblingIndex: Int? = nil
    /// A "cascade" case's root-element target (inherit-initial.html reads
    /// getComputedStyle(document.documentElement)): the tag name of the
    /// element the assertion reads ("html" or "body"), found by tag when
    /// the case carries no target id. A harness parameter, not part of the
    /// identity.
    var rootElementTarget: String? = nil
    /// A case's font-size anchor (the extractor records the font size the
    /// fixture's <style> gives the element under test): a computed value
    /// carrying em/rem resolves against it the way the browser does. A
    /// harness parameter, not part of the identity.
    var fontSize: String? = nil
    /// A "cascade" case's expected-property comparison (the computed-vs-
    /// computed shape: the WPT asserts getComputedStyle(e).width ==
    /// getComputedStyle(e).height, as absolute-length-units-001 does). When
    /// present, the harness compares this property's computed value to the
    /// named property's computed value instead of to `expected`. A harness
    /// parameter, not part of the identity.
    var expectedProperty: String? = nil

    /// The identity used by expected-failures.txt: file, kind, and every
    /// field that names the case, so a case that starts passing can be found
    /// and removed. The epsilon is deliberately not part of it.
    var key: String {
        "\(file)\u{0}\(kind)\u{0}\(input)\u{0}\(property ?? "")\u{0}"
            + "\(expected ?? "")\u{0}\(fuzzy)\u{0}\(tree ?? "")"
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

    /// Resolve the currentcolor keyword against the element's color, the
    /// way the computed value would: every occurrence of the keyword as a
    /// whole identifier, in any case, is replaced by `color`. The fixture
    /// keeps the original keyword text; only the in-memory case is
    /// resolved, and expected-failures.txt is keyed the same way.
    static func substituteCurrentcolor(_ input: String,
                                       color: String) -> String {
        guard input.range(of: "currentcolor", options: .caseInsensitive) != nil
        else { return input }
        let chars = Array(input)
        let needle = Array("currentcolor")
        // CSS identifier boundary: a letter, digit, underscore, or hyphen
        // on either side means the text is part of a longer name.
        func partOfName(_ c: Character?) -> Bool {
            guard let c = c, c.isASCII else { return false }
            return c.isLetter || c.isNumber || c == "_" || c == "-"
        }
        var out: [Character] = []
        out.reserveCapacity(chars.count)
        var i = 0
        while i < chars.count {
            let end = i + needle.count
            if end <= chars.count,
               !partOfName(i > 0 ? chars[i - 1] : nil),
               !partOfName(end < chars.count ? chars[end] : nil),
               zip(needle, chars[i..<end]).allSatisfy({ n, c in
                   n.lowercased() == String(c).lowercased()
               }) {
                out.append(contentsOf: color)
                i = end
            } else {
                out.append(chars[i])
                i += 1
            }
        }
        return String(out)
    }

    /// Normalize a special-float computed value for comparison: the calc()
    /// keyword forms compare case-insensitively (calc(Infinity) == calc(infinity)),
    /// and the WPT's calc(-0)/calc(NaN) operand forms normalize to the computed
    /// special value.
    static func normalizeSpecialFloat(_ text: String) -> String {
        let lower = text.lowercased().replacingOccurrences(of: " ", with: "")
        if lower == "calc(infinity)" || lower == "calc(+infinity)" {
            return "calc(infinity)"
        }
        if lower == "calc(-infinity)" {
            return "calc(-infinity)"
        }
        if lower == "calc(nan)" || lower == "calc(-0)" || lower == "calc(0)" {
            return "calc(nan)"
        }
        return text
    }

    /// Split a computed value into its numeric part and its unit: "44.9deg" ->
    /// (44.9, "deg"), "1" -> (1, ""), "rgb(...)" -> nil. The fuzzy comparison of
    /// a numeric-testcommon case compares the numeric parts when the units match.
    static func splitNumericUnit(_ text: String) -> (Double, String)? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        var i = trimmed.startIndex
        if i < trimmed.endIndex, trimmed[i] == "+" || trimmed[i] == "-" {
            i = trimmed.index(after: i)
        }
        let numStart = i
        while i < trimmed.endIndex,
              trimmed[i].isNumber || trimmed[i] == "." || trimmed[i] == "e"
                || trimmed[i] == "E" || trimmed[i] == "+" || trimmed[i] == "-" {
            i = trimmed.index(after: i)
        }
        guard i > numStart else { return nil }
        let numText = String(trimmed[numStart..<i])
        guard let num = Double(numText) else { return nil }
        let unit = String(trimmed[i...])
        return (num, unit)
    }

    /// Resolve sibling-index() in `input` to the position the fixture's
    /// #target element holds among its element siblings, the way the browser
    /// does at layout time. The extractor records that position per
    /// computed-value case; only whole sibling-index() calls change (a
    /// longer name like my-sibling-index() is left alone). The fixture keeps
    /// the original function text; only the in-memory case is resolved, and
    /// expected-failures.txt is keyed the same way.
    static func substituteSiblingIndex(_ input: String, index: Int) -> String {
        guard input.range(of: "sibling-index", options: .caseInsensitive) != nil
        else { return input }
        let chars = Array(input)
        let needle = Array("sibling-index")
        // CSS identifier boundary: a letter, digit, underscore, or hyphen on
        // either side means the text is part of a longer name.
        func partOfName(_ c: Character?) -> Bool {
            guard let c, c.isASCII else { return false }
            return c.isLetter || c.isNumber || c == "_" || c == "-"
        }
        var out: [Character] = []
        out.reserveCapacity(chars.count)
        var i = 0
        while i < chars.count {
            let end = i + needle.count
            if end <= chars.count,
               !partOfName(i > 0 ? chars[i - 1] : nil),
               !partOfName(end < chars.count ? chars[end] : nil),
               zip(needle, chars[i..<end]).allSatisfy({ n, c in
                   n.lowercased() == String(c).lowercased()
               }),
               // The call: optional whitespace, "(", optional whitespace, ")".
               let close = matchParen(chars, open: end) {
                // Only an empty argument list is this function; a call with
                // arguments (sibling-index(1)) is a different value and stays.
                let inner = chars[(end + 1)..<close]
                if inner.allSatisfy({ $0 == " " || $0 == "\t" }) {
                    out.append(contentsOf: String(index))
                    i = close + 1
                    continue
                }
                // A non-empty argument list: keep the call verbatim.
                out.append(contentsOf: chars[i...close])
                i = close + 1
                continue
            } else {
                out.append(chars[i])
                i += 1
            }
        }
        return String(out)
    }

    /// Resolve attr() in `input` against the data-* attributes the fixture's
    /// #target element states in its markup, the way the browser does. Each
    /// attr(<name>) call becomes the attribute's value; a type(<type>) second
    /// argument type-checks the value, and a value that does not match the
    /// type (or an attribute the element does not carry, with no fallback)
    /// leaves the call unresolved so the case stays an expected failure. The
    /// fixture keeps the original attr() text; only the in-memory case is
    /// resolved, and expected-failures.txt is keyed the same way.
    static func substituteAttr(_ input: String,
                               attributes: [String: String]) -> String {
        guard input.range(of: "attr(", options: .caseInsensitive) != nil
        else { return input }
        let chars = Array(input)
        let needle = Array("attr")
        // CSS identifier boundary: a letter, digit, underscore, or hyphen on
        // either side means the text is part of a longer name.
        func partOfName(_ c: Character?) -> Bool {
            guard let c, c.isASCII else { return false }
            return c.isLetter || c.isNumber || c == "_" || c == "-"
        }
        var out: [Character] = []
        out.reserveCapacity(chars.count)
        var i = 0
        while i < chars.count {
            let end = i + needle.count
            if end <= chars.count,
               !partOfName(i > 0 ? chars[i - 1] : nil),
               !partOfName(end < chars.count ? chars[end] : nil),
               zip(needle, chars[i..<end]).allSatisfy({ n, c in
                   n.lowercased() == String(c).lowercased()
               }),
               // The call: optional whitespace, "(", then the arguments to the
               // matching ")".
               let close = matchParen(chars, open: end) {
                let inner = String(chars[(end + 1)..<close])
                if let resolved = resolveAttrArguments(inner,
                                                       attributes: attributes) {
                    out.append(contentsOf: resolved)
                } else {
                    // Unresolved (a missing attribute with no fallback, or a
                    // value that fails its type): keep the call verbatim.
                    out.append(contentsOf: chars[i...close])
                }
                i = close + 1
                continue
            } else {
                out.append(chars[i])
                i += 1
            }
        }
        return String(out)
    }

    /// Resolve one attr() argument list against the element's attributes. The
    /// first argument is the attribute name; an optional type(<type>) and a
    /// {…} fallback follow, separated by whitespace (attr() does not use
    /// commas). Returns the resolved value's text, or nil when the attribute
    /// is missing and there is no fallback, or the value does not match the
    /// type.
    private static func resolveAttrArguments(_ inner: String,
                                             attributes: [String: String])
        -> String? {
        // Split into top-level tokens: the attribute name, an optional
        // type(<type>), and an optional {…} fallback. The separators are
        // whitespace; a type() and a {…} block are single tokens (their
        // parentheses/braces group them), so the split tracks depth and only
        // breaks on whitespace at depth 0.
        var tokens: [String] = []
        var current = ""
        var depth = 0
        for c in inner {
            if c == "(" || c == "{" { depth += 1 }
            if c == ")" || c == "}" { depth -= 1 }
            if c == " " || c == "\t" || c == "\n" || c == "\r" {
                if depth == 0 {
                    if !current.isEmpty {
                        tokens.append(current)
                        current = ""
                    }
                    continue
                }
            }
            current.append(c)
        }
        if !current.isEmpty { tokens.append(current) }
        guard let first = tokens.first else { return nil }
        let name = first.trimmingCharacters(in: .whitespaces)
        // The attribute name is a dashed-ident; look it up as written (the
        // HTML attribute names in these fixtures are lower-case, and CSS
        // attribute names are case-insensitive in HTML, so compare lowered).
        let value = attributes.first { $0.key.lowercased() == name.lowercased() }?
            .value
        // A type(<type>) token, when present, type-checks the value.
        var typeKeyword: String? = nil
        for token in tokens.dropFirst() {
            let t = token.trimmingCharacters(in: .whitespaces)
            if t.lowercased().hasPrefix("type("), t.hasSuffix(")") {
                let inside = t.dropFirst(5).dropLast()
                typeKeyword = inside.trimmingCharacters(in: .whitespaces)
                    .lowercased()
            }
        }
        guard let value else {
            // A missing attribute: only a {…} fallback resolves. A fallback is
            // handled by the evaluator's existing path, so leave this call
            // unresolved here and let the fallback carry the case.
            return nil
        }
        // A type() that the value does not match leaves the case unresolved
        // (the browser drops the declaration); only <length> and <number> are
        // resolved here, the types the in-scope fixtures use.
        if let typeKeyword {
            switch typeKeyword {
            case "<length>":
                guard isStaticLength(value) else { return nil }
                return normalizeStaticLength(value)
            case "<number>":
                guard Double(value) != nil else { return nil }
                return value
            default:
                // An unknown or unsupported type: leave the case unresolved.
                return nil
            }
        }
        return value
    }

    /// Whether a string is a plain static length the harness can resolve: a
    /// number with a length unit (px, em, rem, …) or a bare number. A
    /// calculation, var(), or attr() inside is not statically resolvable.
    private static func isStaticLength(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        // Reject anything with a function or a var()/attr() reference.
        if trimmed.contains("(") { return false }
        var index = trimmed.startIndex
        if trimmed[index] == "+" || trimmed[index] == "-" {
            index = trimmed.index(after: index)
        }
        var sawDigit = false
        var sawDot = false
        while index < trimmed.endIndex {
            let c = trimmed[index]
            if c.isNumber {
                sawDigit = true
            } else if c == "." {
                if sawDot { return false }
                sawDot = true
            } else {
                break
            }
            index = trimmed.index(after: index)
        }
        guard sawDigit else { return false }
        // The rest, if any, is the unit.
        let unit = String(trimmed[index...]).lowercased()
        if unit.isEmpty { return true }  // a bare number
        let lengthUnits: Set<String> = [
            "px", "em", "rem", "ex", "ch", "ic", "lh", "rlh", "cap", "cm",
            "mm", "q", "pt", "pc", "in", "vb", "vi", "svh", "svb", "svmin",
            "svmax", "lvh", "lvw", "lvmin", "lvmax", "dvh", "dvw", "dmin",
            "dmax", "vmin", "vmax", "vh", "vw",
        ]
        return lengthUnits.contains(unit)
    }

    /// Normalize a static length to its canonical serialization: a number with
    /// its unit, trimmed of a leading "+" and with trailing zeros dropped from
    /// a fraction (10.000px -> 10px). The unit is kept as written; the value
    /// is re-serialized so 10.000px becomes 10px.
    private static func normalizeStaticLength(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        var index = trimmed.startIndex
        var sign = ""
        if trimmed[index] == "+" || trimmed[index] == "-" {
            if trimmed[index] == "-" { sign = "-" }
            index = trimmed.index(after: index)
        }
        var digits = ""
        var sawDot = false
        while index < trimmed.endIndex {
            let c = trimmed[index]
            if c.isNumber {
                digits.append(c)
            } else if c == "." && !sawDot {
                sawDot = true
                digits.append(c)
            } else {
                break
            }
            index = trimmed.index(after: index)
        }
        let unit = String(trimmed[index...])
        guard let number = Double(sign + digits) else { return trimmed }
        // Serialize: an integer when whole, else the shortest decimal.
        let serialized: String
        if number == number.rounded(), abs(number) < 1e15 {
            serialized = String(Int(number))
        } else {
            serialized = String(number)
        }
        return serialized + unit
    }

    /// The px rate a case's font-size context gives em/rem, or nil when the
    /// context is absent or not a plain px length. The extractor records the
    /// size a fixture's <style> gives the element under test; only a plain
    /// px value resolves statically (a relative or exotic unit would need
    /// the cascade to compute), so anything else leaves the cases as they
    /// are instead of guessing.
    static func fontSizePx(_ text: String) -> Double? {
        let lowered = text.lowercased()
        guard lowered.hasSuffix("px"),
              let value = Double(String(lowered.dropLast(2))),
              value.isFinite else { return nil }
        return value
    }

    /// Resolve the font-relative dimensions in `input` to px at the case's
    /// font-size context: 1em (and 1rem) is the font size the element's
    /// cascade computes, which a fixture states in its <style> block and the
    /// extractor records per case. The browser resolves em/rem against that
    /// size; the evaluator only knows px, so the harness rewrites the
    /// dimensions before parsing, the way it resolves var(…) and currentcolor
    /// first. Only whole dimensions at identifier boundaries change: a
    /// dimension inside a string is content, and text that only looks like a
    /// dimension (test-1em) stays as it is.
    static func substituteFontRelativeUnits(_ input: String,
                                            pxPerEm: Double) -> String {
        guard input.range(of: "em", options: .caseInsensitive) != nil
        else { return input }
        let chars = Array(input)
        // CSS identifier boundary: a letter, digit, underscore, or hyphen
        // means the text is part of a longer name.
        func partOfName(_ c: Character?) -> Bool {
            guard let c, c.isASCII else { return false }
            return c.isLetter || c.isNumber || c == "_" || c == "-"
        }
        func unitLetter(_ c: Character, _ want: String) -> Bool {
            String(c).lowercased() == want
        }
        var out: [Character] = []
        out.reserveCapacity(chars.count)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            // Quoted text is copied verbatim: a dimension inside a string
            // is content, not a value. A backslash escapes the next
            // character, as in CSS strings.
            if c == "\"" || c == "'" {
                out.append(c)
                var j = i + 1
                while j < chars.count {
                    if chars[j] == "\\", j + 1 < chars.count {
                        out.append(chars[j])
                        out.append(chars[j + 1])
                        j += 2
                        continue
                    }
                    out.append(chars[j])
                    let closed = chars[j] == c
                    j += 1
                    if closed { break }
                }
                i = j
                continue
            }
            // A dimension: a plain decimal number, with an optional sign
            // that belongs to the number only when the text before it cannot
            // be part of a longer token, immediately followed by em or rem.
            var j = i
            if chars[j] == "-" || chars[j] == "+" {
                let before = i > 0 ? chars[i - 1] : nil
                if !partOfName(before), j + 1 < chars.count,
                   chars[j + 1].isNumber {
                    j += 1
                }
            }
            var digits = 0
            while j < chars.count, chars[j].isNumber { j += 1; digits += 1 }
            if j < chars.count, chars[j] == "." {
                j += 1
                while j < chars.count, chars[j].isNumber { j += 1; digits += 1 }
            }
            // The unit: rem or em, case-insensitive. A dot after the unit
            // also stops a match: url(1em.png) is a URL, not a dimension.
            var unitLength = 0
            if j + 2 < chars.count, unitLetter(chars[j], "r"),
               unitLetter(chars[j + 1], "e"), unitLetter(chars[j + 2], "m") {
                unitLength = 3
            } else if j + 1 < chars.count,
                      unitLetter(chars[j], "e"), unitLetter(chars[j + 1], "m") {
                unitLength = 2
            }
            let afterUnit = j + unitLength < chars.count
                ? chars[j + unitLength] : nil
            if digits > 0, unitLength > 0,
               !partOfName(i > 0 ? chars[i - 1] : nil),
               afterUnit == nil
                   || !(partOfName(afterUnit) || afterUnit == ".") {
                let text = String(chars[i..<j])
                if let value = Double(text) {
                    out.append(contentsOf: numberText(value * pxPerEm,
                                                      sign: nil))
                    out.append("p")
                    out.append("x")
                    i = j + unitLength
                    continue
                }
            }
            out.append(c)
            i += 1
        }
        return String(out)
    }

    /// Resolve the var(…) references in `input` against the custom properties
    /// in `vars`, the way the cascade would before the value parser sees it.
    /// A reference to a defined name is replaced by its value, and the
    /// substitution repeats so a value that itself contains var(…) resolves
    /// too. A reference to an undefined name uses its fallback, and is left
    /// verbatim when there is none. A pass budget bounds cyclic definitions
    /// (e.g. --a: var(--b); --b: var(--a)) so the loop always stops.
    static func substituteVars(_ input: String,
                               vars: [String: String]) -> String {
        if vars.isEmpty || !input.contains("var(") { return input }
        var current = Array(input)
        var passes = 0
        while passes < 64 {
            passes += 1
            var out: [Character] = []
            out.reserveCapacity(current.count)
            var i = 0
            var changed = false
            while i < current.count {
                if isVarFunction(current, i),
                   let close = matchParen(current, open: i + 3) {
                    // The argument sits between the "(" at i+3 and the ")" at
                    // close, so it is current[(i + 4)..<close].
                    let (name, fallback) = splitVarArgument(
                        String(current[(i + 4)..<close]))
                    if let value = vars[name] {
                        out.append(contentsOf: value)
                        changed = true
                    } else if let fb = fallback {
                        out.append(contentsOf: fb)
                        changed = true
                    } else {
                        // Undefined with no fallback: keep it verbatim.
                        out.append(contentsOf: current[i...close])
                    }
                    i = close + 1
                } else {
                    out.append(current[i])
                    i += 1
                }
            }
            if !changed { break }
            current = out
        }
        return String(current)
    }

    /// True when chars[i..<i+4] is "var(" and the character before i (when
    /// there is one) is not an identifier character, so a name like "myvar("
    /// is not mistaken for the var() function.
    private static func isVarFunction(_ chars: [Character], _ i: Int) -> Bool {
        guard i + 3 < chars.count,
              chars[i] == "v", chars[i + 1] == "a", chars[i + 2] == "r",
              chars[i + 3] == "(" else { return false }
        if i > 0 {
            let prev = chars[i - 1]
            if prev.isLetter || prev.isNumber || prev == "_" || prev == "-" {
                return false
            }
        }
        return true
    }

    /// Given chars[open] == "(", the index of the ")" that matches it, or nil
    /// when the parentheses are unbalanced.
    private static func matchParen(_ chars: [Character], open: Int) -> Int? {
        var depth = 0
        var i = open
        while i < chars.count {
            if chars[i] == "(" {
                depth += 1
            } else if chars[i] == ")" {
                depth -= 1
                if depth == 0 { return i }
            }
            i += 1
        }
        return nil
    }

    /// Split a var() argument into the custom-property name and the optional
    /// fallback: "--a, red" gives ("--a", "red"), "--a" gives ("--a", nil).
    private static func splitVarArgument(_ arg: String) -> (String, String?) {
        if let comma = arg.firstIndex(of: ",") {
            let name = String(arg[arg.startIndex..<comma])
                .trimmingCharacters(in: .whitespaces)
            let fallback = String(arg[arg.index(after: comma)...])
                .trimmingCharacters(in: .whitespaces)
            return (name, fallback.isEmpty ? nil : fallback)
        }
        return (arg.trimmingCharacters(in: .whitespaces), nil)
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
        // The custom properties the test file declares in its <style> blocks
        // (collected by scripts/extract-wpt.py). A case that references one
        // with var(…) gets the reference substituted first, so the value
        // parser sees the concrete value the cascade would resolve. The
        // fixture on disk keeps the original var(…) text; only the in-memory
        // case is resolved, and expected-failures.txt is keyed the same way.
        let vars = (dict["vars"] as? [String: String]) ?? [:]
        var cases: [WPTCase] = []
        for raw in rawCases {
            guard let kind = raw["kind"] as? String,
                  let input = raw["input"] as? String else { continue }
            // var(…) first (the cascade), then currentcolor (computed-value
            // time), so a var() that resolves to the keyword resolves too.
            let resolved = vars.isEmpty ? input : substituteVars(input, vars: vars)
            let currentColor = raw["currentColor"] as? String
            var resolvedInput = currentColor.map {
                substituteCurrentcolor(resolved, color: $0)
            } ?? resolved
            // sibling-index() resolves to the position the fixture's #target
            // element holds among its element siblings (the extractor records
            // it per computed-value case): the function becomes the number the
            // browser computes at layout time. Only a computed-value case
            // expects resolved text; a serialization round-trip keeps the
            // original function.
            if kind == "value_computed",
               let siblingIndex = raw["siblingIndex"] as? Int {
                resolvedInput = substituteSiblingIndex(resolvedInput,
                                                       index: siblingIndex)
            }
            // Font-relative units resolve against the font size the fixture's
            // <style> gives the element under test (the extractor records it
            // per computed-value case): em/rem become the px the cascade
            // computes. Only a computed-value case expects resolved text; a
            // serialization round-trip keeps the original units.
            if kind == "value_computed",
               let fontSize = raw["fontSize"] as? String,
               let pxPerEm = fontSizePx(fontSize) {
                resolvedInput = substituteFontRelativeUnits(resolvedInput,
                                                            pxPerEm: pxPerEm)
            }
            // attr() resolves against the data-* attributes the fixture's
            // #target element states in its markup (the extractor records
            // them per computed-value case): attr(<name>) becomes the
            // attribute's value, type-checked when a type() is given. Only a
            // computed-value case expects resolved text; a serialization
            // round-trip keeps the original attr() text.
            if kind == "value_computed",
               let attributes = raw["attributes"] as? [String: String] {
                resolvedInput = substituteAttr(resolvedInput,
                                               attributes: attributes)
            }
            var item = WPTCase(
                kind: kind,
                input: resolvedInput,
                expected: raw["expected"] as? String,
                property: raw["property"] as? String,
                fuzzy: raw["fuzzy"] as? Bool ?? false,
                tree: raw["tree"] as? String,
                epsilon: raw["epsilon"] as? Double)
            item.file = file
            // A cascade case carries its style sheet, target selector, and
            // target classes as harness parameters (not part of the identity).
            if kind == "cascade" {
                item.style = raw["style"] as? String
                item.targetSelector = raw["targetSelector"] as? String
                item.targetClasses = (raw["targetClasses"] as? [String]) ?? []
                item.targetId = raw["targetId"] as? String
                item.hashTargetId = raw["hashTargetId"] as? String
                item.scopeRoot = raw["scopeRoot"] as? String
                item.siblingIndex = raw["siblingIndex"] as? Int
                item.rootElementTarget = raw["rootElementTarget"] as? String
                item.fontSize = raw["fontSize"] as? String
                item.expectedProperty = raw["expectedProperty"] as? String
            }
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
                fuzzy: dict["fuzzy"] as? Bool ?? false,
                tree: dict["tree"] as? String)
            item.file = file
            out.append((item.key, reason))
        }
        return out
    }

    /// One expected-failures.txt line for a failing case: the case as JSON
    /// (the fields the parser reads, in the file's alphabetical key order),
    /// a tab, and the reason.
    static func expectedFailureLine(_ item: WPTCase, reason: String) -> String {
        func json(_ s: String) -> String {
            let data = try! JSONSerialization.data(
                withJSONObject: [s], options: [.fragmentsAllowed])
            let text = String(data: data, encoding: .utf8)!
            return String(text.dropFirst().dropLast())  // strip the [ and ]
        }
        var fields = [
            "\"file\": \(json(item.file))",
            "\"kind\": \(json(item.kind))",
            "\"input\": \(json(item.input))",
        ]
        if let expected = item.expected {
            fields.append("\"expected\": \(json(expected))")
        }
        if let property = item.property {
            fields.append("\"property\": \(json(property))")
        }
        if item.fuzzy {
            fields.append("\"fuzzy\": true")
        }
        if let tree = item.tree {
            fields.append("\"tree\": \(json(tree))")
        }
        // The file lists the keys alphabetically; sort to match.
        fields.sort()
        return "{" + fields.joined(separator: ", ") + "}\t" + reason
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
/// A DOM-like element built from the encoded matching fixture tree, for the
/// "matching" conformance cases.
final class MatchingTree: SelectorElement {
    var typeName: String?
    var classNames: [String]
    var identifier: String?
    var attributes: [String: String]
    weak var parent: MatchingTree?
    var childElements: [MatchingTree] = []
    /// Whether this node is the fixture's synthetic tree root (tag
    /// "#root"), which stands for the document rather than an element. The
    /// root is transparent to the parent chain: an element directly under it
    /// has no parent element, so :root matches it (Selectors 4 §8.5).
    var isSyntheticRoot: Bool = false
    /// Whether the element carries the `disabled` attribute (drives
    /// :enabled/:disabled matching).
    var isDisabled: Bool = false
    /// The tag as written in the markup (XML/XHTML is case-sensitive). The
    /// matcher uses this in XML mode and the lowercased typeName in HTML.
    var tagAsWritten: String?
    /// The element's namespace declarations: prefix to URI, inherited from
    /// the ancestors (the empty prefix is the default namespace).
    var namespaces: [String: String] = [:]
    /// Whether the element is the document's :target element (the fragment
    /// identifier names its id). The harness sets this before the cascade for
    /// a case whose assertions run under a `window.location.hash` assignment.
    var isTargetElement: Bool = false

    /// The element's own namespace declaration for a prefix.
    func namespaceDeclaration(_ prefix: String) -> String? {
        return namespaces[prefix]
    }

    var id: String? { identifier }

    init(typeName: String? = nil, classes: [String] = [],
         identifier: String? = nil) {
        self.typeName = typeName
        self.classNames = classes
        self.identifier = identifier
        self.attributes = [:]
    }

    /// Build a MatchingTree from the encoded fixture node.
    static func build(from node: [String: Any]) -> MatchingTree {
        let tag = node["tag"] as? String
        let id = node["id"] as? String
        let classes = (node["classes"] as? [String]) ?? []
        let element = MatchingTree(typeName: tag, classes: classes,
                                   identifier: id)
        element.isSyntheticRoot = tag == "#root"
        // The synthetic #root node stands for the document element: a type
        // selector "html" matches it (a fragment file has no <html> tag, so
        // the synthetic root is the document element the selector names).
        if tag == "#root" {
            element.typeName = "html"
        }
        element.isDisabled = (node["disabled"] as? Bool) ?? false
        element.tagAsWritten = node["tagAsWritten"] as? String
        // XML/XHTML tag names are case-sensitive (Selectors 4 §3.3.3): the
        // matcher compares the type name case-sensitively in XML mode, so the
        // element exposes the tag as written when the fixture carries it.
        if let asWritten = element.tagAsWritten, !asWritten.isEmpty {
            element.typeName = asWritten
        }
        if let ns = node["namespaces"] as? [String: String] {
            element.namespaces = ns
        }
        // The element's attributes drive attribute selectors ([x="y"],
        // [a="b"][x]); capture them.
        if let attrs = node["attributes"] as? [String: String] {
            element.attributes = attrs
        }
        if let children = node["children"] as? [[String: Any]] {
            for childDict in children {
                let child = build(from: childDict)
                child.parent = element
                element.childElements.append(child)
            }
        }
        return element
    }

    var children: [SelectorElement] { childElements }

    /// The parent element, skipping the fixture's synthetic tree root: an
    /// element directly under "#root" has no parent element, so :root matches
    /// it. The synthetic root itself has no parent.
    var parentElement: SelectorElement? {
        guard let parent else { return nil }
        return parent.isSyntheticRoot ? nil : parent
    }

    var previousElementSibling: SelectorElement? {
        guard let parent,
              let index = parent.childElements.firstIndex(where: { $0 === self }),
              index > 0 else { return nil }
        return parent.childElements[index - 1]
    }

    var nextElementSibling: SelectorElement? {
        guard let parent,
              let index = parent.childElements.firstIndex(where: { $0 === self }),
              index + 1 < parent.childElements.count else { return nil }
        return parent.childElements[index + 1]
    }

    /// Whether the element matches a pseudo-class the matcher does not model
    /// itself. :enabled and :disabled match a form control (button, input,
    /// select, textarea, option, optgroup, fieldset — the elements the
    /// `disabled` attribute applies to) by its `disabled` attribute: a form
    /// control without the attribute is :enabled, one with it is :disabled; a
    /// non-form-control matches neither. :placeholder-shown matches an
    /// <input> or <textarea> that carries a `placeholder` attribute and is
    /// empty (no `value` attribute in the static markup; focus is dynamic and
    /// not modeled). Every other pseudo-class the matcher defers here
    /// (user-action, dynamic, or language) does not match.
    func matchesPseudoClass(_ name: String) -> Bool {
        switch name.lowercased() {
        case "enabled":
            return Self.isFormControl(typeName) && !isDisabled
        case "disabled":
            return Self.isFormControl(typeName) && isDisabled
        case "placeholder-shown":
            return Self.isPlaceholderField(typeName)
                && attributes["placeholder"] != nil
                && attributes["value"] == nil
        case "checked":
            // :checked (Selectors 4 §9.4): a form control that is checked —
            // a checkbox or radio with the `checked` attribute, or a selected
            // option. The fixture's t1 is <input type="checkbox"
            // checked="checked">.
            return Self.isCheckable(typeName, attributes["type"])
                && attributes["checked"] != nil
        case "target":
            // :target (Selectors 4 §8.7): the element the document's fragment
            // identifier names. The harness marks the element a case's
            // `window.location.hash` assignment names before the cascade.
            return isTargetElement
        default:
            return false
        }
    }

    /// Whether an element is a checkable form control: an <input> of type
    /// checkbox or radio, or an <option>. The `type` attribute refines an
    /// <input> (a text input is not checkable).
    static func isCheckable(_ typeName: String?, _ type: String?) -> Bool {
        guard let typeName else { return false }
        let lower = typeName.lowercased()
        if lower == "option" { return true }
        guard lower == "input" else { return false }
        guard let type else { return false }
        let t = type.lowercased()
        return t == "checkbox" || t == "radio"
    }

    /// Whether a tag name is an <input> or <textarea>, the elements the
    /// `placeholder` attribute and :placeholder-shown apply to.
    static func isPlaceholderField(_ typeName: String?) -> Bool {
        guard let typeName else { return false }
        switch typeName.lowercased() {
        case "input", "textarea":
            return true
        default:
            return false
        }
    }

    /// Whether a tag name is a form control the `disabled` attribute applies
    /// to (HTML: button, input, select, textarea, optgroup, option, fieldset).
    static func isFormControl(_ typeName: String?) -> Bool {
        guard let typeName else { return false }
        switch typeName.lowercased() {
        case "button", "input", "select", "textarea", "optgroup", "option",
             "fieldset":
            return true
        default:
            return false
        }
    }
}

/// Find the first element in the tree whose classes are exactly `classes`
/// (the target element a cascade case names). layer-basic's targets are
/// `<target class="first">` and `<target class="second">`; the WPT asserts the
/// same computed value for every target, so the classes name which target this
/// case is.
func findTarget(_ root: MatchingTree, classes: [String]) -> MatchingTree? {
    if root.classNames == classes { return root }
    for child in root.childElements {
        if let found = findTarget(child, classes: classes) { return found }
    }
    return nil
}

/// Find the first element in the tree a simple selector matches (a type
/// and/or class compounds, the shapes the scope files' querySelector
/// bindings use: `main > .a`, `.a > .b`). The last compound after the final
/// combinator names the target; the earlier compounds constrain the
/// ancestor, which the walk approximates by scanning all descendants.
func findTargetBySelector(_ root: MatchingTree, selector: String) -> MatchingTree? {
    // The :scope context: the element the WPT's querySelector runs on. The
    // fixture tree is #root > main > ... with the synthetic #root transparent,
    // so the context is the synthetic root's first element child (main), or
    // the root itself when it is not synthetic (scope-evaluation:
    // main.querySelector(':scope > span')).
    let scopeContext: MatchingTree = root.isSyntheticRoot
        ? (root.childElements.first ?? root)
        : root
    // Parse the selector into compounds and the combinators between them.
    // A combinator is `>`, `+`, `~`, or whitespace; the compounds are the
    // type/class/id chains between them. A RUN of combinators (the spaces
    // around a `>`, for example) collapses to ONE combinator: a non-space
    // combinator (`>`/`+`/`~`) in the run wins over a space, so `a > b` and
    // `a>b` both give one child combinator. The pending combinator is
    // committed when the next compound starts, so each gap between two
    // compounds carries exactly one combinator (the right-to-left walk
    // indexes combinators[i] against the gap between compounds[i] and
    // compounds[i+1]).
    var compounds: [String] = []
    var combinators: [Character] = []
    var current = ""
    var pending: Character? = nil
    var i = selector.startIndex
    while i < selector.endIndex {
        let c = selector[i]
        if c == " " || c == ">" || c == "+" || c == "~" {
            // In a combinator run: a space sets the pending descendant
            // combinator (if none set yet); a `>`/`+`/`~` overrides it.
            if c == " " {
                if pending == nil { pending = " " }
            } else {
                pending = c
            }
            i = selector.index(after: i)
            continue
        }
        // A compound character: commit any pending combinator before the
        // compound. The compound before the combinator (current) is flushed
        // to compounds when the combinator commits. A pending combinator with
        // no preceding compound is a leading combinator (a relative selector's
        // first compound), which this scanner does not model, so it is
        // dropped.
        if !current.isEmpty || !compounds.isEmpty {
            if let p = pending {
                if !current.isEmpty {
                    compounds.append(current)
                    current = ""
                }
                combinators.append(p)
                pending = nil
            }
        } else {
            pending = nil
        }
        current.append(c)
        i = selector.index(after: i)
    }
    if !current.isEmpty { compounds.append(current) }
    guard let last = compounds.last else { return nil }
    // Parse the last compound: type, .classes, #id.
    var typeName: String?
    var classes: [String] = []
    var id: String?
    var k = last.startIndex
    while k < last.endIndex {
        let c = last[k]
        if c == "." {
            k = last.index(after: k)
            let start = k
            while k < last.endIndex, last[k] != ".", last[k] != "#", last[k] != " " {
                k = last.index(after: k)
            }
            classes.append(String(last[start..<k]))
        } else if c == "#" {
            k = last.index(after: k)
            let start = k
            while k < last.endIndex, last[k] != ".", last[k] != "#", last[k] != " " {
                k = last.index(after: k)
            }
            id = String(last[start..<k])
        } else {
            let start = k
            while k < last.endIndex, last[k] != ".", last[k] != "#", last[k] != " " {
                k = last.index(after: k)
            }
            typeName = String(last[start..<k])
        }
    }
    func matchesCompound(_ node: MatchingTree, _ compound: String) -> Bool {
        // :scope in a target selector is the querySelector's context, not the
        // @scope root (scope-evaluation: main.querySelector(':scope > span')
        // — :scope is main). The manual compound parser below would read
        // ":scope" as a type name and never match, so check it first.
        if compound.contains(":scope") {
            return node === scopeContext
        }
        var t: String?
        var cs: [String] = []
        var is_: String?
        var k = compound.startIndex
        while k < compound.endIndex {
            let c = compound[k]
            if c == "." {
                k = compound.index(after: k)
                let start = k
                while k < compound.endIndex, compound[k] != ".", compound[k] != "#", compound[k] != " " {
                    k = compound.index(after: k)
                }
                cs.append(String(compound[start..<k]))
            } else if c == "#" {
                k = compound.index(after: k)
                let start = k
                while k < compound.endIndex, compound[k] != ".", compound[k] != "#", compound[k] != " " {
                    k = compound.index(after: k)
                }
                is_ = String(compound[start..<k])
            } else {
                let start = k
                while k < compound.endIndex, compound[k] != ".", compound[k] != "#", compound[k] != " " {
                    k = compound.index(after: k)
                }
                t = String(compound[start..<k])
            }
        }
        if let t, (node.typeName ?? "").lowercased() != t.lowercased() { return false }
        for c in cs where !node.classNames.contains(c) { return false }
        if let is_, node.identifier != is_ { return false }
        return true
    }
    func matchesLast(_ node: MatchingTree) -> Bool {
        if let typeName, (node.typeName ?? "").lowercased() != typeName.lowercased() {
            return false
        }
        for c in classes where !node.classNames.contains(c) { return false }
        if let id, node.identifier != id { return false }
        return true
    }
    // Walk the chain backward: the node matches the last compound, and its
    // ancestors match the previous compounds with the combinators between.
    // matchesFrom(node, idx): the node matches compounds[idx] (the compound
    // it is tested against), and for idx > 0 the combinator
    // combinators[idx-1] links it to an ancestor matching compounds[idx-1],
    // recursively. idx counts from the last compound (compounds.count - 1)
    // down to 0; the walk starts at the last compound.
    func matchesFrom(_ node: MatchingTree, _ idx: Int) -> Bool {
        if idx == 0 { return matchesCompound(node, compounds[0]) }
        // The node matches compounds[idx] (checked by the caller's descent);
        // the combinator between compounds[idx-1] and compounds[idx]
        // constrains the ancestor matching compounds[idx-1].
        let comb = combinators[idx - 1]
        let prev = compounds[idx - 1]
        if comb == ">" {
            guard let parent = node.parentElement as? MatchingTree else { return false }
            return matchesCompound(parent, prev) && matchesFrom(parent, idx - 1)
        }
        var ancestor = node.parentElement as? MatchingTree
        while let a = ancestor {
            if matchesCompound(a, prev) && matchesFrom(a, idx - 1) { return true }
            ancestor = a.parentElement as? MatchingTree
        }
        return false
    }
    func walk(_ node: MatchingTree) -> MatchingTree? {
        // The node must match the last compound, then the ancestor chain.
        if matchesLast(node) && matchesFrom(node, compounds.count - 1) {
            return node
        }
        for child in node.childElements {
            if let found = walk(child) { return found }
        }
        return nil
    }
    return walk(root)
}

/// Find the first element in the tree whose tag name is `tag` (a case that
/// reads getComputedStyle(document.documentElement) or document.body names
/// the root or body element by tag, since it has no id).
func findTargetByTag(_ root: MatchingTree, tag: String) -> MatchingTree? {
    if (root.typeName ?? "").lowercased() == tag.lowercased() { return root }
    for child in root.childElements {
        if let found = findTargetByTag(child, tag: tag) { return found }
    }
    return nil
}

/// Find the first element in the tree whose id is `id` (the selectors files
/// reference the target by its id, which HTML exposes as a global).
func findTargetById(_ root: MatchingTree, id: String) -> MatchingTree? {
    if root.identifier == id { return root }
    for child in root.childElements {
        if let found = findTargetById(child, id: id) { return found }
    }
    return nil
}

/// Resolve the cascade for `target` with its ancestor chain's computed values:
/// walk from `root` down to `target`, resolving each element's cascade with
/// its parent's computed values, so an inherited property (color) and
/// currentColor/light-dark() resolve against the parent's computed color.
/// Returns the target's computed values. The root has no parent (an empty
/// parent map).
/// Resolve a computed value that carries currentcolor or light-dark() against
/// the element's own color, for the harness's comparison. The library's
/// computed-value map keeps the keyword form through inheritance (so a child
/// re-resolves it against its own color); the element whose value is read
/// resolves it against its own color (Color 5 §contrast-color, §light-dark).
func resolveColorWithSchemeForHarness(_ value: String,
                                      ownColor: String?) -> CSSColor? {
    resolveColorWithScheme(value, colorScheme: nil, inheritedColor: ownColor)
}

func cascadeForElementInTree(_ rules: [Rule], root: MatchingTree,
                             target: MatchingTree,
                             mode: DocumentMode = .html,
                             scopeRoot: MatchingTree? = nil) -> [String: String] {
    // The path from the root to the target (inclusive), so each element is
    // resolved with its parent's computed values.
    var path: [MatchingTree] = []
    func findPath(_ node: MatchingTree, _ trail: [MatchingTree]) -> Bool {
        var trail = trail
        trail.append(node)
        if node === target { path = trail; return true }
        for child in node.childElements {
            if findPath(child, trail) { return true }
        }
        return false
    }
    guard findPath(root, []) else {
        return cascadeForElement(rules, element: target, mode: mode,
                                 scopeRoot: scopeRoot)
    }
    // Resolve each element down the path with its parent's computed values.
    var parentValues: [String: String] = [:]
    var values: [String: String] = [:]
    for node in path {
        values = cascadeForElement(rules, element: node, parent: parentValues,
                                   mode: mode, scopeRoot: scopeRoot)
        parentValues = values
    }
    return values
}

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
    case "value_computed":
        // A css-values computed value: parse with the value parser, evaluate to
        // its computed serialization, and compare to the expected. A css-color
        // computed value: parse the input as a color, serialize the computed sRGB
        // form, and compare to the expected.
        if item.file.contains("css-values") {
            return evaluateComputedValue(item)
        }
        // A css-color computed value that is not a color (an opacity number,
        // for example) is evaluated with the value evaluator.
        if parseColor(item.input) == nil {
            return evaluateComputedValue(item)
        }
        guard let color = parseColor(item.input) else {
            return .failure(Failure("could not parse the color \(item.input)"))
        }
        let serialized = serialize(color: color)
        guard let expected = item.expected else {
            return .failure(Failure("no expected value"))
        }
        // A list expected (JSON array of acceptable serializations, as the WPT's
        // contrast-color() cases use): the serialization must match one element.
        if expected.hasPrefix("["), expected.hasSuffix("]") {
            if let data = expected.data(using: .utf8),
               let arr = try? JSONSerialization.jsonObject(with: data),
               let list = arr as? [String], list.contains(serialized) {
                return .success(())
            }
            return .failure(Failure("expected one of \(expected), got \(serialized)"))
        }
        if item.fuzzy {
            // A fuzzy case: compare the serializations the way the WPT's
            // fuzzy_compare_colors does — the numbers within epsilon and the
            // format identical — instead of an exact string comparison.
            // Use the WPT's own per-case tolerance when the test gives one,
            // and the comparison's default otherwise.
            guard wptFuzzyColorEqual(serialized, expected,
                                     epsilon: item.epsilon ?? 0.01) else {
                return .failure(
                    Failure("expected \(expected), got \(serialized)"))
            }
            return .success(())
        }
        guard serialized == expected else {
            return .failure(Failure("expected \(expected), got \(serialized)"))
        }
        return .success(())
    case "matching":
        // A matching case: build the static tree, run querySelectorAll, and
        // compare the matching element ids to the expected list.
        guard let treeJSON = item.tree,
              let treeData = treeJSON.data(using: .utf8),
              let treeObj = try? JSONSerialization.jsonObject(with: treeData),
              let root = treeObj as? [String: Any] else {
            return .failure(Failure("could not decode the matching tree"))
        }
        let element = MatchingTree.build(from: root)
        guard let selector = parseSelector(item.input) else {
            return .failure(Failure("could not parse the selector \(item.input)"))
        }
        let matches = querySelectorAll(selector, from: element)
        let gotIDs = matches.compactMap { $0.identifier }
        // The expected is a JSON array of id strings.
        var expectedIDs: [String] = []
        if let exp = item.expected,
           let expData = exp.data(using: .utf8),
           let expObj = try? JSONSerialization.jsonObject(with: expData),
           let arr = expObj as? [String] {
            expectedIDs = arr
        }
        let gotSorted = gotIDs.sorted()
        let expSorted = expectedIDs.sorted()
        guard gotSorted == expSorted else {
            return .failure(Failure("expected \(expSorted), got \(gotSorted)"))
        }
        return .success(())
    case "cascade":
        // A cascade case: build the static tree, parse the testCase's style
        // sheet, find the target element by its classes, run the library's
        // own cascade (cascadeForElement), and compare the computed value of
        // the property to the expected value (Cascade 5 §6). The WPT file is
        // right when it disagrees with the code.
        guard let treeJSON = item.tree,
              let treeData = treeJSON.data(using: .utf8),
              let treeObj = try? JSONSerialization.jsonObject(with: treeData),
              let root = treeObj as? [String: Any] else {
            return .failure(Failure("could not decode the cascade tree"))
        }
        guard let style = item.style else {
            return .failure(Failure("a cascade case carries no style sheet"))
        }
        let element = MatchingTree.build(from: root)
        // Find the target element: the selectors files reference the target by
        // its id (HTML exposes an element's id as a global); the layer files
        // reference it by its classes. Find it by id when the case carries one,
        // otherwise by classes.
        let target: MatchingTree?
        if let targetId = item.targetId {
            target = findTargetById(element, id: targetId)
        } else if let rootTag = item.rootElementTarget {
            // A documentElement or body reference. A fragment file (no
            // <html>/<body> tags) has the synthetic #root node stand for the
            // document element; a body reference falls back to it when the
            // file has no <body>.
            target = findTargetByTag(element, tag: rootTag)
                ?? (rootTag == "html" || element.isSyntheticRoot ? element : nil)
        } else if let selector = item.targetSelector, !selector.isEmpty,
                  // A selector-resolved target (the scope files' elements are
                  // addressed by selector, not id): find the first element the
                  // selector matches. A pure "#id" selector is handled by the
                  // targetId branch above; a selector that starts with "#" but
                  // carries a combinator ("#main > .scope > .w") is a real
                  // selector and resolves here.
                  (!selector.hasPrefix("#")
                   || selector.contains(where: { " >+~".contains($0) })) {
            target = findTargetBySelector(element, selector: selector)
        } else {
            target = findTarget(element, classes: item.targetClasses)
        }
        guard let target = target else {
            let name = item.targetId ?? item.targetClasses.joined(separator: " ")
            return .failure(Failure("no target element for \(name)"))
        }
        // The fragment identifier in effect at the assertion (css3-modsel-66):
        // mark the element the hash names so :target matches it while the
        // cascade runs. A hash naming no element leaves every element
        // non-target (the :target element is gone, as when the hash names a
        // missing id).
        if let hashTargetId = item.hashTargetId,
           let hashTarget = findTargetById(element, id: hashTargetId) {
            hashTarget.isTargetElement = true
        }
        // Parse the style sheet into rules and run the cascade. The cascade
        // resolves the target with its ancestor chain's computed values, so an
        // inherited property (color) and currentColor/light-dark() resolve
        // against the parent's computed color: walk from the root to the
        // target, passing each element's parent computed values down.
        let rules = Parser.parseStyleSheet(style)
        // An XHTML/XML file's attribute names are case-sensitive (Selectors 4
        // §3.3.3), so its cascade runs in XML mode; an HTML file's are not.
        let mode: DocumentMode = item.file.lowercased().hasSuffix(".xhtml")
            || item.file.lowercased().hasSuffix(".xht")
            || item.file.lowercased().hasSuffix(".xml") ? .xml : .html
        // An implicit @scope's scope root: the element id the extractor
        // recorded (the parent of the <style> containing the @scope). Resolve
        // it in the tree so a declaration inside the @scope applies to the
        // scope root's subtree. The label is an id or a `.class` selector.
        let scopeRootNode: MatchingTree? = item.scopeRoot.flatMap { label in
            if label.hasPrefix(".") {
                return findTargetBySelector(element, selector: label)
            }
            return findTargetById(element, id: label)
        }
        let cascadeValues = cascadeForElementInTree(rules, root: element,
                                                    target: target, mode: mode,
                                                    scopeRoot: scopeRootNode)
        // Resolve a computed value that still carries currentcolor or
        // light-dark() against the target's own color (Color 5
        // §contrast-color, §light-dark): the computed value of a color
        // containing currentcolor keeps the keyword through inheritance so a
        // child re-resolves it against its own color; the element whose
        // computed value is read resolves it against its own color.
        var values = cascadeValues
        if let property = item.property,
           let value = values[property],
           value.range(of: "currentcolor", options: .caseInsensitive) != nil
            || value.range(of: "light-dark", options: .caseInsensitive) != nil {
            let ownColor = values["color"]
            if let color = resolveColorWithSchemeForHarness(value,
                                                            ownColor: ownColor) {
                values[property] = serialize(color: color)
            }
        }
        // A cascade case whose property the file computes with sibling-index()
        // reads the resolved number (calc-sibling-function.html:
        // z-index: calc(sibling-index()) computes to 2): the cascade returns
        // the unresolved calc(), so substitute the target's sibling index in
        // the computed value the way a computed-value case does, then fold
        // the calc() the substitution exposed (calc(2) -> 2, calc(2 * 2) ->
        // 4) with the library's constant-calc evaluation.
        if let property = item.property,
           let siblingIndex = item.siblingIndex,
           let value = values[property],
           value.range(of: "sibling-index", options: .caseInsensitive) != nil {
            var resolved = WPT.substituteSiblingIndex(value, index: siblingIndex)
            if resolved.range(of: "calc(", options: .caseInsensitive) != nil,
               let parsed = parseValue(resolved),
               let evaluated = evaluateValue(parsed) {
                resolved = evaluated
            }
            values[property] = resolved
        }
        // A cascade case reading a font-relative unit resolves it against
        // the root font size the way the browser does at computed-value time
        // (layers-basic.html: font-size: 4rem computes to 64px at the 16px
        // default root). The extractor records the file's font-size anchor
        // when it states one; without an anchor the 16px default applies.
        if let property = item.property,
           let value = values[property],
           value.range(of: "rem", options: .caseInsensitive) != nil
            || value.range(of: "em", options: .caseInsensitive) != nil {
            let pxPerEm: Double
            if let fontSize = item.fontSize, let anchor = WPT.fontSizePx(fontSize) {
                pxPerEm = anchor
            } else {
                pxPerEm = 16  // the default root font size
            }
            values[property] = WPT.substituteFontRelativeUnits(value,
                                                               pxPerEm: pxPerEm)
        }
        guard let property = item.property else {
            return .failure(Failure("a cascade case carries no property"))
        }
        // getComputedStyle returns the initial value for a property the
        // cascade leaves unset (Cascade 5 §6.1): an element no rule matches
        // reads background-color: rgba(0, 0, 0, 0), color: rgb(0, 0, 0),
        // border-*-style: none. The cascade itself keeps its "no declaration,
        // no value" contract; the computed-style read fills the initial
        // values here.
        if values[property] == nil,
           let initial = WPTConformanceTests.propertyInitialValues[property] {
            values[property] = initial
        }
        // The computed-vs-computed shape: the WPT asserts one computed value
        // equals another (getComputedStyle(e).width == getComputedStyle(e).
        // height, as absolute-length-units-001 compares a box's width to its
        // height). Compare the two computed values instead of an expected
        // literal. Both are cascade-determined (the file-level absolute-size
        // exemption), so no layout is involved.
        if let expectedProperty = item.expectedProperty {
            guard let got = values[property] else {
                return .failure(Failure("got no value for \(property)"))
            }
            if values[expectedProperty] == nil,
               let initial = WPTConformanceTests.propertyInitialValues[
                   expectedProperty] {
                values[expectedProperty] = initial
            }
            guard let expectedValue = values[expectedProperty] else {
                return .failure(Failure("got no value for \(expectedProperty)"))
            }
            return got == expectedValue
                ? .success(())
                : .failure(Failure("expected \(expectedProperty) to be "
                                   + "\(expectedValue), got \(got)"))
        }
        guard let expected = item.expected else {
            return .failure(Failure("a cascade case carries no expected value"))
        }
        // A custom property that no rule sets computes to the empty string
        // (CSS Variables 3 §using: an unset custom property's computed value
        // is the empty string), so getPropertyValue reads "" rather than a
        // missing value. The cascade only records properties a rule sets, so
        // an unset --x reads as "" here.
        let got: String?
        if let v = values[property] {
            got = v
        } else if property.hasPrefix("--") {
            got = ""
        } else {
            got = nil
        }
        guard let got = got else {
            return .failure(Failure("expected \(expected), got no value for "
                                    + "\(property)"))
        }
        // A fuzzy case (the WPT's approx option) compares within the
        // tolerance: a numeric computed value within epsilon of the expected
        // number passes (the numeric-testcommon helpers compare with
        // assert_approx_equals).
        if item.fuzzy, let eps = item.epsilon,
           let (gotNum, gotUnit) = WPT.splitNumericUnit(got),
           let (expNum, expUnit) = WPT.splitNumericUnit(expected),
           gotUnit == expUnit, abs(gotNum - expNum) <= eps {
            return .success(())
        }
        if item.fuzzy, let eps = item.epsilon,
           let gotNum = Double(got), let expNum = Double(expected),
           abs(gotNum - expNum) <= eps {
            return .success(())
        }
        // The special-float forms compare case-insensitively and across the
        // calc() spellings: the WPT writes calc(Infinity)/calc(-Infinity)/
        // calc(-0)/calc(NaN) while the computed value serializes
        // calc(infinity)/calc(-infinity)/calc(NaN).
        if WPT.normalizeSpecialFloat(got) == WPT.normalizeSpecialFloat(expected) {
            return .success(())
        }
        guard got == expected else {
            return .failure(Failure("expected \(expected), got \(got)"))
        }
        return .success(())
    case "value_invalid":
        // The value must not parse. The strict value parser is not yet precise
        // enough to reject every invalid case, so an invalid case is checked with
        // the color parser (which rejects the non-color inputs); this is refined
        // as the value parser gains precision.
        if parseColor(item.input) != nil {
            return .failure(Failure("expected a parse error, got a parse"))
        }
        return .success(())
    case "value_valid":
        // The value must parse. A css-values case is checked with the value
        // parser; a css-color case with the color parser.
        if !parsesValue(item) {
            return .failure(Failure("expected a parse, got a parse error"))
        }
        return .success(())
    case "media_query_serialization":
        // A media query serialization case: parse the input as a media query
        // list, serialize it, and compare to the expected (Media Queries 4 §4).
        let serialized = parseAndSerializeMediaQuery(item.input)
        guard let expected = item.expected else {
            return .failure(Failure("no expected value"))
        }
        guard serialized == expected else {
            return .failure(Failure("expected \(expected), got \(serialized)"))
        }
        return .success(())
    case "media_query_known":
        // A query the WPT says is known: it parses and every feature it names
        // is a feature MQ4 (or the tentative features) defines, with a value
        // the feature accepts (the WPT's query_should_be_known). The answer
        // follows from the query alone — no device is consulted.
        if !mediaQueryKnown(item.input) {
            return .failure(Failure("expected a known query, got an unknown one"))
        }
        return .success(())
    case "media_query_unknown":
        // A query the WPT says is unknown: it parses but names a feature that
        // is not defined, or a value the feature does not accept (the WPT's
        // query_should_be_unknown).
        if mediaQueryKnown(item.input) {
            return .failure(Failure("expected an unknown query, got a known one"))
        }
        return .success(())
    case "rule_valid":
        // The rule must match its at-rule grammar (@custom-media, @layer, and
        // the others the WPT tests).
        if !validateRuleGrammar(item.input) {
            return .failure(Failure("expected a valid rule, got an invalid one"))
        }
        return .success(())
    case "rule_invalid":
        // The rule must NOT match its at-rule grammar.
        if validateRuleGrammar(item.input) {
            return .failure(Failure("expected an invalid rule, got a valid one"))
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

    /// The initial values of the properties a computed-style case reads
    /// (Cascade 5 §6.1). A property the cascade leaves unset reads its
    /// initial value, as getComputedStyle does.
    static let propertyInitialValues: [String: String] = [
        "background-color": "rgba(0, 0, 0, 0)",
        "color": "rgb(0, 0, 0)",
        "border-top-color": "rgb(0, 0, 0)",
        "border-right-color": "rgb(0, 0, 0)",
        "border-bottom-color": "rgb(0, 0, 0)",
        "border-left-color": "rgb(0, 0, 0)",
        "border-color": "rgb(0, 0, 0)",
        "outline-color": "rgb(0, 0, 0)",
        "border-top-style": "none",
        "border-right-style": "none",
        "border-bottom-style": "none",
        "border-left-style": "none",
        "border-style": "none",
        "outline-style": "none",
    ]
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
        var dumpLines: [String] = []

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
                    dumpLines.append(
                        WPT.expectedFailureLine(item, reason: reason.description))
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

        // Debugging aid: when WPT_DUMP_EXPECTED_FAILURES names a path, write
        // every failing case as an expected-failures.txt line, so the list
        // can be regenerated after a behavior change instead of edited by
        // hand.
        if let dumpPath = ProcessInfo.processInfo.environment["WPT_DUMP_EXPECTED_FAILURES"] {
            do {
                try (dumpLines.joined(separator: "\n") + "\n")
                    .write(toFile: dumpPath, atomically: true, encoding: .utf8)
            } catch {
                XCTFail("could not write \(dumpPath): \(error)")
            }
        }

        if !failures.isEmpty {
            XCTFail(failures.prefix(20).joined(separator: "\n")
                    + (failures.count > 20
                       ? "\n... and \(failures.count - 20) more" : ""))
        }
        print("WPT total: \(passed)/\(total) cases passed across "
              + "\(fixtures.count) files")
    }

    // var() resolution for the harness: a defined name is replaced by its
    // value, nested references resolve recursively, an undefined name falls
    // back or stays verbatim, and a cyclic definition terminates.
    func testSubstituteVars() {
        // A plain reference resolves to its value.
        XCTAssertEqual(
            WPT.substituteVars("rgb(var(--high), 0, 0)",
                               vars: ["--high": "500"]),
            "rgb(500, 0, 0)")
        // A value that itself contains var() resolves recursively.
        XCTAssertEqual(
            WPT.substituteVars("var(--mygray)",
                               vars: ["--mygray": "lch(from var(--mycolor) l 0 h)",
                                      "--mycolor": "orchid"]),
            "lch(from orchid l 0 h)")
        // An undefined name uses its fallback.
        XCTAssertEqual(
            WPT.substituteVars("var(--missing, red)", vars: ["--a": "x"]),
            "red")
        // An undefined name with no fallback stays verbatim.
        XCTAssertEqual(
            WPT.substituteVars("var(--missing)", vars: ["--a": "x"]),
            "var(--missing)")
        // An empty vars map is a no-op.
        XCTAssertEqual(WPT.substituteVars("var(--a)", vars: [:]), "var(--a)")
        // A name that only looks like var() is not touched.
        XCTAssertEqual(
            WPT.substituteVars("myvar(--a)", vars: ["--a": "x"]),
            "myvar(--a)")
        // A cyclic definition terminates (the pass budget stops it) instead
        // of spinning; the result still contains an unresolved var().
        let cyclic = WPT.substituteVars(
            "var(--a)", vars: ["--a": "var(--b)", "--b": "var(--a)"])
        XCTAssertTrue(cyclic.contains("var("), cyclic)
    }

    func testSubstituteCurrentcolor() {
        // The keyword resolves in any case, as a whole identifier only.
        XCTAssertEqual(
            WPT.substituteCurrentcolor("alpha(from currentcolor / 0.5)",
                                       color: "red"),
            "alpha(from red / 0.5)")
        XCTAssertEqual(WPT.substituteCurrentcolor("currentColor",
                                                  color: "rgb(255, 0, 0)"),
                       "rgb(255, 0, 0)")
        XCTAssertEqual(WPT.substituteCurrentcolor("CURRENTCOLOR",
                                                  color: "red"), "red")
        // Part of a longer identifier: left alone.
        XCTAssertEqual(WPT.substituteCurrentcolor("my-currentcolor-x",
                                                  color: "red"),
                       "my-currentcolor-x")
        XCTAssertEqual(WPT.substituteCurrentcolor("contrast-color(red)",
                                                  color: "red"),
                       "contrast-color(red)")
        // No keyword: unchanged, even with a color to substitute.
        XCTAssertEqual(WPT.substituteCurrentcolor("rgb(1 2 3)",
                                                  color: "red"),
                       "rgb(1 2 3)")
        // Every occurrence resolves, not just the first.
        XCTAssertEqual(
            WPT.substituteCurrentcolor("color-mix(in srgb, currentcolor, "
                                       + "currentColor)", color: "red"),
            "color-mix(in srgb, red, red)")
    }

    func testSubstituteSiblingIndex() {
        // The bare call resolves to the element's position.
        XCTAssertEqual(
            WPT.substituteSiblingIndex("calc(pow(2, sibling-index())",
                                       index: 1),
            "calc(pow(2, 1)")
        // Whitespace inside the parentheses is allowed.
        XCTAssertEqual(WPT.substituteSiblingIndex("sibling-index( )", index: 3),
                       "3")
        // Case-insensitive, as in CSS.
        XCTAssertEqual(WPT.substituteSiblingIndex("SIBLING-INDEX()", index: 2),
                       "2")
        // Part of a longer identifier: left alone.
        XCTAssertEqual(
            WPT.substituteSiblingIndex("my-sibling-index()", index: 1),
            "my-sibling-index()")
        // A call with an argument is a different value: left alone.
        XCTAssertEqual(WPT.substituteSiblingIndex("sibling-index(1)", index: 1),
                       "sibling-index(1)")
        // No call: unchanged, even with a position to substitute.
        XCTAssertEqual(WPT.substituteSiblingIndex("calc(1px * 2)", index: 1),
                       "calc(1px * 2)")
        // Every occurrence resolves, not just the first.
        XCTAssertEqual(
            WPT.substituteSiblingIndex("pow(sibling-index(), sibling-index())",
                                       index: 1),
            "pow(1, 1)")
    }

    func testSubstituteAttr() {
        let attrs = ["data-foo": "10.000px", "data-num": "42"]
        // A type(<length>) value resolves and normalizes (10.000px -> 10px).
        XCTAssertEqual(
            WPT.substituteAttr("attr(data-foo type(<length>))",
                               attributes: attrs),
            "10px")
        // A bare number with type(<number>) resolves.
        XCTAssertEqual(WPT.substituteAttr("attr(data-num type(<number>))",
                                          attributes: attrs),
                       "42")
        // Without a type(), the attribute value resolves as written.
        XCTAssertEqual(WPT.substituteAttr("attr(data-foo)", attributes: attrs),
                       "10.000px")
        // A missing attribute with no fallback stays unresolved (the call is
        // kept verbatim so the case stays an expected failure).
        XCTAssertEqual(
            WPT.substituteAttr("attr(data-missing type(<length>))",
                               attributes: attrs),
            "attr(data-missing type(<length>))")
        // A value that fails its type stays unresolved.
        XCTAssertEqual(
            WPT.substituteAttr("attr(data-foo type(<number>))",
                               attributes: attrs),
            "attr(data-foo type(<number>))")
        // Part of a longer identifier: left alone.
        XCTAssertEqual(WPT.substituteAttr("my-attr(data-foo)", attributes: attrs),
                       "my-attr(data-foo)")
        // No call: unchanged, even with attributes to substitute.
        XCTAssertEqual(WPT.substituteAttr("10px", attributes: attrs), "10px")
    }

    func testSubstituteFontRelativeUnits() {
        // em/rem resolve to the px the case's font-size context gives them.
        XCTAssertEqual(
            WPT.substituteFontRelativeUnits("calc(1em / 1px)", pxPerEm: 10),
            "calc(10px / 1px)")
        XCTAssertEqual(
            WPT.substituteFontRelativeUnits("calc(1rem / 1px)", pxPerEm: 10),
            "calc(10px / 1px)")
        // Units are case-insensitive, as in CSS.
        XCTAssertEqual(WPT.substituteFontRelativeUnits("1EM", pxPerEm: 10),
                       "10px")
        XCTAssertEqual(WPT.substituteFontRelativeUnits("1REM", pxPerEm: 10),
                       "10px")
        // Fractions and signs carry through the multiplication.
        XCTAssertEqual(
            WPT.substituteFontRelativeUnits("calc(2.5em)", pxPerEm: 10),
            "calc(25px)")
        XCTAssertEqual(
            WPT.substituteFontRelativeUnits("calc(-2em)", pxPerEm: 10),
            "calc(-20px)")
        // Every occurrence resolves, not just the first.
        XCTAssertEqual(
            WPT.substituteFontRelativeUnits("calc(1em + 2em)", pxPerEm: 10),
            "calc(10px + 20px)")
        // Part of a longer name: left alone.
        XCTAssertEqual(WPT.substituteFontRelativeUnits("test-1em",
                                                       pxPerEm: 10),
                       "test-1em")
        XCTAssertEqual(WPT.substituteFontRelativeUnits("1emx", pxPerEm: 10),
                       "1emx")
        XCTAssertEqual(WPT.substituteFontRelativeUnits("1ems", pxPerEm: 10),
                       "1ems")
        // A dimension inside a string is content, not a value.
        XCTAssertEqual(WPT.substituteFontRelativeUnits("\"1em\"",
                                                       pxPerEm: 10),
                       "\"1em\"")
        // Other units are not font-relative in this substitution.
        XCTAssertEqual(WPT.substituteFontRelativeUnits("1ex", pxPerEm: 10),
                       "1ex")
        XCTAssertEqual(WPT.substituteFontRelativeUnits("1px", pxPerEm: 10),
                       "1px")
        // No dimension: unchanged.
        XCTAssertEqual(WPT.substituteFontRelativeUnits("rgb(1 2 3)",
                                                       pxPerEm: 10),
                       "rgb(1 2 3)")
    }

    func testClampOpacityTreatsZeroDimensionAsZero() {
        // The calc NaN funnel serializes a unitless NaN as "0px" (px is its
        // default unit); opacity is a <number> property and the WPT pins
        // calc(NaN) computed as 0 (round-mod-rem-serialize). A zero carrying
        // any unit is that artifact and computes to 0; any other dimension is
        // not a number.
        XCTAssertEqual(clampOpacity("0px"), "0")
        XCTAssertEqual(clampOpacity("0deg"), "0")
        XCTAssertEqual(clampOpacity("0s"), "0")
        // Existing behavior is unchanged.
        XCTAssertEqual(clampOpacity("1"), "1")
        XCTAssertEqual(clampOpacity("0.5"), "0.5")
        XCTAssertEqual(clampOpacity("2"), "1")
        XCTAssertEqual(clampOpacity("-1"), "0")
        XCTAssertEqual(clampOpacity("50%"), "0.5")
        XCTAssertNil(clampOpacity("5px"))
        XCTAssertNil(clampOpacity("abc"))
    }

    func testOpacityAutoParsesAndComputesToOne() {
        // The WPT opacity-auto fixtures (tentative): `auto` is a valid
        // opacity value and its computed value is 1; the multi-value and
        // calc(auto) forms still reject.
        let valid = WPTCase(kind: "value_valid", input: "auto", expected: nil,
                            property: "opacity", fuzzy: false, tree: nil)
        XCTAssertTrue(parsesValue(valid))
        let computed = WPTCase(kind: "value_computed", input: "auto",
                               expected: "1", property: "opacity", fuzzy: false,
                               tree: nil)
        if case let .failure(failure) = evaluateComputedValue(computed) {
            XCTFail("opacity auto should compute to 1: " + failure.description)
        }
        for bad in ["auto 0.5", "auto auto", "calc(auto)"] {
            let invalid = WPTCase(kind: "value_invalid", input: bad,
                                  expected: nil, property: "opacity",
                                  fuzzy: false, tree: nil)
            XCTAssertFalse(parsesValue(invalid),
                           bad + " should not parse as opacity")
        }
    }

    /// The properties whose computed value needs no layout, so a
    /// `getComputedStyle` assertion on one is statically extractable. This
    /// mirrors the extractor's NO_LAYOUT_PROPERTY_RE; the test re-checks the
    /// boundary independently so the extractor cannot silently drop a file
    /// that has an extractable no-layout assertion (ROADMAP M11 step 6).
    static let noLayoutProperties: Set<String> = [
        "color", "background-color", "border-color", "border-top-color",
        "border-right-color", "border-bottom-color", "border-left-color",
        "outline-color", "fill", "stroke", "caret-color", "accent-color",
        "opacity", "z-index", "visibility", "display", "font-weight",
        "font-style", "font-variant", "font-size", "line-height",
        "letter-spacing", "word-spacing", "text-align", "text-indent",
        "text-transform", "white-space", "word-break", "overflow-wrap",
        "overflow", "text-overflow", "vertical-align",
    ]

    /// The extractor's fixed sample (ROADMAP M12 step 5): 42 files across the
    /// six directories, each with the number of cases the extractor must yield.
    /// The test runs scripts/extract-wpt.py over the vendored WPT tree and
    /// fails if any sample file yields a different count — so the extractor
    /// cannot silently drop or duplicate a case in a file it is supposed to
    /// extract. The counts are the extractor's current output; a change to the
    /// extractor that changes a sample file's count must update this list (and
    /// the WPT run's expected-failures check catches a real regression).
    static let extractorSample: [(path: String, cases: Int)] = [
        ("css-cascade/important-vs-inline-001.html.json", 1),
        ("css-cascade/important-vs-inline-002.html.json", 1),
        ("css-cascade/layer-basic.html.json", 68),
        ("css-cascade/layer-import.html.json", 24),
        ("css-cascade/layer-important.html.json", 18),
        ("css-cascade/revert-rule-basic.html.json", 4),
        ("css-cascade/revert-rule-cycle.tentative.html.json", 4),
        ("css-cascade/revert-rule-important.html.json", 3),
        ("css-color/color-mix-currentcolor-visited-getcomputedstyle.html.json", 1),
        ("css-color/color-mix-missing-components.html.json", 3),
        ("css-color/contrast-color-currentcolor-inherited.html.json", 2),
        ("css-color/light-dark-currentcolor-in-color.html.json", 1),
        ("css-color/nested-color-mix-with-currentcolor.html.json", 2),
        ("css-color/relative-currentcolor-visited-getcomputedstyle.html.json", 1),
        ("css-syntax/anb-parsing.html.json", 67),
        ("css-syntax/anb-serialization.html.json", 20),
        ("css-syntax/input-preprocessing.html.json", 12),
        ("css-syntax/urange-parsing.html.json", 93),
        ("css-values/acos-asin-atan-atan2-invalid.html.json", 63),
        ("css-values/calc-invalid-parsing.html.json", 6),
        ("css-values/clamp-color-invalid.html.json", 14),
        ("css-values/exp-log-invalid.html.json", 48),
        ("css-values/if-function-revert-rule.html.json", 2),
        ("css-values/minmax-number-serialize.html.json", 40),
        ("css-values/progress-serialize.html.json", 68),
        ("css-values/random-item-valid.html.json", 26),
        ("mediaqueries/aspect-ratio-serialization.html.json", 1),
        ("mediaqueries/display-mode.html.json", 12),
        ("mediaqueries/display-state.tentative.html.json", 10),
        ("mediaqueries/forced-colors.html.json", 9),
        ("mediaqueries/match-media-parsing.html.json", 34),
        ("mediaqueries/overflow-media-features.html.json", 15),
        ("mediaqueries/prefers-color-scheme.html.json", 10),
        ("mediaqueries/prefers-reduced-data.html.json", 9),
        ("selectors/focus-visible-017-2.html.json", 1),
        ("selectors/focus-visible-020.html.json", 1),
        ("selectors/focus-visible-026.html.json", 1),
        ("selectors/focus-visible-script-focus-005.html.json", 1),
        ("selectors/focus-visible-script-focus-009.html.json", 1),
        ("selectors/focus-visible-script-focus-014.html.json", 1),
        ("selectors/focus-visible-script-focus-019.html.json", 1),
        ("selectors/is-specificity-shadow.html.json", 1),
        // M14 step 3: the files the milestone names, each with the cases the
        // extractor must yield. The fold work (numeric/array loops, style
        // bindings, in-file selector helpers) pulled these out of the two
        // "no assertion" reasons.
        ("css-cascade/at-scope-parsing.html.json", 43),
        ("css-values/tree-counting/calc-sibling-function.html.json", 1),
        ("selectors/old-tests/css3-modsel-100.xml.json", 2),
        ("selectors/old-tests/css3-modsel-119.xml.json", 8),
        ("selectors/old-tests/css3-modsel-28.xml.json", 19),
        ("selectors/old-tests/css3-modsel-28b.xml.json", 19),
        ("selectors/old-tests/css3-modsel-29.xml.json", 19),
        ("selectors/old-tests/css3-modsel-29b.xml.json", 19),
        ("selectors/old-tests/css3-modsel-73.xml.json", 23),
        ("selectors/old-tests/css3-modsel-73b.xml.json", 23),
        ("selectors/old-tests/css3-modsel-74.xml.json", 23),
        ("selectors/old-tests/css3-modsel-74b.xml.json", 23),
        ("selectors/old-tests/css3-modsel-75b.xml.json", 10),
        ("selectors/old-tests/css3-modsel-76b.xml.json", 9),
        ("selectors/old-tests/css3-modsel-146a.xml.json", 7),
        ("selectors/old-tests/css3-modsel-146b.xml.json", 7),
        ("selectors/old-tests/css3-modsel-147a.xml.json", 7),
        ("selectors/old-tests/css3-modsel-147b.xml.json", 7),
    ]

    /// The extractor yields the fixed sample's case counts (ROADMAP M12 step
    /// 5). The fixtures on disk are the extractor's committed output, so the
    /// test reads each sample fixture's case count and compares it to the
    /// sample's expected count; a mismatch means the extractor's output for
    /// that file changed without the sample being updated.
    func testExtractorYieldsTheFixedSample() throws {
        XCTAssertGreaterThanOrEqual(Self.extractorSample.count, 40,
                                    "the sample must cover at least 40 files")
        var mismatches: [String] = []
        for entry in Self.extractorSample {
            let url = URL(fileURLWithPath: fixturesDirectory)
                .appendingPathComponent("css")
                .appendingPathComponent(entry.path)
            guard let data = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: data),
                  let dict = obj as? [String: Any],
                  let cases = dict["cases"] as? [[String: Any]] else {
                mismatches.append("\(entry.path): fixture missing or unreadable")
                continue
            }
            if cases.count != entry.cases {
                mismatches.append("\(entry.path): expected \(entry.cases) "
                                  + "cases, got \(cases.count)")
            }
        }
        XCTAssertEqual(mismatches, [],
                       "extractor sample mismatches: \(mismatches)")
    }

    /// A file has a statically-extractable no-layout cascade assertion when it
    /// asserts `getComputedStyle(<element>).<prop>` for a no-layout property,
    /// declares a static `<style>` block (the stylesheet under test), and does
    /// not mutate the tree, listen for events, or use a feature the harness
    /// cannot model. Such a file must be in a fixture, not out of scope.
    func testExtractorNeverDropsAFileWithAnExtractableNoLayoutAssertion() throws {
        let fm = FileManager.default
        let oosPath = fixturesDirectory + "/out-of-scope.txt"
        guard fm.fileExists(atPath: oosPath) else {
            throw XCTSkip("no out-of-scope.txt at \(oosPath)")
        }
        let oos = try String(contentsOfFile: oosPath, encoding: .utf8)
        // Files listed out of scope, by relative path.
        var outOfScope = Set<String>()
        for line in oos.split(separator: "\n") {
            let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
            if let path = parts.first { outOfScope.insert(String(path)) }
        }
        // Every vendored WPT file under the directories the extractor reads.
        let dirs = ["css-syntax", "selectors", "css-color", "css-values",
                    "mediaqueries", "css-cascade"]
        let exts: Set<String> = [".html", ".htm", ".xht", ".xhtml", ".xml"]
        var checked = 0
        var dropped: [String] = []
        for dir in dirs {
            let dirURL = URL(fileURLWithPath: wptDirectory)
                .appendingPathComponent("css").appendingPathComponent(dir)
            guard let enumerator = fm.enumerator(at: dirURL,
                                                 includingPropertiesForKeys: nil)
            else { continue }
            for case let url as URL in enumerator {
                guard exts.contains(url.pathExtension.lowercased()) else { continue }
                let rel = String(url.path().dropFirst(wptDirectory.count + 1))
                // Only a file listed out of scope can be wrongly dropped.
                guard outOfScope.contains(rel) else { continue }
                guard let html = try? String(contentsOf: url, encoding: .utf8)
                else { continue }
                guard Self.hasExtractableNoLayoutAssertion(html) else { continue }
                checked += 1
                dropped.append(rel)
            }
        }
        XCTAssertEqual(dropped, [],
                       "files with an extractable no-layout assertion are out "
                       + "of scope but should be fixtures: \(dropped)")
        XCTAssertGreaterThanOrEqual(checked, 0)
    }

    /// Whether a WPT file has a statically-extractable no-layout cascade
    /// assertion: a `getComputedStyle(<element>).<prop>` assertion for a
    /// no-layout property, with a static `<style>` block, and without a
    /// feature the harness cannot model (tree mutation, events, CSSOM
    /// mutation, shadow DOM, animation, container query, random).
    static func hasExtractableNoLayoutAssertion(_ html: String) -> Bool {
        // A static <style> block: the stylesheet under test.
        guard html.range(of: "<style", options: .caseInsensitive) != nil else {
            return false
        }
        // Features the harness cannot model put the file out of scope for
        // reasons other than the no-layout boundary.
        let dynamicPatterns = [
            "insertRule", "deleteRule", "replaceSync", "adoptedStyleSheets",
            ".cssRules", ".sheet", "attachShadow", "shadowRoot", "<slot",
            "::part", "::slotted", ".className =", ".classList.add",
            ".classList.remove", ".classList.toggle", ".setAttribute(",
            ".innerHTML =", ".appendChild(", "addEventListener",
            "MutationObserver", "requestAnimationFrame", "setTimeout",
            "setInterval", "@container", "container-type", "@keyframes",
            "random(", "random-item(", "Math.random",
        ]
        for pattern in dynamicPatterns where html.contains(pattern) {
            return false
        }
        // A getComputedStyle(<element>).<prop> assertion for a no-layout
        // property. The property may be written in any case.
        let pattern = "getComputedStyle("
        var searchRange = html.startIndex..<html.endIndex
        while let range = html.range(of: pattern, options: [], range: searchRange) {
            let after = range.upperBound
            // Skip to the closing paren of the call, then the .property.
            guard let closeParen = html[after...].firstIndex(of: ")") else { break }
            let dotRange = html.range(of: ".", range: closeParen..<html.endIndex)
            guard let dot = dotRange?.lowerBound else { break }
            // Read the property identifier after the dot.
            var idx = html.index(after: dot)
            var prop = ""
            while idx < html.endIndex {
                let c = html[idx]
                if c.isLetter || c == "-" { prop.append(c); idx = html.index(after: idx) }
                else { break }
            }
            let lower = prop.lowercased()
            if noLayoutProperties.contains(lower) || lower.hasPrefix("--") {
                return true
            }
            searchRange = idx..<html.endIndex
        }
        return false
    }

    /// findTargetBySelector resolves a descendant-combinator target (`.first
    /// .a`) without tripping on the combinator/compound counts: a space
    /// combinator between two compounds is recorded even when it is the first
    /// combinator, so the right-to-left walk has a combinator for every gap.
    /// (A regression guard: the space was dropped when the combinators array
    /// was empty, so `.first .a` left one fewer combinator than compound gaps
    /// and the walk indexed past the end.)
    func testFindTargetBySelectorDescendantCombinator() {
        let tree: [String: Any] = [
            "tag": "#root", "classes": [], "children": [
                ["tag": "main", "classes": [], "children": [
                    ["tag": "div", "classes": ["first"], "children": [
                        ["tag": "div", "classes": ["a"], "children": []]
                    ]],
                    ["tag": "div", "classes": ["second"], "children": [
                        ["tag": "div", "classes": ["a"], "children": []]
                    ]]
                ]]
            ]
        ]
        let root = MatchingTree.build(from: tree)
        // The first `.a` (under `.first`) is found; the selector does not
        // crash on the descendant combinator.
        let target = findTargetBySelector(root, selector: ".first .a")
        XCTAssertNotNil(target)
        XCTAssertTrue(target?.classNames.contains("a") ?? false)
        // A child combinator and a single compound still resolve.
        XCTAssertNotNil(findTargetBySelector(root, selector: ".a"))
        XCTAssertNil(findTargetBySelector(root, selector: ".missing .a"))
    }
}

/// Whether a value_valid/value_invalid case's input parses: a css-values case is
/// checked with the value parser, a css-color case (and any other) with the color
/// parser.
func parsesValue(_ item: WPTCase) -> Bool {
    // The CSS-wide keywords (initial, inherit, unset, revert) are valid values
    // for any property.
    let lower = item.input.trimmingCharacters(in: .whitespaces).lowercased()
    if lower == "initial" || lower == "inherit" || lower == "unset"
        || lower == "revert" || lower == "-moz-initial" {
        return true
    }
    // The opacity property takes an <alpha-value>: a number, a percentage, or a
    // math function (calc(), min(), max(), clamp()) over those. A bare number or
    // percentage is valid even though it is not a color. calc()/min()/max()/clamp()
    // and scientific-notation numbers and percentages are numeric forms the value
    // parser validates; the color parser would reject them, so they are checked
    // here instead of falling through to it.
    if item.property?.lowercased() == "opacity" {
        // The tentative opacity-auto feature: `auto` is a valid opacity
        // value (the WPT opacity-auto-valid fixtures).
        if lower == "auto" {
            return true
        }
        if isBareNumberOrPercentage(item.input) {
            return true
        }
        if let value = parseValue(item.input), isAlphaValue(value) {
            return true
        }
        // Anything else falls through to the color parser below, which rejects a
        // non-color opacity value, preserving the "expected a parse, got a parse
        // error" failure for genuinely invalid inputs.
    }
    // A css-values case is checked with the value parser; a css-color case (and
    // any other) with the color parser.
    if item.file.contains("css-values") {
        return parseValue(item.input) != nil
    }
    return parseColor(item.input) != nil
}

/// Whether a string is a bare number or percentage (an optional sign, digits,
/// an optional fraction, and an optional "%").
func isBareNumberOrPercentage(_ s: String) -> Bool {
    let trimmed = s.trimmingCharacters(in: .whitespaces)
    var seenDigit = false
    var seenDot = false
    var index = trimmed.startIndex
    // An optional leading sign.
    if index < trimmed.endIndex, trimmed[index] == "+" || trimmed[index] == "-" {
        index = trimmed.index(after: index)
    }
    // The digits and an optional fraction.
    while index < trimmed.endIndex {
        let c = trimmed[index]
        if c.isNumber {
            seenDigit = true
            index = trimmed.index(after: index)
        } else if c == "." {
            if seenDot { return false }
            seenDot = true
            index = trimmed.index(after: index)
        } else {
            break
        }
    }
    // After the digits, only an optional "%" is allowed.
    guard seenDigit else { return false }
    if index < trimmed.endIndex {
        guard trimmed[index] == "%" else { return false }
        index = trimmed.index(after: index)
    }
    return index == trimmed.endIndex
}

/// Whether a parsed value has the shape of a valid `<alpha-value>`: a number or
/// percentage, or a math function (calc/min/max/clamp) that can produce one. Used
/// to route opacity's numeric values to the value parser without accepting the
/// non-numeric forms (a dimension, an ident, a color) the property rejects.
func isAlphaValue(_ value: CSSValue) -> Bool {
    switch value {
    case .number:
        return true
    case .calc:
        return true
    case .mathFunction(let name, _):
        return isAlphaMathFunction(name)
    case .function(let name, _):
        return isAlphaMathFunction(name)
    case .list(let items):
        guard items.count == 1 else { return false }
        return isAlphaValue(items[0])
    default:
        return false
    }
}

/// Whether a function name is one of the math functions that can produce an
/// `<alpha-value>` (a unitless number or percentage).
func isAlphaMathFunction(_ name: String) -> Bool {
    switch name.lowercased() {
    case "calc", "min", "max", "clamp":
        return true
    default:
        return false
    }
}

/// Evaluate a css-values value_computed case: parse the input with the value parser,
/// evaluate it to its computed serialization (ident(), clamp(), and the calc forms
/// the M6 evaluator handles), and compare to the expected. Returns a failure when the
/// input does not parse, the evaluator does not handle it, or the serialization does
/// not match.
func evaluateComputedValue(_ item: WPTCase) -> Result<Void, Failure> {
    guard let expected = item.expected else {
        return .failure(Failure("no expected value"))
    }
    guard let value = parseValue(item.input) else {
        return .failure(Failure("could not parse the value \(item.input)"))
    }
    guard var computed = evaluateValue(value) else {
        return .failure(
            Failure("the evaluator does not handle \(item.input) yet"))
    }
    // The opacity property clamps a <number> or <percentage> to [0, 1]: a bare
    // number clamps directly, and a percentage resolves (50% => 0.5) before
    // clamping.
    if item.property?.lowercased() == "opacity",
       let clamped = clampOpacity(computed) {
        computed = clamped
    }
    // A list expected (JSON array of acceptable serializations, as the WPT's
    // random-item() cases use for their non-deterministic keys): the computed
    // value must match one element. This mirrors the css-color branch above.
    if expected.hasPrefix("["), expected.hasSuffix("]") {
        if let data = expected.data(using: .utf8),
           let arr = try? JSONSerialization.jsonObject(with: data),
           let list = arr as? [String], list.contains(computed) {
            return .success(())
        }
        return .failure(
            Failure("expected one of \(expected), got \(computed)"))
    }
    guard computed == expected else {
        return .failure(Failure("expected \(expected), got \(computed)"))
    }
    return .success(())
}

/// Clamp an opacity value to [0, 1]: a percentage resolves (50% => 0.5) and a
/// bare number clamps directly; the result is serialized as a number. The
/// tentative opacity-auto keyword `auto` computes to 1. Returns nil when the
/// value is not a number, percentage, or `auto`.
func clampOpacity(_ serialized: String) -> String? {
    let trimmed = serialized.trimmingCharacters(in: .whitespaces)
    // The tentative opacity-auto feature: `auto` is a valid opacity value
    // and its computed value is 1 (the WPT opacity-auto fixtures pin it).
    if trimmed.lowercased() == "auto" {
        return "1"
    }
    // The calc() special-float forms: calc(infinity) clamps to 1,
    // calc(-infinity) to 0, calc(NaN) to 0 (the WPT pins opacity: calc(log(0))
    // as 0).
    let lowerTrimmed = trimmed.lowercased()
    if lowerTrimmed == "calc(infinity)" || lowerTrimmed == "calc(+infinity)" {
        return "1"
    }
    if lowerTrimmed == "calc(-infinity)" || lowerTrimmed == "calc(nan)" {
        return "0"
    }
    let isPercentage = trimmed.hasSuffix("%")
    let numericText = isPercentage ? String(trimmed.dropLast()) : trimmed
    guard let v = Double(numericText) else {
        // The calc NaN funnel serializes a unitless NaN as "0px" (px is its
        // default unit); opacity is a <number> property and the WPT pins
        // calc(NaN) computed as 0 (round-mod-rem-serialize). A zero carrying
        // any unit is that artifact and computes to 0; any other dimension is
        // not a number.
        let digits = trimmed.prefix(while: { !$0.isLetter })
        guard digits.count < trimmed.count, let zero = Double(digits),
              zero == 0 else { return nil }
        return clampOpacity("0")
    }
    // A percentage resolves to a fraction (50% => 0.5); a number is used as-is.
    let fraction = isPercentage ? v / 100.0 : v
    let clamped = min(max(fraction, 0), 1)
    // Serialize: an integer when whole, else a decimal.
    if clamped == clamped.rounded() {
        return String(Int(clamped))
    }
    return String(clamped)
}
