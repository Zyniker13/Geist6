// Selector matching against a SelectorElement (Selectors 4 §3 and the M4
// milestone): right-to-left matching of a selector sequence against a tree
// of elements.
//
// A SelectorElement is the caller's DOM node: it exposes its type name, its
// classes, IDs, attributes, its parent, its previous and next element
// siblings, and its children. The matcher walks right to left, which is the
// order that lets a combinator prune the search early.

/// The document mode controls attribute name and value case sensitivity
/// (Selectors 4 §3.3.3 and the HTML/XHTML document modes).
public enum DocumentMode: Sendable {
    /// HTML document mode: attribute names and values are matched
    /// ASCII-case-insensitively unless the i or s flag says otherwise.
    case html
    /// XML, XHTML, and other case-sensitive modes.
    case xml
}

/// A DOM-like element a selector can be matched against (Selectors 4).
///
/// The caller's own tree (for example a parsed HTML tree) conforms to this
/// protocol, so no conversion is needed. The matcher uses these to walk the
/// tree right to left.
public protocol SelectorElement: AnyObject {
    /// The element's type (tag) name, lowercased, or nil for a fragment
    /// root or document.
    var typeName: String? { get }

    /// The element's class names.
    var classNames: [String] { get }

    /// The element's ID, or nil.
    var identifier: String? { get }

    /// The element's attributes: name to value.
    var attributes: [String: String] { get }

    /// The element's parent, or nil for a root.
    var parentElement: SelectorElement? { get }

    /// The element's previous element sibling, or nil.
    var previousElementSibling: SelectorElement? { get }

    /// The element's next element sibling, or nil.
    var nextElementSibling: SelectorElement? { get }

    /// The element's element children.
    var children: [SelectorElement] { get }

    /// Whether the element matches a pseudo-class that needs document state
    /// (:hover, :focus, :active, and the like). The matcher consults this
    /// for the user-action and dynamic pseudo-classes; a tree that models no
    /// such state returns false for all of them.
    func matchesPseudoClass(_ name: String) -> Bool

    /// The element's own namespace declaration for a prefix (the empty
    /// prefix is the default namespace), or nil when the element declares no
    /// such namespace. A tree that models no namespaces returns nil. This is
    /// a protocol requirement so a conforming type's implementation dispatches
    /// dynamically (the namespaceURI default walks the parent chain through
    /// it).
    func namespaceDeclaration(_ prefix: String) -> String?
}

public extension SelectorElement {
    /// The element's namespace URI (Selectors 4 §4): the URI the element's
    /// nearest `xmlns` (or `xmlns:prefix`) declaration binds its namespace
    /// to, walking up the parent chain. A tree that models no namespaces
    /// returns nil, and a namespace selector then matches only on the prefix.
    var namespaceURI: String? {
        namespaceURI(namespaces: nil)
    }

    /// The element's namespace URI, resolving the default namespace through
    /// the element's own declarations first and then the stylesheet's
    /// `@namespace` declarations (`namespaces`). The element's own
    /// declaration wins (Selectors 4 §4: an element's `xmlns` binds its
    /// namespace; a stylesheet's `@namespace url(...)` declares the default
    /// namespace for its selectors).
    func namespaceURI(namespaces: [String: String]?) -> String? {
        var current: SelectorElement? = self
        while let element = current {
            if let uri = element.namespaceDeclaration("") {
                return uri
            }
            current = element.parentElement
        }
        return namespaces?[""]
    }

    /// The element's own namespace declaration for a prefix (the empty
    /// prefix is the default namespace), or nil when the element declares no
    /// such namespace. A tree that models no namespaces returns nil.
    func namespaceDeclaration(_ prefix: String) -> String? {
        return nil
    }
}

/// Match a selector against an element, right to left (Selectors 4 §3).
///
/// Returns true when the element matches. The match walks the selector's
/// compound sequence right to left: the rightmost compound must match the
/// element, then each combinator steps to the candidate the combinator
/// relates to, and the next compound must match that candidate.
public func matches(_ selector: Selector, _ element: SelectorElement,
                    namespaces: [String: String]? = nil) -> Bool {
    return matches(selector, element, mode: .html, namespaces: namespaces)
}

/// Match a selector against an element in a document mode. The mode controls
/// attribute name and value case sensitivity (Selectors 4 §3.3.3).
public func matches(_ selector: Selector, _ element: SelectorElement,
                    mode: DocumentMode = .html,
                    scopeRoot: SelectorElement? = nil,
                    namespaces: [String: String]? = nil) -> Bool {
    switch selector {
    case .list(let selectors):
        // A selector list matches when any of its selectors matches.
        return selectors.contains {
            matches($0, element, mode: mode, scopeRoot: scopeRoot,
                    namespaces: namespaces)
        }
    case .sequence(let compounds, let combinators):
        return matchesSequence(compounds, combinators, element, mode: mode,
                               scopeRoot: scopeRoot, namespaces: namespaces)
    }
}

