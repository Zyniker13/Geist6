// calc-mix(): the weighted-average function of CSS Values 5.
//
// calc-mix() takes a comma-separated list of items, each a value expression
// optionally followed by a weight percentage, and computes the weighted
// average of the items (css-values-5, the calc-mix-function). This file holds
// the evaluator: `evaluateCalcMix` is the top-level entry point (the parser
// stores the function as a .function), and `CalcParser.parseCalcMix` handles
// the same function nested inside calc(), where the token stream is already
// flattened.

/// Evaluate calc-mix() at the top level: `argsText` is the function's
/// argument list (without the name and parentheses). Returns nil when an
/// item cannot be resolved without layout context (sibling-index(), var())
/// or the item values have incompatible units.
func evaluateCalcMix(_ argsText: String) -> String? {
    // The same re-tokenize and flatten the calc() evaluator does, so a nested
    // function becomes a .function Token followed by its contents.
    let values = parseComponentValueList(argsText)
    var tokens: [Token] = []
    flattenComponentValues(values, into: &tokens)
    var parser = CalcParser(tokens: tokens)
    guard let (value, unit) = parser.parseCalcMix(consumeCloseParen: false),
          parser.isAtEnd else {
        return nil
    }
    if value.isNaN {
        // A NaN result computes to 0, the same as a NaN calc() (Values 4 §10.4).
        return "0" + normalizeNaNUnit(unit)
    }
    return numberText(value, sign: nil) + unit
}

/// One calc-mix item after splitting: the value tokens, the weight as a
/// fraction (nil when the item has no weight), and whether a weight was
/// present but could not be evaluated (an unresolvable calc() weight).
struct CalcMixItem {
    var valueTokens: [Token]
    var weight: Double?
    var weightUnresolvable: Bool
}

extension CalcParser {
    /// Parse a calc-mix() item list. The function token has already consumed
    /// its "(", so `consumeCloseParen` says whether a matching ")" follows the
    /// last item (true inside calc(), false at the top level, where the items
    /// run to the end of the token stream). Items split at top-level commas;
    /// each item is a value expression optionally followed by a weight.
    /// Returns the mixed (value, unit), or nil when an item cannot be parsed.
    mutating func parseCalcMix(consumeCloseParen: Bool) -> (Double, String)? {
        var items: [[Token]] = []
        var current: [Token] = []
        var depth = 0
        var i = index
        while i < tokens.count {
            let token = tokens[i]
            switch token {
            case .function, .openParen:
                depth += 1
                current.append(token)
            case .closeParen:
                guard depth > 0 else {
                    // The closing paren of the calc-mix() itself.
                    guard consumeCloseParen else { return nil }
                    items.append(current)
                    index = i + 1
                    return mixCalcMixItems(items)
                }
                depth -= 1
                current.append(token)
            case .comma where depth == 0:
                items.append(current)
                current = []
            default:
                current.append(token)
            }
            i += 1
        }
        // The top-level form: the items run to the end of the token stream.
        guard !consumeCloseParen else { return nil }
        items.append(current)
        index = i
        return mixCalcMixItems(items)
    }
}

/// Mix the parsed calc-mix items into one (value, unit), or nil when an item
/// cannot be resolved. The rules (css-values-5, the calc-mix-function):
///
/// - A weight clamps to [0%, 100%]; a weight that needs layout context
///   (sibling-index(), var()) makes the whole function unresolvable.
/// - An item without a weight shares the percentage left over after the
///   explicit weights (100% minus their sum, never below 0%) equally with the
///   other weightless items.
/// - An item whose weight is 0% contributes nothing and its value is not
///   evaluated, so it may hold a value that needs context.
/// - The result is Σ(value × weight) / max(1, Σweight); every item that
///   contributes must have the same unit.
/// - When every weight is 0%, the result is 0 in the first item's unit.
func mixCalcMixItems(_ items: [[Token]]) -> (Double, String)? {
    guard !items.isEmpty else { return nil }
    var parsed: [CalcMixItem] = []
    for item in items {
        let weightRange = calcMixWeightRange(item)
        var valueTokens = Array(item[0..<(weightRange?.lowerBound ?? item.count)])
        while let last = valueTokens.last, case .whitespace = last {
            valueTokens.removeLast()
        }
        var weight: Double?
        var weightUnresolvable = false
        if let range = weightRange {
            let weightTokens = Array(item[range])
            if weightTokens.count == 1, case .percentage(_, let v, _, _) = weightTokens[0] {
                weight = min(max(v / 100.0, 0), 1)
            } else if weightTokens.count >= 2,
                      case .function = weightTokens[0],
                      case .closeParen = weightTokens[weightTokens.count - 1] {
                // A calc(...) block wrapping the weight: it must evaluate to a
                // percentage.
                let block = Array(weightTokens[1..<weightTokens.count - 1])
                var parser = CalcParser(tokens: block)
                if let (weightValue, weightUnit) = parser.parseExpression(),
                   parser.isAtEnd, weightUnit == "%" {
                    weight = min(max(weightValue / 100.0, 0), 1)
                } else {
                    weightUnresolvable = true
                }
            } else {
                weightUnresolvable = true
            }
        }
        parsed.append(CalcMixItem(valueTokens: valueTokens,
                                  weight: weight,
                                  weightUnresolvable: weightUnresolvable))
    }
    if parsed.contains(where: { $0.weightUnresolvable }) { return nil }
    // Fill in the missing weights: they share the leftover percentage equally.
    let explicitSum = parsed.reduce(0.0) { $0 + ($1.weight ?? 0) }
    let missing = parsed.filter { $0.weight == nil }.count
    if missing > 0 {
        let share = max(0, 1 - explicitSum) / Double(missing)
        for position in parsed.indices where parsed[position].weight == nil {
            parsed[position].weight = share
        }
    }
    let weightSum = parsed.reduce(0.0) { $0 + ($1.weight ?? 0) }
    if weightSum == 0 {
        // Every weight is 0%: the result is 0 in the first item's unit.
        return (0, calcMixFirstUnit(parsed[0].valueTokens))
    }
    var weightedSum = 0.0
    var unit: String?
    for item in parsed {
        let weight = item.weight ?? 0
        if weight == 0 { continue }
        var parser = CalcParser(tokens: item.valueTokens)
        guard let (value, itemUnit) = parser.parseExpression(),
              parser.isAtEnd, itemUnit != "none" else { return nil }
        if let existing = unit {
            guard existing == itemUnit else { return nil }
        } else {
            unit = itemUnit
        }
        weightedSum += value * weight
    }
    let result = weightedSum / max(1, weightSum)
    if result.isNaN {
        return (0, normalizeNaNUnit(unit ?? ""))
    }
    return (result, unit ?? "")
}

