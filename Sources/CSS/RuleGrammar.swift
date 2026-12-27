// At-rule grammar validation for the rules the WPT checks as rule_valid /
// rule_invalid: `@custom-media` (Media Queries 4 §6) and `@layer` (Cascade 5
// §5.3). The general stylesheet parser is forgiving (it consumes any at-rule);
// these validators apply the specific grammar the WPT tests.

/// Validate a single rule's grammar. Returns true when the rule matches the
/// grammar the WPT's rule_valid cases require, and false when it should be
/// rejected (rule_invalid). At-rules other than `@custom-media` and `@layer`
/// are accepted (the WPT does not test their grammar here).
public func validateRuleGrammar(_ input: String) -> Bool {
    // The rule must parse as exactly one rule with nothing after it: a stray
    // `}` or an unclosed `(` that the forgiving stylesheet parser folds into
    // the rule (`@scope }`, `@scope (.a`) is not a valid rule. parseRule
    // enforces "one rule and nothing else".
    guard Parser.parseRule(input) != nil else { return false }
    // Parse the input as a stylesheet and take the single rule.
    let rules = Parser.parseStyleSheet(input)
    guard rules.count == 1, case .at(let atRule) = rules[0] else {
        // Not a single at-rule: the WPT's rule cases are all at-rules.
        return false
    }
    let name = atRule.name.lowercased()
    switch name {
    case "custom-media":
        return validateCustomMedia(atRule)
    case "layer":
        return validateLayer(atRule)
    case "scope":
        // The @scope prelude's parens must balance in the ORIGINAL input: the
        // forgiving parser closes an unclosed `(` at EOF and serializes the
        // block with a closing paren, so the prelude alone cannot tell
        // `@scope (.a` (invalid) from `@scope (.a)` (valid).
        guard hasBalancedParens(input) else { return false }
        return validateScope(atRule)
    default:
        return true
    }
}

/// Whether a string's parentheses balance: every `(` has a matching `)` and
/// no `)` appears before its `(`. A string with unbalanced parens (`@scope (.a`,
/// `@scope )))`) is not a valid rule.
func hasBalancedParens(_ text: String) -> Bool {
    var depth = 0
    for c in text {
        if c == "(" { depth += 1 }
        else if c == ")" {
            depth -= 1
            if depth < 0 { return false }
        }
    }
    return depth == 0
}

/// Validate an `@scope` rule (CSS Scoping 1 §scope-at-rule, as the WPT's
/// at-scope-parsing.html tests it): the prelude is empty (a bare `@scope` is
/// valid), or a parenthesized selector list (the scope-start), optionally
/// followed by ` to ` and another parenthesized selector list (the
/// scope-end). A bare ident without parens (`@scope div`, `@scope creep`) is
/// invalid; `@scope to (.a)` (a scope-end without a scope-start) is valid;
/// relative selectors (`&`, `> .b`, `+ .b`, `~ .b`) are valid inside the
/// parens; an empty selector list (`@scope ()`), an invalid selector
/// (`@scope (.c <> .d)`, `@scope (div::before)`), and unbalanced parens
/// (`@scope (`, `@scope )))`) are invalid.
func validateScope(_ atRule: AtRule) -> Bool {
    let text = scopePreludeText(atRule.prelude)
        .trimmingCharacters(in: .whitespaces)
    // A bare `@scope` (empty prelude) is valid.
    guard !text.isEmpty else { return true }
    // An unclosed `(` in the prelude (`@scope (.a`) is invalid: the
    // forgiving parser consumes to EOF, so count the parens — an unbalanced
    // count means the selector list never closed.
    var parenDepth = 0
    for c in text {
        if c == "(" { parenDepth += 1 }
        else if c == ")" { parenDepth -= 1 }
        if parenDepth < 0 { return false }
    }
    guard parenDepth == 0 else { return false }
    // Split on the top-level `to` (the scope-end separator). The `to` keyword
    // is a bare ident, so it may sit without surrounding spaces
    // (`@scope (.a)to (.b)`).
    let parts = splitScopePrelude(text)
    // A `to` with nothing after it (`@scope to`) is invalid: the scope-end
    // requires a selector list.
    if parts.end == nil, parts.start == nil { return false }
    // The scope-start: when present it must be a parenthesized selector list.
    // A scope-end without a scope-start (`@scope to (.a)`) has no start.
    if let start = parts.start {
        let trimmed = start.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            // An empty start with a scope-end is invalid (`@scope  to (.a)`).
            return false
        }
        guard let inner = unparenthesizedSelectorList(trimmed) else {
            return false
        }
        if !isValidScopeSelectorList(inner) { return false }
    }
    // The scope-end: when present it must be a parenthesized selector list.
    if let end = parts.end {
        let trimmed = end.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        guard let inner = unparenthesizedSelectorList(trimmed) else {
            return false
        }
        if !isValidScopeSelectorList(inner) { return false }
    }
    return true
}

