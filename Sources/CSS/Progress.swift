// progress() (CSS Values 5): the progress of a value across a range,
// (value - start) / (end - start), clamped to [0, 1] unless the optional
// no-clamp keyword is given. The three arguments must share one type family:
// a number, an angle (deg, grad, rad, turn), or a length (percentages and
// lengths are interchangeable, and em/rem resolve to px first). A NaN
// argument makes the result 0, and a zero-length range gives 0 at the start
// and an unclamped infinity beyond it. progress() lives in its own file
// because Value.swift is already far past the per-file guideline; it follows
// the calc-mix pattern: evaluateProgress is the top-level entry, and
// parseProgress is the nested form that calc() and the other math functions
// parse into.

/// Evaluate progress()'s argument text to its computed number. The argument
/// list is re-tokenized and flattened so progress() parses the same way
/// wherever it appears. progress() always produces a unitless number, so a
/// unit outside the families it accepts (number, angle, or length) is
/// invalid. Returns nil when the arguments are invalid or use an unsupported
/// form.
func evaluateProgress(_ argsText: String) -> String? {
    let values = parseComponentValueList(argsText)
    var tokens: [Token] = []
    flattenComponentValues(values, into: &tokens)
    var parser = CalcParser(tokens: tokens)
    guard let (value, unit) = parser.parseProgress(consumeCloseParen: false),
          parser.isAtEnd, unit.isEmpty else {
        return nil
    }
    return numberText(value, sign: nil) + unit
}

extension CalcParser {
    /// Parse progress()'s arguments: an optional no-clamp keyword followed by
    /// three expressions separated by commas. Returns the progress as a
    /// (value, unit) pair — the unit is always empty, progress() is a number
    /// — or nil when the syntax is wrong or the arguments do not share one
    /// type family.
    mutating func parseProgress(consumeCloseParen: Bool) -> (Double, String)? {
        skipWhitespace()
        var noClamp = false
        if case .ident(let name)? = peek(), name.lowercased() == "no-clamp" {
            noClamp = true
            advance()
            skipWhitespace()
        }
        var args: [(Double, String)] = []
        for position in 0..<3 {
            if position > 0 {
                skipWhitespace()
                guard case .comma? = peek() else { return nil }
                advance()
                skipWhitespace()
            }
            guard let arg = parseExpression() else { return nil }
            args.append(arg)
        }
        if consumeCloseParen {
            skipWhitespace()
            guard case .closeParen? = peek() else { return nil }
            advance()
        }
        return applyProgress(args, noClamp: noClamp)
    }
}

/// Apply the progress formula to three already-parsed (value, unit)
/// arguments: (value - start) / (end - start), clamped to [0, 1] unless
/// noClamp. All three must resolve to the same type family (progressFamily);
/// angles convert to degrees first so mixed angle units compare. Returns nil
/// for a family mismatch or a unit progress() does not accept. A NaN argument
/// or a NaN result computes to 0, and a zero-length range gives 0 at the
/// start and an unclamped infinity beyond it.
func applyProgress(_ args: [(Double, String)], noClamp: Bool) -> (Double, String)? {
    guard args.count == 3 else { return nil }
    var family: String?
    var values: [Double] = []
    for (value, unit) in args {
        guard let argFamily = progressFamily(forValue: value, unit: unit) else {
            return nil
        }
        var converted = value
        if argFamily == "angle", let degrees = calcAngleToDegrees(value, unit) {
            converted = degrees
        }
        if let existing = family, existing != argFamily { return nil }
        family = argFamily
        values.append(converted)
    }
    let (value, start, end) = (values[0], values[1], values[2])
    if value.isNaN || start.isNaN || end.isNaN {
        // A NaN argument makes the result 0 (Values 4 §10.4).
        return (0, "")
    }
    if start == end {
        // A zero-length range: the value at the start is 0, and anything
        // beyond it is an unclamped infinity (clamped, it stays 0).
        if value == start { return (0, "") }
        if noClamp {
            return value > start ? (Double.infinity, "") : (-Double.infinity, "")
        }
        return (0, "")
    }
    let fraction = (value - start) / (end - start)
    if fraction.isNaN {
        // 0/0 or an infinite cancellation computes to 0.
        return (0, "")
    }
    if noClamp { return (fraction, "") }
    return (min(max(fraction, 0), 1), "")
}

/// The type family of a parsed (value, unit) pair: "number" when unitless,
/// "angle" for deg, grad, rad, and turn, and "length" for percentages and
/// lengths (em/rem already resolved to px). progress() accepts exactly these
/// three families; any other unit (a time, a frequency, an ident such as
/// none) is invalid, so this returns nil for them.
func progressFamily(forValue value: Double, unit: String) -> String? {
    if unit.isEmpty { return "number" }
    if calcAngleToDegrees(value, unit) != nil { return "angle" }
    if unit == "%" || dimensionCategory(unit) == "length-percentage" {
        return "length"
    }
    return nil
}

/// The type family of a progress() argument group, parsed the way the
/// evaluator parses it, or nil when the group is not a numeric expression or
/// uses a unit outside the accepted families. The validator uses this so the
/// parse-time and computed-value rules agree.
func progressTypeFamily(_ values: [ComponentValue]) -> String? {
    var tokens: [Token] = []
    flattenComponentValues(values, into: &tokens)
    var parser = CalcParser(tokens: tokens)
    guard let (value, unit) = parser.parseExpression(), parser.isAtEnd else {
        return nil
    }
    return progressFamily(forValue: value, unit: unit)
}

/// Whether a component value carries content; whitespace tokens do not. The
/// no-clamp keyword check and the empty-argument check use this predicate.
func isMeaningfulProgressValue(_ value: ComponentValue) -> Bool {
    if case .token(.whitespace) = value { return false }
    return true
}

/// Validate progress()'s three argument groups (the comma-split argument
/// list). The first group may carry a leading "no-clamp" keyword; the keyword
/// alone is not an argument. Every group must parse as a numeric expression,
/// and all three must resolve to the same type family (number, angle, or
/// length/percentage). Returns false when an argument is malformed or the
/// families do not match.
func validateProgress(groups: [[ComponentValue]]) -> Bool {
    guard groups.count == 3 else { return false }
    var argumentGroups = groups
    var first = argumentGroups[0]
    if let keywordIndex = first.firstIndex(where: { isMeaningfulProgressValue($0) }),
       case .token(.ident(let name)) = first[keywordIndex],
       name.lowercased() == "no-clamp" {
        // Strip the keyword; what follows must still be an argument.
        first = Array(first[(keywordIndex + 1)...])
        guard first.contains(where: isMeaningfulProgressValue) else { return false }
    }
    argumentGroups[0] = first
    var family: String?
    for group in argumentGroups {
        guard let groupFamily = progressTypeFamily(group) else { return false }
        if let existing = family, existing != groupFamily { return false }
        family = groupFamily
    }
    return true
}
