# Status

- **Current milestone:** M5 (colors)
- **Last done:** M5 srgbChannels color() percentage (2026-12-12): a color()-form percentage is a [0, 1] fraction (200% = 2.0), not 0-255; the fuzzy comparison of color(from ...) with color(srgb ...) matches; 2 cases pass (WPT total 8039/10875); check.sh and CI green.
- **Next step:** the M6/M5 remainders (relative-color fuzzy comparison, property-aware validation, the space-to-space conversion matrices for the out-of-gamut/none/powerless/color-mix clusters), the remaining invalid_selector clusters, and the M8 cascade.
- **Blocked on:** nothing.

## The WPT fuzzy comparison and the 0-255 normalization (investigated, not landed)

The WPT's `fuzzy_compare_colors` (css/support/color-testcommon.js) compares the NUMBERS in the two
serializations (approximately, epsilon 0.01) and the FORMAT (the serialization stripped of digits,
exactly). This is stricter than the harness's current `srgbChannels` comparison and handles `none`
components and out-of-gamut values, which `srgbChannels` cannot. Rewriting `fuzzyColorEqual` to the
WPT's comparison gains ~481 cases (the none/relative-color clusters) but exposes ~73 regressions:
cases whose serialization has the 0-255 vs [0, 1] ambiguity that the loose comparison masked.

The regressions are a REAL serialization bug, not a comparison artifact. Examples:

- `rgb(from rebeccapurple r 10 20%)` serializes `color(srgb 0.4 10 0.2)` but the WPT expects
  `color(srgb 0.4 0.0392 0.2)` — a bare number `10` in an rgb component position is 0-255 and must
  normalize to 10/255 = 0.0392 for the `color(srgb ...)` result.
- `rgb(from rgb(20%, 40%, 60%, 80%) r 25 b / alpha)` expects `color(srgb 0.2 0.098 0.6 / 0.8)` — here
  the `r`/`b` keywords resolve to the percentage source's [0, 1] values (0.2, 0.6, no division), but
  the bare number `25` is 0-255 (25/255 = 0.098).

So the normalization is **bare-number-specific, not uniform**: a bare number in an rgb()/hwb() target
over a 0-255 OR percentage source divides by 255, but a component KEYWORD (r/g/b) resolves to the
source's already-[0, 1] value (sourceComponent normalizes a percentage source's components) and must
NOT be divided again. A uniform "divide every .number by 255" double-normalizes the keyword-resolved
components (0.2 -> 0.00078). The fix must distinguish a bare-number token (`Double(token) != nil`)
from a keyword token in `parseRelativeNotation`'s component loop.

This is the correct next step before rewriting `fuzzyColorEqual`: land the bare-number normalization,
then the WPT comparison, and the none/relative-color clusters should pass together.

## calc() inside relative-color components (LANDED)

Implemented in commit 606712c. The design that works: `resolveComponent`
detects a `calc()` token and routes it to `resolveCalcComponent`, which
substitutes the component keywords with the source's **native** values
(`resolveKeywordNative`), evaluates the calc with the M6 `CalcParser`, and
converts the result. The component split uses `splitColorTokens` so a calc with
spaces inside it stays one token. Two subtleties that took three reverted
attempts to find:

- The **space-specific keywords** (l/a/b/c/h for lab/lch/oklab/oklch) must
  resolve to the source's own components **before** the HSL keywords, decided
  by the *source's* space — so `l` is an lch source's lightness, not the HSL
  lightness. (`componentsIndexForKeyword` returns 0 for every sRGB keyword, so
  r/g/b need explicit index handling.)
- The **result normalization is role-dependent**: an r/g/b calc() component of
  an rgb()/hwb() target over a 0-255 (non-`isColorFunction`) source is divided
  by 255 for the `color(srgb ...)` result, but the h/s/l and alpha positions
  are left alone. A blanket "source is sRGB → divide by 255" breaks
  `hsl(from rebeccapurple calc(h) calc(s) calc(l))`.

## M2 serialization status

`Sources/CSS/Serializer.swift` serializes the tree back to CSS: rules,
declarations, at-rules, component values, tokens, simple blocks, and
functions. It implements §9's three concrete rules — a backslash delim
serializes as a backslash plus a newline, an unrestricted hash may need
less escaping than an id hash, and a dimension unit may need escaping to
disambiguate from scientific notation — and the §9 pair table that
requires a `/**/` comment between consecutive token pairs.

