// random-item() (Values 5, #funcdef-random-item): pick one item from a
// list using a random key. A `fixed <number>` key makes the choice
// deterministic — the index is floor(fixed * count), clamped to the last
// item — and the WPT's computed cases use it. The other keys (auto, a
// <custom-ident>, element-scoped, property-scoped, and their combinations)
// are non-deterministic, and the WPT accepts any item for them: its
// expected value is a list of serializations. This evaluator picks the
// indexed item for fixed and the first item for every other key, which
// satisfies both shapes.

/// Evaluate random-item()'s argument text: a seed key, a comma, then one or
/// more items. Returns the serialization of the selected item, or nil when
/// the arguments do not form a random-item() call: no items, a malformed or
/// non-finite fixed key, or an item that does not evaluate.
func evaluateRandomItem(_ argsText: String) -> String? {
    let values = parseComponentValueList(argsText)
    // The seed key runs to the first top-level comma; the items follow.
    // Braces and functions nest their contents, so their commas are not
    // top-level and font-list items keep them intact.
    guard let commaIndex = values.firstIndex(where: {
        if case .token(.comma) = $0 { return true }
        return false
    }) else {
        return nil
    }
    let seed = Array(values[..<commaIndex]).filter(isMeaningfulComponent)
    var fixed: Double?
    if let first = seed.first, case .token(.ident(let name)) = first,
       name.lowercased() == "fixed" {
        guard seed.count == 2 else { return nil }
        guard let value = fixedKeyNumber(seed[1]), value.isFinite else {
            return nil
        }
        fixed = value
    }
    // The items: everything after the first top-level comma, split at the
    // remaining top-level commas.
    var items: [[ComponentValue]] = []
    var current: [ComponentValue] = []
    for value in values[values.index(after: commaIndex)...] {
        if case .token(.comma) = value {
            items.append(current)
            current = []
        } else {
            current.append(value)
        }
    }
    items.append(current)
    let itemLists = items.map { $0.filter(isMeaningfulComponent) }
        .filter { !$0.isEmpty }
    guard let firstItem = itemLists.first else { return nil }
    if let fixed {
        let count = itemLists.count
        let scaled = fixed * Double(count)
        let index: Int
        if !(scaled > 0) {
            index = 0
        } else if scaled >= Double(count) {
            index = count - 1
        } else {
            index = Int(scaled.rounded(.down))
        }
        return serializeSelectedItem(itemLists[index])
    }
    return serializeSelectedItem(firstItem)
}

/// The number a fixed key's argument resolves to: a number token, or a
/// calc() whose computed value is a number. Returns nil otherwise.
func fixedKeyNumber(_ value: ComponentValue) -> Double? {
    switch value {
    case .token(.number(let text, _, _, _)):
        return Double(text)
    case .function(let function) where function.name.lowercased() == "calc":
        let text = function.value.map { componentRawText($0) }
            .joined(separator: " ")
        guard let result = evaluateCalc(text) else { return nil }
        return Double(result.trimmingCharacters(in: .whitespaces))
    default:
        return nil
    }
}

/// Serialize a selected item: a brace-enclosed font list serializes as its
/// families joined with ", " (the WPT expects {Times, serif} to compute to
/// "Times, serif"); any other item evaluates as a value and serializes to
/// its computed form.
func serializeSelectedItem(_ item: [ComponentValue]) -> String? {
    if item.count == 1, case .block(.brace(let contents)) = item[0] {
        var families: [String] = []
        var current: [ComponentValue] = []
        for value in contents {
            if case .token(.comma) = value {
                families.append(familyText(current))
                current = []
            } else {
                current.append(value)
            }
        }
        families.append(familyText(current))
        return families.joined(separator: ", ")
    }
    if item.count == 1, let value = cssValue(from: item[0]) {
        return evaluateValue(value)
    }
    // A multi-component item, or one cssValue(from:) does not cover:
    // re-parse its raw text as a value.
    let text = item.map { componentRawText($0) }.joined(separator: " ")
    guard let value = parseValue(text) else { return nil }
    return evaluateValue(value)
}

/// The raw text of one font family: its components' raw text, trimmed.
func familyText(_ components: [ComponentValue]) -> String {
    return components.map { componentRawText($0) }.joined()
        .trimmingCharacters(in: .whitespaces)
}

/// Whether a component value is not whitespace: the seed and item splits
/// skip whitespace components.
private func isMeaningfulComponent(_ value: ComponentValue) -> Bool {
    if case .token(.whitespace) = value { return false }
    return true
}