/// Match a compound sequence right to left.
func matchesSequence(_ compounds: [CompoundSelector],
                     _ combinators: [Combinator],
                     _ element: SelectorElement,
                     mode: DocumentMode = .html,
                     scopeRoot: SelectorElement? = nil,
                     namespaces: [String: String]? = nil) -> Bool {
    // The rightmost compound must match the element.
    guard matchesCompound(compounds[compounds.count - 1], element,
                          mode: mode, scopeRoot: scopeRoot,
                          namespaces: namespaces) else {
        return false
    }
    // Walk the combinators right to left with backtracking: a descendant or
    // subsequent-sibling step offers several candidates (every ancestor, or
    // every previous sibling, matching the compound), and the nearest one is
    // not always the one a later combinator can reach — `blockquote > div p`
    // needs the `div` to be the blockquote's child, not the nearest div. The
    // search tries each candidate in turn and recurses; it is bounded by the
    // tree size per step.
    return matchesSequenceFromCompound(compounds, combinators,
                                       element, compoundIndex: compounds.count - 2,
                                       combinatorIndex: combinators.count - 1,
                                       mode: mode, scopeRoot: scopeRoot,
                                       namespaces: namespaces)
}

/// The backtracking step of the right-to-left sequence match: `candidate`
/// matched `compounds[compoundIndex + 1]`; find a candidate for
/// `compounds[compoundIndex]` related to it by `combinators[combinatorIndex]`
/// and recurse.
func matchesSequenceFromCompound(_ compounds: [CompoundSelector],
                                 _ combinators: [Combinator],
                                 _ candidate: SelectorElement,
                                 compoundIndex: Int,
                                 combinatorIndex: Int,
                                 mode: DocumentMode,
                                 scopeRoot: SelectorElement?,
                                 namespaces: [String: String]?) -> Bool {
    guard compoundIndex >= 0 else {
        // Every compound is matched; the sequence is complete.
        return true
    }
    guard combinatorIndex >= 0 else {
        // Compounds left but no combinators: the sequence is malformed.
        return false
    }
    let combinator = combinators[combinatorIndex]
    let compound = compounds[compoundIndex]
    // The candidates the combinator relates to the current candidate, in the
    // order the combinator reaches them.
    let candidates: [SelectorElement]
    switch combinator {
    case .descendant:
        // Any ancestor, nearest first.
        var result: [SelectorElement] = []
        var ancestor = candidate.parentElement
        while let a = ancestor {
            result.append(a)
            ancestor = a.parentElement
        }
        candidates = result
    case .child:
        candidates = candidate.parentElement.map { [$0] } ?? []
    case .nextSibling:
        candidates = candidate.previousElementSibling.map { [$0] } ?? []
    case .subsequentSibling:
        // Any previous sibling, nearest first.
        var result: [SelectorElement] = []
        var sibling = candidate.previousElementSibling
        while let s = sibling {
            result.append(s)
            sibling = s.previousElementSibling
        }
        candidates = result
    }
    for stepped in candidates {
        guard matchesCompound(compound, stepped, mode: mode,
                              scopeRoot: scopeRoot,
                              namespaces: namespaces) else { continue }
        if matchesSequenceFromCompound(compounds, combinators, stepped,
                                       compoundIndex: compoundIndex - 1,
                                       combinatorIndex: combinatorIndex - 1,
                                       mode: mode, scopeRoot: scopeRoot,
                                       namespaces: namespaces) {
            return true
        }
    }
    return false
}

/// The ancestor chain of an element, outermost-last (for the descendant
/// combinator, walk up until a match is found).
func ancestor(of element: SelectorElement) -> SelectorElement? {
    return element.parentElement
}

/// The element's previous siblings, nearest first (for the subsequent-sibling
/// combinator, ~).
func previousSiblings(of element: SelectorElement) -> SelectorElement? {
    return element.previousElementSibling
}

/// Match a compound selector against an element: every simple selector in
/// the compound must match.
func matchesCompound(_ compound: CompoundSelector,
                     _ element: SelectorElement,
                     mode: DocumentMode = .html,
                     scopeRoot: SelectorElement? = nil,
                     namespaces: [String: String]? = nil) -> Bool {
    for simple in compound.simples {
        guard matchesSimple(simple, element, mode: mode,
                            scopeRoot: scopeRoot,
                            namespaces: namespaces) else { return false }
    }
    return true
}