/// Strip one layer of wrapping parentheses from a scope selector list's text:
/// `(.a)` becomes `.a`. Returns nil when the text is not wrapped in matching
/// parentheses (a bare ident, unbalanced parens).
func unparenthesizedSelectorList(_ text: String) -> String? {
    guard text.hasPrefix("("), text.hasSuffix(")"), text.count >= 2 else {
        return nil
    }
    let inner = String(text.dropFirst().dropLast())
    // The closing paren must be the last character (not a nested close like
    // `:not(.a))`); check the parens balance.
    var depth = 0
    for c in text {
        if c == "(" { depth += 1 }
        else if c == ")" { depth -= 1 }
        if depth == 0 && c != text.last { return nil }  // closed early
        if depth < 0 { return nil }
    }
    guard depth == 0 else { return nil }
    return inner.trimmingCharacters(in: .whitespaces)
}

/// Whether a scope selector list is valid: every top-level comma-separated
/// item parses as a selector, allowing the relative-selector forms a
/// scope-end accepts (`&`, `> .b`, `+ .b`, `~ .b`, and `&` alone). A comma
/// inside a function (`:is(div, span)`) is not a separator. An empty list is
/// invalid; a pseudo-element (`div::before`) is invalid (a scope selector
/// matches an element, not a pseudo-element).
func isValidScopeSelectorList(_ text: String) -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return false }
    for item in splitTopLevelCommas(trimmed) {
        let piece = item.trimmingCharacters(in: .whitespaces)
        guard !piece.isEmpty else { return false }
        // A pseudo-element is invalid in a scope selector.
        if piece.contains("::") { return false }
        // A relative selector: `&` alone, a leading combinator (>, +, ~)
        // followed by a selector, or a sequence of `&` and combinators
        // (`& > &`). The scope-end accepts these.
        if let first = piece.first, first == "&" || first == ">"
            || first == "+" || first == "~" {
            if piece == "&" { continue }
            if piece.contains("::") { return false }
            if !isValidRelativeScopeSelector(piece) { return false }
            continue
        }
        if parseSelector(piece) == nil { return false }
    }
    return true
}



/// The raw text of an @scope prelude. The full serializer (not
/// componentRawText, which joins a paren block's contents with spaces and
/// breaks a class selector like ".a" into ". a").
func scopePreludeText(_ prelude: [ComponentValue]) -> String {
    return serialize(componentValues: prelude)
}

