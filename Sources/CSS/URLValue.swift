// url() with request modifiers (Values 4 §7, the url-request-modifiers
// grammar): a quoted URL followed by zero or more of cross-origin(),
// integrity(), and referrer-policy(), in any input order. The computed
// serialization lists the modifiers in the canonical order cross-origin,
// integrity, referrer-policy, and rejects a modifier whose name or value is
// not one the grammar allows, or that repeats. Unquoted url() forms never
// reach here — the tokenizer consumes those as url tokens, which
// evaluateValue already passes through.

/// Evaluate a quoted url()'s argument text: the URL string followed by
/// optional request modifiers. Returns the canonical serialization —
/// url("<url>" followed by the modifiers in canonical order) — or nil when
/// the first argument is not a string or a modifier is malformed, repeated,
/// or unknown.
func evaluateURL(_ argsText: String) -> String? {
    let values = parseComponentValueList(argsText).filter { value in
        if case .token(.whitespace) = value { return false }
        return true
    }
    guard let first = values.first, case .token(.string) = first else {
        return nil
    }
    var crossOrigin: String?
    var integrity: String?
    var referrerPolicy: String?
    for modifier in values.dropFirst() {
        guard case .function(let function) = modifier else { return nil }
        let inner = function.value.filter { value in
            if case .token(.whitespace) = value { return false }
            return true
        }
        guard inner.count == 1 else { return nil }
        switch function.name.lowercased() {
        case "cross-origin":
            guard case .token(.ident(let value)) = inner[0],
                  value.lowercased() == "anonymous"
                      || value.lowercased() == "use-credentials",
                  crossOrigin == nil else { return nil }
            crossOrigin = componentRawText(modifier)
        case "integrity":
            guard case .token(.string) = inner[0], integrity == nil else {
                return nil
            }
            integrity = componentRawText(modifier)
        case "referrer-policy":
            guard case .token(.ident(let value)) = inner[0],
                  isReferrerPolicy(value), referrerPolicy == nil else {
                return nil
            }
            referrerPolicy = componentRawText(modifier)
        default:
            return nil
        }
    }
    var parts = [componentRawText(first)]
    if let crossOrigin { parts.append(crossOrigin) }
    if let integrity { parts.append(integrity) }
    if let referrerPolicy { parts.append(referrerPolicy) }
    return "url(" + parts.joined(separator: " ") + ")"
}

/// Whether an ident is one of the referrer-policy keywords the
/// referrer-policy() modifier accepts (the Fetch standard's ReferrerPolicy).
func isReferrerPolicy(_ value: String) -> Bool {
    switch value.lowercased() {
    case "no-referrer", "no-referrer-when-downgrade", "origin",
         "origin-when-cross-origin", "same-origin", "strict-origin",
         "strict-origin-when-cross-origin", "unsafe-url":
        return true
    default:
        return false
    }
}