`Tests/Conformance/SerializerRoundTripTests.swift` verifies §9's
round-trip requirement against the css-parsing-tests stylesheet oracle's
inputs: parse, serialize, parse again, and compare the two trees with
consecutive whitespace collapsed. All 16 stylesheet inputs round-trip.

`Parser` and `parseStyleSheet` are now public so the serializer and later
milestones can use them from outside the module.

## M2 unit tests for the css-syntax WPT cases

The css-syntax WPT files that assert through a live stylesheet's DOM
cannot be extracted statically, so their behavior is covered by unit
tests named after the WPT case:

- `testNonASCIIIdentCodePointRanges` (§4.2): the non-ASCII ident code
  point ranges, checked against the WPT non-ascii-codepoints.html range
  list.
- `testCDCVersusIdentTokens` (§4.3.1): "-->" is a CDC and "--foo" is an
  ident, checked against the WPT cdc-vs-ident-tokens.html.
- `testWhitespaceCodePoints` (§4.2): the whitespace code points, checked
  against the WPT whitespace.html lists (CR is normalized to LF in
  preprocessing before the tokenizer sees it).

## M2 tokenizer and extractor status

Beyond the parser and An+B work, this session landed:

- **Input preprocessing (§3.3):** the extractor recognizes `testParsing`
  from input-preprocessing.html as the `preprocess` kind (11 cases); the
  harness applies `WPT.preprocess` (NUL and lone surrogates → U+FFFD; CR and
  CRLF → one LF) and all 11 pass.
- **Unicode range (§4.3.14, §5.5.11):** the extractor recognizes `testUrange`
  and `testInvalidUrange` as the `urange` / `urange_invalid` kinds (92 cases);
  the harness tokenizes with unicode ranges allowed and applies the
  setProperty validation (start or end above U+10FFFF is rejected). All 92
  pass. The tokenizer now skips comments between the U, the +, the hex
  digits, and the ? (but not whitespace).
- **Form feed is whitespace (§4.2):** U+000C is in `CodePointClass.isWhitespace`
  and the whitespace token case.

## M2 parser oracle status

`Tests/Conformance/ParserOracleTests.swift` runs the vendored
css-parsing-tests parser oracles against the parser. All six are green:

- `one_rule`, `one_declaration`, `rule_list` (landed earlier).
- `declaration_list`, `blocks_contents`, `stylesheet` (new): the parser's
  §5.5 consume loops, compared in the oracle's raw shape (a rule's block is
  the block's raw component values, not parsed declarations).

Two parser bugs were found and fixed while landing these:

- `simpleBlock` double-consumed each token (it called `next()` to test for
  the ending token, then `consumeComponentValue()` which called `next()`
  again), dropping the first token of every simple block. Fixed by
  reconsuming the token before consuming it as a component value.
- `oracleComponentValue` dropped bare strings (whitespace, CDO, CDC,
  single-char delims) inside simple block contents. Fixed by mapping them
  to their tokens.

Oracle divergences recorded as skipped rows (with written reasons in the
test):

- Rows where a bad declaration is followed by more content: the oracle
  keeps parsing after a bad declaration, while Syntax §5.5.6 consumes the
  full remnants and stops. The parser follows the spec.
- Rows with a nested block or an at-rule block: the oracle represents the
  block's raw component values, which the parser's `consumeAtRule` does not
  produce (it returns parsed `BlockContent`). Skipped until a raw at-rule
  block parser lands.

## M2 An+B status

`Sources/CSS/ANPlusB.swift` implements the <a-n-plus-b> type:

- `parseANPlusB(_ tokens:)` recognizes every clause of the §6.2 grammar
  (odd, even, <integer>, <n-dimension>, the '+'? n and -n forms, the
  ndashdigit and dashndashdigit idents, and the signed/signless integer
  combinations), working on the tokenizer's ident and dimension tokens.
- `ANPlusB.serialized` implements the §9.1 serialization (A zero → B;
  A 1/-1 → n/-n; B signed).

The harness runs the 85 extracted WPT An+B round-trip cases
(anb-parsing and anb-serialization) against it; all pass, so they are
removed from expected-failures.txt. The harness's bidirectional
enforcement keeps the list exact.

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