/// Whether a piece is a valid relative scope selector: `&` alone, a leading
/// combinator (>, +, ~) followed by a valid selector, or a sequence of `&`
/// and combinators (`& > &`, `& + &`). The scope-end accepts these; the
/// ordinary selector parser does not allow a leading combinator or a bare
/// `&` compound, so validate the shape directly.
func isValidRelativeScopeSelector(_ piece: String) -> Bool {
    // Tokenize into a sequence of & anchors, combinators, and other tokens.
    // A valid relative scope selector is a non-empty sequence where every
    // token is either `&`, a combinator (>, +, ~), or whitespace, and the
    // sequence starts and ends with an & anchor (not a combinator).
    var tokens: [String] = []
    var current = ""
    for c in piece {
        if c == "&" || c == ">" || c == "+" || c == "~" {
            if !current.trimmingCharacters(in: .whitespaces).isEmpty {
                tokens.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            }
            tokens.append(String(c))
        } else {
            current.append(c)
        }
    }
    if !current.trimmingCharacters(in: .whitespaces).isEmpty {
        tokens.append(current.trimmingCharacters(in: .whitespaces))
    }
    guard !tokens.isEmpty else { return false }
    // The first token is an & anchor or a combinator (the `> .b` form: a
    // leading combinator with no preceding &); the last token is an & anchor
    // or a selector fragment (not a combinator).
    let combinators: Set<String> = [">", "+", "~"]
    guard let first = tokens.first, first == "&" || combinators.contains(first)
    else { return false }
    guard let last = tokens.last, last != ">", last != "+", last != "~"
    else { return false }
    // Between anchors, only combinators and whitespace are allowed; a
    // leading combinator (>, +, ~) with no preceding & is the
    // `> .b` form, which the first-token check already excludes — so a
    // token sequence like [&, >, .b] has .b (a selector) after the
    // combinator, which is valid. Validate: every token is &, a combinator,
    // or a valid selector fragment.
    var i = 0
    while i < tokens.count {
        let t = tokens[i]
        if t == "&" || t == ">" || t == "+" || t == "~" {
            i += 1
            continue
        }
        // A selector fragment: it must parse as a selector (possibly with a
        // leading combinator already consumed). Validate it parses.
        if parseSelector(t) == nil { return false }
        i += 1
    }
    return true
}

/// Split an @scope prelude on the top-level `to` separator: the scope-start
/// and the optional scope-end. The `to` keyword is a bare ident token, so it
/// may sit without surrounding spaces (`@scope (.a)to (.b)`,
/// `@scope (.a)to(.b)`); the split finds the `to` ident that is not part of a
/// larger word and is not inside parentheses. A leading `to` (no scope-start)
/// splits with an empty start.
func splitScopePrelude(_ text: String)
    -> (start: String?, end: String?) {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    // Find the top-level `to` ident: a `to` that is not inside parentheses
    // and is not part of a longer ident (no letter/digit/-/_ before or after).
    if let range = topLevelToRange(trimmed) {
        let start = String(trimmed[trimmed.startIndex..<range.lowerBound])
            .trimmingCharacters(in: .whitespaces)
        let end = String(trimmed[range.upperBound...])
            .trimmingCharacters(in: .whitespaces)
        return (start.isEmpty ? nil : start, end.isEmpty ? nil : end)
    }
    return (trimmed, nil)
}

/// The range of the top-level `to` keyword in a scope prelude: a `to` that is
/// not inside parentheses and is not part of a longer identifier. Returns nil
/// when there is no such `to` (the prelude is a single scope-start).
func topLevelToRange(_ text: String) -> Range<String.Index>? {
    var depth = 0
    var index = text.startIndex
    while index < text.endIndex {
        let c = text[index]
        if c == "(" { depth += 1 }
        else if c == ")" { depth > 0 ? (depth -= 1) : nil }
        // At depth 0, a `to` ident bounded by non-ident characters is the
        // separator.
        if depth == 0, c == "t" || c == "T" {
            let next = text.index(after: index)
            if next < text.endIndex, text[next] == "o" || text[next] == "O" {
                let after = text.index(next, offsetBy: 1)
                let beforeIsIdentChar = index > text.startIndex
                    && isIdentChar(text[text.index(before: index)])
                let afterIsIdentChar = after < text.endIndex
                    && isIdentChar(text[after])
                if !beforeIsIdentChar && !afterIsIdentChar {
                    return index..<after
                }
                index = after
                continue
            }
        }
        index = text.index(after: index)
    }
    return nil
}

