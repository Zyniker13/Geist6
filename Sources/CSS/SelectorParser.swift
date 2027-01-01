// The selector parser (Selectors 4 §3): turning a selector string into the
// selector tree.
//
// The parser consumes the CSS Syntax token stream and builds Selector
// values. A selector list is a comma-separated list of selectors; a
// selector is a sequence of compound selectors joined by combinators; a
// compound selector is one or more simple selectors with no combinator
// between them.

/// Parse a selector list (Selectors 4 §3.2). Returns nil when the input is
/// not a valid selector list.
public func parseSelector(_ input: String) -> Selector? {
    var parser = SelectorParser(input)
    return parser.parseSelectorList()
}

/// Parse a single selector allowing a LEADING combinator (a relative
/// selector, as CSS Scoping 1 §scope-at-rule allows inside an @scope block:
/// `@scope (.a) { > span { ... } }`). The leading combinator is relative to
/// the scope root, which the element-level cascade matches with
/// `matchesRelative`. Returns nil when the input is not a valid selector.
public func parseSelectorAllowingLeadingCombinator(_ input: String) -> Selector? {
    var parser = SelectorParser(input)
    return parser.parseSelector(allowLeadingCombinator: true)
}

/// Parse a selector list with the given limits (the ROADMAP's "Safe by
/// default" clause). Past the selector-list-length limit the parse fails with
/// a parse error naming the limit, never a crash or a hang. This is the entry
/// point the hostile-input selector-list test uses.
public func parseSelectorListWithResult(_ input: String, limits: ParseLimits)
    -> ParseResult<Selector> {
    var parser = SelectorParser(input)
    parser.limits = limits
    guard let selector = parser.parseSelectorList() else {
        return .error("invalid-selector-list")
    }
    if parser.limitFired, let reason = parser.limitError {
        return .error(reason)
    }
    return .value(selector)
}

/// The selector parser: a token stream and a position.
struct SelectorParser {
    var tokens: [Token]
    var index: Int = 0
    /// The configurable parser limits (the ROADMAP's "Safe by default"
    /// clause). Past the selector-list-length limit the parse fails with a
    /// parse error, never a crash or a hang.
    var limits: ParseLimits = .default
    /// Whether the selector-list-length limit fired.
    var limitFired: Bool = false
    /// The selector-list-length limit error, if it fired.
    var limitError: String? = nil

    init(_ input: String) {
        // Tokenize the input. The selector parser works on the token
        // stream, so it uses the CSS Syntax tokenizer.
        self.tokens = tokenizeAll(input)
    }

    /// The current token, or nil at EOF.
    var current: Token? {
        index < tokens.count ? tokens[index] : nil
    }

    /// Whether the parser is at EOF.
    var atEOF: Bool { index >= tokens.count }

    /// Consume the current token and advance.
    mutating func consume() -> Token? {
        guard index < tokens.count else { return nil }
        defer { index += 1 }
        return tokens[index]
    }

    /// Whether the current token is the given token.
    func isToken(_ token: Token) -> Bool { current == token }

    /// Parse a selector list: one or more selectors separated by commas.
    mutating func parseSelectorList() -> Selector? {
        var selectors: [Selector] = []
        guard let first = parseSelector() else { return nil }
        selectors.append(first)
        while isToken(.comma) {
            _ = consume()
            while isToken(.whitespace) { _ = consume() }
            guard let next = parseSelector() else { return nil }
            selectors.append(next)
            // Check the selector-list-length limit (the ROADMAP's "Safe by
            // default" clause): past the limit the parse fails with a parse
            // error, never a crash or a hang.
            if limits.maxSelectorListLength > 0,
               selectors.count > limits.maxSelectorListLength {
                limitFired = true
                limitError = LimitError
                    .selectorListLength(limits.maxSelectorListLength).reason
                return nil
            }
        }
        guard atEOF else { return nil }  // trailing garbage
        // A selector with an unknown pseudo-element is invalid (Selectors 4
        // §pseudo-elements), and a rule whose selector list contains an
        // invalid selector is dropped entirely (x-pseudo-element.html:
        // `::x-something-nobody-would-think-of, p { color: red }` is invalid,
        // so p keeps the earlier green).
        for selector in selectors {
            if containsUnknownPseudoElement(selector) { return nil }
        }
        if selectors.count == 1 { return selectors[0] }
        return .list(selectors)
    }

    /// Parse a FORGIVING selector list: each comma-separated item is
    /// parsed; an invalid item is dropped, and the list is valid when at
    /// least one item parses (:is, :where, :not, :has, :matches). Returns
    /// nil when no item parses or there is trailing garbage.
    mutating func parseForgivingSelectorList() -> Selector? {
        var selectors: [Selector] = []
        // Parse items until EOF or a trailing comma with no valid item.
        while !atEOF {
            while isToken(.whitespace) { _ = consume() }
            if atEOF { break }
            if let selector = parseSelector() {
                selectors.append(selector)
            } else {
                // An invalid item: skip its tokens until the next comma or
                // EOF so the list can continue with the next item.
                while !atEOF, !isToken(.comma) { _ = consume() }
            }
            // After an item, expect a comma or EOF.
            while isToken(.whitespace) { _ = consume() }
            if isToken(.comma) {
                _ = consume()
                continue
            }
            break
        }
        guard atEOF else { return nil }  // trailing garbage
        guard !selectors.isEmpty else { return nil }
        if selectors.count == 1 { return selectors[0] }
        return .list(selectors)
    }

    /// Parse one selector: a sequence of compound selectors joined by
    /// combinators.
    mutating func parseSelector() -> Selector? {
        return parseSelector(allowLeadingCombinator: false)
    }

