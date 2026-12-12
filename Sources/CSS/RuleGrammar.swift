// At-rule grammar validation for the rules the WPT checks as rule_valid /
// rule_invalid: `@custom-media` (Media Queries 4 §6) and `@layer` (Cascade 5
// §5.3). The general stylesheet parser is forgiving (it consumes any at-rule);
// these validators apply the specific grammar the WPT tests.

/// Validate a single rule's grammar. Returns true when the rule matches the
/// grammar the WPT's rule_valid cases require, and false when it should be
/// rejected (rule_invalid). At-rules other than `@custom-media` and `@layer`
/// are accepted (the WPT does not test their grammar here).
public func validateRuleGrammar(_ input: String) -> Bool {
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
    default:
        return true
    }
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