/// Whether a character is part of a CSS identifier (a letter, digit, `-`, or
/// `_`, or a non-ASCII code point).
func isIdentChar(_ c: Character) -> Bool {
    if c.isLetter || c.isNumber || c == "-" || c == "_" { return true }
    // A non-ASCII character (above the ASCII range) is an ident char in CSS.
    return !c.isASCII
}

/// Whether a selector list is valid: every comma-separated item parses as a
/// selector. An empty list is invalid; an item that does not parse makes the
/// list invalid.
func isValidSelectorList(_ text: String) -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return false }
    for item in trimmed.split(separator: ",") {
        let piece = item.trimmingCharacters(in: .whitespaces)
        guard !piece.isEmpty else { return false }
        guard parseSelector(piece) != nil else { return false }
    }
    return true
}

/// Validate an `@custom-media` rule (Media Queries 4 §6): `@custom-media
/// <custom-property-name> <media-query>`. The name must be a custom property
/// (start with `--`), and the prelude after it must be a single media query.
func validateCustomMedia(_ atRule: AtRule) -> Bool {
    // The prelude is the name followed by the media query. Find the first
    // component (the custom property name).
    guard let firstName = customPropertyName(from: atRule.prelude) else {
        return false
    }
    // The name must start with "--".
    guard firstName.hasPrefix("--") else { return false }
    // The rest of the prelude (after the name) is the media query; it must be
    // a single, non-empty query.
    let queryText = mediaQueryText(afterName: firstName, in: atRule.prelude)
    guard !queryText.isEmpty else { return false }
    // A trailing "!" or a second query makes it invalid.
    if queryText.contains("!") { return false }
    // The query must parse as a media query (serializeAndCheckMediaQuery).
    return isValidMediaQuery(queryText)
}

/// The custom property name at the start of the prelude, as raw text. A custom
/// property name starts with `--`; the leading dashes may be separate `-` delim
/// tokens, so collect them. Returns nil when the prelude is empty.
func customPropertyName(from prelude: [ComponentValue]) -> String? {
    var name = ""
    var done = false
    for value in prelude {
        if case .token(.whitespace) = value {
            if !name.isEmpty { break }  // the name ended
            continue
        }
        if done { break }
        // Collect leading `-` delim tokens (the `--` prefix) and the first ident.
        if case .token(.delim("-")) = value, name.hasPrefix("--") == false {
            name += "-"
            continue
        }
        // The name body: an ident or a hash.
        name += componentRawText(value)
        done = true
        break
    }
    return name.isEmpty ? nil : name
}

/// The media query text after the custom property name in the prelude.
func mediaQueryText(afterName name: String, in prelude: [ComponentValue]) -> String {
    var seenName = false
    var parts: [String] = []
    for value in prelude {
        if case .token(.whitespace) = value {
            if seenName { parts.append(" ") }
            continue
        }
        if !seenName {
            seenName = true
            continue  // skip the name itself
        }
        parts.append(componentRawText(value))
    }
    return parts.joined(separator: "").trimmingCharacters(in: .whitespaces)
}