    /// Parse one selector, optionally allowing a leading combinator (a
    /// relative selector, as :has() and :has-slotted() accept).
    mutating func parseSelector(allowLeadingCombinator: Bool) -> Selector? {
        var compounds: [CompoundSelector] = []
        var combinators: [Combinator] = []
        // A relative selector may start with a combinator.
        if allowLeadingCombinator {
            var sawWhitespace = false
            while isToken(.whitespace) {
                _ = consume()
                sawWhitespace = true
            }
            if isToken(.delim(">")) {
                _ = consume()
                combinators.append(.child)
            } else if isToken(.delim("+")) {
                _ = consume()
                combinators.append(.nextSibling)
            } else if isToken(.delim("~")) {
                _ = consume()
                combinators.append(.subsequentSibling)
            } else if sawWhitespace {
                combinators.append(.descendant)
            }
            while isToken(.whitespace) { _ = consume() }
        }
        // A selector may start with a combinator (a descendant combinator
        // is implicit at the start in some contexts, but a leading
        // combinator is invalid except in :has() and similar). For the top
        // level, a leading combinator is invalid.
        guard let first = parseCompoundSelector() else { return nil }
        compounds.append(first)
        while !atEOF {
            // Skip whitespace to find a combinator.
            var sawWhitespace = false
            while isToken(.whitespace) {
                _ = consume()
                sawWhitespace = true
            }
            if atEOF { break }
            if isToken(.comma) { break }  // the list parser handles it
            let combinator: Combinator?
            if isToken(.delim(">")) {
                _ = consume()
                combinator = .child
            } else if isToken(.delim("+")) {
                _ = consume()
                combinator = .nextSibling
            } else if isToken(.delim("~")) {
                _ = consume()
                combinator = .subsequentSibling
            } else if sawWhitespace {
                combinator = .descendant
            } else {
                combinator = nil
            }
            guard let combinator else { return nil }  // unexpected token
            combinators.append(combinator)
            // Skip whitespace after the combinator.
            while isToken(.whitespace) { _ = consume() }
            guard let compound = parseCompoundSelector() else {
                return nil
            }
            compounds.append(compound)
        }
        // At most one part-family pseudo-element per selector:
        // ::part(foo) + ::part(bar) and ::slotted(foo) + ::slotted(bar)
        // are invalid (CSS Shadow 1 and the parsing fixtures).
        var partFamilyCount = 0
        for compound in compounds {
            for simple in compound.simples {
                if let pe = simple.pseudoElement {
                    let name = pe.name.lowercased()
                    if name == "part" || name == "slotted" { partFamilyCount += 1 }
                }
            }
        }
        if partFamilyCount > 1 { return nil }
        return .sequence(compounds, combinators)
    }

    /// Parse one compound selector: one or more simple selectors with no
    /// combinator between them.
    mutating func parseCompoundSelector() -> CompoundSelector? {
        var simples: [SimpleSelector] = []
        // Ordering constraints on pseudo-elements (Selectors 4
        // #pseudo-element-states, CSS Shadow 1, and the parsing
        // fixtures): track the last pseudo-element in this compound and
        // validate each pseudo that follows it.
        var lastPseudoElement: String? = nil
        while !atEOF {
            if isToken(.whitespace) || isToken(.comma) { break }
            // A combinator delim ends the compound; the caller handles it.
            if isToken(.delim(">")) || isToken(.delim("+"))
                || isToken(.delim("~")) { break }
            // After the first simple selector, a type, universal, or
            // namespace delimiter is invalid: a compound has at most one
            // type/universal, at the start (Selectors 4
            // #compound-selector). This also rejects `.foo*` and
            // `.foo-**`: an asterisk that does not directly follow a
            // dash-terminated identifier is a bare universal selector,
            // not a class prefix (the parse-class-prefix fixture).
            if !simples.isEmpty, let token = current {
                switch token {
                case .ident, .delim("*"), .delim("|"):
                    return nil
                default:
                    break
                }
            }
            guard let simple = parseSimpleSelector() else { return nil }
            if lastPseudoElement != nil
                && simple.pseudoElement == nil
                && simple.pseudoClasses.isEmpty {
                // Only pseudo-classes and pseudo-elements may follow a
                // pseudo-element within the same compound.
                return nil
            }
            // Validate this simple selector's pseudos against the last
            // pseudo-element from before it, not against its own: a
            // pseudo-class that precedes the simple selector's own
            // pseudo-element (as in :state(foo)::before) is not "after"
            // a pseudo-element at all. The parseSimpleSelector loop
            // already validates each pseudo in token order against the
            // last pseudo-element seen so far within the simple selector.
            let precedingPseudoElement = lastPseudoElement
            if let pe = simple.pseudoElement {
                if !isPseudoElementValidAfterPseudoElement(
                        pe.name, after: precedingPseudoElement) {
                    return nil
                }
                lastPseudoElement = pe.name.lowercased()
            }
            for pc in simple.pseudoClasses {
                if !isPseudoClassValidAfterPseudoElement(
                        pc.name, after: precedingPseudoElement) {
                    return nil
                }
            }
            simples.append(simple)
        }
        guard !simples.isEmpty else { return nil }
        return CompoundSelector(simples: simples)
    }

    /// The user action pseudo-classes (Selectors 4 #user-action), which
    /// may follow any pseudo-element (Selectors 4 #pseudo-element-states).
    static let userActionPseudoClasses: Set<String> = [
        "hover", "active", "focus", "focus-visible", "focus-within",
    ]

    /// The logical combination pseudo-classes (Selectors 4), which may
    /// follow any pseudo-element. (:has() is a logical combination but
    /// never follows a pseudo-element; the parsing fixtures mark
    /// ::part(foo):has(li) invalid.)
    static let logicalCombinationPseudoClasses: Set<String> = [
        "is", "where", "not",
    ]

    /// The tree-structural pseudo-classes, which describe an element's
    /// position in the tree and may not follow ::part().
    static let treeStructuralPseudoClasses: Set<String> = [
        "first-child", "last-child", "only-child", "nth-child",
        "nth-last-child", "first-of-type", "last-of-type",
        "only-of-type", "nth-of-type", "nth-last-of-type", "root",
    ]

    /// The pseudo-elements that represent an element in the outer tree
    /// and may therefore follow ::slotted() (CSS Shadow 1: "The ::slotted()
    /// pseudo-element can be followed by a tree-abiding pseudo-element").
    static let treeAbidingPseudoElements: Set<String> = [
        "before", "after", "marker", "backdrop", "picker", "picker-icon",
        "details-content", "file-selector-button", "placeholder",
    ]

    /// Whether a pseudo-class named `name` may follow a pseudo-element
    /// named `preceding` within the same compound selector. `preceding`
    /// is nil when no pseudo-element precedes it. (Selectors 4
    /// #pseudo-element-states, CSS Shadow 1, and the parsing fixtures.)
    func isPseudoClassValidAfterPseudoElement(_ name: String,
                                              after preceding: String?) -> Bool {
        guard let preceding = preceding?.lowercased() else { return true }
        let lower = name.lowercased()
        // A :has() never follows a pseudo-element.
        if lower == "has" { return false }
        // The logical combinations may follow any pseudo-element.
        if Self.logicalCombinationPseudoClasses.contains(lower) { return true }
        // ::slotted() may only be followed by tree-abiding pseudo-elements.
        if preceding == "slotted" { return false }
        // ::part() may be followed by any pseudo-class but the
        // tree-structural ones (the parsing fixtures: ::part(foo):lang(en),
        // :dir(ltr), :disabled, :checked, and :state(bar) are valid).
        if preceding == "part" {
            return !Self.treeStructuralPseudoClasses.contains(lower)
        }
        // After a standard pseudo-element, only the user action
        // pseudo-classes may follow (Selectors 4 #pseudo-element-states).
        return Self.userActionPseudoClasses.contains(lower)
    }

