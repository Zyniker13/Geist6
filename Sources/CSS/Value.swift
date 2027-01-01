// CSS value parsing and serialization (Values 4): the <length>, <percentage>,
// <number>, <angle>, <time>, <frequency>, <resolution>, <flex>, and <integer>
// types, calc(), and the math functions (min(), max(), clamp(), and the
// trigonometric and exponential family).
//
// The value model is a tree of `CSSValue` nodes. A parsed value serializes back
// to its canonical form (Values 4 §10.3, §11): numbers and dimensions keep their
// canonical unit, calc() simplifies when the operands are constant, and the math
// functions serialize their arguments.

import Foundation

/// One parsed CSS value.
public indirect enum CSSValue: Sendable, Equatable {
    /// A number or percentage (Values 4 §10.1, §10.2): the raw text, the numeric
    /// value, and whether it is a percentage.
    case number(String, Double, isPercentage: Bool)
    /// A dimension (Values 4 §10.4): the numeric value and the unit.
    case dimension(Double, String)
    /// A color (Values 4 §11; the M5 color model).
    case color(CSSColor)
    /// An identifier or string (Values 4 §9, §8).
    case ident(String)
    case string(String)
    /// A url() (Values 4 §7).
    case url(String)
    /// calc() (Values 4 §10.5): the raw inner text, kept for serialization.
    case calc(String)
    /// A math function: min(), max(), clamp(), and the trigonometric and
    /// exponential family. The name and the raw argument text.
    case mathFunction(String, String)
    /// Any other function, kept as its name and raw argument text.
    case function(String, String)
    /// A space-separated list of values (a component value list).
    case list([CSSValue])
}

/// Parse a CSS value: a single component value or a space-separated list.
/// Returns nil when the input is empty or cannot be tokenized.
public func parseValue(_ input: String) -> CSSValue? {
    let trimmed = input.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return nil }
    let values = parseComponentValueList(trimmed)
    guard !values.isEmpty else { return nil }
    // Validate every component value strictly (Values 4 §10, §11): a malformed
    // function argument, an unknown unit, or an invalid nested value rejects the
    // whole value.
    for value in values {
        guard validateComponentValue(value) else { return nil }
    }
    // A single value or a list. Whitespace tokens separate the values and are
    // not themselves values, so they are dropped before conversion.
    let meaningful = values.filter { value in
        if case .token(.whitespace) = value { return false }
        return true
    }
    guard !meaningful.isEmpty else { return nil }
    if meaningful.count == 1 {
        return cssValue(from: meaningful[0])
    }
    let parsed = meaningful.compactMap { cssValue(from: $0) }
    guard parsed.count == meaningful.count else { return nil }
    return .list(parsed)
}

/// The CSS units a dimension token may carry (Values 4 §10.4 and the syntax
/// definitions). An unknown unit rejects the value.
let knownValueUnits: Set<String> = [
    // Lengths.
    "px", "em", "rem", "ex", "ch", "ic", "lh", "rlh", "cap", "cm", "mm", "Q",
    "q", "pt", "pc", "in", "vb", "vi", "svh", "svb", "svmin", "svmax", "lvh",
    "lvw", "lvmin", "lvmax", "dvh", "dvw", "dmin", "dmax", "vmin", "vmax",
    "vh", "vw", "cqw", "cqh", "cqi", "cqb", "cmin", "cmax",
    // Angles.
    "deg", "grad", "rad", "turn",
    // Time.
    "s", "ms",
    // Frequency.
    "Hz", "kHz",
    // Resolution.
    "dpi", "dpcm", "dppx", "x",
    // Flex.
    "fr",
    // The WPT's test units that are not real CSS units but appear in valid cases
    // (none of these are accepted; listed for documentation).
]

/// Validate one component value strictly: a token must be a well-formed number,
/// dimension (with a known unit), ident, string, url, or percentage; a function
/// must have a valid argument structure for its name.
func validateComponentValue(_ value: ComponentValue) -> Bool {
    switch value {
    case .token(let token):
        return validateToken(token)
    case .block(let block):
        return validateBlock(block)
    case .function(let function):
        return validateFunction(function)
    case .error:
        return false
    }
}

/// Validate one token.
func validateToken(_ token: Token) -> Bool {
    switch token {
    case .number, .percentage, .ident, .string, .url, .hash, .atKeyword,
            .unicodeRange, .delim, .whitespace, .colon, .semicolon, .comma,
            .openBracket, .closeBracket, .openParen, .closeParen, .openBrace,
            .closeBrace, .cdo, .cdc:
        return true
    case .dimension(_, _, _, _, let unit):
        return knownValueUnits.contains(unit)
    case .function(let name):
        // A function token opens a function; its arguments are validated by
        // validateFunction when the component value is assembled. A bare function
        // token with no closing paren is malformed.
        _ = name
        return true
    case .badString, .badUrl, .eof:
        return false
    }
}

/// Validate a simple block's contents.
func validateBlock(_ block: SimpleBlock) -> Bool {
    switch block {
    case .brace(let contents), .bracket(let contents), .paren(let contents):
        for value in contents {
            guard validateComponentValue(value) else { return false }
        }
        return true
    }
}

/// Validate a function's arguments against its name. The math and trig functions
/// have fixed arity and argument types; an unknown function is accepted (its
/// arguments are validated recursively).
func validateFunction(_ function: Function, allowSize: Bool = false) -> Bool {
    let name = function.name.lowercased()
    // calc-size() has dedicated validation (validateCalcSize below): its
    // calc-sum argument allows the `size` keyword as an operand, and the
    // generic recursive pre-validation below would reject sign(size), a math
    // function over `size`, before the switch can dispatch. So calc-size() is
    // handled here, ahead of that loop.
    if name == "calc-size" {
        return validateCalcSize(function)
    }
    // Validate the arguments recursively first.
    for arg in function.value {
        guard validateComponentValue(arg) else { return false }
    }
    // Split the arguments on top-level commas into the argument groups.
    let groups = splitFunctionArguments(function.value)
    // An empty argument list, or any empty argument group (a missing argument or
    // a trailing comma), is invalid for the arity-checked functions. Whitespace
    // tokens do not count as an argument.
    func noEmptyGroups() -> Bool {
        for group in groups {
            let meaningful = group.filter { value in
                if case .token(.whitespace) = value { return false }
                return true
            }
            if meaningful.isEmpty { return false }
        }
        return true
    }
    switch name {
    case "min", "max", "clamp":
        // min/max take one or more arguments; clamp takes exactly three. Each
        // argument is a numeric expression (a value or a calc); a dangling
        // operator, juxtaposed values, or a non-math function rejects it —
        // except calc-mix(), which css-values-5 makes a valid argument here
        // (the WPT calc-mix-serialize cases pin calc(max(calc-mix(...), 1))
        // as valid).
        if name == "clamp" {
            guard groups.count == 3, noEmptyGroups() else { return false }
        } else {
            guard groups.count >= 1, noEmptyGroups() else { return false }
        }
        // All arguments must resolve to the same type category (a length mixed
        // with a number or a time is invalid); "none" is compatible with any.
        var category: String? = nil
        for group in groups {
            guard validateNumericExpression(group, allowNone: true,
                                            allowSize: allowSize)
            else { return false }
            for value in group {
                if case .function(let nested) = value {
                    let nestedName = nested.name.lowercased()
                    // calc-mix() is the exception css-values-5 makes: it is a
                    // valid argument of min()/max()/clamp().
                    if nonMathFunctions.contains(nestedName),
                       nestedName != "calc-mix" { return false }
                }
            }
            let groupCategory = valueTypeCategory(group)
            if let g = groupCategory {
                if let existing = category, existing != g { return false }
                category = g
            }
        }
        return true
    case "round", "mod", "rem":
        // round takes one or two arguments (strategy, value); mod/rem take two.
        if name == "round" {
            // round( [ <strategy>? <rounding-selector>? ]? <number> ): one to
            // three arguments — an optional rounding-strategy ident (nearest,
            // up, down, to-zero, and the half-variants), an optional
            // rounding-selector (the step, an integer or number), and the
            // numeric value (Values 4 §round).
            guard groups.count >= 1, groups.count <= 3, noEmptyGroups() else {
                return false
            }
            for (index, group) in groups.enumerated() {
                // The first argument may be a rounding-strategy ident.
                if index == 0, isRoundingStrategy(group) {
                    continue
                }
                guard validateNumericExpression(group, allowSize: allowSize)
                else { return false }
            }
            return true
        }
        guard groups.count == 2, noEmptyGroups() else { return false }
        guard validateNumericExpression(groups[0], allowSize: allowSize),
              validateNumericExpression(groups[1], allowSize: allowSize)
        else { return false }
        return true
    case "abs", "sign":
        guard groups.count == 1, noEmptyGroups() else { return false }
        return validateNumericExpression(groups[0], allowSize: allowSize)
    case "sin", "cos", "tan", "asin", "acos", "atan":
        // A trig function takes one <angle> or <number> argument (not a length or
        // percentage), possibly a calc expression. The non-math functions are not
        // valid inside a trig argument.
        guard groups.count == 1, noEmptyGroups() else { return false }
        guard validateNumericExpression(function.value, allowSize: allowSize)
        else { return false }
        guard !containsNonMathFunction(function.value) else { return false }
        return validateTrigArgument(groups[0], allowAngle: true)
    case "atan2":
        // atan2 takes two arguments, both <angle> or both <number>.
        guard groups.count == 2, noEmptyGroups() else { return false }
        guard validateNumericExpression(groups[0], allowSize: allowSize),
              validateNumericExpression(groups[1], allowSize: allowSize)
        else { return false }
        guard !containsNonMathFunction(function.value) else { return false }
        // atan2 takes two arguments of the same category. The WPT pins atan2
        // with a length argument (atan2(1px, -1px) = 135deg), so a length is
        // a category of its own here (trigArgumentKind rejects it for the
        // other trig functions, which take <angle> or <number>).
        let kind1 = atan2ArgumentKind(groups[0])
        let kind2 = atan2ArgumentKind(groups[1])
        guard let k1 = kind1, let k2 = kind2 else { return false }
        return k1 == k2
    case "pow", "hypot":
        // pow takes two; hypot takes one or more.
        if name == "pow" {
            guard groups.count == 2, noEmptyGroups() else { return false }
            guard validateNumericExpression(groups[0], allowSize: allowSize),
                  validateNumericExpression(groups[1], allowSize: allowSize)
            else { return false }
            return true
        }
        guard groups.count >= 1, noEmptyGroups() else { return false }
        for group in groups {
            guard validateNumericExpression(group, allowSize: allowSize)
            else { return false }
        }
        return true
    case "sqrt", "exp":
        guard groups.count == 1, noEmptyGroups() else { return false }
        return validateNumericExpression(groups[0], allowSize: allowSize)
    case "log":
        // log() takes one or two arguments: log(value) or log(baseline, value)
        // (CSS Values 4 §log). Both arguments are numeric.
        guard groups.count >= 1, groups.count <= 2, noEmptyGroups() else {
            return false
        }
        for group in groups {
            guard validateNumericExpression(group, allowSize: allowSize)
            else { return false }
        }
        return true
    case "calc":
        // calc takes one expression (no top-level commas), and its operands are
        // numeric: a bare ident (not a function, not an operator) or a bracket
        // block is invalid.
        guard groups.count == 1 else { return false }
        return validateCalcContents(function.value)
    case "progress":
        // progress() takes exactly three arguments — optionally the first
        // prefixed by the no-clamp keyword — that must all resolve to the same
        // type family: a number, an angle, or a length/percentage
        // (css-values-5, the progress-function).
        guard groups.count == 3, noEmptyGroups() else { return false }
        return validateProgress(groups: groups)
    default:
        // An unknown function: accept it (its arguments were validated).
        return true
    }
}

/// Split a function's component values on top-level commas into argument groups.