/// The range of an item's trailing weight, or nil when the item has no
/// weight. The weight is a trailing percentage token, or a trailing function
/// or paren block; a weight preceded by an arithmetic operator (+ - * /) is
/// part of the value expression instead. The range covers the weight tokens
/// only; the value tokens are everything before it.
func calcMixWeightRange(_ item: [Token]) -> Range<Int>? {
    var i = item.count
    while i > 0, case .whitespace = item[i - 1] { i -= 1 }
    guard i > 0 else { return nil }
    switch item[i - 1] {
    case .percentage:
        guard !calcOperatorPrecedes(item, before: i - 1) else { return nil }
        // A weight must follow a value: a lone percentage (nothing but
        // whitespace before it) is the item's value, not its weight.
        var k = i - 1
        while k > 0 {
            k -= 1
            if case .whitespace = item[k] { continue }
            return (i - 1)..<i
        }
        return nil
    case .closeParen:
        // Walk back to the block's opening token with a depth counter.
        var depth = 0
        var j = i - 1
        while j >= 0 {
            switch item[j] {
            case .closeParen:
                depth += 1
            case .function, .openParen:
                depth -= 1
                if depth == 0 {
                    guard !calcOperatorPrecedes(item, before: j) else { return nil }
                    // Walk forward to the block's matching close paren: the
                    // block may be followed by whitespace before the item
                    // ends (the value parser joins component raw texts with
                    // spaces, so argsText carries extra whitespace tokens).
                    var k = j
                    var closeDepth = 0
                    while k < item.count {
                        switch item[k] {
                        case .closeParen:
                            closeDepth -= 1
                            if closeDepth == 0 { return j..<(k + 1) }
                        case .function, .openParen:
                            closeDepth += 1
                        default:
                            break
                        }
                        k += 1
                    }
                    return nil
                }
            default:
                break
            }
            j -= 1
        }
        return nil
    default:
        return nil
    }
}

/// Whether an arithmetic operator (+ - * /) precedes the token at `index`
/// (skipping whitespace): a trailing weight preceded by an operator belongs
/// to the value expression, not to the item's weight.
func calcOperatorPrecedes(_ item: [Token], before index: Int) -> Bool {
    var i = index
    while i > 0 {
        i -= 1
        switch item[i] {
        case .whitespace:
            continue
        case .delim(let c):
            return c == "+" || c == "-" || c == "*" || c == "/"
        default:
            return false
        }
    }
    return false
}

/// The unit of a first calc-mix item when every weight is 0%: evaluate its
/// value tokens when they are resolvable, otherwise take the unit of the
/// first percentage or dimension token (a zero-weight item may hold a value
/// that needs layout context). Unitless when neither is found.
func calcMixFirstUnit(_ valueTokens: [Token]) -> String {
    var parser = CalcParser(tokens: valueTokens)
    if let (_, unit) = parser.parseExpression(), parser.isAtEnd,
       unit != "none" {
        return unit
    }
    for token in valueTokens {
        switch token {
        case .percentage:
            return "%"
        case .dimension(_, _, _, _, let unit):
            return calcMixUnitName(unit)
        default:
            continue
        }
    }
    return ""
}

/// The unit name after em/rem resolution (1em = 1rem = 16px, the default
/// font size), the same resolution the calc evaluator applies.
func calcMixUnitName(_ unit: String) -> String {
    switch unit.lowercased() {
    case "em", "rem":
        return "px"
    default:
        return unit
    }
}