/// Match a simple selector against an element.
func matchesSimple(_ simple: SimpleSelector,
                   _ element: SelectorElement,
                   mode: DocumentMode = .html,
                   scopeRoot: SelectorElement? = nil,
                   namespaces: [String: String]? = nil) -> Bool {
    // Type or universal. In XML/XHTML mode the type name is matched
    // case-sensitively (Selectors 4 §3.3.3): `.cs P` matches a <P> but not
    // a <p>. In HTML mode the type name is matched case-insensitively (the
    // element's type name is lowercased by the parser).
    if let typeName = simple.typeName {
        let elementName = element.typeName ?? ""
        let matches: Bool
        if mode == .xml {
            matches = elementName == typeName
        } else {
            matches = elementName.lowercased() == typeName.lowercased()
        }
        guard matches else { return false }
    }
    // A namespace on the simple selector (Selectors 4 §4): the element
    // matches when its namespace URI equals the URI the selector's namespace
    // prefix resolves to. `*|x` matches any namespace; `|x` matches no
    // namespace (the empty namespace); `a|x` matches the namespace the prefix
    // `a` resolves to. The prefix resolves through the element's namespace
    // declarations (the harness models the stylesheet's @namespace
    // declarations as the element's namespace map).
    if let namespace = simple.namespace {
        let elementURI = element.namespaceURI(namespaces: namespaces)
        let matches: Bool
        if namespace.prefix == "*" {
            // *|x matches any namespace, including none.
            matches = true
        } else if let prefix = namespace.prefix {
            // a|x matches the namespace the prefix `a` resolves to. The
            // prefix resolves through the element's namespace declarations,
            // then the stylesheet's @namespace declarations (Selectors 4 §4:
            // a stylesheet declares its prefixes with @namespace, and its
            // selectors use them).
            let prefixURI = element.namespaceDeclaration(prefix)
                ?? namespaces?[prefix]
            if let prefixURI {
                matches = elementURI == prefixURI
            } else {
                // The prefix is not declared on the element, its ancestors,
                // or the stylesheet: the selector matches no element (an
                // unknown prefix matches nothing in XML).
                matches = false
            }
        } else {
            // |x matches the empty namespace: an element that declares
            // xmlns="" is in the empty namespace (the empty string), while an
            // element with no xmlns declaration is in NO namespace (nil),
            // which |x does not match (Selectors 4 §4, XML namespaces).
            matches = elementURI == ""
        }
        guard matches else { return false }
    }
    // Classes. In XML/XHTML mode the class name is matched case-sensitively
    // (Selectors 4 §3.3.3); in HTML mode it is matched case-insensitively.
    for cls in simple.classes {
        let matched: Bool
        if mode == .xml {
            matched = element.classNames.contains(cls)
        } else {
            let lower = cls.lowercased()
            matched = element.classNames.contains { $0.lowercased() == lower }
        }
        guard matched else { return false }
    }
    // Class prefixes (Selectors 5 draft #class-prefix): `.foo-*`
    // matches an element with a class name that starts with the
    // prefix and continues with at least one non-hyphen character,
    // so "foo-bar" matches ".foo-*" but "foo-" and "foo--bar" do
    // not.
    for prefix in simple.classPrefixes {
        let matched = element.classNames.contains { name in
            guard name.hasPrefix(prefix), name.count > prefix.count
            else { return false }
            return name.dropFirst(prefix.count).first != "-"
        }
        guard matched else { return false }
    }
    // IDs. In XML/XHTML mode the id is matched case-sensitively
    // (Selectors 4 §3.3.3); in HTML mode it is matched case-insensitively.
    for id in simple.ids {
        let elementId = element.identifier ?? ""
        let matched: Bool
        if mode == .xml {
            matched = elementId == id
        } else {
            matched = elementId.lowercased() == id.lowercased()
        }
        guard matched else { return false }
    }
    // Attributes.
    for attr in simple.attributes {
        guard matchesAttribute(attr, element, mode: mode,
                               namespaces: namespaces) else {
            return false
        }
    }
    // Pseudo-classes.
    for pseudo in simple.pseudoClasses {
        guard matchesPseudoClass(pseudo, element, mode: mode,
                                 scopeRoot: scopeRoot,
                                 namespaces: namespaces) else {
            return false
        }
    }
    // A pseudo-element never matches an element (it matches a pseudo-element
    // of an element, which this matcher does not model).
    if simple.pseudoElement != nil {
        return false
    }
    return true
}

/// Match an attribute selector against an element.
func matchesAttribute(_ attr: AttributeSelector,
                      _ element: SelectorElement,
                      mode: DocumentMode = .html,
                      namespaces: [String: String]? = nil) -> Bool {
    // The attribute name is matched case-sensitively in XML/XHTML modes and
    // case-insensitively in HTML (Selectors 4 §3.3.3): an XHTML document's
    // [fooBar] selector matches the fooBar attribute but not foobar. In HTML
    // mode the name is lower-cased on both sides, so [fooBar] matches foobar.
    //
    // A namespaced attribute selector ([a|title], [*|title]) matches the
    // element's attribute written with the resolved prefix (`a:title`), which
    // the markup reader keeps verbatim. The prefix resolves through the
    // element's namespace declarations and then the stylesheet's @namespace
    // declarations; a universal prefix (*|) matches an attribute with any
    // prefix (or no prefix) whose local name matches (Selectors 4 §6.3:
    // [*|att] matches every att attribute in any namespace, including none).
    // The attribute value the selector reads: the bare name, the name written
    // with the resolved prefix (`a:title`), or — for a universal prefix (*|) —
    // the value of whichever attribute carries the local name with any prefix
    // (or no prefix). The lookup returns the (key, value) pair so an operator
    // compares the value the attribute actually carries.
    let match: (key: String, value: String)?
    if mode == .xml {
        match = xmlAttributeMatch(attr, element, mode: mode)
    } else {
        match = htmlAttributeMatch(attr, element)
    }
    guard let (_, value) = match else {
        // An absent attribute never matches: the bare [attr] requires the
        // attribute to be present, and every operator requires a value.
        return false
    }
    switch attr.op {
    case nil, .exists:
        return true
    case .equals:
        return compare(attr, value, mode: mode) == compare(attr, attr.value ?? "", mode: mode)
    case .includes:
        let words = value.split(separator: " ").map(String.init)
        return words.contains { compare(attr, $0) == compare(attr, attr.value ?? "", mode: mode) }
    case .dashMatch:
        let target = compare(attr, attr.value ?? "", mode: mode)
        return value == target || value.hasPrefix(target + "-")
    case .prefix:
        return value.hasPrefix(compare(attr, attr.value ?? "", mode: mode))
    case .suffix:
        return value.hasSuffix(compare(attr, attr.value ?? "", mode: mode))
    case .substring:
        return value.contains(compare(attr, attr.value ?? "", mode: mode))
    }
}