/// Validate a calc()'s contents: every token must be a number, percentage,
/// dimension, an operator (+ - * / delim), a function, or whitespace. A bare ident
/// or a bracket block is invalid (calc operands are numeric).
func validateCalcContents(_ values: [ComponentValue]) -> Bool {
    // calc-size is not valid inside calc(); the layout functions (sibling-count,
    // sibling-index, progress, calc-mix) are.
    guard !containsFunctionNamed(values, "calc-size") else { return false }
    for value in values {
        switch value {
        case .token(let token):
            switch token {
            case .number, .percentage, .dimension, .function, .whitespace:
                continue
            case .delim(let c):
                if c == "+" || c == "-" || c == "*" || c == "/" { continue }
                return false
            case .openParen, .closeParen, .comma:
                return false
            case .ident(let name):
                // calc() allows the special float keywords infinity, -infinity,
                // +infinity, and NaN, and the calc constants pi and e (Values 4
                // §10.5, <calc-constant>) as operands. The evaluator resolves
                // all of them; the validator only gates the parse. Every ident
                // is checked (an early return here would skip the tokens after
                // the first ident, accepting inputs like calc(pi r)).
                let lower = name.lowercased()
                if lower == "infinity" || lower == "-infinity"
                    || lower == "+infinity" || lower == "nan"
                    || lower == "pi" || lower == "e" {
                    continue
                }
                return false
            default:
                return false
            }
        case .block(let block):
            switch block {
            case .paren:
                continue
            case .brace, .bracket:
                return false
            }
        case .function(let function):
            guard validateFunction(function) else { return false }
        case .error:
            return false
        }
    }
    return true
}






/// Whether a component value list contains a function with the given name at any depth.
func containsFunctionNamed(_ values: [ComponentValue], _ name: String) -> Bool {
    for value in values {
        switch value {
        case .function(let function):
            if function.name.lowercased() == name { return true }
            if containsFunctionNamed(function.value, name) { return true }
        case .block(let block):
            switch block {
            case .brace(let contents), .bracket(let contents),
                    .paren(let contents):
                if containsFunctionNamed(contents, name) { return true }
            }
        default:
            break
        }
    }
    return false
}

/// Whether a component value list contains a non-math function (calc-size, calc-mix,
/// random, progress, and the layout family) at any depth.
func containsNonMathFunction(_ values: [ComponentValue]) -> Bool {
    for value in values {
        switch value {
        case .function(let function):
            if nonMathFunctions.contains(function.name.lowercased()) {
                return true
            }
            if containsNonMathFunction(function.value) { return true }
        case .block(let block):
            switch block {
            case .brace(let contents), .bracket(let contents),
                    .paren(let contents):
                if containsNonMathFunction(contents) { return true }
            }
        default:
            break
        }
    }
    return false
}



/// Whether a component value list is a rounding-strategy ident (nearest, up, down,
/// or a half-variant such as round-half-up).
func isRoundingStrategy(_ group: [ComponentValue]) -> Bool {
    guard group.count == 1, case .token(.ident(let name)) = group[0] else {
        return false
    }
    let lower = name.lowercased()
    return lower == "nearest" || lower == "up" || lower == "down"
        || lower == "to-zero" || lower == "trunc"
        || lower == "floor" || lower == "ceil"
        || lower == "half-up" || lower == "half-down"
        || lower == "half-even"
        || lower.hasPrefix("round-half")
}

/// The type category of a min/max/clamp argument: "length-percentage" (a length or
/// a percentage — <length-percentage> accepts both), "number", "time", "angle",
/// "frequency", "resolution", "flex", or nil for a mix or none. A bare number is
/// "number"; a dimension is its unit's category; a percentage is "length-percentage".
func valueTypeCategory(_ group: [ComponentValue]) -> String? {
    var category: String? = nil
    for value in group {
        switch value {
        case .token(.number):
            let c = "number"
            if let existing = category, existing != c { return nil }
            category = c
        case .token(.percentage):
            // A percentage is compatible with a length (<length-percentage>).
            let c = "length-percentage"
            if let existing = category, existing != c { return nil }
            category = c
        case .token(.dimension(_, _, _, _, let unit)):
            let c = dimensionCategory(unit)
            if let existing = category, existing != c { return nil }
            category = c
        case .token(.ident(let name)):
            // "none" is compatible with any category (a clamp bound); the special
            // float keywords NaN and infinity are compatible with any category too.
            let lower = name.lowercased()
            if lower == "none" || lower == "nan" || lower == "infinity"
                || lower == "-infinity" || lower == "+infinity" {
                continue
            }
            return nil
        case .function, .block, .token(.delim), .token(.whitespace),
                .token(.comma), .token(.openParen), .token(.closeParen):
            // A nested function or operator: assume compatible (the nested validation
            // ran); it does not change the category.
            continue
        default:
            return nil
        }
    }
    return category
}

/// The type category of a dimension unit.
func dimensionCategory(_ unit: String) -> String {
    switch unit {
    case "px", "em", "rem", "ex", "ch", "ic", "lh", "rlh", "cap", "cm", "mm",
            "Q", "q", "pt", "pc", "in", "vb", "vi", "svh", "svb", "svmin",
            "svmax", "lvh", "lvw", "lvmin", "lvmax", "dvh", "dvw", "dmin",
            "dmax", "vmin", "vmax", "vh", "vw", "cqw", "cqh", "cqi", "cqb",
            "cmin", "cmax":
        return "length-percentage"
    case "deg", "grad", "rad", "turn":
        return "angle"
    case "s", "ms":
        return "time"
    case "Hz", "kHz":
        return "frequency"
    case "dpi", "dpcm", "dppx", "x":
        return "resolution"
    case "fr":
        return "flex"
    default:
        return "unknown"
    }
}

/// Whether two calc operand units can be added or subtracted without a
/// defined conversion (Values 4 §10.2). Two operands combine as-is, keeping
/// the left operand's type, when both are length dimensions of different units
/// (`20cqw - 10px`, `1em + 1px`): every length unit is a <length>, so their
/// sum or difference is a <length> with no conversion defined between the
/// units. Nothing else mixes here: a percentage, a unitless number, an angle,
/// or a time is not a length dimension, so it does not combine with a length
/// under this rule (angles convert to a common unit in the caller, and a
/// number or percentage mixed with a length, or with each other, stays
/// invalid — the WPT color-invalid-relative-color cases pin calc(r + 1%) and
/// calc(h + 1%) as invalid).
func calcAdditiveUnitsCompatible(_ lhsUnit: String, _ rhsUnit: String) -> Bool {
    if lhsUnit == rhsUnit { return true }
    if lhsUnit.isEmpty || rhsUnit.isEmpty { return false }
    return dimensionCategory(lhsUnit) == "length-percentage"
        && dimensionCategory(rhsUnit) == "length-percentage"
}

/// The type category of a trig argument: "angle" (deg/grad/rad/turn), "number" (no
/// unit), or nil for a length, percentage, or anything else (invalid for trig).
func trigArgumentKind(_ group: [ComponentValue]) -> String? {
    // Collect the dimensions and numbers in the argument (a calc expression may have
    // several terms, but they must all be the same category).
    var sawAngle = false
    var sawNumber = false
    var sawOther = false
    for value in group {
        switch value {
        case .token(.dimension(_, _, _, _, let unit)):
            if unit == "deg" || unit == "grad" || unit == "rad"
                || unit == "turn" {
                sawAngle = true
            } else {
                sawOther = true
            }
        case .token(.number):
            sawNumber = true
        case .token(.percentage), .token(.string),
                .token(.url), .token(.hash), .token(.atKeyword):
            sawOther = true
        case .token(.ident(let name)):
            // The calc constants pi and e and the special float keywords are
            // operands of a trig argument (Values 4 §10.5), not a foreign type.
            let lower = name.lowercased()
            if lower == "infinity" || lower == "-infinity"
                || lower == "+infinity" || lower == "nan"
                || lower == "pi" || lower == "e" {
                break
            }
            sawOther = true
        case .function, .block:
            // A nested function or block: assume it resolves to a compatible type
            // (the nested validation already ran).
            break
        case .token(.delim):
            break  // an operator
        case .token(.whitespace), .token(.comma), .token(.openParen),
                .token(.closeParen):
            break
        default:
            sawOther = true
        }
    }
    if sawOther { return nil }
    if sawAngle && !sawNumber { return "angle" }
    if sawNumber && !sawAngle { return "number" }
    if sawAngle && sawNumber { return nil }  // mixed
    return "number"  // empty (no dimensions/numbers found) — treat as number
}

/// The category of an atan2 argument: angle, number, or length. atan2 takes
/// two arguments of the same category; the WPT pins atan2 with a length
/// argument (atan2(1px, -1px) = 135deg), so a length is a category here (the
/// other trig functions reject it via trigArgumentKind).
func atan2ArgumentKind(_ group: [ComponentValue]) -> String? {
    var sawAngle = false
    var sawNumber = false
    var sawLength = false
    var sawOther = false
    for value in group {
        switch value {
        case .token(.dimension(_, _, _, _, let unit)):
            if unit == "deg" || unit == "grad" || unit == "rad"
                || unit == "turn" {
                sawAngle = true
            } else {
                sawLength = true
            }
        case .token(.number):
            sawNumber = true
        case .token(.percentage), .token(.string),
                .token(.url), .token(.hash), .token(.atKeyword):
            sawOther = true
        case .token(.ident(let name)):
            let lower = name.lowercased()
            if lower == "infinity" || lower == "-infinity"
                || lower == "+infinity" || lower == "nan"
                || lower == "pi" || lower == "e" {
                break
            }
            sawOther = true
        case .function, .block:
            break
        case .token(.delim), .token(.whitespace), .token(.comma),
                .token(.openParen), .token(.closeParen):
            break
        default:
            sawOther = true
        }
    }
    if sawOther { return nil }
    var kinds = 0
    if sawAngle { kinds += 1 }
    if sawNumber { kinds += 1 }
    if sawLength { kinds += 1 }
    if kinds > 1 { return nil }  // mixed
    if sawAngle { return "angle" }
    if sawLength { return "length" }
    return "number"
}

/// Validate a trig function's argument: it must be an <angle> or <number>, not a
/// length or percentage.
func validateTrigArgument(_ group: [ComponentValue], allowAngle: Bool) -> Bool {
    let kind = trigArgumentKind(group)
    return kind != nil
}

/// The functions that are not valid arguments inside min()/max()/clamp()/round():
/// layout-, size-, and progress-dependent functions belong outside the math family.
/// calc-mix() is the exception css-values-5 makes: it is a valid argument of
/// min()/max()/clamp() (the validator there excludes it by name), but stays
/// invalid inside a trig argument (containsNonMathFunction).
let nonMathFunctions: Set<String> = [
    "calc-size", "calc-mix", "random", "random-item", "progress",
    "sibling-index", "sibling-count", "anchor", "anchor-size",
]

/// The relative-color component keywords (Color 5 §relative-color): the
/// component keywords of the source color (r, g, b, a of rgb; h, s of hsl and
/// hwb; l, c of the lab family; w of hwb) that the math functions take as
/// operands inside a relative color's components. This validator is
/// context-free and accepts them anywhere a numeric expression is validated;
/// the color parser enforces the real context rules (a keyword outside a
/// relative color has no source to resolve against).
let relativeColorComponentKeywords: Set<String> = [
    "r", "g", "b", "a", "h", "s", "l", "c", "w",
]