/// Whether a media query text is valid for @custom-media: a media query (possibly
/// a comma-separated list), with no trailing "!" and no trailing content after a
/// keyword query.
func isValidMediaQuery(_ query: String) -> Bool {
    // A trailing "!" is invalid.
    if query.contains("!") { return false }
    // The query must serialize to something other than the empty string.
    let serialized = parseAndSerializeMediaQuery(query)
    if serialized.isEmpty { return false }
    // A keyword query ("true"/"false"/"all") followed by more content is invalid
    // ("false true"): the serialized form would keep the trailing content, which
    // a keyword query does not allow.
    let firstWord = serialized.split(separator: " ").first.map(String.init)?.lowercased()
    if firstWord == "true" || firstWord == "false" || firstWord == "all" {
        // A keyword query must stand alone (no trailing content beyond commas).
        let trimmed = serialized.trimmingCharacters(in: .whitespaces)
        // Split on top-level commas; each part must be a bare keyword.
        var depth = 0
        var part = ""
        var parts: [String] = []
        for c in trimmed {
            if c == "(" { depth += 1 }
            if c == ")" { if depth > 0 { depth -= 1 } }
            if c == "," && depth == 0 {
                parts.append(part)
                part = ""
            } else {
                part.append(c)
            }
        }
        parts.append(part)
        for p in parts {
            let t = p.trimmingCharacters(in: .whitespaces).lowercased()
            if t != "true" && t != "false" && t != "all" {
                return false
            }
        }
    }
    return true
}

/// Validate an `@layer` rule (Cascade 5 §5.3). The statement form (`@layer A;`
/// or `@layer A, B;`) takes one or more comma-separated layer names; the block
/// form (`@layer { ... }` or `@layer A { ... }`) takes at most one name. A
/// name is a dotted identifier (letters, digits, `-`, `_`, and `.`); spaces
/// around the dot are not allowed.
func validateLayer(_ atRule: AtRule) -> Bool {
    let hasBlock = atRule.block != nil
    // The prelude is the layer name list (possibly empty for an anonymous block).
    let preludeText = layerPreludeText(atRule.prelude)
    let trimmed = preludeText.trimmingCharacters(in: .whitespaces)
    if hasBlock {
        // The block form: an empty prelude (anonymous) or a single name.
        if trimmed.isEmpty { return true }
        // A single name (no top-level comma).
        if containsTopLevelComma(trimmed) { return false }
        return isValidLayerNameList(trimmed)
    }
    // The statement form: one or more comma-separated names; an empty prelude
    // is invalid.
    if trimmed.isEmpty { return false }
    return isValidLayerNameList(trimmed)
}

/// The prelude text of an @layer rule, reconstructed from its components.
func layerPreludeText(_ prelude: [ComponentValue]) -> String {
    return prelude.map { componentRawText($0) }.joined(separator: "")
}

/// Whether a text contains a top-level comma (not inside parentheses or a
/// string).
func containsTopLevelComma(_ text: String) -> Bool {
    var depth = 0
    for c in text {
        if c == "(" { depth += 1 }
        if c == ")" { if depth > 0 { depth -= 1 } }
        if c == "," && depth == 0 { return true }
    }
    return false
}

/// Whether a layer name list is valid: comma-separated dotted identifiers,
/// with no spaces around the dots or within a name.
func isValidLayerNameList(_ text: String) -> Bool {
    // Split on top-level commas.
    var names: [String] = []
    var current = ""
    var depth = 0
    for c in text {
        if c == "(" { depth += 1 }
        if c == ")" { if depth > 0 { depth -= 1 } }
        if c == "," && depth == 0 {
            names.append(current)
            current = ""
        } else {
            current.append(c)
        }
    }
    names.append(current)
    for name in names {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return false }
        // A name with internal spaces (e.g. "A . A") is invalid.
        if trimmed.contains(" ") { return false }
        if !isValidLayerName(trimmed) { return false }
    }
    return true
}

/// Whether a single layer name is valid: a dotted identifier (identifiers and
/// dots, no leading/trailing dot, no double dot).
func isValidLayerName(_ name: String) -> Bool {
    if name.isEmpty { return false }
    if name.hasPrefix(".") || name.hasSuffix(".") { return false }
    if name.contains("..") { return false }
    for c in name {
        if c.isLetter || c.isNumber || c == "-" || c == "_" || c == "." {
            continue
        }
        return false
    }
    return true
}