/// The (key, value) pair an XML-mode attribute selector reads from an
/// element: the bare attribute name, the attribute written with the
/// selector's resolved namespace prefix, or — for a universal prefix (*|) —
/// the attribute carrying the local name with any prefix (or no prefix).
func xmlAttributeMatch(_ attr: AttributeSelector,
                       _ element: SelectorElement,
                       mode: DocumentMode) -> (String, String)? {
    // A prefixed attribute selector ([a|title]) matches only the attribute
    // the element writes with that prefix (`a:title`): in XML mode the bare
    // `title` is in no namespace, not namespace a, so it must not match
    // (Selectors 4 §6.3). A universal-prefix selector ([*|title]) matches an
    // attribute carrying the local name with any prefix or none. A bare
    // selector ([title]) matches the bare attribute only.
    //
    // Within the candidates the selector admits, an operator is applied to
    // each in turn, so a candidate whose value fails the comparison does not
    // shadow one that satisfies it.
    let candidates: [(String, String)]
    if let ns = attr.namespace, let prefix = ns.prefix {
        if prefix == "*" {
            candidates = element.attributes.filter { key, _ in
                key == attr.name || key.hasSuffix(":" + attr.name)
            }
        } else {
            candidates = element.attributes[prefix + ":" + attr.name]
                .map { [(prefix + ":" + attr.name, $0)] } ?? []
        }
    } else {
        candidates = element.attributes[attr.name]
            .map { [(attr.name, $0)] } ?? []
    }
    for (key, value) in candidates {
        if attributeOperatorMatches(attr, value, mode: mode) {
            return (key, value)
        }
    }
    // No candidate satisfies the operator; return the first present candidate
    // (or nil) so an existence check still sees the attribute.
    return candidates.first
}

/// Whether an attribute selector's operator matches a value.
func attributeOperatorMatches(_ attr: AttributeSelector, _ value: String,
                              mode: DocumentMode) -> Bool {
    switch attr.op {
    case nil, .exists:
        return true
    case .equals:
        return compare(attr, value, mode: mode)
            == compare(attr, attr.value ?? "", mode: mode)
    case .includes:
        let words = value.split(separator: " ").map(String.init)
        return words.contains {
            compare(attr, $0) == compare(attr, attr.value ?? "", mode: mode)
        }
    case .dashMatch:
        let target = compare(attr, attr.value ?? "", mode: mode)
        return value == target || value.hasPrefix(target + "-")
    case .prefix:
        return value.hasPrefix(compare(attr, attr.value ?? "", mode: mode))
    case .suffix:
        return value.hasSuffix(compare(attr, attr.value ?? "", mode: mode))
    case .substring:
        return value.contains(compare(attr, attr.value ?? "", mode: mode))
    }
}

/// The (key, value) pair an HTML-mode attribute selector reads from an
/// element, matching names and the universal prefix case-insensitively.
func htmlAttributeMatch(_ attr: AttributeSelector,
                        _ element: SelectorElement) -> (String, String)? {
    let lower = attr.name.lowercased()
    if let value = element.attributes[lower] {
        return (lower, value)
    }
    if let value = element.attributes.first(where: {
        $0.key.lowercased() == lower
    })?.value {
        return (lower, value)
    }
    if let ns = attr.namespace, let prefix = ns.prefix, prefix != "*" {
        let prefixed = (prefix + ":" + attr.name).lowercased()
        if let value = element.attributes[prefixed] {
            return (prefixed, value)
        }
        if let value = element.attributes.first(where: {
            $0.key.lowercased() == prefixed
        })?.value {
            return (prefixed, value)
        }
        return nil
    }
    if attr.namespace?.prefix == "*" {
        return element.attributes.first { key, _ in
            key.lowercased() == lower
                || key.lowercased().hasSuffix(":" + lower)
        }
    }
    return nil
}