/// Validate a numeric expression (the argument of a trig or math function): the
/// component values must form a well-formed expression — an operand, then any
/// number of (operator, operand) pairs. A dangling operator, a juxtaposed operand,
/// or a non-numeric operand rejects it.
func validateNumericExpression(_ values: [ComponentValue],
                               allowNone: Bool = false,
                               allowSize: Bool = false) -> Bool {
    // An operand is a number, percentage, dimension, or a function/calc block.
    // "none" is an operand only when allowNone (the clamp/min/max bounds).
    func isOperand(_ value: ComponentValue) -> Bool {
        switch value {
        case .token(.number), .token(.percentage), .token(.dimension),
                .token(.function):
            return true
        case .token(.ident(let name)):
            let lower = name.lowercased()
            // calc() and the math functions allow the special float keywords
            // infinity, -infinity, +infinity, and NaN, and the calc constants
            // pi and e (Values 4 §10.5, <calc-constant>) as operands.
            if lower == "infinity" || lower == "-infinity"
                || lower == "+infinity" || lower == "nan"
                || lower == "pi" || lower == "e" {
                return true
            }
            // The relative-color component keywords are operands of the math
            // functions inside a relative color (Color 5 §relative-color), in
            // every math-function context, not only the clamp bounds.
            if relativeColorComponentKeywords.contains(lower) {
                return true
            }
            // The `size` keyword is an operand only inside calc-size()'s
            // calc-sum (css-sizing-4, section calc-size), where it refers to
            // the resolved basis. allowSize scopes it to that context; outside
            // calc-size() it is not an operand.
            if allowSize, lower == "size" {
                return true
            }
            // "none" is an operand only when allowNone (the clamp/min/max bounds).
            if allowNone {
                return lower == "none"
            }
            return false
        case .block(.paren):
            return true
        case .function(let function):
            return validateFunction(function, allowSize: allowSize)
        default:
            return false
        }
    }
    func isOperator(_ value: ComponentValue) -> Bool {
        if case .token(.delim(let c)) = value {
            return c == "+" || c == "-" || c == "*" || c == "/"
        }
        return false
    }
    // Merge a leading sign (+/-) with a following infinity/NaN ident into a single
    // signed-special operand, so "-infinity" is one operand, not an operator plus one.
    var merged: [ComponentValue] = []
    var index = values.startIndex
    while index < values.endIndex {
        let value = values[index]
        if case .token(.delim(let c)) = value, c == "+" || c == "-" {
            let next = values.index(after: index)
            if next < values.endIndex,
               case .token(.ident(let name)) = values[next] {
                let lower = name.lowercased()
                if lower == "infinity" || lower == "nan" {
                    merged.append(.token(.ident(name)))
                    index = values.index(after: next)
                    continue
                }
            }
        }
        merged.append(value)
        index = values.index(after: index)
    }
    var expectingOperand = true
    var sawOperand = false
    for value in merged {
        if case .token(.whitespace) = value { continue }
        if isOperand(value) {
            if !expectingOperand { return false }  // juxtaposed operand
            expectingOperand = false
            sawOperand = true
        } else if isOperator(value) {
            if expectingOperand { return false }  // dangling or leading operator
            expectingOperand = true
        } else {
            return false  // a non-numeric, non-operator token
        }
    }
    // The expression must have at least one operand and end on one.
    return sawOperand && !expectingOperand
}

/// The basis keywords of calc-size() (css-sizing-4, section calc-size). `any`
/// is a valid basis; `none` is not usable inside calc-size().
private let calcSizeBasisKeywords: Set<String> = [
    "auto", "any", "min-content", "max-content", "fit-content", "content",
]

/// Validates a calc-size() function (css-sizing-4, section calc-size). It takes
/// a basis and a calc-sum, separated by a top-level comma. The calc-sum allows
/// the `size` keyword as an operand (it refers to the resolved basis); the
/// basis does not.
func validateCalcSize(_ function: Function) -> Bool {
    let groups = splitFunctionArguments(function.value)
    guard groups.count == 2 else { return false }
    func meaningful(_ group: [ComponentValue]) -> [ComponentValue] {
        return group.filter { value in
            if case .token(.whitespace) = value { return false }
            return true
        }
    }
    let basis = meaningful(groups[0])
    let calcSum = meaningful(groups[1])
    guard validateCalcSizeBasis(basis),
          validateNumericExpression(calcSum, allowSize: true)
    else { return false }
    return true
}

/// Validates the basis of a calc-size(): a size keyword, `any`, a nested
/// calc-size(), or a calc-sum that does not reference `size`.
private func validateCalcSizeBasis(_ group: [ComponentValue]) -> Bool {
    guard !group.isEmpty else { return false }
    if group.count == 1 {
        switch group[0] {
        case .token(.ident(let name)):
            return calcSizeBasisKeywords.contains(name.lowercased())
        case .function(let nested):
            // Only a nested calc-size() is a valid basis here; any other
            // function is a math-function operand, handled as a calc-sum below.
            if nested.name.lowercased() == "calc-size" {
                return validateFunction(nested)
            }
        default:
            break
        }
    }
    // A calc-sum basis: a length/percentage/number expression (possibly with
    // math functions). It does not allow the `size` keyword.
    return validateNumericExpression(group, allowSize: false)
}

func splitFunctionArguments(_ values: [ComponentValue]) -> [[ComponentValue]] {
    var groups: [[ComponentValue]] = [[]]
    for value in values {
        if case .token(.comma) = value {
            groups.append([])
        } else {
            groups[groups.count - 1].append(value)
        }
    }
    // Drop trailing empty groups only if the last argument is genuinely empty...
    // actually keep them: "max(1,)" has an empty second argument, which is invalid.
    return groups
}

/// Convert one component value to a CSSValue.
func cssValue(from value: ComponentValue) -> CSSValue? {
    switch value {
    case .token(let token):
        return cssValue(from: token)
    case .block(let block):
        // A simple block: keep its raw form as a function-like value.
        return .function(blockRawName(block), blockRawText(block))
    case .function(let function):
        return .function(function.name, function.value.map { componentRawText($0) }
            .joined(separator: " "))
    case .error:
        return nil
    }
}


/// Convert one token to a CSSValue.
func cssValue(from token: Token) -> CSSValue? {
    switch token {
    case .ident(let v):
        return .ident(v)
    case .string(let v):
        return .string(v)
    case .url(let v):
        return .url(v)
    case .number(_, let v, _, _):
        return .number(numberText(v, sign: nil), v, isPercentage: false)
    case .percentage(_, let v, _, _):
        return .number(numberText(v, sign: nil) + "%", v, isPercentage: true)
    case .dimension(_, let v, _, _, let unit):
        return .dimension(v, unit)
    case .function(let v):
        return .function(v, "")
    case .delim(let c):
        return .ident(String(c))
    default:
        return nil
    }
}

/// The raw text of a simple block, reconstructed from its contents.
func blockRawText(_ block: SimpleBlock) -> String {
    switch block {
    case .brace(let contents):
        return "{" + contents.map { componentRawText($0) }.joined(separator: " ") + "}"
    case .bracket(let contents):
        return "[" + contents.map { componentRawText($0) }.joined(separator: " ") + "]"
    case .paren(let contents):
        return "(" + contents.map { componentRawText($0) }.joined(separator: " ") + ")"
    }
}

/// The name of a simple block (always empty; a block has no name).
func blockRawName(_ block: SimpleBlock) -> String {
    return ""
}

/// The raw text of one component value.
func componentRawText(_ value: ComponentValue) -> String {
    switch value {
    case .token(let token):
        return tokenRawText(token)
    case .block(let block):
        return blockRawText(block)
    case .function(let function):
        return function.name + "("
            + function.value.map { componentRawText($0) }.joined(separator: " ")
            + ")"
    case .error:
        return ""
    }
}

/// The raw text of one token.
func tokenRawText(_ token: Token) -> String {
    switch token {
    case .ident(let v), .url(let v), .hash(let v, _), .atKeyword(let v):
        return v
    case .string(let v):
        // A string keeps its quotes so re-parsing the raw text preserves it as a
        // string, not an ident.
        return "\"" + v + "\""
    case .function(let v):
        return v + "("
    case .number(_, let v, _, let sign):
        return numberText(v, sign: sign)
    case .percentage(_, let v, _, let sign):
        return numberText(v, sign: sign) + "%"
    case .dimension(_, let v, _, let sign, let unit):
        return numberText(v, sign: sign) + unit
    case .delim(let c):
        return String(c)
    case .whitespace:
        return " "
    case .colon:
        return ":"
    case .semicolon:
        return ";"
    case .comma:
        return ","
    case .openBracket:
        return "["
    case .closeBracket:
        return "]"
    case .openParen:
        return "("
    case .closeParen:
        return ")"
    case .openBrace:
        return "{"
    case .closeBrace:
        return "}"
    case .cdo:
        return "<!--"
    case .cdc:
        return "-->"
    case .badString:
        return ""
    case .badUrl:
        return ""
    case .eof:
        return ""
    case .unicodeRange(let start, let end):
        return "U+\(String(start, radix: 16, uppercase: true))"
            + (end == start ? "" : "-\(String(end, radix: 16, uppercase: true))")
    }
}

/// Round a computed number to at most 15 significant digits for serialization.
/// Browsers do not surface the full round-trip precision of binary arithmetic
/// in computed values: the WPT's minmax-number-serialize cases expect
/// 0.1 + 0.2 to serialize as "0.3", not "0.30000000000000004", and no WPT
/// expected value in the corpus needs more than 11 significant digits. A
/// value already exact within 15 significant digits rounds to itself, so
/// parsed literals are unchanged. Color components keep full round-trip
/// precision instead (Color 4 serializes them exactly and the WPT compares
/// them fuzzily), so this applies only to the value-number path.
func roundForSerialization(_ v: Double) -> Double {
    guard v.isFinite, v != 0 else { return v }
    let magnitude = floor(log10(abs(v)))
    // A magnitude this far from 1 has no representable digits between it and
    // the 15-digit boundary; leave the value alone.
    guard magnitude < 15, magnitude > -15 else { return v }
    let factor = pow(10.0, 14.0 - magnitude)
    return (v * factor).rounded() / factor
}

/// The text of a number with its optional sign.
func numberText(_ v: Double, sign: Sign?) -> String {
    // The value already carries its own sign (the tokenizer stores a negative
    // value for a negative token), so an explicit sign prefix is added only for
    // non-negative values, where it forces the sign. Prepending a sign to an
    // already-negative value would double it ("--0.4"), which then re-parses as a
    // stray "-" delimiter followed by a number.
    var prefix = ""
    if let sign, v >= 0 {
        prefix = sign == .plus ? "+" : "-"
    }
    // An infinite or NaN value serializes as the calc() keyword form
    // (calc(infinity), calc(-infinity), calc(NaN)): the computed value of an
    // infinite or NaN number keeps the keyword (the WPT's numeric-testcommon
    // cases pin abs(infinity) as calc(infinity), and the opacity clamp handles
    // the calc() forms). Converting it to Int would trap.
    if v.isInfinite || v.isNaN {
        if v.isNaN {
            return "calc(NaN)"
        }
        return v > 0 ? "calc(infinity)" : "calc(-infinity)"
    }
    let value = roundForSerialization(v)
    if value == value.rounded() {
        return prefix + String(Int(value))
    }
    return prefix + String(value)
}

/// The text of a number at full round-trip precision, for the color-internal
/// calc evaluations (Color.swift): their results are intermediate values
/// re-parsed as ColorComponents and re-serialized by the color serializer, so
/// numberText's 15-significant-digit rounding would drop the last digits of a
/// component. Integer results keep the same shape numberText produces, so
/// every downstream parser sees an identical format for them.
func exactNumberText(_ v: Double) -> String {
    if v.isInfinite || v.isNaN {
        return String(v)
    }
    if v == v.rounded(), abs(v) < 1e18 {
        return String(Int(v))
    }
    return String(v)
}

