// The An+B microsyntax (Syntax §6) and its serialization (§9.1).
//
// <a-n-plus-b> = odd | even | <integer> | <n-dimension> | '+'? n | -n
//   | <ndashdigit-dimension> | '+'? <ndashdigit-ident> | <dashndashdigit-ident>
//   | <n-dimension> <signed-integer> | '+'? n <signed-integer>
//   | -n <signed-integer> | <ndash-dimension> <signless-integer>
//   | '+'? n- <signless-integer> | -n- <signless-integer>
//   | <n-dimension> ['+' | '-'] <signless-integer>
//   | '+'? n ['+' | '-'] <signless-integer>
//   | -n ['+' | '-'] <signless-integer>
//
// The tokenizer produces "n" as .ident("n"), "5n" as a dimension with unit
// "n", "-n" as .ident("-n"), "n-5" as .ident("n-5"), and so on. This parser
// works on those tokens directly.

/// An <a-n-plus-b> value: an integer step A and offset B.
public struct ANPlusB: Sendable, Equatable, Hashable {
    public var a: Int
    public var b: Int

    public init(a: Int, b: Int) {
        self.a = a
        self.b = b
    }

    /// Serialize per Syntax §9.1.
    ///
    /// If A is zero, return the serialization of B. Otherwise build the
    /// string: A is 1 -> "n", A is -1 -> "-n", else serialize A + "n".
    /// Then if B > 0 append "+" + B, if B < 0 append B (already has "-").
    public var serialized: String {
        if a == 0 {
            return String(b)
        }
        var result = ""
        if a == 1 {
            result = "n"
        } else if a == -1 {
            result = "-n"
        } else {
            result = String(a) + "n"
        }
        if b > 0 {
            result += "+" + String(b)
        } else if b < 0 {
            result += String(b)
        }
        return result
    }
}