    /// Whether a pseudo-element named `name` may follow a pseudo-element
    /// named `preceding` within the same compound selector.
    func isPseudoElementValidAfterPseudoElement(_ name: String,
                                                after preceding: String?) -> Bool {
        guard let preceding = preceding?.lowercased() else { return true }
        let lower = name.lowercased()
        switch preceding {
        case "part":
            // Any pseudo-element but ::part() itself (at most one
            // part-family pseudo-element per selector is enforced
            // separately).
            return lower != "part"
        case "slotted":
            // Only the tree-abiding pseudo-elements (CSS Shadow 1).
            return Self.treeAbidingPseudoElements.contains(lower)
        default:
            // Nothing may follow a standard pseudo-element with another
            // pseudo-element.
            return false
        }
    }

    /// Parse one simple selector: a type or universal selector with an
    /// optional namespace, plus classes, IDs, attribute selectors,
    /// pseudo-classes, and a pseudo-element.
    mutating func parseSimpleSelector() -> SimpleSelector? {
        var simple = SimpleSelector()
        var sawTypeOrUniversal = false
        // A leading namespace or type/universal. The namespace forms are:
        //   prefix|type, *|type, |type, prefix|*, *|*, |*
        // A namespace is an ident or * followed by a | delim.
        if case .ident(let prefix)? = current {
            // Could be a namespace prefix (prefix|...) or a type name.
            // Peek: if the next token is a | delim, it is a namespace.
            if index + 1 < tokens.count, tokens[index + 1] == .delim("|") {
                _ = consume()  // the prefix
                _ = consume()  // the |
                simple.namespace = Namespace(prefix: prefix, uri: nil)
                // Now the type or universal.
                if isToken(.delim("*")) {
                    _ = consume()
                    simple.typeName = nil
                    sawTypeOrUniversal = true
                } else if case .ident(let name)? = current {
                    _ = consume()
                    simple.typeName = name
                    sawTypeOrUniversal = true
                } else {
                    return nil
                }
            } else {
                // A type name.
                _ = consume()
                simple.typeName = prefix
                sawTypeOrUniversal = true
            }
        } else if isToken(.delim("|")) {
            // |type or |* (no prefix).
            _ = consume()
            simple.namespace = Namespace(prefix: nil, uri: nil)
            if isToken(.delim("*")) {
                _ = consume()
                simple.isUniversal = true
                sawTypeOrUniversal = true
            } else if case .ident(let name)? = current {
                _ = consume()
                simple.typeName = name
                sawTypeOrUniversal = true
            } else {
                return nil
            }
        } else if isToken(.delim("*")) {
            _ = consume()
            // *|type or *|* or just *. After consuming the *, the next
            // token is at index; check it for the | delimiter.
            if index < tokens.count, tokens[index] == .delim("|") {
                _ = consume()  // the |
                simple.namespace = Namespace(prefix: "*", uri: nil)
                if isToken(.delim("*")) {
                    _ = consume()
                    simple.isUniversal = true
                    sawTypeOrUniversal = true
                } else if case .ident(let name)? = current {
                    _ = consume()
                    simple.typeName = name
                    sawTypeOrUniversal = true
                } else {
                    return nil
                }
            } else {
                simple.isUniversal = true
                sawTypeOrUniversal = true
            }
        } else if case .hash = current {
            // An ID selector at the start (e.g. #foo).
            guard let simple2 = parseIDSelector() else { return nil }
            simple = simple2
            return finishSimpleSelector(simple)
        } else if isToken(.delim(".")) {
            // A class selector at the start (e.g. .foo).
            guard let simple2 = parseClassSelector() else { return nil }
            simple = simple2
            return finishSimpleSelector(simple)
        } else if isToken(.openBracket) {
            // An attribute selector at the start.
            guard let simple2 = parseAttributeSelector() else { return nil }
            simple = simple2
            return finishSimpleSelector(simple)
        } else if isToken(.colon) {
            // A pseudo-class or pseudo-element at the start.
            guard let simple2 = parsePseudo() else { return nil }
            // Merge the pseudo into the simple.
            if let pseudoClass = simple2.pseudoClasses.first {
                simple.pseudoClasses.append(pseudoClass)
            }
            if let pseudoElement = simple2.pseudoElement {
                simple.pseudoElement = pseudoElement
            }
            return finishSimpleSelector(simple)
        } else {
            return nil  // not a simple selector
        }
        // Continue with classes, IDs, attributes, pseudos. Track the
        // last pseudo-element in this simple selector and validate each
        // pseudo that follows it (Selectors 4 #pseudo-element-states,
        // CSS Shadow 1, and the parsing fixtures).
        var lastPseudoElement: String? = nil
        while !atEOF {
            if isToken(.delim(".")) {
                if lastPseudoElement != nil { return nil }
                guard let s = parseClassSelector() else { return nil }
                simple.classes.append(contentsOf: s.classes)
                simple.classPrefixes.append(contentsOf: s.classPrefixes)
            } else if case .hash = current {
                if lastPseudoElement != nil { return nil }
                guard let s = parseIDSelector() else { return nil }
                simple.ids.append(contentsOf: s.ids)
            } else if isToken(.openBracket) {
                if lastPseudoElement != nil { return nil }
                guard let s = parseAttributeSelector() else { return nil }
                simple.attributes.append(contentsOf: s.attributes)
            } else if isToken(.colon) {
                guard let s = parsePseudo() else { return nil }
                if let pe = s.pseudoElement {
                    if !isPseudoElementValidAfterPseudoElement(
                            pe.name, after: lastPseudoElement) {
                        return nil
                    }
                    // A simple selector carries at most one
                    // pseudo-element; a second one makes the selector
                    // invalid here (the compound level accepts the
                    // equivalent form without a type selector, like
                    // ::part(foo)::before).
                    if simple.pseudoElement != nil { return nil }
                    simple.pseudoElement = pe
                    lastPseudoElement = pe.name.lowercased()
                }
                for pc in s.pseudoClasses {
                    if !isPseudoClassValidAfterPseudoElement(
                            pc.name, after: lastPseudoElement) {
                        return nil
                    }
                }
                simple.pseudoClasses.append(contentsOf: s.pseudoClasses)
            } else {
                break
            }
        }
        guard sawTypeOrUniversal || !simple.classes.isEmpty
            || !simple.classPrefixes.isEmpty
            || !simple.ids.isEmpty || !simple.attributes.isEmpty
            || !simple.pseudoClasses.isEmpty || simple.pseudoElement != nil
        else { return nil }
        return simple
    }

    /// Finish a simple selector that was built from a single leading part.
    func finishSimpleSelector(_ simple: SimpleSelector) -> SimpleSelector? {
        return simple
    }