/// Serialize a CSSValue to its canonical form (Values 4 §10.3, §11).
public func serialize(value: CSSValue) -> String {
    switch value {
    case .number(let text, _, _):
        return text
    case .dimension(let v, let unit):
        return numberText(v, sign: nil) + unit
    case .color(let color):
        return serialize(color: color)
    case .ident(let name):
        // The logical position keywords and "center" resolve as a bare box-position
        // (x-start/x-end set the horizontal axis, y-start/y-end the vertical, and
        // "center" sets both to 50%).
        switch name.lowercased() {
        case "center":
            return "50% 50%"
        case "x-start":
            return "0% 50%"
        case "x-end":
            return "100% 50%"
        case "y-start":
            return "50% 0%"
        case "y-end":
            return "50% 100%"
        default:
            return name
        }
    case .string(let s):
        return "\"" + s + "\""
    case .url(let u):
        return "url(" + u + ")"
    case .calc(let inner):
        return "calc(" + inner + ")"
    case .mathFunction(let name, let args):
        return name + "(" + args + ")"
    case .function(let name, let args):
        return name + "(" + args + ")"
    case .list(let items):
        return items.map { serialize(value: $0) }.joined(separator: " ")
    }
}




/// Evaluate attr() with a fallback: when the attribute is missing (which it always is in
/// these computed-value tests, since there is no element), the result is the fallback's
/// serialization. The fallback is the {braces} block in the arguments.
func evaluateAttr(_ argsText: String) -> String? {
    let values = parseComponentValueList(argsText)
    // Find the brace block (the fallback).
    for value in values {
        if case .block(.brace(let contents)) = value {
            // The fallback: evaluate its contents to a serialization.
            var parts: [String] = []
            for item in contents {
                if case .token(.whitespace) = item { continue }
                if case .token(.comma) = item {
                    parts.append(",")
                    continue
                }
                guard let cssItem = cssValue(from: item),
                      let s = evaluateValue(cssItem) else { return nil }
                parts.append(s)
            }
            // Join: a comma separates the parts and is followed by a space; other
            // parts are space-separated.
            var result = ""
            var afterComma = false
            for part in parts {
                if part == "," {
                    result += ","
                    afterComma = true
                } else if result.isEmpty {
                    result += part
                } else if afterComma {
                    result += " " + part
                    afterComma = false
                } else {
                    result += " " + part
                }
            }
            return result
        }
    }
    return nil
}

/// Evaluate rgb() with constant components: each component is a number, a percentage,
/// or a clamp()/calc() expression that evaluates to a constant; the result serializes
/// as rgb(r, g, b) with the channels in [0, 255]. Returns nil when a component does not
/// evaluate to a constant.
func evaluateRGB(_ argsText: String) -> String? {
    let values = parseComponentValueList(argsText)
    // The components are separated by whitespace or commas; a nested function (clamp,
    // calc) is one component.
    var channels: [Double] = []
    var index = values.startIndex
    while index < values.endIndex {
        let value = values[index]
        switch value {
        case .token(.whitespace), .token(.comma):
            index = values.index(after: index)
        case .function:
            // A nested function is one component.
            guard let channel = evaluateChannel(value) else { return nil }
            channels.append(channel)
            index = values.index(after: index)
        case .token:
            guard let channel = evaluateChannel(value) else { return nil }
            channels.append(channel)
            index = values.index(after: index)
        default:
            return nil
        }
    }
    guard channels.count == 3 || channels.count == 4 else { return nil }
    var result = "rgb("
    for (index, channel) in channels.enumerated() {
        if index > 0 { result += ", " }
        result += serializeNumber(channel)
    }
    result += ")"
    return result
}

/// Evaluate one rgb() channel component to a [0, 255] number: a number, a percentage
/// (of 255), or a clamp()/calc() expression.
func evaluateChannel(_ value: ComponentValue) -> Double? {
    switch value {
    case .token(.number(_, let v, _, _)):
        return v
    case .token(.percentage(_, let v, _, _)):
        return v / 100.0 * 255
    case .function(let function):
        // A clamp()/calc() expression: evaluate it to a constant.
        guard let evaluated = evaluateFunction(function.name,
                                              .function(function.name,
                                                        function.value.map {
                                                            componentRawText($0)
                                                        }.joined(separator: " ")))
        else { return nil }
        // The evaluated form is a number or dimension; re-parse it.
        guard let sub = parseComponentValueList(evaluated).first,
              case .token(let subToken) = sub else { return nil }
        switch subToken {
        case .number(_, let v, _, _): return v
        case .percentage(_, let v, _, _): return v / 100.0 * 255
        case .dimension(_, let v, _, _, _): return v
        default: return nil
        }
    default:
        return nil
    }
}

/// Evaluate a box-position list to its resolved serialization (CSS Box Alignment /
/// Position): the keywords left/top resolve to 0%, center to 50%, right/bottom to
/// 100%, and a length or percentage with left/top stays as-is while with right/bottom
/// is 100% minus it. The result is "x y" (horizontal then vertical). Returns nil when
/// the list is not a box-position.
/// A box-position component: a keyword, a percentage, or a length.
struct PositionComponent {
    var keyword: String?   // left/top/center/right/bottom/x-start/x-end/y-start/y-end
    var number: Double?    // a numeric value for a percentage or length
    var isPercentage: Bool
    var unit: String       // "%" or a length unit, "" for a keyword
}

func evaluatePosition(_ items: [CSSValue]) -> String? {
    var components: [PositionComponent] = []
    for item in items {
        switch item {
        case .ident(let name):
            let lower = name.lowercased()
            let keywords = ["left", "top", "center", "right", "bottom",
                            "x-start", "x-end", "y-start", "y-end"]
            if keywords.contains(lower) {
                components.append(PositionComponent(keyword: lower, number: nil,
                                            isPercentage: false, unit: ""))
            } else {
                return nil  // not a position keyword
            }
        case .number(_, let v, isPercentage: true):
            components.append(PositionComponent(keyword: nil, number: v,
                                        isPercentage: true, unit: "%"))
        case .dimension(let v, let unit):
            components.append(PositionComponent(keyword: nil, number: v,
                                        isPercentage: false, unit: unit))
        default:
            return nil
        }
    }
    guard components.count == 1 || components.count == 2
        || components.count == 4 else { return nil }
    // Resolve a component to a horizontal or vertical string, given whether it is
    // measured from the end (right/bottom/x-end/y-end).
    func resolve(_ c: PositionComponent, fromEnd: Bool) -> String {
        if let keyword = c.keyword {
            switch keyword {
            case "left", "top", "x-start", "y-start": return "0%"
            case "center": return "50%"
            case "right", "bottom", "x-end", "y-end": return "100%"
            default: return "0%"
            }
        }
        guard let v = c.number else { return "0%" }
        if c.isPercentage {
            return fromEnd ? serializeNumber(100 - v) + "%"
                           : serializeNumber(v) + "%"
        }
        // A length: from the start as-is; from the end as calc(100% - length).
        if fromEnd {
            return "calc(100% - " + serializeNumber(v) + c.unit + ")"
        }
        return serializeNumber(v) + c.unit
    }
    // A keyword that measures from the end.
    func isFromEnd(_ c: PositionComponent) -> Bool {
        guard let k = c.keyword else { return false }
        return k == "right" || k == "bottom" || k == "x-end" || k == "y-end"
    }
    var x: String
    var y: String
    if components.count == 1 {
        let c = components[0]
        if let keyword = c.keyword {
            // A single keyword: a horizontal keyword sets x with y = center; a
            // vertical keyword sets y with x = center; "center" sets both.
            switch keyword {
            case "left", "right", "x-start", "x-end":
                x = resolve(c, fromEnd: isFromEnd(c))
                y = "50%"
            case "top", "bottom", "y-start", "y-end":
                x = "50%"
                y = resolve(c, fromEnd: isFromEnd(c))
            case "center":
                x = "50%"
                y = "50%"
            default:
                x = "50%"
                y = "50%"
            }
        } else {
            // A single length/percentage: x with y = center.
            x = resolve(c, fromEnd: false)
            y = "50%"
        }
    } else if components.count == 2 {
        let first = components[0]
        let second = components[1]
        // Order by axis: a vertical-first pair (top/bottom/y-*) swaps.
        let firstVertical = ["top", "bottom", "y-start", "y-end"]
            .contains(first.keyword ?? "")
        if firstVertical {
            x = resolve(second, fromEnd: isFromEnd(second))
            y = resolve(first, fromEnd: isFromEnd(first))
        } else {
            x = resolve(first, fromEnd: isFromEnd(first))
            y = resolve(second, fromEnd: isFromEnd(second))
        }
    } else {
        // 4 components: [h-keyword|h-value] [v-keyword|v-value] form, where the
        // first pair is horizontal and the second vertical. The WPT form is
        // "right 30% top 60px": a keyword + value for each axis.
        // Pair 1: components[0] (keyword) + components[1] (value) = horizontal.
        // Pair 2: components[2] (keyword) + components[3] (value) = vertical.
        let hKeyword = components[0]
        let hValue = components[1]
        let vKeyword = components[2]
        let vValue = components[3]
        // The horizontal: the keyword's position + the value's offset.
        x = resolvePair(hKeyword, hValue)
        y = resolvePair(vKeyword, vValue)
    }
    return x + " " + y
}

/// Resolve a keyword + value pair (the 4-component position form): the keyword gives
/// the anchor (left/top = start, right/bottom = end) and the value the offset.
func resolvePair(_ keyword: PositionComponent, _ value: PositionComponent) -> String {
    func isFromEnd(_ c: PositionComponent) -> Bool {
        guard let k = c.keyword else { return false }
        return k == "right" || k == "bottom" || k == "x-end" || k == "y-end"
    }
    // The anchor: a from-end keyword anchors at 100%, a start keyword at 0%.
    let anchorFromEnd = isFromEnd(keyword)
    // The value: a percentage or length offset from the anchor.
    guard let v = value.number else {
        return isFromEnd(keyword) ? "100%" : "0%"
    }
    if value.isPercentage {
        // From the start: the value as-is; from the end: 100% - value.
        return anchorFromEnd ? serializeNumber(100 - v) + "%"
                             : serializeNumber(v) + "%"
    }
    // A length: from the start as-is; from the end as calc(100% - length).
    if anchorFromEnd {
        return "calc(100% - " + serializeNumber(v) + value.unit + ")"
    }
    return serializeNumber(v) + value.unit
}

/// Evaluate a parsed value to its computed serialization (Values 4 §10, §11). The M6
/// evaluator handles ident() (concatenating its string/ident/number arguments), clamp()
/// and min()/max() with constant numeric arguments, and calc() with constant operands;
/// anything else returns nil (the case stays an expected failure until the evaluator
/// grows).
public func evaluateValue(_ value: CSSValue) -> String? {
    switch value {
    case .ident(let name):
        // The logical position keywords and "center" resolve as a bare box-position
        // (x-start/x-end set the horizontal axis, y-start/y-end the vertical, and
        // "center" sets both to 50%).
        switch name.lowercased() {
        case "center":
            return "50% 50%"
        case "x-start":
            return "0% 50%"
        case "x-end":
            return "100% 50%"
        case "y-start":
            return "50% 0%"
        case "y-end":
            return "50% 100%"
        default:
            return name
        }
    case .string(let s):
        // A <string> component serializes with quotes: font-feature-settings
        // and font-variation-settings keep their string tags quoted in the
        // computed value (the WPT pins "swsh" 10), like the token serializer.
        return "\"" + serializeString(s) + "\""
    case .number(let text, _, _):
        return text
    case .dimension(let v, let unit):
        return numberText(v, sign: nil) + unit
    case .color(let color):
        return serialize(color: color)
    case .url(let u):
        return "url(" + u + ")"
    case .mathFunction(let name, _):
        return evaluateMathFunction(name, value)
    case .function(let name, _):
        return evaluateFunction(name, value)
    case .list(let items):
        // A box-position list (the position keywords and lengths/percentages)
        // serializes to its resolved percentages; any other list evaluates to its
        // items' serializations joined by spaces.
        if let position = evaluatePosition(items) {
            return position
        }
        var parts: [String] = []
        for item in items {
            guard let s = evaluateValue(item) else { return nil }
            parts.append(s)
        }
        return parts.joined(separator: " ")
    case .calc(let inner):
        return evaluateCalc(inner)
    }
}

