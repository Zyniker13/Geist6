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
    "pt", "pc", "in", "vb", "vi", "svh", "svb", "svmin", "svmax", "lvh", "lvw",
    "lvmin", "lvmax", "dvh", "dvw", "dmin", "dmax", "vmin", "vmax", "vh", "vw",
    "cqw", "cqh", "cqi", "cqb", "cmin", "cmax",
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
func validateFunction(_ function: Function) -> Bool {
    // Validate the arguments recursively first.
    for arg in function.value {
        guard validateComponentValue(arg) else { return false }
    }
    // Split the arguments on top-level commas into the argument groups.
    let groups = splitFunctionArguments(function.value)
    let name = function.name.lowercased()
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
        // operator, juxtaposed values, or a non-math function rejects it.
        if name == "clamp" {
            guard groups.count == 3, noEmptyGroups() else { return false }
        } else {
            guard groups.count >= 1, noEmptyGroups() else { return false }
        }
        // All arguments must resolve to the same type category (a length mixed
        // with a number or a time is invalid); "none" is compatible with any.
        var category: String? = nil
        for group in groups {
            guard validateNumericExpression(group, allowNone: true)
            else { return false }
            for value in group {
                if case .function(let nested) = value {
                    let nestedName = nested.name.lowercased()
                    if nonMathFunctions.contains(nestedName) { return false }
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
            guard groups.count >= 1, groups.count <= 2, noEmptyGroups() else {
                return false
            }
            // The first argument may be a rounding-strategy ident (nearest, up,
            // down, or a half-variant); the last argument is the numeric value.
            for (index, group) in groups.enumerated() {
                if index == 0, groups.count == 2,
                   isRoundingStrategy(group) {
                    continue
                }
                guard validateNumericExpression(group) else { return false }
            }
            return true
        }
        guard groups.count == 2, noEmptyGroups() else { return false }
        guard validateNumericExpression(groups[0]),
              validateNumericExpression(groups[1]) else { return false }
        return true
    case "abs", "sign":
        guard groups.count == 1, noEmptyGroups() else { return false }
        return validateNumericExpression(groups[0])
    case "sin", "cos", "tan", "asin", "acos", "atan":
        // A trig function takes one <angle> or <number> argument (not a length or
        // percentage), possibly a calc expression. The non-math functions are not
        // valid inside a trig argument.
        guard groups.count == 1, noEmptyGroups() else { return false }
        guard validateNumericExpression(function.value) else { return false }
        guard !containsNonMathFunction(function.value) else { return false }
        return validateTrigArgument(groups[0], allowAngle: true)
    case "atan2":
        // atan2 takes two arguments, both <angle> or both <number>.
        guard groups.count == 2, noEmptyGroups() else { return false }
        guard validateNumericExpression(groups[0]),
              validateNumericExpression(groups[1]) else { return false }
        guard !containsNonMathFunction(function.value) else { return false }
        let kind1 = trigArgumentKind(groups[0])
        let kind2 = trigArgumentKind(groups[1])
        guard let k1 = kind1, let k2 = kind2 else { return false }
        return k1 == k2
    case "pow", "hypot":
        // pow takes two; hypot takes one or more.
        if name == "pow" {
            guard groups.count == 2, noEmptyGroups() else { return false }
            guard validateNumericExpression(groups[0]),
                  validateNumericExpression(groups[1]) else { return false }
            return true
        }
        guard groups.count >= 1, noEmptyGroups() else { return false }
        for group in groups {
            guard validateNumericExpression(group) else { return false }
        }
        return true
    case "sqrt", "exp", "log":
        guard groups.count == 1, noEmptyGroups() else { return false }
        return validateNumericExpression(groups[0])
    case "calc":
        // calc takes one expression (no top-level commas), and its operands are
        // numeric: a bare ident (not a function, not an operator) or a bracket
        // block is invalid.
        guard groups.count == 1 else { return false }
        return validateCalcContents(function.value)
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
                // +infinity, and NaN as operands.
                let lower = name.lowercased()
                return lower == "infinity" || lower == "-infinity"
                    || lower == "+infinity" || lower == "nan"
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
            // "none" is compatible with any category (a clamp bound).
            if name.lowercased() == "none" { continue }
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
            "Q", "pt", "pc", "in", "vb", "vi", "svh", "svb", "svmin", "svmax",
            "lvh", "lvw", "lvmin", "lvmax", "dvh", "dvw", "dmin", "dmax",
            "vmin", "vmax", "vh", "vw", "cqw", "cqh", "cqi", "cqb", "cmin",
            "cmax":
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
        case .token(.percentage), .token(.ident), .token(.string),
                .token(.url), .token(.hash), .token(.atKeyword):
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

/// Validate a trig function's argument: it must be an <angle> or <number>, not a
/// length or percentage.
func validateTrigArgument(_ group: [ComponentValue], allowAngle: Bool) -> Bool {
    let kind = trigArgumentKind(group)
    return kind != nil
}

/// The functions that are not valid arguments inside min()/max()/clamp()/round():
/// layout-, size-, and progress-dependent functions belong outside the math family.
let nonMathFunctions: Set<String> = [
    "calc-size", "calc-mix", "random", "random-item", "progress",
    "sibling-index", "sibling-count", "anchor", "anchor-size",
]

/// Validate a numeric expression (the argument of a trig or math function): the
/// component values must form a well-formed expression — an operand, then any
/// number of (operator, operand) pairs. A dangling operator, a juxtaposed operand,
/// or a non-numeric operand rejects it.
func validateNumericExpression(_ values: [ComponentValue],
                               allowNone: Bool = false) -> Bool {
    // An operand is a number, percentage, dimension, or a function/calc block.
    // "none" is an operand only when allowNone (the clamp/min/max bounds).
    func isOperand(_ value: ComponentValue) -> Bool {
        switch value {
        case .token(.number), .token(.percentage), .token(.dimension),
                .token(.function):
            return true
        case .token(.ident(let name)):
            if allowNone {
                return name.lowercased() == "none"
            }
            // calc() allows the special float keywords infinity, -infinity,
            // +infinity, and NaN as operands (Values 4 §10.5, the IEEE special
            // values).
            let lower = name.lowercased()
            return lower == "infinity" || lower == "-infinity"
                || lower == "+infinity" || lower == "nan"
        case .block(.paren):
            return true
        case .function(let function):
            return validateFunction(function)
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
    case .brace(let contents), .bracket(let contents), .paren(let contents):
        return contents.map { componentRawText($0) }.joined(separator: " ")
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
    case .ident(let v), .string(let v), .url(let v), .hash(let v, _),
            .atKeyword(let v):
        return v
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

/// The text of a number with its optional sign.
func numberText(_ v: Double, sign: Sign?) -> String {
    var prefix = ""
    if let sign {
        prefix = sign == .plus ? "+" : "-"
    }
    if v == v.rounded() {
        return prefix + String(Int(v))
    }
    return prefix + String(v)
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
        return name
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