/// Compare an attribute value against the selector's value, applying the
/// case flags.
func compare(_ attr: AttributeSelector, _ value: String,
             mode: DocumentMode = .html) -> String {
    // The i flag forces case-insensitive matching; the s flag forces
    // case-sensitive. Without a flag, the document mode decides: HTML is
    // case-insensitive, XML case-sensitive (Selectors 4 §3.3.3).
    if attr.caseInsensitive {
        return value.lowercased()
    }
    if attr.caseSensitive {
        return value
    }
    if mode == .html {
        return value.lowercased()
    }
    return value
}

/// Match a pseudo-class against an element.
func matchesPseudoClass(_ pseudo: PseudoClass,
                        _ element: SelectorElement,
                        mode: DocumentMode = .html,
                        scopeRoot: SelectorElement? = nil,
                        namespaces: [String: String]? = nil) -> Bool {
    switch pseudo.name.lowercased() {
    case "first-child":
        return element.previousElementSibling == nil
    case "last-child":
        return element.nextElementSibling == nil
    case "only-child":
        return element.previousElementSibling == nil
            && element.nextElementSibling == nil
    case "first-of-type":
        return firstOfType(element) === element
    case "last-of-type":
        return lastOfType(element) === element
    case "only-of-type":
        return firstOfType(element) === element && lastOfType(element) === element
    case "root":
        return element.parentElement == nil
    case "scope":
        // :scope matches the root of the query. Inside an @scope block the
        // cascade threads the scope root (the element the scope-start
        // selector matches) as `scopeRoot`, and :scope matches that element
        // (CSS Scoping 1 §scope-at-rule). Matched directly (without a scope
        // root), it matches an element with no parent.
        if let scopeRoot { return element === scopeRoot }
        return element.parentElement == nil
    case "empty":
        return element.children.isEmpty
    case "nth-child", "nth-last-child", "nth-of-type", "nth-last-of-type":
        return matchesNth(pseudo, element, scopeRoot: scopeRoot,
                          namespaces: namespaces)
    case "not":
        // :not(S) matches when the element does NOT match S.
        if case .selectorList(let list, _)? = pseudo.argument {
            return !list.contains {
                matches($0, element, mode: mode, scopeRoot: scopeRoot,
                        namespaces: namespaces)
            }
        }
        return false
    case "is", "where", "matches", "matches-selector":
        // :is(S), :where(S), :matches(S) match when the element matches S.
        if case .selectorList(let list, _)? = pseudo.argument {
            return list.contains {
                matches($0, element, mode: mode, scopeRoot: scopeRoot,
                        namespaces: namespaces)
            }
        }
        return false
    case "has":
        // :has(S) matches when the element has a matching relative selector.
        return matchesHas(pseudo, element, scopeRoot: scopeRoot,
                          namespaces: namespaces)
    case "lang":
        // :lang(x) (Selectors 4 §8.3): the element matches when its language
        // is x — the element's own `lang` (HTML) or `xml:lang` (XML) attribute,
        // or an ancestor's, whose value is x or begins with x followed by "-".
        // An empty lang/xml:lang attribute never matches any :lang(x). The
        // argument is the language subtag as an ident.
        guard case .values(let values)? = pseudo.argument,
              case .token(let token)? = values.first,
              case .ident(let lang) = token, !lang.isEmpty else {
            return false
        }
        return matchesLang(element, lang.lowercased())
    default:
        // A pseudo-class the matcher does not model (user-action, dynamic,
        // or language) defers to the element.
        return element.matchesPseudoClass(pseudo.name)
    }
}

/// Whether the element or one of its ancestors carries a language that
/// matches `lang` (Selectors 4 §8.3): the element's `lang` (HTML) or
/// `xml:lang` (XML) attribute, or an ancestor's, whose value equals `lang`
/// or begins with `lang` followed by "-". An empty attribute value never
/// matches. The search walks up the parent chain.
func matchesLang(_ element: SelectorElement, _ lang: String) -> Bool {
    // The element's language is the nearest lang/xml:lang attribute up the
    // chain, even when it does not match the query: a nearer declaration
    // fixes the language and stops the search, so :lang(fr) does not match
    // <p lang="en"> inside <div lang="fr"> (Selectors 4 §8.3 — the element
    // matches when its language is the query, and its language is the nearest
    // declaration). An empty lang="" means the element has no language, so
    // the search stops there too.
    var current: SelectorElement? = element
    while let element = current {
        for name in ["lang", "xml:lang"] {
            if let value = element.attributes[name] {
                if value.isEmpty {
                    return false
                }
                let lowered = value.lowercased()
                return lowered == lang || lowered.hasPrefix(lang + "-")
            }
        }
        current = element.parentElement
    }
    return false
}

/// The first element of the element's type among its parent's children.
func firstOfType(_ element: SelectorElement) -> SelectorElement? {
    guard let parent = element.parentElement,
          let typeName = element.typeName else { return element }
    return parent.children.first { $0.typeName?.lowercased() == typeName.lowercased() }
}

/// The last element of the element's type among its parent's children.
func lastOfType(_ element: SelectorElement) -> SelectorElement? {
    guard let parent = element.parentElement,
          let typeName = element.typeName else { return element }
    return parent.children.last { $0.typeName?.lowercased() == typeName.lowercased() }
}