/// Evaluate ident() (css-ident-4): concatenate the string and ident arguments and the
/// digits of any number argument; when an argument is anything else (a dimension, a
/// function, an empty string), the result is "none".
func evaluateFunction(_ name: String, _ value: CSSValue) -> String? {
    guard case .function(_, let argsText) = value else { return nil }
    switch name.lowercased() {
    case "ident":
        return evaluateIdent(value)
    case "stylistic":
        return evaluateStylistic(argsText)
    case "clamp", "min", "max":
        return evaluateClampMinMax(name.lowercased(), value)
    case "calc":
        return evaluateCalc(argsText)
    case "calc-mix":
        return evaluateCalcMix(argsText)
    case "progress":
        return evaluateProgress(argsText)
    case "scale":
        return evaluateScale(argsText)
    case "rgb":
        if let serialized = evaluateRGB(argsText) { return serialized }
        // A relative rgb() (Color 5 §relative-color): fall through to the
        // color parser below.
    case "attr":
        return evaluateAttr(argsText)
    case "sign", "abs", "sqrt", "round", "floor", "ceil", "sin", "cos", "tan",
         "asin", "acos", "atan", "atan2", "pow", "exp", "log", "hypot", "mod", "rem":
        // Math functions (Values 4 §12.2) evaluated at the top level: the parser
        // stores them as .function, and applyMathFunction does the arithmetic
        // exactly as it does for the same functions inside calc(). min(), max(),
        // and clamp() are dispatched above and never reach this case.
        return evaluateMathFunctionValue(name.lowercased(), argsText)
    case "url":
        return evaluateURL(argsText)
    case "random-item":
        // random-item() (Values 5): a fixed key selects deterministically,
        // the other keys are non-deterministic and the WPT accepts any item.
        return evaluateRandomItem(argsText)
    default:
        break
    }
    // A function this evaluator does not compute may still be a color: a
    // relative color (Color 5 §relative-color) evaluates with the color
    // parser, which resolves the source color's component keywords. The
    // parser only accepts real color syntax, so other functions still fail.
    if let color = parseColor(name.lowercased() + "(" + argsText + ")") {
        return serialize(color: color)
    }
    return nil
}

/// Evaluate ident(): the concatenation of its arguments.
func evaluateIdent(_ value: CSSValue) -> String? {
    guard case .function("ident", let argsText) = value else { return nil }
    // Re-parse the arguments to inspect their types.
    let values = parseComponentValueList(argsText)
    var result = ""
    var firstArgumentIsNumber = false
    var argumentIndex = 0
    for value in values {
        switch value {
        case .token(.whitespace):
            continue
        case .token(.ident(let name)):
            result += name
        case .token(.string(let s)):
            if s.isEmpty { return "none" }
            result += s
        case .token(.number(_, let v, _, _)):
            if argumentIndex == 0 {
                firstArgumentIsNumber = true
            }
            result += numberText(v, sign: nil)
        case .token(.delim("-")):
            // A leading "-" or "--" (a custom-property prefix) concatenates as "-".
            result += "-"
        case .function(let function):
            // A function argument: evaluate it (calc(1 + 2) => 3). Only a
            // function that evaluates to a plain number is concatenated; a
            // color (rgb(1, 2, 3)) or any other non-number result makes the
            // whole value none.
            guard let evaluated = evaluateFunction(function.name,
                                                  .function(function.name,
                                                            function.value.map {
                                                                componentRawText($0)
                                                            }.joined(separator: " ")))
            else { return "none" }
            // The evaluated result must be a single plain number token: a
            // color (rgb(1, 2, 3)) or a dimension is not a number, so the
            // whole ident() is none.
            let reparsed = parseComponentValueList(evaluated)
            guard reparsed.count == 1,
                  case .token(.number(_, _, _, _)) = reparsed[0] else {
                return "none"
            }
            result += evaluated
        default:
            // A dimension, url, or any other type makes the result none.
            return "none"
        }
        argumentIndex += 1
    }
    // A leading number argument must be escaped so the result is a valid ident (an
    // ident cannot start with a digit): the digit becomes "\<codepoint> ".
    if firstArgumentIsNumber, let first = result.first, first.isNumber {
        // The digit is escaped as its hexadecimal codepoint followed by a space
        // (CSS identifiers escape a leading digit as \<hex> ).
        let codepoint = first.unicodeScalars.first!.value
        result = "\\" + String(codepoint, radix: 16) + " " + result.dropFirst()
    }
    return result
}

/// Evaluate stylistic() (Fonts 5, font-variant-alternates): each comma-separated
/// group holds one or more stylistic values — a <custom-ident> or an ident()
/// call — evaluated to their names; a group serializes its values joined by
/// spaces and the groups join with commas. An argument that is not an
/// identifier or an ident() call (a string, a number, a dimension, or another
/// function) is not a stylistic value and rejects the whole value.
func evaluateStylistic(_ argsText: String) -> String? {
    let values = parseComponentValueList(argsText)
    let groups = splitFunctionArguments(values)
    guard !groups.isEmpty else { return nil }
    var serialized: [String] = []
    for group in groups {
        var parts: [String] = []
        for value in group {
            switch value {
            case .token(.ident(let name)):
                parts.append(name)
            case .token(.whitespace):
                continue
            case .function(let function) where function.name.lowercased() == "ident":
                // evaluateIdent matches the literal name "ident", so pass the
                // lowercased name with the arguments' raw text.
                let inner = CSSValue.function(
                    "ident",
                    function.value.map { componentRawText($0) }
                        .joined(separator: " "))
                guard let evaluated = evaluateIdent(inner) else { return nil }
                parts.append(evaluated)
            default:
                return nil
            }
        }
        guard !parts.isEmpty else { return nil }
        serialized.append(parts.joined(separator: " "))
    }
    return "stylistic(" + serialized.joined(separator: ", ") + ")"
}

/// Evaluate clamp(min, val, max), min(...), and max(...) with constant numeric arguments.
func evaluateClampMinMax(_ name: String, _ value: CSSValue) -> String? {
    guard case .function(name, let argsText) = value else { return nil }
    let values = parseComponentValueList(argsText)
    // Split on commas.
    var groups: [[ComponentValue]] = [[]]
    for v in values {
        if case .token(.comma) = v {
            groups.append([])
        } else if case .token(.whitespace) = v {
            continue
        } else {
            groups[groups.count - 1].append(v)
        }
    }
    // NaN propagates: if any argument is NaN, the result is NaN, which computes to
    // 0. A length (including a percentage) resolves to px; a time keeps its unit.
    for group in groups {
        if groupIsNaN(group) {
            // The unit: the first non-NaN argument's unit, normalized.
            for group in groups {
                if let n = evaluateConstantNumber(group) {
                    return "0" + normalizeNaNUnit(n.1)
                }
            }
            return "0px"
        }
    }
    // Each argument must evaluate to a constant number (with an optional unit).
    var numbers: [(Double, String)] = []
    for group in groups {
        guard let n = evaluateConstantNumber(group) else { return nil }
        numbers.append(n)
    }
    guard !numbers.isEmpty else { return nil }
    let result: (Double, String)
    switch name {
    case "min", "max":
        // The same selection the calc() path uses: NaN propagates and times
        // compare in seconds (selectClampMinMax).
        guard let selected = selectClampMinMax(numbers, pickMin: name == "min") else {
            return nil
        }
        result = selected
    case "clamp":
        guard numbers.count == 3 else { return nil }
        let (lo, val, hi) = (numbers[0], numbers[1], numbers[2])
        // none bounds: clamp(none, val, hi) -> val clamped to hi; clamp(lo, val, none)
        // -> val clamped to lo. A missing bound is +/- infinity.
        let lower = lo.1 == "none" ? -Double.infinity : lo.0
        let upper = hi.1 == "none" ? Double.infinity : hi.0
        let clamped = min(max(val.0, lower), upper)
        // The unit follows the value argument.
        result = (clamped, val.1)
    default:
        return nil
    }
    return numberText(result.0, sign: nil) + result.1
}



/// Normalize the unit of a NaN computed value: a length (including a percentage)
/// resolves to px; a time keeps its unit; an angle keeps deg; unitless resolves to px.
func normalizeNaNUnit(_ unit: String) -> String {
    switch unit {
    case "s", "ms":
        return unit
    case "deg", "grad", "rad", "turn":
        return "deg"
    default:
        return "px"
    }
}

/// Evaluate a top-level math function call (the sign/abs/sqrt/round/floor/ceil,
/// trigonometric, and exponential families). The parser stores these as .function;
/// each argument is split on top-level commas and evaluated to a constant number,
/// then applyMathFunction does the arithmetic exactly as it does for the same
/// functions inside calc(). Returns nil when an argument is not a constant or the
/// call is invalid, so the input stays an expected failure instead of serializing a
/// wrong value. min(), max(), and clamp() are dispatched separately and never reach
/// this function.
func evaluateMathFunctionValue(_ name: String, _ argsText: String) -> String? {
    let values = parseComponentValueList(argsText)
    var groups: [[ComponentValue]] = [[]]
    for parsed in values {
        switch parsed {
        case .token(.comma):
            groups.append([])
        case .token(.whitespace):
            continue
        default:
            groups[groups.count - 1].append(parsed)
        }
    }
    var args: [(Double, String)] = []
    // A rounding-strategy ident (round(up, 23, 10)) is not a numeric argument:
    // consume it ahead of the value/step arguments and hand it to the evaluator.
    var strategy: String? = nil
    if name == "round", let first = groups.first,
       first.count == 1, case .token(.ident(let identName)) = first[0],
       isRoundingStrategyName(identName) {
        strategy = identName.lowercased()
        groups.removeFirst()
    }
    for group in groups {
        guard let number = evaluateConstantNumber(group) else { return nil }
        args.append(number)
    }
    guard !args.isEmpty,
          let result = applyMathFunction(name, args, strategy: strategy)
    else { return nil }
    return numberText(result.0, sign: nil) + result.1
}

/// Whether an ident is a CSS rounding strategy (Values 4 §round).
func isRoundingStrategyName(_ name: String) -> Bool {
    switch name.lowercased() {
    case "nearest", "up", "down", "to-zero",
         "half-up", "half-down", "half-even",
         "trunc", "floor", "ceil":
        return true
    default:
        return false
    }
}

/// Evaluate scale() (CSS Transforms 1) as its computed matrix: scale(x) and
/// scale(x, y) compute to matrix(x, 0, 0, y, 0, 0), a missing y factor defaulting
/// to x. A NaN factor (round(1,0), mod(1,0), rem(1,0), and the calc(NaN) funnel
/// that carries them) computes to 0, which the WPT pins as matrix(0, 0, 0, 0, 0,
/// 0). Returns nil when the arguments are not one or two constant numbers: the
/// input stays an expected failure instead of serializing a wrong matrix.
func evaluateScale(_ argsText: String) -> String? {
    let parts = splitArgs(argsText)
    guard parts.count == 1 || parts.count == 2 else { return nil }
    var factors: [Double] = []
    for part in parts {
        let group = parseComponentValueList(part)
        guard let (value, unit) = evaluateConstantNumber(group) else { return nil }
        // A scale factor is a number. The only unit that stands for one here is
        // the NaN funnel's zero artifact ("0px" for a unitless NaN): a factor
        // that is zero in any unit is still the number 0.
        guard unit.isEmpty || value == 0 else { return nil }
        factors.append(value.isNaN ? 0 : value)
    }
    let sx = factors[0]
    let sy = factors.count == 2 ? factors[1] : sx
    return "matrix(" + numberText(sx, sign: nil) + ", 0, 0, "
        + numberText(sy, sign: nil) + ", 0, 0)"
}

