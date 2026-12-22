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

/// The selector parser: a token stream and a position.
struct SelectorParser {
    var tokens: [Token]
    var index: Int = 0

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
        }
        guard atEOF else { return nil }  // trailing garbage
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
        return .sequence(compounds, combinators)
    }

    /// Parse one compound selector: one or more simple selectors with no
    /// combinator between them.
    mutating func parseCompoundSelector() -> CompoundSelector? {
        var simples: [SimpleSelector] = []
        while !atEOF {
            if isToken(.whitespace) || isToken(.comma) { break }
            // A combinator delim ends the compound; the caller handles it.
            if isToken(.delim(">")) || isToken(.delim("+"))
                || isToken(.delim("~")) { break }
            guard let simple = parseSimpleSelector() else { return nil }
            simples.append(simple)
        }
        guard !simples.isEmpty else { return nil }
        return CompoundSelector(simples: simples)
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
        // Continue with classes, IDs, attributes, pseudos.
        while !atEOF {
            if isToken(.delim(".")) {
                guard let s = parseClassSelector() else { return nil }
                simple.classes.append(contentsOf: s.classes)
            } else if case .hash = current {
                guard let s = parseIDSelector() else { return nil }
                simple.ids.append(contentsOf: s.ids)
            } else if isToken(.openBracket) {
                guard let s = parseAttributeSelector() else { return nil }
                simple.attributes.append(contentsOf: s.attributes)
            } else if isToken(.colon) {
                guard let s = parsePseudo() else { return nil }
                simple.pseudoClasses.append(contentsOf: s.pseudoClasses)
                if let pe = s.pseudoElement {
                    if simple.pseudoElement != nil { return nil }
                    simple.pseudoElement = pe
                }
            } else {
                break
            }
        }
        guard sawTypeOrUniversal || !simple.classes.isEmpty
            || !simple.ids.isEmpty || !simple.attributes.isEmpty
            || !simple.pseudoClasses.isEmpty || simple.pseudoElement != nil
        else { return nil }
        return simple
    }

    /// Finish a simple selector that was built from a single leading part.
    func finishSimpleSelector(_ simple: SimpleSelector) -> SimpleSelector? {
        return simple
    }

    /// Parse a class selector (.name).
    mutating func parseClassSelector() -> SimpleSelector? {
        guard isToken(.delim(".")) else { return nil }
        _ = consume()
        guard case .ident(let name)? = current else { return nil }
        _ = consume()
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
        let listPseudos: Set<String> = ["is", "where", "not", "has",
                                        "matches", "matches-selector",
                                        "has-slotted"]
        var argument: SelectorArgument? = nil
        var forgiving = false
        // :heading() and the nth-* family validate their argument strictly:
        // an invalid argument invalidates the whole pseudo-class. The nth-*
        // family takes only an An+B, so an unparseable argument must not
        // fall through to a bare (argument-less) pseudo-class.
        let nthStrict: Set<String> = ["nth-child", "nth-last-child",
                                      "nth-of-type", "nth-last-of-type"]
        let strictArgument = lower == "heading" || nthStrict.contains(lower)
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
                                            "has-slotted"]
        if selectorPseudos.contains(lower) {
            // Parse the tokens as a selector list by re-tokenizing. The
            // list pseudo-classes are forgiving: an unparseable argument
            // does not make the whole pseudo-class invalid; it is kept as
            // raw values so the selector still parses. :has and
            // :has-slotted take a relative selector, so their sub-parser
            // allows a leading combinator.
            let argumentString = serializeTokens(argumentTokens)
            var subParser = SelectorParser(argumentString)
            let relative = lower == "has" || lower == "has-slotted"
            let list: Selector?
            if relative {
                list = subParser.parseRelativeSelectorList()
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
        return .values(argumentTokens.map { .token($0) })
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
        let impliesType = !simple.classes.isEmpty || !simple.ids.isEmpty
            || !simple.attributes.isEmpty || !simple.pseudoClasses.isEmpty
        if !impliesType {
            result += "*"
        }
    }
    // Classes and IDs.
    for cls in simple.classes { result += "." + cls }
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
    // Pseudo-element.
    if let pseudoElement = simple.pseudoElement {
        result += "::" + pseudoElement.name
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
                    b += simple.attributes.count
                    b += simple.pseudoClasses.count
                    if simple.typeName != nil { c += 1 }
                    if simple.pseudoElement != nil { c += 1 }
                }
            }
            return Specificity(a: a, b: b, c: c)
        }
    }
}