    /// Parse a class selector (.name) or a class prefix selector
    /// (Selectors 5 #class-prefix): a dash-terminated identifier
    /// immediately followed by an asterisk (.foo-*). The identifier
    /// keeps its trailing hyphen; the asterisk is consumed here. An
    /// asterisk that does not directly follow a dash-terminated
    /// identifier is not part of a class selector; the compound-level
    /// check rejects it as a bare universal selector (.foo* is
    /// invalid).
    mutating func parseClassSelector() -> SimpleSelector? {
        guard isToken(.delim(".")) else { return nil }
        _ = consume()
        guard case .ident(let name)? = current else { return nil }
        _ = consume()
        if name.hasSuffix("-"), isToken(.delim("*")) {
            _ = consume()
            return SimpleSelector(typeName: nil, classPrefixes: [name])
        }
        return SimpleSelector(typeName: nil, classes: [name])
    }

    /// Parse an ID selector (#name).
    mutating func parseIDSelector() -> SimpleSelector? {
        guard case .hash(let name, _)? = current else { return nil }
        _ = consume()
        return SimpleSelector(typeName: nil, ids: [name])
    }

    /// Parse a pseudo-class or pseudo-element (:name or ::name, with an
    /// optional functional argument).
    mutating func parsePseudo() -> SimpleSelector? {
        guard isToken(.colon) else { return nil }
        _ = consume()
        // A pseudo-element is ::name; a pseudo-class is :name.
        var isElement = false
        if isToken(.colon) {
            _ = consume()
            isElement = true
        }
        let name: String
        var isFunction = false
        if case .ident(let n)? = current {
            name = n
            _ = consume()
        } else if case .function(let n)? = current {
            name = n
            isFunction = true
            _ = consume()
        } else {
            return nil
        }
        // A pseudo-class or pseudo-element whose name starts with "-" is
        // a vendor extension, invalid in standard CSS (the WPT
        // invalid-pseudos.html lists them as invalid).
        if name.hasPrefix("-") { return nil }
        if isElement {
            // ::has-slotted is not a pseudo-element; it is invalid.
            if name.lowercased() == "has-slotted" { return nil }
            // ::part() and ::slotted() are functional pseudo-elements with
            // a specified grammar (CSS Shadow 1): ::part(<ident>+) and
            // ::slotted(<compound-selector>). They require an argument,
            // and an argument that does not match the grammar invalidates
            // the selector.
            let lowerName = name.lowercased()
            if lowerName == "part" || lowerName == "slotted" {
                guard isFunction || isToken(.openParen) else { return nil }
                if isToken(.openParen) { _ = consume() }
                var depth = 1
                var argTokens: [Token] = []
                while !atEOF, depth > 0 {
                    guard let token = current else { break }
                    if token == .openParen { depth += 1 }
                    if case .function = token { depth += 1 }
                    if token == .closeParen {
                        depth -= 1
                        if depth == 0 { break }
                    }
                    argTokens.append(token)
                    _ = consume()
                }
                guard isToken(.closeParen) else { return nil }
                _ = consume()
                if lowerName == "part" {
                    guard isValidPartArgument(argTokens) else { return nil }
                } else {
                    guard isValidSlottedArgument(argTokens) else { return nil }
                }
                // Keep the argument so ::part(foo) and ::slotted(div)
                // serialize back with it (the parse-part-serialization
                // fixture round-trips them).
                let argument = SelectorArgument.values(argTokens.map { .token($0) })
                return SimpleSelector(pseudoElement: PseudoElement(
                    name: name, argument: argument))
            }
            // A pseudo-element may be functional (::part(foo)). Consume
            // the argument and keep the name; the argument is not parsed
            // further in M3.
            if isFunction || isToken(.openParen) {
                if isToken(.openParen) { _ = consume() }
                var depth = 1
                while !atEOF, depth > 0 {
                    guard let token = current else { break }
                    if token == .openParen { depth += 1 }
                    if case .function = token { depth += 1 }
                    if token == .closeParen { depth -= 1 }
                    _ = consume()
                }
            }
            return SimpleSelector(pseudoElement: PseudoElement(name: name))
        }
        // A functional pseudo-class has an argument in parentheses. For a
        // .function token the open paren is already consumed by the
        // tokenizer; for an .ident followed by an open paren, consume it.
        let lower = name.lowercased()
        // part and slotted are pseudo-element names only; as pseudo-classes
        // (:part(...), :slotted(...)) they are invalid (CSS Shadow 1).
        if lower == "part" || lower == "slotted" { return nil }
        let listPseudos: Set<String> = ["is", "where", "not", "has",
                                        "matches", "matches-selector",
                                        "has-slotted"]
        var argument: SelectorArgument? = nil
        var forgiving = false
        // :heading(), :state(), and :has-slotted() validate their argument
        // strictly: an invalid argument invalidates the whole pseudo-class.
        // The nth-* family takes only an An+B, so an unparseable argument
        // must not fall through to a bare (argument-less) pseudo-class.
        // :has-slotted() is strict in its functional form; the bare
        // :has-slotted (no parentheses) stays valid.
        let nthStrict: Set<String> = ["nth-child", "nth-last-child",
                                      "nth-of-type", "nth-last-of-type"]
        let strictArgument = lower == "heading" || lower == "state"
            || lower == "has-slotted" || lower == "host"
            || nthStrict.contains(lower)
        if isFunction {
            if let arg = parsePseudoArgument(name: name) {
                argument = arg
            } else if strictArgument {
                return nil
            }
            guard isToken(.closeParen) else { return nil }
            _ = consume()
        } else if isToken(.openParen) {
            _ = consume()
            if let arg = parsePseudoArgument(name: name) {
                argument = arg
            } else if strictArgument {
                return nil
            }
            guard isToken(.closeParen) else { return nil }
            _ = consume()
        }
        // The list pseudo-classes require an argument that parses to at
        // least one valid selector; a bare :has or an empty :has() is
        // invalid.
        // :has-slotted is valid bare (no argument); the others require one.
        if listPseudos.contains(lower), lower != "has-slotted" {
            guard argument != nil else { return nil }
            if case .selectorList(let selectors, _) = argument ?? .values([]),
               selectors.isEmpty {
                return nil
            }
        }
        // :state() requires an argument; a bare :state is invalid.
        if lower == "state" {
            guard argument != nil else { return nil }
        }
        return SimpleSelector(pseudoClasses: [
            PseudoClass(name: name, argument: argument, forgiving: forgiving),
        ])
    }

    /// Parse a functional pseudo-class's argument. The argument tokens are
    /// collected until the matching close paren (which the caller consumes).
    /// For the selector-list pseudo-classes, the tokens are parsed as a
    /// selector list; for others, they are kept as raw component values.

    /// Whether a selector contains a pseudo-element anywhere (used to
    /// reject :not(::before), which Selectors 4 forbids).
    func containsPseudoElement(_ selector: Selector) -> Bool {
        switch selector {
        case .list(let selectors):
            return selectors.contains { containsPseudoElement($0) }
        case .sequence(let compounds, _):
            for compound in compounds {
                for simple in compound.simples {
                    if simple.pseudoElement != nil { return true }
                    for pc in simple.pseudoClasses {
                        if let argument = pc.argument,
                           case .selectorList(let list, _) = argument,
                           containsPseudoElement(.list(list)) {
                            return true
                        }
                    }
                }
            }
            return false
        }
    }