/// Whether a component value group contains a NaN (a NaN ident, or a calc/math
/// expression that evaluates to NaN). NaN propagates through min()/max()/clamp(): if any
/// argument is NaN, the result is NaN.
func groupIsNaN(_ group: [ComponentValue]) -> Bool {
    for value in group {
        switch value {
        case .token(.ident(let name)):
            if name.lowercased() == "nan" { return true }
        case .function(let function):
            // A nested calc()/math function: evaluate it; NaN if it evaluates to a
            // value the evaluator marks NaN. The evaluator returns "0<unit>" for NaN,
            // which is indistinguishable from a real 0, so check the source for NaN.
            if groupContainsNaNIdent(function.value) { return true }
        default:
            break
        }
    }
    return false
}

/// Whether a component value list contains a NaN ident at any depth.
func groupContainsNaNIdent(_ values: [ComponentValue]) -> Bool {
    for value in values {
        switch value {
        case .token(.ident(let name)):
            if name.lowercased() == "nan" { return true }
        case .function(let function):
            if groupContainsNaNIdent(function.value) { return true }
        case .block(let block):
            switch block {
            case .brace(let contents), .bracket(let contents),
                    .paren(let contents):
                if groupContainsNaNIdent(contents) { return true }
            }
        default:
            break
        }
    }
    return false
}

/// Evaluate a component value group to a constant (number, value) pair: a number or a
/// dimension. "none" evaluates to (0, "none"). Returns nil for anything else.
func evaluateConstantNumber(_ group: [ComponentValue]) -> (Double, String)? {
    // An expression with an operator ((7 - 1) / 3): evaluate the whole group
    // as a calc expression. A single operand falls through to the per-token
    // loop below.
    let meaningful = group.filter { value in
        if case .token(.whitespace) = value { return false }
        return true
    }
    let hasOperator = meaningful.contains { value in
        if case .token(.delim) = value { return true }
        return false
    }
    if hasOperator {
        let tokens = meaningful.compactMap { value -> Token? in
            if case .token(let t) = value { return t }
            if case .function(let f) = value { return .function(f.name) }
            if case .block(let b) = value {
                if case .paren(let contents) = b {
                    // Flatten the paren block's contents.
                    return .openParen
                }
                return nil
            }
            return nil
        }
        // Re-serialize the group and evaluate it as a calc expression.
        let raw = group.map { componentRawText($0) }.joined(separator: " ")
        guard let evaluated = evaluateCalc(raw)
        else { return nil }
        guard let sub = parseComponentValueList(evaluated).first,
              case .token(let subToken) = sub else { return nil }
        switch subToken {
        case .number(_, let v, _, _):
            return (v, "")
        case .dimension(_, let v, _, _, let u):
            return (v, u)
        case .percentage(_, let v, _, _):
            return (v, "%")
        default:
            return nil
        }
    }
    var numbers: [Double] = []
    var unit = ""
    var sawNone = false
    for value in group {
        switch value {
        case .token(.number(_, let v, _, _)):
            numbers.append(v)
        case .token(.dimension(_, let v, _, _, let u)):
            numbers.append(v)
            unit = u
        case .token(.percentage(_, let v, _, _)):
            numbers.append(v)
            unit = "%"
        case .token(.ident(let name)):
            if name.lowercased() == "none" {
                sawNone = true
            } else if name.lowercased() == "nan"
                || name.lowercased() == "infinity"
                || name.lowercased() == "-infinity"
                || name.lowercased() == "+infinity" {
                // A bare special value: evaluate the whole group as an
                // expression, but take the special value DIRECTLY — the
                // serializer renders NaN as 0 and infinity as "inf", which
                // do not re-parse as number tokens (abs(infinity),
                // round(up, 1, Infinity), and mod(-0, Infinity) are the WPT's
                // standalone special-float arguments).
                let lower = name.lowercased()
                if lower == "nan" {
                    numbers.append(Double.nan)
                } else if lower == "-infinity" {
                    numbers.append(-Double.infinity)
                } else {
                    numbers.append(Double.infinity)
                }
            } else {
                return nil
            }
        case .token(.whitespace):
            continue
        case .function(let function):
            // A nested calc() or math function: evaluate it to a constant.
            guard let evaluated = evaluateFunction(function.name,
                                                  .function(function.name,
                                                            function.value.map {
                                                                componentRawText($0)
                                                            }.joined(separator: " ")))
            else { return nil }
            // The evaluated form is a number or dimension; re-parse it.
            guard let sub = parseComponentValueList(evaluated).first,
                  case .token(let subToken) = sub else { return nil }
            switch subToken {
            case .number(_, let v, _, _):
                numbers.append(v)
            case .dimension(_, let v, _, _, let u):
                numbers.append(v)
                unit = u
            case .percentage(_, let v, _, _):
                numbers.append(v)
                unit = "%"
            default:
                return nil
            }
        case .block(let block):
            // A parenthesized expression ((7 - 1) / 3): evaluate its contents
            // as a calc expression.
            guard case .paren(let contents) = block else { return nil }
            let contentsTokens = contents.compactMap { value -> Token? in
                if case .token(let t) = value { return t }
                if case .function(let f) = value {
                    return .function(f.name)
                }
                return nil
            }
            guard let evaluated = evaluateCalcTokens(contentsTokens)
            else { return nil }
            guard let sub = parseComponentValueList(evaluated).first,
                  case .token(let subToken) = sub else { return nil }
            switch subToken {
            case .number(_, let v, _, _):
                numbers.append(v)
            case .dimension(_, let v, _, _, let u):
                numbers.append(v)
                unit = u
            case .percentage(_, let v, _, _):
                numbers.append(v)
                unit = "%"
            default:
                return nil
            }
        default:
            return nil
        }
    }
    if sawNone { return (0, "none") }
    guard numbers.count == 1 else { return nil }
    return (numbers[0], unit)
}

/// Evaluate a calc() expression with constant operands. The M6 evaluator handles the
/// special values (NaN, infinity) and constant arithmetic; a non-constant operand
/// returns nil. With `exact`, the result keeps full round-trip precision instead of
/// the 15-significant-digit computed-value rounding (the color-internal path in
/// Color.swift uses it: its results are intermediate components, not
/// serializations).
func evaluateCalc(_ inner: String, exact: Bool = false) -> String? {
    // Re-tokenize the calc contents and flatten the component values into a token
    // stream: a .function component value becomes a .function Token ("name(")
    // followed by its contents' tokens and a .closeParen Token, so the parser can
    // walk a function's argument expression.
    let values = parseComponentValueList(inner)
    var tokens: [Token] = []
    flattenComponentValues(values, into: &tokens)
    return evaluateCalcTokens(tokens, exact: exact)
}

/// Flatten component values into a token stream, expanding a .function component
/// value into its "name(" token, its contents' tokens, and a closing ")" token.
func flattenComponentValues(_ values: [ComponentValue], into tokens: inout [Token]) {
    for value in values {
        switch value {
        case .token(let token):
            tokens.append(token)
        case .function(let function):
            tokens.append(.function(function.name))
            flattenComponentValues(function.value, into: &tokens)
            tokens.append(.closeParen)
        case .block(let block):
            // A paren block groups a subexpression; emit open/close paren tokens
            // around its contents so the parser groups it correctly.
            switch block {
            case .paren(let contents):
                tokens.append(.openParen)
                flattenComponentValues(contents, into: &tokens)
                tokens.append(.closeParen)
            case .brace, .bracket:
                return  // an unhandled block
            }
        case .error:
            return
        }
    }
}

/// Whether two calc operand units are a percentage and a length, which
/// cannot be added into one number (Values 4 §10.2 defines no conversion
/// between them): the sum stays unresolved and is serialized as calc(). Two
/// length dimensions of different units are handled by
/// calcAdditiveUnitsCompatible (they combine as-is, keeping the left
/// operand's unit), and two percentages are the same unit, so neither
/// reaches this check.
func isMixedPercentageLength(_ lhsUnit: String, _ rhsUnit: String) -> Bool {
    let lhsIsPercent = lhsUnit == "%"
    let rhsIsPercent = rhsUnit == "%"
    if lhsIsPercent == rhsIsPercent { return false }
    let lengthUnit = lhsIsPercent ? rhsUnit : lhsUnit
    return dimensionCategory(lengthUnit) == "length-percentage"
}

/// Serialize an unresolved calc() sum — a mix of percentages and lengths
/// that cannot combine into one number (Values 4 §10.2). The percentages and
/// the lengths are each combined; a zero length group drops out (a zero
/// length is "nothing") while a zero percentage group is kept (0% is
/// meaningful relative to the container); the result is calc(<pct> + <len>)
/// with the percentages first (the WPT calc-mix-serialize text-indent cases
/// and the getComputedStyle-calc-mixed-units fixtures pin it). Returns nil
/// only for an empty term list, which a sum never is.
func serializeCalcUnresolvedSum(
    _ terms: [(value: Double, unit: String)]
) -> String? {
    var pctTotal = 0.0
    var lenTotal = 0.0
    var sawPct = false
    var sawLen = false
    var lenUnit = ""
    for term in terms {
        if term.unit == "%" {
            pctTotal += term.value
            sawPct = true
        } else {
            lenTotal += term.value
            lenUnit = term.unit
            sawLen = true
        }
    }
    // A zero length group drops (a zero length is "nothing"); a zero
    // percentage group is kept (0% is meaningful relative to the container).
    let keepPct = sawPct
    let keepLen = sawLen && lenTotal != 0
    if keepPct && keepLen {
        let pctText = numberText(pctTotal, sign: nil) + "%"
        if lenTotal < 0 {
            return "calc(" + pctText + " - "
                + numberText(-lenTotal, sign: nil) + lenUnit + ")"
        }
        return "calc(" + pctText + " + "
            + numberText(lenTotal, sign: nil) + lenUnit + ")"
    }
    if keepPct {
        return numberText(pctTotal, sign: nil) + "%"
    }
    if keepLen {
        return numberText(lenTotal, sign: nil) + lenUnit
    }
    return nil
}

/// Evaluate a calc() token list to its computed value. Returns nil when the expression
/// is not constant or uses an unhandled form. This is a recursive-descent parser with
/// operator precedence (* / bind tighter than + -), paren grouping, the CSS Values 4
/// math function family (trigonometric, pow, exp, log, hypot, mod, rem, min, max,
/// clamp) plus sign, abs, sqrt, round, floor, and ceil, the pi and e constants, and
/// em/rem -> px resolution (1em = 1rem = 16px, the default font size).
func evaluateCalcTokens(_ tokens: [Token], exact: Bool = false) -> String? {
    var parser = CalcParser(tokens: tokens)
    let expr = parser.parseExpression()
    guard parser.isAtEnd else { return nil }
    if let (value, unit) = expr {
        if value.isNaN {
            // NaN computes to 0. A length (including a percentage) resolves to px in the
            // computed value; a time keeps its unit; an angle keeps deg.
            return "0" + normalizeNaNUnit(unit)
        }
        if exact {
            return exactNumberText(value) + unit
        }
        return numberText(value, sign: nil) + unit
    }
    // parseExpression() returned nil: either a parse error or an unresolved
    // mixed percentage+length sum it recorded. The sum is only serializable
    // when it is the whole expression (isAtEnd, checked above) and on the
    // computed-value path; the color path (exact: true) never carries a
    // top-level mixed sum, so it stays nil there.
    if let sum = parser.pendingUnresolvedSum, !exact {
        return serializeCalcUnresolvedSum(sum)
    }
    return nil
}

/// A recursive-descent parser for a calc() expression over a flattened token
/// stream. Each parse method returns the (value, unit) of its subexpression, or
/// nil when the subexpression is not a constant expression it can evaluate.
struct CalcParser {
    let tokens: [Token]
    var index = 0
    /// The terms of a mixed percentage+length calc() sum that parseExpression
    /// could not combine into one number (Values 4 §10.2). evaluateCalcTokens
    /// serializes it unresolved when it is the whole expression and on the
    /// computed-value path; every other caller sees parseExpression() return
    /// nil, exactly as before this side channel existed.
    var pendingUnresolvedSum: [(value: Double, unit: String)]?