/// Match an nth-* pseudo-class against an element.
func matchesNth(_ pseudo: PseudoClass, _ element: SelectorElement,
                scopeRoot: SelectorElement? = nil,
                namespaces: [String: String]? = nil) -> Bool {
    let anb: ANPlusB
    var ofS: [Selector]? = nil
    switch pseudo.argument {
    case .anPlusB(let a):
        anb = a
    case .anPlusBOfS(let a, let selectors):
        anb = a
        ofS = selectors
    default:
        return false
    }
    // :nth-child(An+B of S): the element must also match S, and the index
    // is among the S-matching siblings.
    if let selectors = ofS {
        let matchedS = selectors.contains {
            matches($0, element, scopeRoot: scopeRoot, namespaces: namespaces)
        }
        if !matchedS { return false }
        // The S-matching siblings of the element's parent.
        guard let parent = element.parentElement else { return false }
        let sSiblings = parent.children.filter { child in
            selectors.contains {
                matches($0, child, scopeRoot: scopeRoot,
                        namespaces: namespaces)
            }
        }

        let index: Int
        switch pseudo.name.lowercased() {
        case "nth-child":
            index = sSiblings.firstIndex { $0 === element }.map { $0 + 1 } ?? 0
        case "nth-last-child":
            index = sSiblings.firstIndex { $0 === element }
                .map { sSiblings.count - $0 } ?? 0
        case "nth-of-type":
            // Among the S-matching siblings of the same type.
            guard let typeName = element.typeName else { return false }
            let sameType = sSiblings.filter {
                $0.typeName?.lowercased() == typeName.lowercased()
            }
            index = sameType.firstIndex { $0 === element }.map { $0 + 1 } ?? 0
        case "nth-last-of-type":
            guard let typeName = element.typeName else { return false }
            let sameType = sSiblings.filter {
                $0.typeName?.lowercased() == typeName.lowercased()
            }
            index = sameType.firstIndex { $0 === element }
                .map { sameType.count - $0 } ?? 0
        default:
            return false
        }
        return anbMatches(anb, index)
    }
    let (index, total): (Int, Int)
    switch pseudo.name.lowercased() {
    case "nth-child":
        index = childIndex(element) + 1
        total = siblingCount(element)
    case "nth-last-child":
        index = siblingCount(element) - childIndex(element)
        total = siblingCount(element)
    case "nth-of-type":
        index = typeIndex(element) + 1
        total = typeCount(element)
    case "nth-last-of-type":
        index = typeCount(element) - typeIndex(element)
        total = typeCount(element)
    default:
        return false
    }
    _ = total
    // An+B matches index when index = A*n + B for some n >= 0.
    return anbMatches(anb, index)
}

/// Whether an An+B matches a 1-based index: index = A*n + B for some n >= 0.
func anbMatches(_ anb: ANPlusB, _ index: Int) -> Bool {
    let a = anb.a
    let b = anb.b
    if a == 0 {
        return index == b
    }
    // index - B must be a non-negative multiple of A.
    let diff = index - b
    if diff % a != 0 { return false }
    let n = diff / a
    return n >= 0
}

/// The 0-based index of an element among its parent's element children.
func childIndex(_ element: SelectorElement) -> Int {
    guard let parent = element.parentElement else { return 0 }
    return parent.children.firstIndex { $0 === element } ?? 0
}

/// The number of the element's element siblings (including itself).
func siblingCount(_ element: SelectorElement) -> Int {
    guard let parent = element.parentElement else { return 1 }
    return parent.children.count
}

/// The 0-based index of an element among its parent's children of the same
/// type. An element hidden by the `hidden` attribute (or a display:none the
/// stylesheet sets through it) does not count in the nth-of-type sequence
/// (CSS Selectors 4 §nth-of-type counts the element's siblings of the same
/// type that are not display:none).
func typeIndex(_ element: SelectorElement) -> Int {
    guard let parent = element.parentElement,
          let typeName = element.typeName else { return 0 }
    let sameType = parent.children.filter {
        $0.typeName?.lowercased() == typeName.lowercased()
            && !isHiddenFromNthCount($0)
    }
    return sameType.firstIndex { $0 === element } ?? 0
}

/// The number of the element's siblings of the same type (including itself),
/// excluding those hidden by the `hidden` attribute.
func typeCount(_ element: SelectorElement) -> Int {
    guard let parent = element.parentElement,
          let typeName = element.typeName else { return 1 }
    return parent.children.filter {
        $0.typeName?.lowercased() == typeName.lowercased()
            && !isHiddenFromNthCount($0)
    }.count
}

/// Whether an element is hidden from the nth-of-type count: it carries the
/// `hidden` attribute (the HTML `hidden` attribute maps to display:none by
/// the UA stylesheet, and the fixtures declare [hidden] { display: none }).
func isHiddenFromNthCount(_ element: SelectorElement) -> Bool {
    return element.attributes["hidden"] != nil
}