    /// Whether a selector uses a child combinator at the top level of the
    /// selector (directly in its combinator list, not nested inside a
    /// functional pseudo-class's argument). Used to validate the
    /// :has-slotted() argument.
    func containsTopLevelChildCombinator(_ selector: Selector) -> Bool {
        switch selector {
        case .list(let selectors):
            return selectors.contains { containsTopLevelChildCombinator($0) }
        case .sequence(_, let combinators):
            return combinators.contains(.child)
        }
    }

    /// Whether a relative selector list contains a `:has()` pseudo-class
    /// directly in one of its top-level compounds, without descending
    /// into the arguments of other pseudo-classes. Only the top level
    /// counts: a `:has()` wrapped in `:is()` or `:where()` is not a
    /// nesting violation (the parse-has-disallow-nesting-has-inside-has
    /// fixture marks `.a:has(.b:has(.c))` invalid but accepts
    /// `:has(:is(:has(*)))`, which parses and never matches).
    func containsTopLevelHas(_ selector: Selector) -> Bool {
        switch selector {
        case .list(let items):
            return items.contains { containsTopLevelHas($0) }
        case .sequence(let compounds, _):
            for compound in compounds {
                for simple in compound.simples {
                    for pc in simple.pseudoClasses
                    where pc.name.lowercased() == "has" {
                        return true
                    }
                }
            }
            return false
        }
    }

    /// Whether a selector list has a combinator between two compounds at
    /// any depth, descending into the selector-list arguments of
    /// pseudo-classes (`:not(.a .b)`, `:is(div .foo)`) but not into a
    /// relative selector's leading combinator: `:has(> .foo)` is a
    /// relative selector whose first compound legitimately carries a
    /// combinator, and the walk only counts combinators between
    /// compounds, never the leading one. Used for `:host()`, which takes
    /// a compound selector (css-scoping).
    func hasCombinatorBetweenCompounds(_ selector: Selector) -> Bool {
        switch selector {
        case .list(let selectors):
            return selectors.contains { hasCombinatorBetweenCompounds($0) }
        case .sequence(let compounds, let combinators):
            // A leading combinator (one more combinator than compounds)
            // is a relative selector's own, not between compounds; the
            // extra one at the front does not count.
            let between = combinators.count > compounds.count - 1
                ? Array(combinators.dropFirst()) : combinators
            if !between.isEmpty { return true }
            for compound in compounds {
                for simple in compound.simples {
                    for pc in simple.pseudoClasses {
                        if case .selectorList(let items, _) = pc.argument,
                           hasCombinatorBetweenCompounds(.list(items)) {
                            return true
                        }
                    }
                }
            }
            return false
        }
    }

    /// The Selectors 4 pseudo-classes that :not() may contain (no layout
    /// or user state beyond what the parser models). An unknown pseudo-
    /// class in :not() makes the whole :not() invalid.
    static let knownPseudoClasses: Set<String> = [
        // Structural.
        "first-child", "last-child", "only-child",
        "first-of-type", "last-of-type", "only-of-type",
        "nth-child", "nth-last-child", "nth-of-type", "nth-last-of-type",
        "empty", "root", "scope",
        // Logical and link.
        "any-link", "link", "visited", "target",
        // User action and dynamic.
        "hover", "active", "focus", "focus-visible", "focus-within",
        // Form.
        "checked", "disabled", "enabled", "indeterminate",
        "invalid", "optional", "required", "read-only", "read-write",
        "placeholder-shown", "default", "valid",
        // Functional and language.
        "not", "is", "where", "has", "matches", "matches-selector",
        "dir", "lang", "host", "host-context", "has-slotted",
    ]

    /// The pseudo-elements Selectors 4 and the CSS specs define, plus the
    /// vendor-prefixed forms engines accept and the shadow DOM ::part() /
    /// ::slotted() forms. A selector with a pseudo-element outside this set
    /// is invalid (Selectors 4 §pseudo-elements: an unknown pseudo-element
    /// makes the selector invalid), and a rule whose selector list contains
    /// an invalid selector is dropped entirely.
    static let knownPseudoElements: Set<String> = [
        // Standard pseudo-elements.
        "before", "after", "first-line", "first-letter", "selection",
        "placeholder", "marker", "backdrop", "file-selector-button",
        "search", "search-button", "search-cancel-button",
        "search-decoration", "results", "parser-error",
        // Shadow DOM.
        "part", "slotted",
        // Vendor prefixes (the WPT corpus and engines accept these).
        "-moz-focusring", "-moz-list-bullet", "-moz-list-number",
        "-moz-placeholder", "-moz-progress-bar", "-moz-scrollbar",
        "-webkit-file-upload-button", "-webkit-inner-spin-button",
        "-webkit-outer-spin-button", "-webkit-search-cancel-button",
        "-webkit-search-decoration", "-webkit-search-results-button",
        "-webkit-search-results-decoration",
    ]

    /// Whether a selector contains a pseudo-element that is not in
    /// knownPseudoElements (used to reject a rule with an unknown
    /// pseudo-element, which Selectors 4 makes invalid).
    func containsUnknownPseudoElement(_ selector: Selector) -> Bool {
        switch selector {
        case .list(let selectors):
            return selectors.contains { containsUnknownPseudoElement($0) }
        case .sequence(let compounds, _):
            for compound in compounds {
                for simple in compound.simples {
                    if let pe = simple.pseudoElement,
                       !SelectorParser.knownPseudoElements.contains(
                           pe.name.lowercased()) {
                        return true
                    }
                    for pc in simple.pseudoClasses {
                        if let argument = pc.argument,
                           case .selectorList(let list, _) = argument,
                           containsUnknownPseudoElement(.list(list)) {
                            return true
                        }
                    }
                }
            }
            return false
        }
    }

    /// Whether a selector contains a pseudo-class that is not in
    /// knownPseudoClasses (used to reject :not(:unknownpseudo)).
    func containsUnknownPseudoClass(_ selector: Selector) -> Bool {
        switch selector {
        case .list(let selectors):
            return selectors.contains { containsUnknownPseudoClass($0) }
        case .sequence(let compounds, _):
            for compound in compounds {
                for simple in compound.simples {
                    for pc in simple.pseudoClasses {
                        if !SelectorParser.knownPseudoClasses.contains(
                            pc.name.lowercased()) {
                            return true
                        }
                        if let argument = pc.argument,
                           case .selectorList(let list, _) = argument,
                           containsUnknownPseudoClass(.list(list)) {
                            return true
                        }
                    }
                }
            }
            return false
        }
    }

