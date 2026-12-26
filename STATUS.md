# Status

- **Current milestone:** M11 (Close the scope gaps, 0.2.0), added 2026-12-26 after a review of 0.1.0. Read ROADMAP M11 first.
- **Last done:** 2026-12-26: M11 step 7 — fix the selector round-trip bug that blocked the `:is()`/`:where()` cascade cases. `consumeFunction` (Parser.swift §5.5.8) consumed a token with `next()`, then called the no-argument `consumeComponentValue()` — which calls `next()` AGAIN — so it consumed a SECOND token and discarded the first, skipping every other token in a function's argument list. A nested `:is()` with combinators (`.e:is(.b+.f, .c>.e)`) came out corrupted (`Function.value` dropped the leading `delim(".")`, `delim("+")`, `ident("f")`, …), so `serialize(componentValues:)` mangled the prelude, `parseSelector` could not re-parse it, and the rule's selector was nil — its declarations matched nothing and lost to a lower-specificity rule. The fix: `consumeComponentValue(startingWith:)` consumes an already-consumed token as the component value it is, and `consumeFunction` (and `consumeListOfComponentValues`) use it instead of the reconsume/re-consume double-handling, so a function's arguments are consumed in stream order. This unblocks the `:is()`/`:where()` cases: the is-nested e1 case passes, and the light-dark case clears. Cascade failures drop 21 → 20; WPT passes rise 11514 → 11515. Test: `testNestedFunctionArgumentsArePreserved`. Commit (this); check.sh green.
- **Next step:** M11 step 7 (continue): the 20 remaining cascade failures are 8 wrong-winner (`got rgb(255, 0, 0)`), 5 `got rgb(0, 0, 0)`, 4 no-value, 2 `if(--x`, 1 `attr(`. The wrong-winner and rgb(0,0,0) groups are the `:is()`/`:where()` computed-style cases (is-where-pseudo-classes) that the round-trip fix unblocked but that still pick the wrong winner — investigate the `:where()`/`:is()` matching or specificity for those. The WPT files are right when they disagree with the code. Then tag v0.2.0 on a green commit when `expected-failures.txt` is empty.
  - **Finding (2026-12-26, reverted attempt):** the wrong-winner group also includes layer-basic E4 and layer-import D5, which use the `@layer` statement form with a dot shorthand (`@layer B, A.B, A.A;` / `@layer A.B, A.A;`). `walkLayerStatement` records each comma-separated name as a single layer, so the statement's dot shorthands do not match the nested layers the blocks create. Making `walkLayerStatement` split each name on `.` and push the components as nested layers did NOT fix E4 and BROKE D5 (net +1 failure), so it was reverted. That statement-dot-shorthand / block-nested-layer interaction needs careful Cascade 5 §6.4 analysis before it is attempted again; do not rush it.

## M11 baseline counts (before the scope-gap change)

Recorded 2026-12-26 (M11 step 1) so the change is measurable. Source:
`Tests/Conformance/fixtures/wpt/out-of-scope.txt` (2681 lines) and the fixture
JSON files.

### In-scope WPT cases: 11388 across 170 files

- css/css-color: 8859
- css/css-values: 1769
- css/selectors: 498
- css/css-syntax: 192
- css/mediaqueries: 49
- css/css-cascade: 21

### Out-of-scope files: 2681 lines, by reason

