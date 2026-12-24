// Selectors: parsing, serialization, and specificity (Selectors 4).
//
// M3 builds the selector tree, its parser, its CSSOM serialization, and
// its specificity. This file holds the selector vocabulary; the parser and
// serializer land with the milestone's steps.

/// A namespace: a prefix and an optional namespace URI.
public struct Namespace: Sendable, Equatable, Hashable {
    public var prefix: String?
    public var uri: String?

    public init(prefix: String?, uri: String?) {
        self.prefix = prefix
        self.uri = uri
    }
}

/// An attribute selector: a name (with an optional namespace), an
/// optional operator, an optional value, and optional case flags.
public struct AttributeSelector: Sendable, Equatable, Hashable {
    public enum Operator: Sendable, Equatable, Hashable {
        case exists
        case equals
        case includes      // ~=
        case dashMatch    // |=
        case prefix       // ^=
        case suffix       // $=
        case substring    // *=
    }

    public var namespace: Namespace?
    public var name: String
    public var op: Operator?
    public var value: String?
    public var caseInsensitive: Bool  // the i flag
    public var caseSensitive: Bool    // the s flag

    public init(namespace: Namespace? = nil, name: String,
                op: Operator? = nil, value: String? = nil,
                caseInsensitive: Bool = false, caseSensitive: Bool = false) {
        self.namespace = namespace
        self.name = name
        self.op = op
        self.value = value
        self.caseInsensitive = caseInsensitive
        self.caseSensitive = caseSensitive
    }
}

/// A pseudo-class: a name, an optional argument (a selector list for the
/// functional pseudo-classes, or an An+B for :nth-child and family), and
/// whether the argument list is forgiving.
public struct PseudoClass: Sendable, Equatable, Hashable {
    public var name: String
    public var argument: SelectorArgument?
    public var forgiving: Bool

    public init(name: String, argument: SelectorArgument? = nil,
                forgiving: Bool = false) {
        self.name = name
        self.argument = argument
        self.forgiving = forgiving
    }
}

/// The argument of a functional pseudo-class: a selector list, an An+B,
/// or a raw component-value list (for pseudo-elements kept as parsed
/// names and future argument shapes).
public indirect enum SelectorArgument: Sendable, Equatable, Hashable {
    case selectorList([Selector], forgiving: Bool)
    case anPlusB(ANPlusB)
    /// :nth-child(An+B of S): an An+B and a selector list S.
    case anPlusBOfS(ANPlusB, [Selector])
    case values([ComponentValue])
}

/// A pseudo-element: a name (kept as a parsed name in M3) and an
/// optional argument: the raw component values of a functional
/// pseudo-element's argument (CSS Shadow 1: ::part(<ident>+) and
/// ::slotted(<compound-selector>)), kept so serialization round-trips.
public struct PseudoElement: Sendable, Equatable, Hashable {
    public var name: String
    public var argument: SelectorArgument?

    public init(name: String, argument: SelectorArgument? = nil) {
        self.name = name
        self.argument = argument
    }
}

/// A simple selector: a type or universal selector with an optional
/// namespace, plus classes, IDs, attribute selectors, pseudo-classes, and
/// a pseudo-element.
public struct SimpleSelector: Sendable, Equatable, Hashable {
    public var namespace: Namespace?
    /// The type name, or nil when there is no type selector.
    public var typeName: String?
    /// Whether the source had an explicit universal selector (*). This is
    /// distinct from typeName == nil, which also means "no type selector".
    public var isUniversal: Bool
    public var classes: [String]
    /// Class prefix selectors (Selectors 5 #class-prefix): each entry is
    /// the dash-terminated identifier of a `.name-*` selector, stored
    /// with its trailing hyphen.
    public var classPrefixes: [String]
    public var ids: [String]
    public var attributes: [AttributeSelector]
    public var pseudoClasses: [PseudoClass]
    public var pseudoElement: PseudoElement?

    public init(namespace: Namespace? = nil, typeName: String? = nil,
                isUniversal: Bool = false,
                classes: [String] = [], classPrefixes: [String] = [],
                ids: [String] = [],
                attributes: [AttributeSelector] = [],
                pseudoClasses: [PseudoClass] = [],
                pseudoElement: PseudoElement? = nil) {
        self.namespace = namespace
        self.typeName = typeName
        self.isUniversal = isUniversal
        self.classes = classes
        self.classPrefixes = classPrefixes
        self.ids = ids
        self.attributes = attributes
        self.pseudoClasses = pseudoClasses
        self.pseudoElement = pseudoElement
    }
}

/// A compound selector: one or more simple selectors with no combinator
/// between them.
public struct CompoundSelector: Sendable, Equatable, Hashable {
    public var simples: [SimpleSelector]

    public init(simples: [SimpleSelector]) {
        self.simples = simples
    }
}

/// A combinator between two compound selectors.
public enum Combinator: Sendable, Equatable, Hashable {
    case descendant      // whitespace
    case child           // >
    case nextSibling     // +
    case subsequentSibling  // ~
}

/// A selector: a list of compound selectors joined by combinators, or a
/// selector list (a comma-separated list of selectors).
public indirect enum Selector: Sendable, Equatable, Hashable {
    case sequence([CompoundSelector], [Combinator])
    case list([Selector])
}