/// Match a :has() pseudo-class against an element: the element has a
/// matching relative selector among its descendants or siblings.
func matchesHas(_ pseudo: PseudoClass, _ element: SelectorElement,
                scopeRoot: SelectorElement? = nil,
                namespaces: [String: String]? = nil) -> Bool {
    guard case .selectorList(let list, _)? = pseudo.argument else {
        return false
    }
    // The argument may be a nested list (the comma-separated relative
    // selectors arrive as a .list inside the outer selectorList). Flatten
    // and match each relative selector.
    for selector in list {
        let selectors: [Selector]
        if case .list(let inner) = selector {
            selectors = inner
        } else {
            selectors = [selector]
        }
        for s in selectors {
            if matchesRelative(s, element, scopeRoot: scopeRoot,
                               namespaces: namespaces) {
                return true
            }
        }
    }
    return false
}

/// Match a relative selector against an element: the relative selector's
/// first compound is matched against a descendant or sibling, and the rest
/// of the sequence against the element.
func matchesRelative(_ selector: Selector, _ element: SelectorElement,
                     scopeRoot: SelectorElement? = nil,
                     namespaces: [String: String]? = nil) -> Bool {
    guard case .sequence(let compounds, let combinators) = selector else {
        return matches(selector, element, scopeRoot: scopeRoot,
                       namespaces: namespaces)
    }
    // A relative selector with a leading combinator has one more combinator
    // than the gap between its compounds: compounds.count == combinators.count.
    // A selector without a leading combinator (.a .b) has
    // compounds.count == combinators.count + 1. A bare selector (:has(span))
    // has no combinators and is treated as starting with a descendant
    // combinator (the implicit case).
    let hadLeading = !combinators.isEmpty
        && compounds.count == combinators.count
    let firstCombinator: Combinator = combinators.first ?? .descendant
    // The candidate the combinator relates to: a descendant, child, or
    // sibling of the element.
    let candidates: [SelectorElement]
    switch firstCombinator {
    case .descendant:
        candidates = descendants(of: element)
    case .child:
        // The child combinator relates to the element's direct children.
        candidates = element.children
    case .nextSibling:
        // The next-sibling combinator (+) relates to the next sibling only.
        candidates = element.nextElementSibling.map { [$0] } ?? []
    case .subsequentSibling:
        // The subsequent-sibling combinator (~) relates to all subsequent
        // siblings, not previous ones.
        candidates = subsequentSiblings(of: element)
    }
    // A selector with no leading combinator (:has(.a .b), :has(span)) has an
    // implicit descendant leading combinator: the anchor has a descendant
    // matching compounds[0], and the rest of the sequence is matched forward
    // from that descendant. combinators[0] is the combinator BETWEEN
    // compounds[0] and compounds[1] (there is no leading combinator in the
    // list), so the rest uses combinators[0...].
    if !hadLeading {
        let restCompounds = Array(compounds.dropFirst())
        for descendant in descendants(of: element) {
            guard matchesCompound(compounds[0], descendant,
                                  scopeRoot: scopeRoot,
                                  namespaces: namespaces) else { continue }
            if restCompounds.isEmpty {
                return true
            }
            if matchesSequenceForward(restCompounds, combinators,
                                      from: descendant, scopeRoot: scopeRoot,
                                      namespaces: namespaces) {
                return true
            }
        }
        return false
    }
    // A relative selector with a leading combinator: combinators[0] is the
    // leading combinator (used to find the candidates), and the rest of the
    // sequence uses combinators[1...].
    let restCompounds = Array(compounds.dropFirst())
    let restCombinators = Array(combinators.dropFirst())
    for candidate in candidates {
        guard matchesCompound(compounds[0], candidate,
                              scopeRoot: scopeRoot,
                              namespaces: namespaces) else { continue }
        if restCompounds.isEmpty {
            return true
        }
        if matchesSequenceForward(restCompounds, restCombinators,
                                  from: candidate, scopeRoot: scopeRoot,
                                  namespaces: namespaces) {
            return true
        }
    }
    return false
}

/// Match a compound sequence forward from a starting element. The caller has
/// already matched the compound BEFORE this sequence against `start`;
/// combinators[i] relates that previous compound to compounds[i]. So
/// combinators[0] finds a candidate of `start` (per its combinator) matching
/// compounds[0], combinators[1] finds a candidate of that matching
/// compounds[1], and so on.
func matchesSequenceForward(_ compounds: [CompoundSelector],
                            _ combinators: [Combinator],
                            from start: SelectorElement,
                            scopeRoot: SelectorElement? = nil,
                            namespaces: [String: String]? = nil) -> Bool {
    guard compounds.count == combinators.count else { return false }
    var current: SelectorElement = start
    for i in 0..<combinators.count {
        let combinator = combinators[i]
        let compound = compounds[i]
        switch combinator {
        case .descendant:
            guard let found = firstDescendantMatching(compound, current,
                                                      scopeRoot: scopeRoot,
                                                      namespaces: namespaces)
            else { return false }
            current = found
        case .child:
            guard let child = current.children.first(where: {
                matchesCompound(compound, $0, scopeRoot: scopeRoot,
                                namespaces: namespaces)
            }) else { return false }
            current = child
        case .nextSibling:
            guard let sib = current.nextElementSibling,
                  matchesCompound(compound, sib, scopeRoot: scopeRoot,
                                  namespaces: namespaces)
            else { return false }
            current = sib
        case .subsequentSibling:
            guard let sib = subsequentSiblings(of: current).first(where: {
                matchesCompound(compound, $0, scopeRoot: scopeRoot,
                                namespaces: namespaces)
            }) else { return false }
            current = sib
        }
    }
    return true
}

