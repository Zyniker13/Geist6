// The CSS tree: rules, declarations, and at-rules (CSS Syntax §5.2).
//
// A stylesheet is a list of rules. A rule is either a qualified rule
// (prelude, declarations, child rules) or an at-rule (name, prelude,
// optional block). A declaration is a name, a value (a list of component
// values), and an !important flag.

/// A declaration (Syntax §5.2): name, value, and the !important flag.
public struct Declaration: Sendable, Equatable, Hashable {
    public var name: String
    public var value: [ComponentValue]
    public var important: Bool

    public init(name: String, value: [ComponentValue], important: Bool = false) {
        self.name = name
        self.value = value
        self.important = important
    }
}

/// A qualified rule: a prelude (selector), declarations, and child rules
/// (Syntax §5.2).
public struct QualifiedRule: Sendable, Equatable, Hashable {
    public var prelude: [ComponentValue]
    public var declarations: [Declaration]
    public var childRules: [Rule]

    public init(prelude: [ComponentValue], declarations: [Declaration],
                childRules: [Rule]) {
        self.prelude = prelude
        self.declarations = declarations
        self.childRules = childRules
    }
}

/// The css-parsing-tests one_rule oracle represents a qualified rule's
/// block as the block's raw contents — a flat list of component values
/// including the semicolons and whitespace — not as parsed declarations.
/// `parseQualifiedRuleBlock` produces that shape.
public struct QualifiedRuleBlock: Sendable, Equatable, Hashable {
    public var prelude: [ComponentValue]
    public var block: [ComponentValue]

    public init(prelude: [ComponentValue], block: [ComponentValue]) {
        self.prelude = prelude
        self.block = block
    }
}

/// A rule in the one_rule oracle's shape: an at-rule (name, prelude,
/// optional block) or a qualified rule (prelude, raw block contents).
public enum RuleOracleShape: Sendable, Equatable, Hashable {
    case atRule(name: String, prelude: [ComponentValue],
                block: [BlockContent]?)
    case qualifiedRule(prelude: [ComponentValue], block: [ComponentValue])
}

/// An at-rule: a name, a prelude, and an optional block of child rules
/// (Syntax §5.2).
public struct AtRule: Sendable, Equatable, Hashable {
    public var name: String
    public var prelude: [ComponentValue]
    public var block: [BlockContent]?

    public init(name: String, prelude: [ComponentValue],
                block: [BlockContent]? = nil) {
        self.name = name
        self.prelude = prelude
        self.block = block
    }
}

/// A rule: a qualified rule or an at-rule (Syntax §5.2).
public enum Rule: Sendable, Equatable, Hashable {
    case qualified(QualifiedRule)
    case at(AtRule)
}

/// The contents of a block: rules, declarations, or a list of
/// declarations (Syntax §5.5.5). A block's contents is a list of these.
public indirect enum BlockContent: Sendable, Equatable, Hashable {
    case rule(Rule)
    case declarations([Declaration])
}