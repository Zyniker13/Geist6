# Status

- **Current milestone:** M2 (parser and the An+B microsyntax)
- **Last done:** M1 done (2026-12-11): check.sh green locally and on CI (ubuntu + macOS jobs passed).
- **Next step:** M2: rebuild the parser (the WIP was reverted to keep main green) and fix the oracle divergences below.
- **Blocked on:** nothing.

## M2 notes (parser WIP reverted)

A first parser pass (tree model, §5.4 entry points, §5.5 consume
algorithms, and a parser-oracle harness) was committed as e710e0f and
reverted in b5dc867 because its oracle test was red, which breaks the
"every push green" rule. The divergences to fix before re-landing it:

- `one_declaration` keeps `;` and trailing whitespace inside a
  declaration's value (`foo:;` → value `[";"]`), so the oracle's
  "parse a declaration" does not stop the value at `;` the way §5.5.6's
  consume-a-declaration does. The entry point and the consume algorithm
  need to be separated.
- `extra-input` errors (`div {} -->`, `{}a`) are not yet detected: the
  parser must reject a stylesheet with trailing content after one rule.
- `@foo:` (an at-rule whose prelude is just a colon) must be an error,
  not an at-rule with a colon prelude.
- `!important` stripping must match the oracle exactly: `!important`
  sets the flag, but `!important!` (a trailing `!`) keeps the `!` and
  the ident in the value with the flag unset.
- The An+B microsyntax (§6) and serialization (§9) are not started.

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