    mutating func parsePseudoArgument(name: String) -> SelectorArgument? {
        // Collect the argument tokens until the matching close paren. A
        // .function token counts as an open paren (it represents "name(").
        var depth = 1
        var argumentTokens: [Token] = []
        while !atEOF {
            guard let token = current else { break }
            if token == .openParen { depth += 1 }
            if case .function = token { depth += 1 }
            if token == .closeParen {
                depth -= 1
                if depth == 0 { break }
            }
            argumentTokens.append(token)
            _ = consume()
        }
        // The selector-list pseudo-classes parse their argument as a
        // selector list; the rest keep raw values.
        let lower = name.lowercased()
        // The nth-* family takes an An+B argument.
        let nthPseudos: Set<String> = ["nth-child", "nth-last-child",
                                       "nth-of-type", "nth-last-of-type"]
        if nthPseudos.contains(lower) {
            let argumentString = serializeTokens(argumentTokens)
            // :nth-child(An+B of S): split on " of " and parse the An+B and
            // the selector list separately.
            // Split on " of " manually (the library is dependency-free).
            if let ofIndex = argumentString.firstRange(of: " of ") {
                let anbString = String(argumentString[argumentString.startIndex
                    ..< ofIndex.lowerBound])
                let sString = String(argumentString[ofIndex.upperBound...])
                if let anb = parseANPlusB(tokenizeAll(anbString)) {
                    var subParser = SelectorParser(sString)
                    if let list = subParser.parseSelectorList(),
                       subParser.atEOF {
                        return .anPlusBOfS(anb, [list])
                    }
                }
                return nil
            }
            if let anb = parseANPlusB(tokenizeAll(argumentString)) {
                return .anPlusB(anb)
            }
            // "odd" and "even" are handled by parseANPlusB. An argument
            // that is not a valid An+B makes the whole pseudo-class
            // invalid: :nth-child() and its friends take only an An+B
            // (Selectors 4), so there is no forgiving raw-values fallback.
            return nil
        }
        let selectorPseudos: Set<String> = ["is", "where", "not", "has",
                                            "matches", "matches-selector",
                                            "has-slotted", "host"]
        if selectorPseudos.contains(lower) {
            // Parse the tokens as a selector list by re-tokenizing. The
            // list pseudo-classes are forgiving: an unparseable argument
            // does not make the whole pseudo-class invalid; it is kept as
            // raw values so the selector still parses. :has and
            // :has-slotted take a relative selector, so their sub-parser
            // allows a leading combinator. :host is strict and takes an
            // absolute selector list (css-scoping).
            let argumentString = serializeTokens(argumentTokens)
            var subParser = SelectorParser(argumentString)
            let relative = lower == "has" || lower == "has-slotted"
            let list: Selector?
            if relative {
                list = subParser.parseRelativeSelectorList()
            } else if lower == "host" {
                list = subParser.parseSelectorList()
            } else {
                list = subParser.parseForgivingSelectorList()
            }
            if let list, subParser.atEOF {
                // :not() cannot contain a pseudo-element (Selectors 4).
                if lower == "not", containsPseudoElement(list) {
                    return nil
                }
                // :not() cannot contain an unknown pseudo-class (the
                // argument must be a known Selectors 4 pseudo-class or a
                // compound/attribute/type selector).
                if lower == "not", containsUnknownPseudoClass(list) {
                    return nil
                }
                // :has-slotted() rejects a top-level child combinator: the
                // WPT parse-has-slotted fixture marks
                // :has-slotted(div > span) invalid while
                // :has-slotted(div + div) is valid. A child combinator
                // nested inside a functional pseudo-class (as in
                // :has-slotted(div:has(> span))) is not top-level and is
                // fine.
                if lower == "has-slotted",
                   containsTopLevelChildCombinator(list) {
                    return nil
                }
                // :has() cannot contain another :has() at the top level
                // of its relative selector list (Selectors 4 #has-pseudo;
                // the parse-has-disallow-nesting-has-inside-has fixture
                // marks .a:has(.b:has(.c)) invalid). A :has() wrapped in
                // :is() or :where() is not rejected here: those lists are
                // forgiving, so the selector parses but never matches.
                if lower == "has", containsTopLevelHas(list) {
                    return nil
                }
                // :host() takes a compound selector and rejects a
                // combinator between compounds at any depth
                // (css-scoping; the parse-not fixture marks
                // :host(:not(.a .b)) and :host(:is(div .foo)) invalid).
                // A relative selector's leading combinator inside a
                // nested :has() argument is not counted.
                if lower == "host", hasCombinatorBetweenCompounds(list) {
                    return nil
                }
                let forgiving = lower == "has" || lower == "not"
                    || lower == "has-slotted"
                return .selectorList([list], forgiving: forgiving)
            }
            // An unparseable argument makes the pseudo-class invalid (the
            // forgiving list drops invalid items from a valid list, but a
            // list that parses to nothing is invalid).
            return nil
        }
        // :heading() takes a single integer heading level (1-6); :state()
        // takes a single custom-state name (an ident). Any other argument
        // is invalid.
        if lower == "heading" {
            return validateHeadingArgument(argumentTokens)
        }
        if lower == "state" {
            return validateStateArgument(argumentTokens)
        }
        return .values(argumentTokens.map { .token($0) })
    }

    /// Validate a :state() argument: exactly one ident (a custom-state
    /// name; a dashed-ident counts as one ident). An empty argument, a
    /// number, a function, or anything else is invalid.
    func validateStateArgument(_ tokens: [Token]) -> SelectorArgument? {
        let meaningful = tokens.filter {
            if case .whitespace = $0 { return false }
            return true
        }
        guard meaningful.count == 1, case .ident = meaningful[0] else { return nil }
        return .values(meaningful.map { .token($0) })
    }

    /// Validate a ::part() argument: one or more idents (a dashed-ident
    /// counts as one ident) separated by whitespace (CSS Shadow 1:
    /// ::part(<ident>+)). Commas, functions, numbers, and anything else
    /// are invalid.
    func isValidPartArgument(_ tokens: [Token]) -> Bool {
        var sawIdent = false
        for token in tokens {
            if case .whitespace = token { continue }
            guard case .ident = token else { return false }
            sawIdent = true
        }
        return sawIdent
    }

    /// Validate a ::slotted() argument: a single compound selector
    /// (CSS Shadow 1: ::slotted(<compound-selector>)). The tokens are
    /// serialized and re-parsed as a compound selector; anything else
    /// (an empty argument, a combinator, a non-selector) is invalid.
    func isValidSlottedArgument(_ tokens: [Token]) -> Bool {
        let argumentString = serializeTokens(tokens)
        var subParser = SelectorParser(argumentString)
        while subParser.isToken(.whitespace) { _ = subParser.consume() }
        guard let compound = subParser.parseCompoundSelector() else { return false }
        while subParser.isToken(.whitespace) { _ = subParser.consume() }
        return subParser.atEOF && !compound.simples.isEmpty
    }