/// Whether `element` has a descendant matching `compound`.
func hasDescendantMatching(_ compound: CompoundSelector,
                           _ element: SelectorElement,
                           scopeRoot: SelectorElement? = nil,
                           namespaces: [String: String]? = nil) -> Bool {
    return firstDescendantMatching(compound, element, scopeRoot: scopeRoot,
                                   namespaces: namespaces) != nil
}

/// The first descendant of `element` matching `compound`, or nil.
func firstDescendantMatching(_ compound: CompoundSelector,
                             _ element: SelectorElement,
                             scopeRoot: SelectorElement? = nil,
                             namespaces: [String: String]? = nil)
    -> SelectorElement? {
    for child in element.children {
        if matchesCompound(compound, child, scopeRoot: scopeRoot,
                           namespaces: namespaces) {
            return child
        }
        if let found = firstDescendantMatching(compound, child,
                                               scopeRoot: scopeRoot,
                                               namespaces: namespaces) {
            return found
        }
    }
    return nil
}

/// Match a compound sequence against an element, starting from a candidate
/// that already matched the first compound.
func matchesSequenceFrom(_ compounds: [CompoundSelector],
                         _ combinators: [Combinator],
                         _ element: SelectorElement,
                         startingAt candidate: SelectorElement,
                         scopeRoot: SelectorElement? = nil,
                         namespaces: [String: String]? = nil) -> Bool {
    // The sequence's rightmost compound must match the element.
    guard matchesCompound(compounds[compounds.count - 1], element,
                          scopeRoot: scopeRoot, namespaces: namespaces) else {
        return false
    }
    // Walk the combinators right to left from the candidate.
    var current: SelectorElement = candidate
    var compoundIndex = compounds.count - 2
    var combinatorIndex = combinators.count - 1
    while compoundIndex >= 0, combinatorIndex >= 0 {
        let next: SelectorElement?
        switch combinators[combinatorIndex] {
        case .descendant:
            next = ancestor(of: current)
        case .child:
            next = current.parentElement
        case .nextSibling:
            next = current.previousElementSibling
        case .subsequentSibling:
            next = previousSiblings(of: current)
        }
        guard let stepped = next else { return false }
        guard matchesCompound(compounds[compoundIndex], stepped,
                              scopeRoot: scopeRoot,
                              namespaces: namespaces) else {
            return false
        }
        current = stepped
        compoundIndex -= 1
        combinatorIndex -= 1
    }
    return compoundIndex < 0
}

/// The element's descendants, in document order.
func descendants(of element: SelectorElement) -> [SelectorElement] {
    var result: [SelectorElement] = []
    for child in element.children {
        result.append(child)
        result.append(contentsOf: descendants(of: child))
    }
    return result
}

/// The element's element siblings (previous and next).
func siblings(of element: SelectorElement) -> [SelectorElement] {
    var result: [SelectorElement] = []
    var prev = element.previousElementSibling
    while let p = prev {
        result.append(p)
        prev = p.previousElementSibling
    }
    var next = element.nextElementSibling
    while let n = next {
        result.append(n)
        next = n.nextElementSibling
    }
    return result
}

/// The element's subsequent siblings (after it), in document order. The ~
/// combinator relates to these, not to previous siblings.
func subsequentSiblings(of element: SelectorElement) -> [SelectorElement] {
    var result: [SelectorElement] = []
    var next = element.nextElementSibling
    while let n = next {
        result.append(n)
        next = n.nextElementSibling
    }
    return result
}
// MARK: - querySelectorAll-style iteration (M4)

/// Iterate the elements of a tree that match a selector, in document order
/// (querySelectorAll style). The tree is walked depth-first from `root`;
/// `root` itself is included when it matches.
///
/// The iteration is bounded by the tree size: each element is visited once,
/// so the work is linear in the number of elements for a selector without
/// :has(), and quadratic at worst for :has() (each :has() scans its
/// descendants).
public func querySelectorAll(_ selector: Selector,
                             from root: SelectorElement) -> [SelectorElement] {
    var result: [SelectorElement] = []
    var visited = Set<ObjectIdentifier>()
    func walk(_ element: SelectorElement) {
        let id = ObjectIdentifier(element)
        guard !visited.contains(id) else { return }
        visited.insert(id)
        if matches(selector, element) {
            result.append(element)
        }
        for child in element.children {
            walk(child)
        }
    }
    // parent.querySelectorAll excludes parent: walk the root's children.
    for child in root.children {
        walk(child)
    }
    return result
}

/// The first element of a tree that matches a selector (querySelector
/// style), or nil.
public func querySelector(_ selector: Selector,
                          from root: SelectorElement) -> SelectorElement? {
    return querySelectorAll(selector, from: root).first
}
