// The parser limits (the ROADMAP's "Safe by default" clause): configurable
// limits on input size, nesting depth, token count, and selector-list length.
// Past each limit comes a parse error, never a crash or a hang.
//
// The limits are a configuration type (`ParseLimits`) threaded through the
// parser and the selector parser. A caller that does not configure limits uses
// `ParseLimits.default`, which is safe (bounded) so ordinary parsing stays
// bounded without any caller action. The limits surface as parse errors (via
// the tokenizer's `recordParseError` and the `ParseResult` error case), so a
// hostile input fails within the limit instead of consuming unbounded memory
// or stack.
//
// The limits are checked at the points the ROADMAP names: nesting depth
// (blocks, functions, and `:is()`/`:has()` arguments), token count, input
// size, and selector-list length. A limit of 0 means "no limit" for that
// dimension, so a caller can disable a limit explicitly.

/// Configurable parser limits (the ROADMAP's "Safe by default" clause).
///
/// Each limit bounds one dimension of the input. Past a limit the parse fails
/// with a parse error naming the limit, never a crash or a hang. A limit of 0
/// means "no limit" for that dimension.
public struct ParseLimits: Sendable, Equatable {
    /// The maximum nesting depth of blocks, functions, and `:is()`/`:has()`
    /// arguments. 0 means no limit.
    public var maxNestingDepth: Int
    /// The maximum number of tokens. 0 means no limit.
    public var maxTokenCount: Int
    /// The maximum input size in bytes (the UTF-8 byte count). 0 means no
    /// limit.
    public var maxInputSize: Int
    /// The maximum number of selectors in a selector list. 0 means no limit.
    public var maxSelectorListLength: Int

    public init(maxNestingDepth: Int, maxTokenCount: Int, maxInputSize: Int,
                maxSelectorListLength: Int) {
        self.maxNestingDepth = maxNestingDepth
        self.maxTokenCount = maxTokenCount
        self.maxInputSize = maxInputSize
        self.maxSelectorListLength = maxSelectorListLength
    }

    /// The default limits: safe (bounded) values so ordinary parsing stays
    /// bounded without any caller action. The values are generous enough for
    /// real-world stylesheets and tight enough to bound a hostile input.
    public static let `default` = ParseLimits(
        maxNestingDepth: 128,
        maxTokenCount: 10_000_000,
        maxInputSize: 50_000_000,
        maxSelectorListLength: 10_000
    )

    /// No limits at all (every dimension unbounded). Equivalent to the default
    /// for a caller that trusts its input, but the default is preferred.
    public static var unlimited: ParseLimits {
        ParseLimits(maxNestingDepth: 0, maxTokenCount: 0, maxInputSize: 0,
                    maxSelectorListLength: 0)
    }
}

/// A parse error that names the limit a hostile input exceeded. The reason
/// string carries the limit name so a caller (and the tests) can tell which
/// limit fired.
enum LimitError: Error, Equatable {
    case nestingDepth(Int)
    case tokenCount(Int)
    case inputSize(Int)
    case selectorListLength(Int)

    /// The reason string surfaced as a `ParseResult.error`.
    var reason: String {
        switch self {
        case .nestingDepth(let limit):
            return "nesting-depth-limit-exceeded (\(limit))"
        case .tokenCount(let limit):
            return "token-count-limit-exceeded (\(limit))"
        case .inputSize(let limit):
            return "input-size-limit-exceeded (\(limit))"
        case .selectorListLength(let limit):
            return "selector-list-length-limit-exceeded (\(limit))"
        }
    }
}