    /// Validate a :heading() argument: a non-empty, comma-separated list of
    /// integer tokens (any integers). An empty argument, a float, an An+B, or
    /// a function is invalid.
    func validateHeadingArgument(_ tokens: [Token]) -> SelectorArgument? {
        // Strip whitespace.
        let meaningful = tokens.filter {
            if case .whitespace = $0 { return false }
            return true
        }
        guard !meaningful.isEmpty else { return nil }
        // Split on commas; each part must be a single integer token.
        var parts: [[Token]] = [[]]
        for token in meaningful {
            if case .comma = token {
                parts.append([])
            } else {
                parts[parts.count - 1].append(token)
            }
        }
        for part in parts {
            guard part.count == 1, case .number(_, _, .integer, _) = part[0] else {
                return nil
            }
        }
        return .values(meaningful.map { .token($0) })
    }

    /// Parse a relative selector list: a list of selectors that may start
    /// with a combinator (:has() and :has-slotted() arguments).
    mutating func parseRelativeSelectorList() -> Selector? {
        var selectors: [Selector] = []
        guard let first = parseSelector(allowLeadingCombinator: true) else {
            return nil
        }
        selectors.append(first)
        while isToken(.comma) {
            _ = consume()
            while isToken(.whitespace) { _ = consume() }
            guard let next = parseSelector(allowLeadingCombinator: true)
            else { return nil }
            selectors.append(next)
        }
        if selectors.count == 1 { return selectors[0] }
        return .list(selectors)
    }

    /// Serialize a token list back to a string, for re-parsing a nested
    /// selector argument.
    func serializeTokens(_ tokens: [Token]) -> String {
        tokens.map { token in
            switch token {
            case .ident(let s): return s
            case .function(let s): return s + "("
            case .atKeyword(let s): return "@" + s
            case .hash(let s, _): return "#" + s
            case .string(let s): return "\"" + s + "\""
            case .number(let s, _, _, _): return s
            case .percentage(let s, _, _, _): return s
            case .dimension(let s, _, _, _, let u): return s + u
            case .delim(let c): return String(c)
            case .whitespace: return " "
            case .comma: return ","
            case .colon: return ":"
            case .semicolon: return ";"
            case .openBracket: return "["
            case .closeBracket: return "]"
            case .openParen: return "("
            case .closeParen: return ")"
            case .openBrace: return "{"
            case .closeBrace: return "}"
            default: return ""
            }
        }.joined()
    }

    /// Parse an attribute selector ([name op value flags]).
    mutating func parseAttributeSelector() -> SimpleSelector? {
        guard isToken(.openBracket) else { return nil }
        _ = consume()
        while isToken(.whitespace) { _ = consume() }
        // An optional namespace: ns|, *|, or |.
        var namespace: Namespace? = nil
        if case .ident(let prefix)? = current {
            // "|" is a namespace delimiter only when it is not the start
            // of an operator ([att|=val] has "|" then "=").
            if index + 1 < tokens.count, tokens[index + 1] == .delim("|"),
               index + 2 >= tokens.count || tokens[index + 2] != .delim("=") {
                _ = consume()  // the prefix
                _ = consume()  // the |
                namespace = Namespace(prefix: prefix, uri: nil)
            }
        } else if isToken(.delim("*")) {
            if index + 1 < tokens.count, tokens[index + 1] == .delim("|") {
                _ = consume()  // the *
                _ = consume()  // the |
                namespace = Namespace(prefix: "*", uri: nil)
            }
        } else if isToken(.delim("|")) {
            _ = consume()  // the |
            namespace = Namespace(prefix: nil, uri: nil)
        }
        while isToken(.whitespace) { _ = consume() }
        guard case .ident(let name)? = current else { return nil }
        _ = consume()
        while isToken(.whitespace) { _ = consume() }
        var op: AttributeSelector.Operator? = nil
        var value: String? = nil
        if isToken(.delim("~")) {
            _ = consume()
            guard isToken(.delim("=")) else { return nil }
            _ = consume()
            op = .includes
        } else if isToken(.delim("|")) {
            _ = consume()
            guard isToken(.delim("=")) else { return nil }
            _ = consume()
            op = .dashMatch
        } else if isToken(.delim("^")) {
            _ = consume()
            guard isToken(.delim("=")) else { return nil }
            _ = consume()
            op = .prefix
        } else if isToken(.delim("$")) {
            _ = consume()
            guard isToken(.delim("=")) else { return nil }
            _ = consume()
            op = .suffix
        } else if isToken(.delim("*")) {
            _ = consume()
            guard isToken(.delim("=")) else { return nil }
            _ = consume()
            op = .substring
        } else if isToken(.delim("=")) {
            _ = consume()
            op = .equals
        }
        if op != nil {
            while isToken(.whitespace) { _ = consume() }
            // The value is a string or an ident (unquoted).
            if case .string(let v)? = current {
                _ = consume()
                value = v
            } else if case .ident(let v)? = current {
                _ = consume()
                value = v
            } else {
                return nil
            }
            while isToken(.whitespace) { _ = consume() }
        }
        // Case flags (i and s).
        var caseInsensitive = false
        var caseSensitive = false
        while case .ident = current {
            if case .ident(let flag)? = current {
                if flag.lowercased() == "i" { caseInsensitive = true }
                if flag.lowercased() == "s" { caseSensitive = true }
            }
            _ = consume()
            while isToken(.whitespace) { _ = consume() }
        }
        guard isToken(.closeBracket) else { return nil }
        _ = consume()
        return SimpleSelector(attributes: [
            AttributeSelector(namespace: namespace, name: name, op: op,
                              value: value, caseInsensitive: caseInsensitive,
                              caseSensitive: caseSensitive),
        ])
    }
}
// MARK: - Selector serialization (CSSOM)

/// Serialize a selector back to its CSSOM form (Selectors 4 §3.2 and the
/// CSSOM serialization rules). The expected serializations in the WPT
/// fixtures show: attribute values quoted with double quotes, selector
/// lists joined with ", ", combinators surrounded by spaces, and the
/// universal selector dropped when a more specific selector follows.
public func serialize(selector: Selector) -> String {
    switch selector {
    case .list(let selectors):
        return selectors.map { serialize(selector: $0) }.joined(separator: ", ")
    case .sequence(let compounds, let combinators):
        var result = ""
        // A relative selector has one more combinator than compounds: a
        // leading combinator precedes the first compound.
        let hasLeading = combinators.count == compounds.count
            && !compounds.isEmpty
        if hasLeading {
            switch combinators[0] {
            case .descendant: result += " "
            case .child: result += "> "
            case .nextSibling: result += "+ "
            case .subsequentSibling: result += "~ "
            }
        }
        for (index, compound) in compounds.enumerated() {
            if index > 0 || hasLeading {
                let cIndex = hasLeading ? index : index - 1
                if cIndex >= 0 && cIndex < combinators.count {
                    switch combinators[cIndex] {
                    case .descendant:
                        if !(index == 0 && hasLeading) { result += " " }
                    case .child:
                        if !(index == 0 && hasLeading) { result += " > " }
                    case .nextSibling:
                        if !(index == 0 && hasLeading) { result += " + " }
                    case .subsequentSibling:
                        if !(index == 0 && hasLeading) { result += " ~ " }
                    }
                }
            }
            result += serialize(compound: compound)
        }
        return result
    }
}

