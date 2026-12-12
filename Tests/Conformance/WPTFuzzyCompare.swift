/// The WPT's fuzzy color comparison, ported from
/// `css/support/color-testcommon.js` (`fuzzy_compare_colors`). The harness
/// uses it for the cases the WPT marks fuzzy, so a computed serialization
/// that differs from the expected only in rounding passes exactly the way
/// it passes in a browser.
///
/// The comparison is on the serialization strings, not on parsed colors:
/// the numbers in both strings must agree within epsilon, and the strings
/// with every digit and period removed (the color space, function, and
/// format) must be identical.

/// Parse the leading number of a segment the way JavaScript's `parseFloat`
/// does: an optional sign, digits, an optional fraction, and an optional
/// exponent. Returns nil when the segment does not start with a number.
func wptParseFloat(_ s: Substring) -> Double? {
    var i = s.startIndex
    while i < s.endIndex, s[i] == " " || s[i] == "\t" || s[i] == "\n" || s[i] == "\r" {
        i = s.index(after: i)
    }
    if i < s.endIndex, s[i] == "+" || s[i] == "-" {
        i = s.index(after: i)
    }
    var sawDigit = false
    while i < s.endIndex, s[i].isASCII, ("0"..."9").contains(s[i]) {
        i = s.index(after: i)
        sawDigit = true
    }
    if i < s.endIndex, s[i] == "." {
        i = s.index(after: i)
        while i < s.endIndex, s[i].isASCII, ("0"..."9").contains(s[i]) {
            i = s.index(after: i)
            sawDigit = true
        }
    }
    guard sawDigit else { return nil }
    var mantissa = String(s[..<i])
    if i < s.endIndex, s[i] == "e" || s[i] == "E" {
        var j = s.index(after: i)
        if j < s.endIndex, s[j] == "+" || s[j] == "-" {
            j = s.index(after: j)
        }
        var expDigits = false
        while j < s.endIndex, s[j].isASCII, ("0"..."9").contains(s[j]) {
            j = s.index(after: j)
            expDigits = true
        }
        if expDigits {
            mantissa += String(s[i..<j])
        }
    }
    return Double(mantissa)
}

/// Every number in a serialization, in order: the string split on spaces,
/// parentheses, and commas (the WPT's `colorElementDividers`), each segment
/// parsed as a leading number, and the segments without one skipped.
func wptNumbers(_ s: String) -> [Double] {
    var result: [Double] = []
    for element in s.split(whereSeparator: { $0 == " " || $0 == "(" || $0 == "," }) {
        if let v = wptParseFloat(element) {
            result.append(v)
        }
    }
    return result
}

/// A serialization with every digit and period removed: the color space,
/// function name, and format the WPT compares exactly.
func wptNonNumbers(_ s: String) -> String {
    String(s.filter { c in !(("0"..."9").contains(c) || c == ".") })
}

/// Whether two color serializations match under the WPT's fuzzy comparison:
/// the same count of numbers, each pair within epsilon (the WPT's default
/// is 0.01), and the same format.
func wptFuzzyColorEqual(_ got: String, _ expected: String, epsilon: Double = 0.01) -> Bool {
    let gotNumbers = wptNumbers(got)
    let expectedNumbers = wptNumbers(expected)
    guard gotNumbers.count == expectedNumbers.count else { return false }
    for (a, b) in zip(gotNumbers, expectedNumbers) where abs(a - b) > epsilon {
        return false
    }
    return wptNonNumbers(got) == wptNonNumbers(expected)
}