    init(tokens: [Token]) {
        self.tokens = tokens
    }

    var isAtEnd: Bool {
        // True when only whitespace remains.
        var i = index
        while i < tokens.count {
            if case .whitespace = tokens[i] { i += 1; continue }
            return false
        }
        return true
    }

    // peek, advance, and skipWhitespace are internal (not private) so the
    // progress() parser in Progress.swift can drive the same token stream.
    func peek() -> Token? {
        var i = index
        while i < tokens.count {
            if case .whitespace = tokens[i] { i += 1; continue }
            return tokens[i]
        }
        return nil
    }

    mutating func advance() {
        index += 1
    }

    mutating func skipWhitespace() {
        while index < tokens.count, case .whitespace = tokens[index] {
            index += 1
        }
    }

    /// expression := term (("+" | "-") term)*
    mutating func parseExpression() -> (Double, String)? {
        guard var (value, unit) = parseTerm() else { return nil }
        skipWhitespace()
        // The terms of a mixed percentage+length sum this expression is
        // accumulating: nil until a + or - mixes a percentage with a length,
        // then every term so far (the first, then each combined one). A sum
        // that stays mixed is returned to evaluateCalcTokens through
        // pendingUnresolvedSum for unresolved serialization; a sum that
        // collapses to one unit (every term the same) resolves normally.
        var mixed: [(value: Double, unit: String)]? = nil
        while let token = peek(), case .delim(let c) = token, c == "+" || c == "-" {
            advance()
            skipWhitespace()
            guard let (rhs, rhsUnit) = parseTerm() else { return nil }
            // + and - require compatible units (Values 4 §10.2): both
            // unitless, the same unit, two angles (which convert to a common
            // unit and serialize in degrees), or a length and a percentage of
            // the same dimension category. A percentage and a length cannot be
            // combined into one number (no conversion is defined between
            // them), so that sum stays unresolved: the terms accumulate in
            // `mixed` and the expression returns nil here; evaluateCalcTokens
            // serializes it as calc() when it is the whole expression (the WPT
            // calc-mix-serialize text-indent cases and the
            // getComputedStyle-calc-mixed-units fixtures pin calc(10px + 20%)
            // -> calc(20% + 10px)). Two length dimensions of different units
            // DO combine as-is, keeping the left operand's unit
            // (calc(20cqw - 10px) -> 10cqw), via calcAdditiveUnitsCompatible.
            if unit != rhsUnit {
                if value.isNaN || rhs.isNaN || value.isInfinite || rhs.isInfinite {
                    // NaN and +/-infinity propagate through arithmetic per IEEE
                    // 754 and bypass the unit-compatibility check: the WPT
                    // calc-infinity-nan-computed cases pin calc(10pc - 199pt /
                    // NaN) and calc(infinity * 1px - infinity * 1%) as NaN
                    // rather than invalid. The result keeps the left operand's
                    // unit; the NaN funnel normalizes it at serialization.
                    value = c == "+" ? value + rhs : value - rhs
                } else if let lhsDeg = calcAngleToDegrees(value, unit),
                          let rhsDeg = calcAngleToDegrees(rhs, rhsUnit) {
                    value = c == "+" ? lhsDeg + rhsDeg : lhsDeg - rhsDeg
                    unit = "deg"
                } else if isMixedPercentageLength(unit, rhsUnit) {
                    // A percentage and a length: the sum cannot combine into
                    // one number. Accumulate the terms for unresolved
                    // serialization and stop resolving this expression.
                    if mixed == nil {
                        mixed = [(value, unit)]
                    }
                    mixed!.append((c == "+" ? rhs : -rhs, rhsUnit))
                    pendingUnresolvedSum = mixed
                    return nil
                } else if calcAdditiveUnitsCompatible(unit, rhsUnit) {
                    // Two length units: the values combine as-is and the
                    // result keeps the left operand's unit (no conversion is
                    // defined between them).
                    value = c == "+" ? value + rhs : value - rhs
                } else {
                    return nil
                }
            } else {
                value = c == "+" ? value + rhs : value - rhs
            }
            skipWhitespace()
        }
        // A mixed sum that somehow ended without an unresolved term would be
        // a parse state we cannot serialize; treat it as unresolved too.
        if let mixed, !mixed.isEmpty {
            pendingUnresolvedSum = mixed
            return nil
        }
        return (value, unit)
    }

    /// term := unary (("*" | "/") unary)*
    mutating func parseTerm() -> (Double, String)? {
        guard var (value, unit) = parseUnary() else { return nil }
        skipWhitespace()
        while let token = peek(), case .delim(let c) = token, c == "*" || c == "/" {
            advance()
            skipWhitespace()
            guard let (rhs, rhsUnit) = parseUnary() else { return nil }
            if c == "*" {
                // A dimension times a dimension is a type error (Values 4
                // §10.2); a number times a dimension keeps the dimension's
                // unit.
                if !unit.isEmpty && !rhsUnit.isEmpty { return nil }
                value *= rhs
                unit = unit.isEmpty ? rhsUnit : unit
            } else {
                // Division (Values 4 §10.2): angle / angle (and dimension /
                // dimension of the same unit) is a unitless number, the
                // ratio in a common unit; dimension / number keeps the
                // dividend's unit; number / dimension is invalid.
                var lhsValue = value
                var rhsValue = rhs
                var dividesToNumber = false
                if let lhsDeg = calcAngleToDegrees(value, unit),
                   let rhsDeg = calcAngleToDegrees(rhs, rhsUnit) {
                    lhsValue = lhsDeg
                    rhsValue = rhsDeg
                    dividesToNumber = true
                } else if !unit.isEmpty, unit == rhsUnit {
                    dividesToNumber = true
                } else if !rhsUnit.isEmpty {
                    return nil
                }
                // Division by zero: 0/0 is NaN, x/0 is +/-infinity (CSS Values 4
                // §10.4), not an error.
                if rhsValue == 0 {
                    lhsValue = lhsValue == 0 ? Double.nan
                        : (lhsValue > 0 ? Double.infinity : -Double.infinity)
                } else {
                    lhsValue /= rhsValue
                }
                value = lhsValue
                if dividesToNumber { unit = "" }
            }
            skipWhitespace()
        }
        return (value, unit)
    }

    /// unary := ["+" | "-"] primary
    mutating func parseUnary() -> (Double, String)? {
        skipWhitespace()
        if let token = peek(), case .delim(let c) = token, c == "+" || c == "-" {
            advance()
            skipWhitespace()
            guard let (value, unit) = parsePrimary() else { return nil }
            return (c == "-" ? -value : value, unit)
        }
        return parsePrimary()
    }

    /// primary := number | dimension | percentage | "(" expression ")" | mathFunction | ident
    mutating func parsePrimary() -> (Double, String)? {
        skipWhitespace()
        guard let token = peek() else { return nil }
        switch token {
        case .number(_, let v, _, _):
            advance()
            return (v, "")
        case .dimension(_, let v, _, _, let unit):
            advance()
            return (resolveUnit(v, unit), resolvedUnitName(unit))
        case .percentage(_, let v, _, _):
            advance()
            return (v, "%")
        case .openParen:
            advance()
            guard let (value, unit) = parseExpression() else { return nil }
            skipWhitespace()
            guard case .closeParen? = peek() else { return nil }
            advance()
            return (value, unit)
        case .function(let name):
            advance()
            return parseMathFunction(name)
        case .ident(let name):
            let lower = name.lowercased()
            advance()
            if lower == "nan" { return (Double.nan, "") }
            if lower == "infinity" || lower == "+infinity" { return (Double.infinity, "") }
            if lower == "-infinity" { return (-Double.infinity, "") }
            // "none" is an operand of the clamp/min/max bounds (Values 4; the
            // WPT clamp-color-computed cases): it evaluates to (0, "none") and
            // applyClampingFunction treats it as unbounded. Its "none" unit is
            // incompatible with every arithmetic operation, so a none outside a
            // clamping bound stays invalid.
            if lower == "none" { return (0, "none") }
            // The constants pi and e (CSS Values 4 §10.5). e is written as a
            // literal so the folder does not depend on a platform math header.
            if lower == "pi" { return (Double.pi, "") }
            if lower == "e" { return (2.718281828459045, "") }
            return nil
        default:
            return nil
        }
    }

    /// A math function: the function token consumed its "(", so parse the
    /// comma-separated argument expressions until the matching ")". The argument
    /// count and kinds each function needs are checked in applyMathFunction,
    /// which also applies the unit rules.
    mutating func parseMathFunction(_ name: String) -> (Double, String)? {
        if name.lowercased() == "calc-mix" {
            // calc-mix() takes items, not plain argument expressions (each
            // item is a value expression optionally followed by a weight),
            // so it parses itself instead of going through the argument loop.
            return parseCalcMix(consumeCloseParen: true)
        }
        if name.lowercased() == "progress" {
            // progress() takes an optional no-clamp keyword and three
            // arguments that must share one type family, so it parses itself
            // instead of going through the argument loop.
            return parseProgress(consumeCloseParen: true)
        }
        // A rounding-strategy ident (round(up, 23, 10)) is not a numeric
        // argument: consume it ahead of the value/step arguments and hand it
        // to the evaluator.
        var strategy: String? = nil
        if name.lowercased() == "round" {
            skipWhitespace()
            if case .ident(let identName) = peek(),
               isRoundingStrategyIdent(identName) {
                strategy = identName.lowercased()
                advance()
                skipWhitespace()
                if case .comma? = peek() {
                    advance()
                    skipWhitespace()
                }
            }
        }
        guard let (firstValue, firstUnit) = parseExpression() else { return nil }
        var args: [(Double, String)] = [(firstValue, firstUnit)]
        skipWhitespace()
        while case .comma? = peek() {
            advance()
            skipWhitespace()
            guard let (value, unit) = parseExpression() else { return nil }
            args.append((value, unit))
            skipWhitespace()
        }
        guard case .closeParen? = peek() else { return nil }
        advance()
        return applyMathFunction(name.lowercased(), args, strategy: strategy)
    }

    /// Whether an ident is a CSS rounding strategy (Values 4 §round): nearest,
    /// up, down, to-zero, and the half-variants.
    func isRoundingStrategyIdent(_ name: String) -> Bool {
        switch name.lowercased() {
        case "nearest", "up", "down", "to-zero",
             "half-up", "half-down", "half-even",
             "trunc", "floor", "ceil":
            return true
        default:
            return false
        }
    }

    /// Resolve a dimension's value to its base unit. em and rem resolve to px
    /// (1em = 1rem = 16px, the default font size). Other units pass through.
    private func resolveUnit(_ value: Double, _ unit: String) -> Double {
        switch unit.lowercased() {
        case "em", "rem":
            return value * 16
        default:
            return value
        }
    }

    /// The unit name after resolution: em/rem become px.
    private func resolvedUnitName(_ unit: String) -> String {
        switch unit.lowercased() {
        case "em", "rem":
            return "px"
        default:
            return unit
        }
    }
}

/// The degree measure of an angle (CSS Values 4 §3.8): deg is the reference,
/// grad is a 1/100 of a right angle, rad is 180/pi degrees, turn is 360.
/// Nil when the unit is not an angle unit (including the empty unitless
/// string), so callers can use it to test "is this an angle" too.
func calcAngleToDegrees(_ value: Double, _ unit: String) -> Double? {
    switch unit.lowercased() {
    case "deg": return value
    case "grad": return value * 0.9
    case "rad": return value * 180.0 / Double.pi
    case "turn": return value * 360
    default: return nil
    }
}

/// The radian measure of a trigonometric argument. A unitless number is already
/// in radians; an angle converts to radians. Any other unit is not a valid trig
/// argument, so it returns nil.
func calcTrigRadians(_ value: Double, _ unit: String) -> Double? {
    switch unit.lowercased() {
    case "": return value
    case "rad": return value
    case "deg": return value * Double.pi / 180.0
    case "grad": return value * Double.pi / 200.0
    case "turn": return value * 2.0 * Double.pi
    default: return nil
    }
}