/// Parse an <a-n-plus-b> from a token list (Syntax §6.2).
///
/// Returns nil if the tokens do not match the grammar. Whitespace between
/// tokens is ignored, except that a `+` immediately before an `n` ident must
/// have no whitespace (the WPT tests this with "+ n" expecting a parse
/// error). The `tokens` slice must contain only the tokens of the An+B value.
public func parseANPlusB(_ tokens: [Token]) -> ANPlusB? {
    // Keep whitespace tokens but remember their positions, so the
    // "no whitespace before n" rule can be checked.
    let toks = tokens
    // Build a list of (token, index) for non-whitespace tokens, and record
    // whether any whitespace immediately precedes each non-whitespace token.
    var nonWS: [(token: Token, precededByWS: Bool)] = []
    var lastWasWS = false
    for t in toks {
        if t == .whitespace {
            lastWasWS = true
            continue
        }
        nonWS.append((t, lastWasWS))
        lastWasWS = false
    }
    guard !nonWS.isEmpty else { return nil }

    // Helper: integer token value and sign.
    func integerToken(_ t: Token) -> (value: Int, sign: Sign?)? {
        guard case .number(_, let dbl, .integer, let sign) = t else { return nil }
        return (Int(dbl), sign)
    }
    // Helper: dimension with integer type and the given unit (case-insensitive).
    func intDimension(_ t: Token, unit: String) -> Int? {
        guard case .dimension(_, let dbl, .integer, _, let u) = t,
              u.lowercased() == unit.lowercased() else { return nil }
        return Int(dbl)
    }
    // Helper: ident matching "n-<digits>" (case-insensitive), returns digits.
    func ndashdigitIdent(_ t: Token) -> Int? {
        guard case .ident(let s) = t else { return nil }
        let lower = s.lowercased()
        guard lower.hasPrefix("n-"), lower.count > 2 else { return nil }
        let digits = lower.dropFirst(2)
        guard digits.allSatisfy({ $0.isNumber }) else { return nil }
        return Int(digits)
    }
    // Helper: ident matching "-n-<digits>" (case-insensitive), returns digits.
    func dashndashdigitIdent(_ t: Token) -> Int? {
        guard case .ident(let s) = t else { return nil }
        let lower = s.lowercased()
        guard lower.hasPrefix("-n-"), lower.count > 3 else { return nil }
        let digits = lower.dropFirst(3)
        guard digits.allSatisfy({ $0.isNumber }) else { return nil }
        return Int(digits)
    }
    // Helper: ident "n-" (the <ndash-dimension> unit as a bare ident).
    func isNdashIdent(_ t: Token) -> Bool {
        guard case .ident(let s) = t else { return false }
        return s.lowercased() == "n-"
    }
    // Helper: ident "-n-" (the <ndash-dimension> with a leading minus).
    func isDashNdashIdent(_ t: Token) -> Bool {
        guard case .ident(let s) = t else { return false }
        return s.lowercased() == "-n-"
    }

    var idx = 0

    // odd | even
    if case .ident(let s) = nonWS[0].token {
        let lower = s.lowercased()
        if lower == "odd" { return ANPlusB(a: 2, b: 1) }
        if lower == "even" { return ANPlusB(a: 2, b: 0) }
        if nonWS.count == 1 {
            // Could be a bare integer or an n-ident form.
        }
    }

    // <integer> as a single token: A=0, B=value.
    if nonWS.count == 1, let i = integerToken(nonWS[0].token) {
        return ANPlusB(a: 0, b: i.value)
    }

    // <n-dimension> as a single token: A=value, B=0.
    if nonWS.count == 1, let v = intDimension(nonWS[0].token, unit: "n") {
        return ANPlusB(a: v, b: 0)
    }

    // <ndashdigit-dimension> as a single token: "5n-5" -> A=5, B=-5.
    if nonWS.count == 1, case .dimension(_, let dbl, .integer, _, let u) = nonWS[0].token {
        let lower = u.lowercased()
        if lower.hasPrefix("n-"), lower.count > 2 {
            let digits = lower.dropFirst(2)
            if digits.allSatisfy({ $0.isNumber }), let b = Int(digits) {
                return ANPlusB(a: Int(dbl), b: -b)
            }
        }
    }

    // <ndashdigit-ident> as a single token: "n-5" -> A=1, B=-5.
    if nonWS.count == 1, let b = ndashdigitIdent(nonWS[0].token) {
        return ANPlusB(a: 1, b: -b)
    }

    // <dashndashdigit-ident> as a single token: "-n-5" -> A=-1, B=-5.
    if nonWS.count == 1, let b = dashndashdigitIdent(nonWS[0].token) {
        return ANPlusB(a: -1, b: -b)
    }

    // Now multi-token forms. The first token may be a "+" delim (for the
    // '+'? forms), or an n-ident, or a dimension, or a "-" delim.
    var a: Int? = nil
    var b: Int? = nil
    var consumedN = false

    // Optional leading "+" delim. The grammar's '+'? requires no whitespace
    // between the "+" and the n; if there is whitespace, it is a parse error.
    var explicitPlus = false
    if case .delim("+") = nonWS[0].token {
        // The next non-whitespace token must be an n-related token with no
        // whitespace between (the "†" rule).
        if nonWS.count < 2 { return nil }
        if nonWS[1].precededByWS { return nil }  // "+ n" -> parse error
        explicitPlus = true
        idx = 1
    }

    guard idx < nonWS.count else { return nil }
    let t0 = nonWS[idx].token

    // Try to consume the "n" part and determine A.
    // Forms: n (ident), 5n (dimension), -n (ident), 5n- (dimension unit "n-"),
    //        n-5 (ident), -n-5 (ident), +n (delim+ident), etc.
    if case .ident(let s) = t0 {
        let lower = s.lowercased()
        if lower == "n" {
            a = explicitPlus ? 1 : 1
            consumedN = true
            idx += 1
        } else if lower == "-n" {
            // "-n" form: A=-1. The leading "-" is part of the ident.
            a = -1
            consumedN = true
            idx += 1
        } else if let bd = ndashdigitIdent(t0) {
            // "n-5" form: A=1, B=-5.
            a = explicitPlus ? 1 : 1
            b = -bd
            consumedN = true
            idx += 1
        } else if let bd = dashndashdigitIdent(t0) {
            // "-n-5" form: A=-1, B=-5.
            a = -1
            b = -bd
            consumedN = true
            idx += 1
        } else if isNdashIdent(t0) {
            // "n-" ident (the <ndash-dimension> unit as a bare ident):
            // needs a signless integer B after it, negated.
            a = explicitPlus ? 1 : 1
            consumedN = true
            idx += 1
            guard idx < nonWS.count else { return nil }
            guard let i = integerToken(nonWS[idx].token), i.sign == nil else {
                return nil
            }
            b = -i.value
            idx += 1
        } else if isDashNdashIdent(t0) {
            // "-n-" ident: A=-1, needs a signless integer B after it.
            a = -1
            consumedN = true
            idx += 1
            guard idx < nonWS.count else { return nil }
            guard let i = integerToken(nonWS[idx].token), i.sign == nil else {
                return nil
            }
            b = -i.value
            idx += 1
        } else {
            return nil
        }
    } else if let v = intDimension(t0, unit: "n") {
        // "5n" dimension: A=5 (or with explicit +, still 5).
        a = explicitPlus ? v : v
        consumedN = true
        idx += 1
    } else if case .dimension(_, let dbl, .integer, _, let u) = t0 {
        let lower = u.lowercased()
        if lower == "n-" {
            // "5n-" dimension (ndash-dimension): needs a signless integer B.
            a = explicitPlus ? Int(dbl) : Int(dbl)
            consumedN = true
            idx += 1
            // Next: a signless integer (the B), negated.
            guard idx < nonWS.count else { return nil }
            guard let i = integerToken(nonWS[idx].token), i.sign == nil else {
                return nil
            }
            b = -i.value
            idx += 1
        } else if lower.hasPrefix("n-"), lower.count > 2 {
            // "5n-5" ndashdigit-dimension: A=5, B=-5.
            let digits = lower.dropFirst(2)
            if digits.allSatisfy({ $0.isNumber }), let bd = Int(digits) {
                a = explicitPlus ? Int(dbl) : Int(dbl)
                b = -bd
                consumedN = true
                idx += 1
            } else {
                return nil
            }
        } else {
            return nil
        }
    } else {
        return nil
    }

    guard consumedN, let aVal = a else { return nil }

    // If B is already determined (ndashdigit forms), check no extra tokens.
    if b != nil {
        guard idx == nonWS.count else { return nil }
        return ANPlusB(a: aVal, b: b!)
    }

    // Look for B: either a signless integer after a +/- delim, or a signed
    // integer directly.
    if idx < nonWS.count {
        let tNext = nonWS[idx].token
        // <n-dimension> ['+' | '-'] <signless-integer>
        if case .delim(let d) = tNext, d == "+" || d == "-" {
            idx += 1
            guard idx < nonWS.count else { return nil }
            guard let i = integerToken(nonWS[idx].token), i.sign == nil else {
                return nil
            }
            idx += 1
            b = (d == "-") ? -i.value : i.value
        }
        // <n-dimension> <signed-integer>
        else if let i = integerToken(tNext), i.sign != nil {
            idx += 1
            b = i.value
        } else {
            return nil
        }
    } else {
        // No B token: B = 0.
        b = 0
    }

    guard idx == nonWS.count else { return nil }
    return ANPlusB(a: aVal, b: b!)
}