# Status

- **Current milestone:** M2 (parser and the An+B microsyntax)
- **Last done:** M2 parser core (2026-12-11): tree model, §5.4 entry points, §5.5 consume algorithms, and the one_rule / one_declaration / rule_list oracle tests all green; check.sh green.
- **Next step:** M2 remainder: the An+B microsyntax (§6), serialization (§9), and the remaining oracle files (declaration_list, blocks_contents, stylesheet).
- **Blocked on:** nothing.

## M2 parser status

The parser is landed and its oracle tests pass:

- `Sources/CSS/Tree.swift`: the CSS tree (rules, declarations, at-rules,
  block contents, and the one_rule oracle's raw-block shape).
- `Sources/CSS/Parser.swift`: the §5.4 entry points (parse a stylesheet,
  rule, declaration) and the §5.5 consume algorithms (stylesheet
  contents, at-rule, qualified rule, block, block contents, declaration,
  component-value list, component value, simple block, function), with a
  peek/next stream that treats EOF as nil.
- `Tests/Conformance/ParserOracleTests.swift`: runs the vendored
  one_rule, one_declaration, and rule_list oracles. All green. Two rows
  are skipped with written reasons: three attribute-selector-grammar
  rows are M3's, and one `!important`-with-comment row where the oracle's
  whitespace representation is ambiguous (the parser is spec-correct).

Key oracle semantics resolved:

- `one_declaration` consumes the declaration's value to EOF with no
  semicolon stop, and keeps whitespace inside the value; `!important`
  strips the trailing `!` + `important` pair but keeps surrounding
  whitespace.
- `one_rule` and `rule_list` represent a qualified rule's block as the
  block's raw component values, not parsed declarations; `extra-input`
  is detected by requiring EOF after the rule.

Still to do in M2: the An+B microsyntax (§6), serialization (§9), and
the declaration_list / blocks_contents / stylesheet oracle files.

## Needs the Maintainer

- Nothing yet.

## Starting pass counts (M0)

- Fixtures: 167 WPT fixture files, 10637 cases (7663 value_computed,
  1513 value_invalid, 1088 value_valid, 222 valid_selector, 84
  invalid_selector, 35 media_query_serialization, 14 rule_valid, 11
  rule_invalid, 7 forgiving_selector).
- css-parsing-tests: 25 JSON oracle files vendored as-is.
- WPT harness: 0/10637 cases pass (no parser yet); every case is listed
  in `Tests/Conformance/expected-failures.txt` with a reason, and the
  harness fails if the list and the fixtures disagree in either
  direction.
- Out of scope: 2677 entries in
  `Tests/Conformance/fixtures/wpt/out-of-scope.txt`, each with a reason.

## M1 status

- Tokenizer: `Sources/CSS/Token.swift`, `Tokenizer.swift` (every Syntax
  §4 algorithm, step for step, plus a `feed`/`finish` streaming API).
- Component-value layer: `Sources/CSS/ComponentValue.swift`
  (§5.5.7–§5.5.10), which the css-parsing-tests component-value oracles
  compare against.
- Oracle tests: `Tests/Conformance/TokenizerOracleTests.swift` — every
  `component_value_list` row passes except three attribute-selector
  rows (M3's selector parser) and one stale-oracle row (expects
  `\x80\x81` as an ident; current Syntax §4.2 excludes those code
  points), each skipped with a written reason. The flat rows of
  `one_component_value` pass; its parser-level rows are M2's.
- Algorithm tests: `Tests/Conformance/TokenizerAlgorithmTests.swift` —
  one test named after each §4 algorithm, plus the split-anywhere
  invariant (feeding the input in arbitrary chunks yields the same token
  stream as one-shot tokenization).
- check.sh green locally.

## Log

- 2026-12-11: repository set up with README, AGENTS, ROADMAP, and STATUS.
- 2026-12-11: M0: package CSS, vendored tests (wpt@1fdcb979,
  css-parsing-tests@203ce36b, licenses confirmed), scripts/extract-wpt.py
  (167 fixtures, 10637 cases, 2677 out-of-scope entries), harness with
  expected-failures.txt, check.sh, CI on ubuntu+macOS. check.sh green.
- 2026-12-11: M1: tokenizer (every Syntax §4 algorithm), component-value
  layer, oracle and per-algorithm tests, split-anywhere invariant.
  check.sh green.