/// Serialize a compound selector.
func serialize(compound: CompoundSelector) -> String {
    compound.simples.map { serialize(simple: $0) }.joined()
}

/// Serialize a simple selector.
func serialize(simple: SimpleSelector) -> String {
    var result = ""
    // The namespace and type/universal. A "*" namespace with a universal
    // type is the default, so it is dropped (CSSOM serialization).
    if let ns = simple.namespace {
        let isDefaultUniversal = ns.prefix == "*" && simple.typeName == nil
            && simple.isUniversal
        if !isDefaultUniversal {
            if let prefix = ns.prefix {
                result += prefix
            }
            result += "|"
        }
    }
    if let typeName = simple.typeName {
        result += typeName
    } else if simple.isUniversal {
        // The universal selector is dropped when a class, ID, attribute,
        // or pseudo-class follows in the same compound (those imply a
        // type); it is kept otherwise (CSSOM serialization).
        let impliesType = !simple.classes.isEmpty
            || !simple.classPrefixes.isEmpty
            || !simple.ids.isEmpty
            || !simple.attributes.isEmpty || !simple.pseudoClasses.isEmpty
        if !impliesType {
            result += "*"
        }
    }
    // Classes, class prefixes, and IDs.
    for cls in simple.classes { result += "." + cls }
    for prefix in simple.classPrefixes { result += "." + prefix + "*" }
    for id in simple.ids { result += "#" + id }
    // Attributes.
    for attr in simple.attributes {
        result += "[" + attr.name
        if let op = attr.op {
            switch op {
            case .exists: break
            case .equals: result += "="
            case .includes: result += "~="
            case .dashMatch: result += "|="
            case .prefix: result += "^="
            case .suffix: result += "$="
            case .substring: result += "*="
            }
            if let value = attr.value {
                result += "\"" + value + "\""
            }
        }
        result += "]"
    }
    // Pseudo-classes.
    for pseudo in simple.pseudoClasses {
        result += ":" + pseudo.name
        if let argument = pseudo.argument {
            result += "(" + serialize(argument: argument) + ")"
        }
    }
    // Pseudo-element, with its argument when present (::part(foo),
    // ::slotted(div); the parse-part-serialization fixture round-trips).
    if let pseudoElement = simple.pseudoElement {
        result += "::" + pseudoElement.name
        if let argument = pseudoElement.argument {
            result += "(" + serialize(argument: argument) + ")"
        }
    }
    return result
}

/// Serialize a selector argument.
func serialize(argument: SelectorArgument) -> String {
    switch argument {
    case .selectorList(let selectors, _):
        return selectors.map { serialize(selector: $0) }.joined(separator: ", ")
    case .anPlusB(let anb):
        return anb.serialized
    case .anPlusBOfS(let anb, let selectors):
        return anb.serialized + " of "
            + selectors.map { serialize(selector: $0) }.joined(separator: ", ")
    case .values(let values):
        return values.map { serialize(componentValue: $0) }.joined()
    }
}

// MARK: - Specificity (Selectors 4 §17)

/// The specificity of a selector: a tuple (a, b, c) where a counts ID
/// selectors, b counts class, attribute, and pseudo-class selectors, and c
/// counts type and pseudo-element selectors. The universal selector and
/// combinators contribute nothing (§17).
public struct Specificity: Sendable, Equatable, Hashable, Comparable {
    public var a: Int
    public var b: Int
    public var c: Int

    public init(a: Int, b: Int, c: Int) {
        self.a = a
        self.b = b
        self.c = c
    }

    /// Compare two specificities lexicographically (a, then b, then c).
    public static func < (lhs: Specificity, rhs: Specificity) -> Bool {
        if lhs.a != rhs.a { return lhs.a < rhs.a }
        if lhs.b != rhs.b { return lhs.b < rhs.b }
        return lhs.c < rhs.c
    }

    /// The specificity of a selector.
    public static func of(_ selector: Selector) -> Specificity {
        switch selector {
        case .list(let selectors):
            // A selector list's specificity is the max of its selectors'
            // (§17: the list does not add to the specificity).
            return selectors.map { Specificity.of($0) }.max()
                ?? Specificity(a: 0, b: 0, c: 0)
        case .sequence(let compounds, _):
            var a = 0, b = 0, c = 0
            for compound in compounds {
                for simple in compound.simples {
                    a += simple.ids.count
                    b += simple.classes.count
                    b += simple.classPrefixes.count
                    b += simple.attributes.count
                    // A functional pseudo-class that takes a selector list
                    // contributes the specificity of its highest-specificity
                    // argument (Selectors 4 §17): :is(), :not(), :has(), and
                    // :matches() each count the full specificity (a, b, c) of
                    // their most specific argument, and :where() contributes
                    // nothing. Every other pseudo-class counts as one class.
                    for pc in simple.pseudoClasses {
                        let (pa, pb, pc_) = pseudoClassSpecificity(pc)
                        a += pa
                        b += pb
                        c += pc_
                    }
                    if simple.typeName != nil { c += 1 }
                    if simple.pseudoElement != nil { c += 1 }
                }
            }
            return Specificity(a: a, b: b, c: c)
        }
    }

    /// The full specificity (a, b, c) of one pseudo-class (Selectors 4 §17). A
    /// functional pseudo-class that takes a selector list — :is(), :not(),
    /// :has(), :matches(), :host() — contributes the full specificity of its
    /// highest-specificity argument; :where() contributes nothing; every other
    /// pseudo-class contributes one class (b = 1).
    private static func pseudoClassSpecificity(_ pc: PseudoClass)
        -> (Int, Int, Int) {
        switch pc.name.lowercased() {
        case "where":
            return (0, 0, 0)
        case "is", "not", "has", "matches", "matches-selector", "host":
            guard let argument = pc.argument,
                  case .selectorList(let selectors, _) = argument else {
                return (0, 1, 0)  // No selector-list argument: one class.
            }
            // The full specificity of the highest-specificity argument.
            let best = selectors.map { Specificity.of($0) }.max()
            return (best?.a ?? 0, best?.b ?? 0, best?.c ?? 0)
        default:
            return (0, 1, 0)
        }
    }
}