File-level reasons (the extractor's `file_reason`):

- 1087 "no inline script, not a test"
- 502 "asserts through computed style or layout" — M11 target: most read a
  computed value that needs no layout (color, a custom property), so they test
  the cascade and selector matching directly
- 401 "matches against a document tree (M4), not a parsing assertion" — M11
  target: every `.xml`/`.xht`/`.xhtml` file (299 xml, 85 xht, 16 xhtml, 1 htm);
  no milestone ever took them back
- 278 "contains no test() calls"
- 128 "no statically extractable assertion calls"
- 21 "needs media query evaluation against a device" — M11 target: M7 added
  `MediaEnvironment` for exactly this

Case-level reasons (top): 164 duplicate of an earlier case, 70 dynamic
arguments, 8 dynamic arguments (unknown variable prop), 6 container query
units need layout, 4 dynamic arguments (list index out of range), 3 file
redefines test_computed_value, 3 dynamic condition (!document.body.attachShadow),
plus singletons.

### The three M11 pattern exclusions, per directory

- css/css-cascade: computed-style 85, doc-tree-M4 2, matchMedia 0
- css/css-color: computed-style 15, doc-tree-M4 57, matchMedia 0
- css/css-syntax: computed-style 22, doc-tree-M4 1, matchMedia 0
- css/css-values: computed-style 178, doc-tree-M4 7, matchMedia 0
- css/mediaqueries: computed-style 6, doc-tree-M4 5, matchMedia 21
- css/selectors: computed-style 196, doc-tree-M4 329, matchMedia 0

Totals: computed-style 502, doc-tree-M4 401, matchMedia 21 — the 924 files M11
takes back by what each really is.

- **Blocked on:** nothing.

## Remaining failures (EF 0)

The expected-failures list is empty: every in-scope css-values parsing and serialization case passes (WPT 11388/11388). The 3 viewport-units files (69 cases), the container-query computed-value cases (17), and the width calc-mix used-value cases (17) are out of scope, not failures. M6's "done when" (every in-scope css-values parsing and serialization case passes) is met.

## Needs the Maintainer

- Nothing yet. The move to BITS-Freeware waits for v0.2.0 (ROADMAP M11).

## Log

- 2026-12-26: **review of 0.1.0:** the empty expected-failures list rests on file-level out-of-scope patterns (502 computed-style files, 401 XML files, 21 matchMedia files), so M4, M7, and M8 were never held to their tests. M11 added.

- 2026-12-26: **M8 cascade sort:** commit e55bd98. A new Sources/CSS/CascadeSort.swift adds the cascade sort (Cascade 5 §6.4) as a pure function over a list of CascadeInputDeclaration (a Declaration plus its origin, layer, specificity, and order of appearance): CascadeOrigin (user-agent < user < author < animation < transition < style, then the matching !important origins), cascadeSorted/cascadeWinner, and a sort key (importanceClass, origin, layerRank, specificity, order) compared in the spec's order. Importance crosses origins (an !important declaration beats a normal one from a lower origin); layer order depends on importance (for normal declarations the unlayered bucket is last and an unlayered declaration beats any layered one; for !important declarations the layer order is reversed and a later-declared layer wins) — both pinned by the vendored css-cascade layer-basic A1-A4 and layer-important D1-D3 fixtures, not guessed. CascadeSortTests has one test per criterion (importance, origin, layer order both ways, specificity, order of appearance, the style attribute, the whole sort) — 11 tests. The whole suite stays green (WPT 11388/11388, 0 regressions). check.sh green.

- 2026-12-26: **M7 media-query evaluation layer:** commit 0176087. A new Sources/CSS/MediaQueryMatch.swift adds the M7 evaluation half: a parsed media-query AST (parseMediaQueryList -> MediaQueryQuery — optional not, an optional ignored only, a media type or a true/false constant, and and-joined feature constraints; each feature is a boolean, a colon form with min-/max- prefixes, or a range form with > >= < <=) and a MediaEnvironment (width, height, font-size, resolution, scan, color, hover, pointer, display-mode, the prefers-* preferences) with mediaQueryMatches(query, environment). It reuses the existing tokenizer/comma splitter and leaves the passing serialization path untouched. mediaFeature evaluates width/height (percentages against the environment's own dimension, em/rem against its font size), aspect-ratio, resolution (dppx/dpcm/dpi/x), the boolean color/hover/pointer features, the ident features (orientation derived from the viewport, scan, display-mode, prefers-*), and the legacy prefers-contrast values; unknown features never match (MQ4). MediaQueryMatchTests covers every feature family plus the range syntax and the not/and/or/comma logic — 12 tests. The whole suite stays green (WPT 11388/11388, 0 regressions). check.sh green.

- 2026-12-26: **unresolved mixed length+percentage calc(), EF 4 -> 0 — M6 complete:** commit 1fe4809. A calc() sum mixing a percentage and a length cannot combine into one number (Values 4 §10.2 defines no conversion between them), so it stays unresolved and serializes as calc(<pct> + <len>) with the percentages first. parseExpression's + and - now record the terms of such a sum in a pendingUnresolvedSum side channel (CalcParser) instead of returning nil, and evaluateCalcTokens serializes them on the computed-value path (exact: false): percentages combine among themselves and lengths among themselves (em/rem -> px), a zero length term drops (a zero length is "nothing") while a zero percentage term is kept (0% is meaningful relative to the container), joined with the percentage group first. The 4 calc-mix-serialize text-indent cases pass: calc(10px + calc-mix(10% 50%, 30% 50%)) -> calc(20% + 10px), calc(10px + calc-mix(1% 0%, 3px 0%)) -> calc(0% + 10px), calc(10% + calc-mix(1px 0%, 3% 0%)) -> 10% (the zero length drops), calc(10px + calc-mix(10% * sibling-index() 50%, 30% 50%)) -> calc(20% + 10px). The color path resolves via evaluateCalc(exact: true) and never carries a top-level mixed len+% sum (calc(50% + (sign(1em - 10px) * 10%)) reduces to 60% inside sign()), so it is untouched; the two stale ValueMathTests assertions (1px + 1% / 1% + 1px expected nil) were updated to the WPT-pinned calc(1% + 1px). EF 4 -> 0 (WPT 11388/11388); 0 regressions. Tests: testUnresolvedMixedLengthPercentageCalc. check.sh green. M6 complete.

- 2026-12-26: **attr() static resolution, EF 5 -> 4:** commit 6588824. The extractor records the #target element's data-* attributes per computed-value case (target_attributes, a markup scan — no layout); the harness substitutes attr(<name>) with the attribute's value, type-checked when a type() is given (substituteAttr, with isStaticLength/normalizeStaticLength for <length> and <number>). The WPT attr-serialization case (attr(data-foo type(<length>)) on width -> 10px) now passes. The attr-fallback-braces cases (a missing attribute + a {…} fallback) are unaffected — they keep their evaluator fallback path, since substituteAttr leaves an unresolvable attr() call verbatim. EF 5 -> 4 (WPT 11384/11388); 0 regressions. Test: testSubstituteAttr. check.sh green.

- 2026-12-26: **width calc-mix computed-value cases skipped, EF 15 -> 5:** commit 1b9f4f3. A width computed-value case whose value uses calc-mix() asserts the USED value: getComputedStyle().width resolves the mixed lengths and percentages against the container (the WPT's own fixture comment: "width computed value resolves all the way down to px", against #parent{width:100px}). Resolving a calc-mix() percentage against a known container width needs layout, so the ROADMAP's no-layout boundary puts these in out-of-scope.txt. The extractor skips them (value_computed, prop width, value has calc-mix); the 17 value_valid (specified serialization) width cases are unaffected. The text-indent twins keep their <length-percentage> computed value and stay in the fixtures. The 10 width EF cases move to out-of-scope.txt; the denominator drops 11405 -> 11388 (WPT 11383/11388); 0 regressions. Remaining EF: calc-mix-serialize 4 (text-indent unresolved calc serialization), attr-serialization 1. check.sh green.

- 2026-12-26: **calc() length-unit addition, EF 16 -> 15:** commit d056609. parseExpression's + and - required identical units, so calc(20cqw - 10px) (two length dimensions) was rejected. Values 4 §10.2 defines no conversion between length units, but every length unit is a <length>, so a new calcAdditiveUnitsCompatible lets two length-percentage dimensions combine as-is, keeping the left operand's unit. That unblocks the WPT contrast-color-function-calc-container case: contrast-color(color(srgb calc(0.5) calc(1 + (sign(20cqw - 10px) * 0.5)) 1 / .5)) now parses. The rule is deliberately narrow — a percentage, unitless number, angle, or time does not combine with a length under it — so the color-invalid-relative-color cases (calc(r + 1%), calc(h + 1%)) stay invalid and 10px + 1deg stays invalid. Test: testLengthUnitsCombineAcrossUnits. check.sh green.

- 2026-12-26: **sibling-index() static resolution, EF 25 -> 16:** commit 06d35d7. The extractor computes the 1-based position of #target among its element siblings (target_sibling_index, a tag-stack scan) and records it as siblingIndex on every computed-value case whose input uses sibling-index(); the harness substitutes the call with that number before parsing (substituteSiblingIndex), the way it substitutes font sizes and currentcolor. value_valid round-trips keep the original function text. 9 cases pass: 3 calc(pow(…, sibling-index())) on orphans, 5 calc-mix() scale cases with sibling-index() in a value or weight, 1 LCH(from …) relative color with calc(h + 180 * sibling-index()). The remaining calc-mix EF are width/text-indent used-value cases (percentages resolve against the parent's width — layout) and zero-weight unit bugs. Tests: testSubstituteSiblingIndex. check.sh green.

- 2026-12-25: **container-query computed-value cases skipped, EF 42 -> 25:** commit 248b564. The extractor skips computed-value cases whose value uses a container-query length unit (cqw, cqh, cqi, cqb, cqmin, cqmax), recorded in out-of-scope.txt with the reason. These units resolve against the layout engine's query container, so a computed value that uses one needs layout; the ROADMAP extracts computed-value fixtures only where the computation needs no layout. Parsing cases are unaffected (recognizing a unit needs no layout). The 17 color-computed-*/contrast-color cases move out of the fixtures (the 3 viewport-units files stay out of scope as before); the denominator drops 11422 -> 11405. Remaining EF: calc-mix-serialize 19, calc-complex-unresolved-serialize 3, color-computed-relative-color 1, contrast-color-function-calc-container 1 (value_valid), attr-serialization 1. Tests: testWptVendoredFileCount unchanged (skips are per-case, files still extracted). check.sh green; CI pending.

- 2026-12-25: **ident() rejecting non-number function arguments, EF 43 -> 42:** commit 3aa2394. `evaluateIdent`'s function-argument case evaluated the argument and concatenated its serialization unconditionally, so `ident(rgb(1, 2, 3))` leaked the color into the computed value instead of rejecting it (the WPT ident-function-computed case). It now requires the evaluated result to be a single plain number token (re-parsed with `parseComponentValueList`); a color or any other non-number result makes the whole `ident()` none, matching the existing dimension/url rejection. The 1 case passes (WPT 11379 -> 11380/11422); 0 regressions (EF dump diff: 1 line removed, 0 added). Test: testIdentRejectsFunctionArgumentsThatAreNotNumbers. check.sh green; pushed, CI green (3aa2394).

- 2026-12-24: **calc-size() basis and calc-sum validation, EF 44 -> 43:** commit ab8090a. calc-size() (css-sizing-4) had no dedicated validation: it fell through to the default case, so calc-size(), calc-size(30px), and calc-size(banana, 10px) were accepted, while calc-size(10px, sign(size) * size) failed to parse because sign()'s argument validator rejected the size keyword. A new validateCalcSize — dispatched at the top of validateFunction, before the recursive pre-validation that would reject sign(size) — enforces the two-argument form: the basis is a size keyword, any, a nested calc-size(), or a calc-sum without size, and the second argument is a calc-sum where size is a valid operand. An allowSize flag threaded through validateNumericExpression and validateFunction scopes size to calc-size()'s calc-sum, so a bare sign(size) outside it is still rejected. The 1 calc-size-parsing case passes (WPT 11378 -> 11379/11422); 0 regressions (EF dump diff: 1 line removed, 0 added). Tests: CalcSizeTests (sign(size) parses, valid values and nested bases parse, invalid bases and arity rejected, size scoped to calc-size()). check.sh green; pushed, CI green (ab8090a).
- 2026-12-24: **calc constants pi/e, EF 46 -> 44:** commit b56e601. `validateCalcContents` (calc() contents) and `validateNumericExpression` (top-level math functions) allowed only the special float keywords (infinity, NaN) as ident operands, so `calc(sibling-index() * 2rad * pi)` and `calc(sibling-count() * 1rad * pi)` failed to parse even though `CalcParser` has resolved `pi` and `e` (Values 4 §10.5, calc-constant) since M3; both validators now accept them. The test also exposed a latent early return in `validateCalcContents`: its ident case returned instead of continuing, so validation stopped at the first ident and never checked the tokens after it (`calc(pi r)` was accepted); every ident is now checked. `r` stays accepted everywhere by the context-free validator — it is a relative-color component keyword the color parser confines to a relative color. The 2 calc-sibling-function-parsing cases pass (WPT 11376 -> 11378/11422); 0 regressions (EF dump diff: 2 lines removed, 0 added). Test: testCalcConstantsParse. check.sh green; pushed, CI green (b56e601).
- 2026-12-24: **opacity auto, EF 48 -> 46:** commit c22fedc. The tentative opacity-auto keyword `auto` is a valid opacity value and computes to 1 (the WPT opacity-auto fixtures). The harness's opacity routing accepts the bare ident `auto` (the multi-value and calc(auto) forms still reject: calc(auto) fails the value parser's calc-content validation), and clampOpacity maps `auto` to `1` on the computed path. The 2 opacity-auto cases pass (WPT 11374 -> 11376/11422); 0 regressions (EF dump diff: 2 lines removed, 0 added). Test: testOpacityAutoParsesAndComputesToOne. check.sh green; pushed, CI green (c22fedc).
- 2026-12-24: **symbolic alpha() in alpha(), EF 52 -> 48:** commit 95e126a. The alpha() alpha position accepts a symbolic alpha (Color 5): a bare sibling-index()/sibling-count(), var(--…), or a math function (calc, min, max, clamp, round) whose contents include one of those. These resolve at substitution/layout time, so the text is kept unresolved on a new CSSColor.symbolicAlpha field (alpha nil) and serialized as written in the `/ ` position; resolved alphas are unaffected. Non-symbolic junk (r, l, red, calc(r * 0.5), alpha alpha, 0.5 0.5) still rejects. The 4 alpha-color-parsing-valid cases pass (WPT 11370 -> 11374/11422); 0 regressions (EF dump diff: 4 lines removed, 0 added). Tests: AlphaFunctionTests (parse, serialize round-trip, junk rejection). check.sh green; pushed, CI green (95e126a).

Older entries: docs/LOG.md ("M6 status history" and "M5 status history").