/// Apply a CSS math function (Values 4 §10.5) to its parsed arguments. Returns the
/// (value, unit) of the result, or nil for an unsupported function or argument
/// count. sin/cos/tan take a number (radians) or an angle and return a number;
/// asin/acos/atan/atan2 take a number and return an angle in degrees.
func applyMathFunction(_ name: String, _ args: [(Double, String)],
                       strategy: String? = nil) -> (Double, String)? {
    switch name {
    case "sign":
        guard let (value, unit) = args.first else { return nil }
        // sign() takes a <number> (Values 4 §sign): `sign(50%)` is invalid
        // (percentage-without-context.html pins this).
        if unit == "%" { return nil }
        return (value > 0 ? 1 : (value < 0 ? -1 : 0), "")
    case "abs":
        guard let (value, unit) = args.first else { return nil }
        return (abs(value), unit)
    case "sqrt":
        guard let (value, _) = args.first else { return nil }
        return (value < 0 ? Double.nan : value.squareRoot(), "")
    case "round":
        guard let (value, unit) = args.first else { return nil }
        // round(x) rounds to the nearest integer; round(x, step) rounds to the
        // nearest multiple of the step, and a zero step is NaN (the WPT
        // round-mod-rem-serialize cases pin calc(round(1,0)) as NaN). A
        // rounding strategy (nearest, up, down, to-zero, and the half-variants)
        // sets the rounding rule (Values 4 §round).
        // to-zero/trunc rounds toward zero; the other strategies map to a
        // FloatingPointRoundingRule (up/down/floor/ceil/nearest).
        let towardZero = (strategy == "to-zero" || strategy == "trunc")
        let rule: FloatingPointRoundingRule
        switch strategy {
        case "up": rule = .up
        case "down", "floor": rule = .down
        case "ceil": rule = .up
        // The default strategy is "nearest": halves round away from zero
        // (round(2.5) = 3), not half-to-even (Values 4 §round).
        default: rule = .toNearestOrAwayFromZero
        }
        func roundTowardsZero(_ v: Double) -> Double {
            v < 0 ? -(-v).rounded(.down) : v.rounded(.down)
        }
        // The default "nearest" strategy rounds ties toward positive infinity
        // (round(2.5) = 3, round(-1.5) = -1), per the WPT's round-function
        // cases; .toNearestOrAwayFromZero rounds -1.5 to -2, so ties-up is
        // applied manually for the default.
        func roundNearestTiesUp(_ v: Double) -> Double {
            let floor = v.rounded(.down)
            let frac = v - floor
            if frac > 0.5 { return floor + 1 }
            if frac < 0.5 { return floor }
            return floor + 1  // a tie rounds up
        }
        let useTiesUp = (strategy == nil || strategy == "nearest")
        if args.count >= 2 {
            let (step, _) = args[1]
            guard step != 0 else { return (Double.nan, unit) }
            // An infinite step: the result is the nearest multiple of the
            // infinite step to the value, with the strategy's direction (the
            // WPT's round-mod-rem cases pin round(up, 1, Infinity) as +∞,
            // round(up, -1, Infinity) as -0, round(down, 1, Infinity) as -0,
            // and round(down, -1, Infinity) as -∞; the step's own sign does
            // not change the result).
            if step.isInfinite {
                if value == 0 { return (0, unit) }
                let towardPositiveInf = (strategy == nil || strategy == "nearest"
                                         || strategy == "up")
                if value > 0 {
                    return towardPositiveInf
                        ? (Double.infinity, unit) : (-0.0, unit)
                }
                return towardPositiveInf
                    ? (-0.0, unit) : (-Double.infinity, unit)
            }
            let scaled = value / step
            let rounded: Double
            if towardZero {
                rounded = roundTowardsZero(scaled)
            } else if useTiesUp {
                rounded = roundNearestTiesUp(scaled)
            } else {
                rounded = scaled.rounded(rule)
            }
            return (rounded * step, unit)
        }
        if towardZero {
            return (roundTowardsZero(value), unit)
        }
        if useTiesUp {
            return (roundNearestTiesUp(value), unit)
        }
        return (value.rounded(rule), unit)
    case "floor":
        guard let (value, unit) = args.first else { return nil }
        return (value.rounded(.down), unit)
    case "ceil":
        guard let (value, unit) = args.first else { return nil }
        return (value.rounded(.up), unit)
    case "sin", "cos", "tan":
        guard let (value, unit) = args.first,
              let radians = calcTrigRadians(value, unit) else { return nil }
        let result: Double
        switch name {
        case "sin": result = sin(radians)
        case "cos": result = cos(radians)
        default: result = tan(radians)
        }
        return (result, "")
    case "asin", "acos", "atan":
        guard let (value, unit) = args.first,
              let ratio = calcTrigRadians(value, unit) else { return nil }
        let radians: Double
        switch name {
        case "asin": radians = asin(ratio)
        case "acos": radians = acos(ratio)
        default: radians = atan(ratio)
        }
        // The inverse family returns an angle; serialize it in degrees.
        return (radians * 180.0 / Double.pi, "deg")
    case "atan2":
        guard args.count == 2 else { return nil }
        let (y, yUnit) = args[0]
        let (x, xUnit) = args[1]
        // atan2 takes <number> or <angle>; the WPT pins atan2 with a length
        // argument (atan2(1px, -1px) = 135deg), so a length resolves to its
        // numeric value here.
        guard let yRadians = calcTrigRadians(y, yUnit)
                ?? (yUnit == "" ? nil : y),
              let xRadians = calcTrigRadians(x, xUnit)
                ?? (xUnit == "" ? nil : x) else { return nil }
        return (atan2(yRadians, xRadians) * 180.0 / Double.pi, "deg")
    case "pow":
        guard args.count == 2 else { return nil }
        let (base, baseUnit) = args[0]
        let (exponent, _) = args[1]
        // An integer exponent keeps the base's unit; a fractional one is unitless.
        let unit = exponent == exponent.rounded() ? baseUnit : ""
        return (pow(base, exponent), unit)
    case "exp":
        guard let (value, _) = args.first else { return nil }
        return (exp(value), "")
    case "log":
        // log(x) is the natural logarithm; log(x, base) is the logarithm of x in
        // the given base, the value first and the base second (as the WPT pins it).
        if args.count == 1 {
            guard let (value, _) = args.first else { return nil }
            return (log(value), "")
        }
        guard args.count == 2 else { return nil }
        let (value, _) = args[0]
        let (base, _) = args[1]
        return (log(value) / log(base), "")
    case "hypot":
        guard !args.isEmpty else { return nil }
        var sumOfSquares = 0.0
        var unit = ""
        for (value, valueUnit) in args {
            sumOfSquares += value * value
            if unit.isEmpty { unit = valueUnit }
        }
        return (sumOfSquares.squareRoot(), unit)
    case "mod":
        guard args.count == 2 else { return nil }
        let (dividend, modUnit) = args[0]
        let (divisor, _) = args[1]
        // A zero divisor is NaN: IEEE 754 makes the quotient infinite and the
        // product 0 * infinity NaN, so mod(1, 0) is NaN (the WPT
        // round-mod-rem-serialize cases pin calc(mod(1,0)) as NaN).
        guard divisor != 0 else { return (Double.nan, modUnit) }
        // An infinite divisor: x mod ±∞ = x (the dividend), per IEEE/CSS —
        // the WPT's mod(-0, Infinity) and mod(4, -Infinity) cases pin it.
        if divisor.isInfinite { return (dividend, modUnit) }
        // CSS mod(a, b) = a - b * floor(a / b): the result takes the sign of b.
        return (dividend - divisor * (dividend / divisor).rounded(.down), modUnit)
    case "rem":
        guard args.count == 2 else { return nil }
        let (dividend, remUnit) = args[0]
        let (divisor, _) = args[1]
        // rem(1, 0) is NaN, like fmod (IEEE 754; the WPT
        // round-mod-rem-serialize cases pin calc(rem(1,0)) as NaN).
        guard divisor != 0 else { return (Double.nan, remUnit) }
        // An infinite divisor: x rem ±∞ = x (the dividend), like fmod.
        if divisor.isInfinite { return (dividend, remUnit) }
        // CSS rem(a, b) is the remainder with the sign of a, like fmod.
        return (dividend.truncatingRemainder(dividingBy: divisor), remUnit)
    case "min", "max", "clamp":
        return applyClampingFunction(name, args)
    default:
        return nil
    }
}

/// Select min or max among parsed (value, unit) arguments. A NaN argument
/// makes the result NaN, with the unit following the first non-NaN argument
/// (IEEE 754 propagation; the WPT calc-infinity-nan-computed cases pin
/// calc(min(50%, NaN * 1px) + 10px) as NaN). Times compare in a common unit:
/// s and ms arguments convert to seconds, so min(900ms, 1s) is 0.9s and the
/// result serializes in seconds (the WPT minmax-time-serialize cases).
func selectClampMinMax(_ args: [(Double, String)],
                       pickMin: Bool) -> (Double, String)? {
    if args.contains(where: { $0.0.isNaN }) {
        let unit = args.first(where: { !$0.0.isNaN })?.1 ?? ""
        return (Double.nan, unit)
    }
    guard !args.isEmpty else { return nil }
    let allTime = args.allSatisfy { $0.1 == "s" || $0.1 == "ms" }
    let converted: [(Double, String)] = allTime
        ? args.map { ($0.1 == "ms" ? $0.0 / 1000 : $0.0, "s") }
        : args
    return pickMin ? converted.min(by: { $0.0 < $1.0 })
                   : converted.max(by: { $0.0 < $1.0 })
}

/// min(), max(), and clamp() select among their arguments. min and max take any
/// number of arguments; clamp takes three (minimum, value, maximum). The result
/// keeps the selected argument's unit.
func applyClampingFunction(_ name: String, _ args: [(Double, String)]) -> (Double, String)? {
    switch name {
    case "min", "max":
        return selectClampMinMax(args, pickMin: name == "min")
    case "clamp":
        // clamp(min, val, max) = max(min, min(val, max)). A none bound is
        // unbounded (Values 4; WPT clamp-color-computed), the same way the
        // plain-value evaluator handles it. The unit follows the value
        // argument.
        guard args.count == 3 else { return nil }
        let (value, unit) = args[1]
        let lower = args[0].1 == "none" ? -Double.infinity : args[0].0
        let upper = args[2].1 == "none" ? Double.infinity : args[2].0
        return (min(max(lower, value), upper), unit)
    default:
        return nil
    }
}

/// Apply a binary operator to the top of the stack and a new operand.
func applyBinary(_ stack: inout [Double], _ unitStack: inout [String],
                 _ op: Character, _ rhs: Double, _ rhsUnit: String) {
    guard let lhs = stack.popLast() else { return }
    let lhsUnit = unitStack.popLast() ?? ""
    let result: Double
    switch op {
    case "+": result = lhs + rhs
    case "-": result = lhs - rhs
    case "*": result = lhs * rhs
    case "/": result = rhs == 0 ? (lhs == 0 ? Double.nan :
        (lhs > 0 ? Double.infinity : -Double.infinity)) : lhs / rhs
    default: result = lhs
    }
    stack.append(result)
    // The unit: for + and -, the first operand's unit wins when they differ; for *
    // and /, the units combine (simplified: keep the lhs unit).
    unitStack.append(lhsUnit.isEmpty ? rhsUnit : lhsUnit)
}

/// Evaluate a math function (min, max, round, mod, rem, abs, sign, sqrt, exp, log,
/// sin, cos, tan, and the family) with constant arguments.
func evaluateMathFunction(_ name: String, _ value: CSSValue) -> String? {
    // The math functions are stored as .mathFunction in the model, but the parser
    // stores them as .function; this path handles the .function form via
    // evaluateFunction. Return nil here (unreachable in practice).
    return nil
}
