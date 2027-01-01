# STATUS

M15 (Check the new reasons, 0.3.3). M14 done; v0.3.2 tagged 2026-12-27.

## Counts

- WPT cases: 12867/12867 passed across 390 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3244 files (was 3251 at M15 step 1; the four color-computed
  files — rgb, hsl, hwb, lab — taken back). M14's baseline was 3238.
- The numeric-testcommon, getPropertyValue, template, and color-computed
  files yield cases.

## Milestone: the color-computed files taken back (9cec6e3)

The four `css/css-color/parsing/color-computed-*.html` files (rgb, hsl, hwb,
lab) were out of scope as "dynamic arguments", but the reason was false. Their
`for (const test of tests)` loop calls `fuzzy_test_computed_color`/
`test_computed_value` with an optional-title ternary (`test[2] ? ... :
undefined`); the extractor's ternary fix (a condition that is an out-of-range
list index is undefined, so the else branch is taken) makes them statically
extractable. Their computed values exposed 79 color-computation failures, all
now fixed (79 → 0, no regressions): calc() in hsl/hwb components, sign()
rejecting a percentage, hwb() having no legacy comma syntax, lightness/chroma
clamping for specified lab/lch/oklab/oklch, a none component serializing in
the color(srgb ...) form, a none alpha keeping the hsl/hwb polar form,
polar-hue normalization/rounding, a positive-infinite chroma staying as
`calc(infinity)`, and 8-bit channel rounding that snaps float error near a
half-integer. WPT 12631 → 12867 cases across 390 files, all passing;
out-of-scope 3251 → 3244.

## Done (M15 steps 1-2, 4 partial)

- Step 1: counts recorded (ae35d61).
- Step 2 (library, 82316e5 + 551e70b + 488fe4a + 32d6323): the computed-value
  walk evaluates a math function; the value evaluator gains log() with two
  arguments, round() with a rounding strategy (ties toward +inf), pi/e in a
  trig argument, atan2 with a length argument, special-float operands, round/
  mod/rem with an infinite step/divisor, and parenthesized expressions;
  special floats serialize as calc(infinity)/calc(-infinity)/calc(NaN).
- Step 2 (expander, cb57ba4): the numeric-testcommon helpers
  (test_math_used/test_math_computed) are read as assertion helpers.
- Step 3 (library 37b16d2 + expander 5148684): inherit(<custom-property>)
  resolves to the inherited value of the named custom property (CSS Values 5
  §inherit); template trees extract as static, with the implicit @scope's scope
  root resolved.
- Step 4 (6a20270): position joins the no-layout properties and its initial
  value (static) resolves, so inherit-initial.html's position: inherit on the
  root element extracts.
- Step 4 (9585366 + 3e92ae3 + 26b2873 + 2f36daa + 21aa1f9 + 57e9d34 + bc5fc7d):
  the expander allows a no-layout property and reads a quoted option key; custom
  properties keep their token form; attr(<name> type(<type>), <fallback>)
  resolves to the attribute's value when present; custom properties always
  inherit (a revert-rule cycle resolves to unset, inheriting from the parent);
  a declaration inside @scope applies to the scope root's subtree; and
  getPropertyValue custom-property reads extract. Percentage reads,
  container-query files, and typed arithmetic stay out with a specific reason.

## Step 3 (template trees): extracted (5148684)

- A <template> whose content a test clones before asserting getComputedStyle is
  read as a static tree: the extractor parses the template's own <style> as the
  stylesheet and its literal markup as the tree, keeping the <style> element so
  its parent is findable.
- Two @scope fixes land with it: a declaration directly inside @scope carries
  zero specificity (tying with a :where() rule and winning by source order), and
  the implicit @scope's scope root is the parent of the <style> whose body holds
  the implicit `@scope {` (recorded as an id or `.class` label, resolved by the
  harness).
- scope-declarations.html yields its three cases. WPT 12631/12631 across 389
  files; expected-failures.txt empty.

## Step 4 (getPropertyValue): extracted (bc5fc7d)

- A getComputedStyle(<elem>).getPropertyValue("--x") assertion in a static block
  now extracts as a cascade case, reading the custom property's computed value.
  The per-block run-time mutation analysis (ce00e96) skips a read in a block
  that mutates the tree or an attribute at run time; a custom property defined
  inside an implicit @scope (no prelude) or with a transition stays out.
- The revert-rule-cycle sample grows from 2 to 4 cases: the custom-property
  inherit fix (21aa1f9) resolves the --x revert-rule-cycle cases.
- WPT 12626/12626 across 387 files; expected-failures.txt empty.

## The @scope gap: resolved (57e9d34 + 7df789e)

- A declaration directly inside an `@scope` block is carried with the enclosing
  scope's scope-start/scope-end, and the cascade's containment check applies it to
  the scope root's subtree (57e9d34): `@scope (.a) { color: red; }` resolves for an
  element in `.a`'s subtree.
- An implicit `@scope` (no prelude) now resolves (7df789e): the extractor finds the
  `<style>` containing the @scope, records its parent's id as the case's scopeRoot,
  and the harness resolves that id in the tree and passes it to the cascade.
  scope-implicit-remove-sheet.html yields its case.

## Next step

- Step 3 (template trees): fix the cascade's @scope/inherit()/var() resolution
  for template-cloned trees, then rebuild the template expander.
- Step 4 (rest): review the "mutates the tree" (573) group's inline-style subset.
- Step 5: fix every new failure, largest group first.
- Tag v0.3.3 on a green commit (CHANGELOG 0.3.3 entry added, 4e8bbf4).

## This session

- Fixed a latent harness bug (1dab2d4): `findTargetBySelector` collapsed a
  selector's combinators per run (the spaces around a `>` produce one
  combinator, a non-space winning over a space), committed when the next
  compound starts. The old scanner appended a space combinator only when the
  combinators array was already non-empty, so a descendant-combinator target
  (`.first .a`) left one fewer combinator than compound gaps and the
  right-to-left walk indexed past the end (Index out of range). A unit test
  pins the descendant-combinator case. WPT 12631/12631, EF empty.
- Investigated the `test_scope` extraction for scope-evaluation.html (a
  ROADMAP-named file): an anonymous `<template>` followed by
  `test_scope(document.currentScript, callback)` script. The extractor was
  built (template content as the static tree under `<main id=main>`, the
  callback's `assert_green`/`assert_not_green` as cascade cases) and yielded
  60 cases. Two real fixes landed from the investigation, then the extraction
  was reverted because the remaining failures need deep CSS Scoping work and
  EF must be empty for the v0.3.3 tag:
  - A `#id` target (`.a`-style selectors like `#above`) must carry its id in
    `targetId`, not `targetSelector`: the harness's class-based finder matches
    the synthetic root's empty class list for a `#id` left in targetSelector.
    This alone took the failures from 31 to 15.
  - The "scope can not match its own root without :scope" rule (CSS Scoping 1
    §scope-at-rule): a selector inside `@scope` that does not contain `:scope`
    does not match the scope root, only its descendants. Implemented as
    `selectorContainsScope` + a root-exclusion check in the cascade's scope
    containment; it took the failures from 15 to 11. Both fixes were reverted
    with the extraction (untested without it); re-land them with the
    extraction.
  - The remaining failures are deep CSS Scoping semantics, each verified
    correct-by-hand against the WPT. A follow-up session landed FOUR more
    correct fixes that took the scope-evaluation failures from 11 to 6 (no
    other file regressed; WPT otherwise 12631/12631):
    1. A full scope STACK on the cascade declaration (outermost first) so a
       nested @scope's containment is checked against EVERY enclosing scope:
       an inner scope whose root is not within an outer scope's subtree is
       empty (11 → 10).
    2. A `:scope` in a scope-START prelude matches the ENCLOSING scope's root
       (`resolveScopeRoot` threads `enclosingScopeRoot`), so an inner
       `@scope (:scope > .b)` resolves `.b` under the outer root (10 → 8).
    3. A `:scope` in a scope-END selector matches the scope root
       (`crossesScopeEnd` threads the root) (8 → 6).
    4. (from above) the root-exclusion rule for non-`:scope` selectors.
    A further session resolved the `:scope`-leading TARGET selectors (6 → 3):
    a `:scope` in a target selector is a querySelector `:scope` — it matches
    the querySelector's CONTEXT element (the `<main id=main>` wrapper the test
    clones into, the WPT's `main.querySelector(sel)`), NOT an @scope root, so
    the extractor substitutes `main` for `:scope` in the target (`:scope >
    span` → `main > span`). These five fixes were reverted with the extraction
    (untested without it); re-land them together with the extraction.
  - The remaining 3 scope-evaluation failures, precisely (the harness and a
    direct cascade probe AGREE on these — there is NO harness discrepancy; the
    library genuinely does not resolve them yet):
    - `:scope` inside a block SELECTOR: `@scope (.a) { :scope > span { green }
      }` with `.a > span` expected green. The matcher resolves `:scope > span`
      with the scope root in isolation (verified), but the cascade's scope
      containment for a single explicit @scope does not thread the root into
      the block selector's match for this shape.
    - A RELATIVE selector inside @scope: `@scope (.a) { > span { green } }` —
      a leading combinator scoped to the root. The selector matcher does not
      handle a leading combinator in a scoped context.
    - `@scope (.a) to (:scope > .b) { .c { green } }` — a scope-end with
      `:scope` interacting with the scope-end exclusion for `.c`.
    A later session attempted the RELATIVE-selector fix and it REGRESSED: adding
    `parseRelativeSelector` (a leading combinator) to the cascade walk plus a
    `matchesSequence` route for the leading-combinator form took the
    scope-evaluation failures from 3 to 14 (green applied where black was
    expected — the leading-combinator match and its specificity were too broad
    for the other scoped selectors). It was reverted; the tree is clean at
    12631/12631. The relative-selector fix needs a narrower approach: the
    leading-combinator match must be confined to the scoped rule's own subtree
    (the scope root's descendants) and must not change the specificity-based
    winner for the other scoped selectors. Diagnose with the per-case debug
    print (the harness and a direct probe agree; the regression is in the
    matcher's routing, not the harness).
    Together these need a focused CSS Scoping library effort (threading the
    scope root into a single explicit @scope's block-selector match, relative
    selectors in @scope) before the file can be taken back. The harness crash
    fix above is independent and kept.

## The three ROADMAP-named files (M15 step 4 status)

- `css/css-values/acos-asin-atan-atan2-computed.html` — EXTRACTED (35 cases
  via the numeric-testcommon `test_math_used`/`test_angle_equals` helpers);
  the 16 skipped cases genuinely need layout (percentage / flex-basis values).
- `css/css-values/absolute-length-units-001.html` — still out of scope. It
  asserts `getComputedStyle(el).width == getComputedStyle(el).height` for boxes
  sized in absolute units (96px == 2.54cm == 25.4mm == 101.6q == 1in == 6pc ==
  72pt). Two gaps block it: (1) the library does not convert absolute lengths
  to px (`2.54cm` computes to `2.54cm`, `101.6q` does not even parse), and
  `getComputedStyle().width` returns the USED value (px), which the cascade
  does not compute for width/height (layout properties); (2) the assertion is
  a computed-value COMPARISON (two getComputedStyle reads), a shape the
  extractor does not handle. Needs absolute-length px conversion + a
  computed-value-comparison extraction shape.
  - A LATER session confirmed the px-conversion infrastructure ALREADY EXISTS:
    `mediaUnitToPixels` (MediaQueryMatch.swift) converts every absolute unit —
    px, cm, mm, q (`96 / 25.4 / 4`), in, pc, pt — to px, and a length-conversion
    path uses it. What is missing is (1) the `q` unit in the VALUE parser
    (`101.6q` does not parse — the tokenizer/value parser lack the quarter-
    millimetre unit, though `mediaUnitToPixels` handles it), (2) a used-value
    path that converts an absolute-length width/height to px (the cascade
    computes the computed value `2.54cm`, not the used value `96px`), and
    (3) the computed-value-comparison extraction shape. This is the most
    tractable remaining named file (the ROADMAP names it and it needs no
    layout), but it is a three-part feature, not a quick fix. Tree green at
    12867/12867.
  - A LATER session landed part 1 of the three (cc5e5b8): the lowercase `q`
    quarter-millimetre unit is now accepted by the value parser (CSS Syntax
    4.3.3 case-insensitivity; `knownValueUnits` and `dimensionCategory` listed
    only `Q`), covered by `testQuarterMillimetreUnitIsCaseInsensitive`.
    check.sh ok, 12867/12867, CI green. Parts 2 (a used-value path converting
    an absolute-length width/height to px) and 3 (the computed-value-comparison
    extraction shape) remain before the absolute-length file can be taken back.
    Tree green at 12867/12867.
  - A LATER session assessed parts 2 + 3 and decided they are NOT worth the
    effort for the out-of-scope reduction: the absolute-length file has only
    ONE out-of-scope line, so completing the whole feature removes 1 line
    (3244 → 3243), far short of the 7+ lines needed to bring the list under
    M14's 3238. The feature is a real used-value + comparison-extraction
    improvement, but it does not advance the v0.3.3 tag threshold on its own,
    and the other remaining files (color-valid, minmax, scope-evaluation) are
    each blocked by deep architectural work. Parts 2 + 3 are left for a future
    session that wants the used-value/comparison capability for its own sake,
    not for the out-of-scope count. Tree green at 12867/12867.
- `css/css-cascade/scope-evaluation.html` — still out of scope; the deep
  CSS Scoping gaps above.

## A real extractor fix found (M15 step 4): the optional-title ternary

The four `css/css-color/parsing/color-computed-*.html` files (rgb, hsl, hwb,
lab) were out of scope as "dynamic arguments", but the reason is FALSE: they
are statically extractable. Their `for (const test of tests)` loop calls
`fuzzy_test_computed_color(test[0], test[1], undefined, test[2] ? ... :
undefined)`, and `test[2]` (the optional title) is out of range for a 2-element
row, so `eval_expr(test[2])` raised Dynamic and skipped the whole call.

The fix (in `eval_expr`'s ternary handling): a ternary CONDITION that is an
out-of-range list index is undefined (falsy) — take the else branch instead of
raising. This took the four files from 62 to 96 cases each (+236 cases total,
12631 → 12867) with NO regression to any other file.

BUT the newly-extracted cases expose 79 REAL library failures across diverse
color spaces (rgba 16, lch 16, oklch 16, rgb 7, lab 4, oklab 4): none-component
serialization (`color(srgb none none none)` serializes as `rgb(none, ...)`),
hue wrapping (`lch(10 20 -700)` instead of `lch(10 20 20)`), rounding
(`rgba(77, 127, ...)` vs `rgba(77, 128, ...)`), and calc-in-hsl the evaluator
does not handle. These are deep color-computation/serialization gaps, not one
bug. The fix was REVERTED to keep the tree green (EF must be empty and every
push green); re-land it together with the color-computation fixes. The ternary
fix itself is correct and tested by the +236 cases it extracts.

### Color-computation fixes identified and verified (M15 step 5)

A later session traced the 79 failures to specific, fixable causes and verified
each fix against the WPT (each took the failure count down with NO regression to
any other file; the count fell 79 → 37):

1. **none-component sRGB serialization** (18 cases, FIXED & verified): a color
   with a `none` component serializes in the `color(srgb ...)` form, not
   `rgb(none, ...)` (Color 4 §8.9). In `serialize(color:)`'s sRGB path, when any
   component is `.none`, normalize the 0-255 number components by 255 (the
   color() form uses [0, 1] fractions) and route through
   `serializeColorFunction`. `rgb(128 none none)` → `color(srgb 0.501961 none
   none)`.
2. **none ALPHA preserves hsl/hwb** (2 cases, FIXED & verified): `hsl(120 100%
   50% / none)` and `hwb(120 30% 50% / none)` keep their polar form (a none
   alpha cannot serialize in legacy rgb()). In `parseHSLish` and `parseHWB`, a
   none ALPHA also keeps the polar form (the existing none-COMPONENT check did
   not cover a none alpha).
3. **polar hue normalization** (FIXED & verified): an lch()/oklch() hue is an
   angle normalized to [0, 360) in the computed value (Color 4 §8.4). In
   `serializeLabLike`, normalize the third component (lch/oklch index 2) via
   `((v % 360) + 360) % 360` (Swift: `truncatingRemainder`). `lch(10 20 -700)`
   → `lch(10 20 20)`.

**PITFALL found — lightness clamping must NOT be in serialization**: clamping
the lightness (index 0) to [0, range] in `serializeLabLike` fixed
`lab(400 0 10)` → `lab(100 0 10)` but BROKE 2 existing
`color-computed-powerless.html` color-mix cases: `color-mix(in lch, oklch(0
0.2 0))` expects `lch(-0.00996014 ...)` — a tiny NEGATIVE lightness from
interpolation that must be preserved, not clamped to 0. The clamp belongs at
PARSE/compute time for a SPECIFIED lab/lch value, not in serialization (which
also covers color-mix results). REVERTED; do not re-add serialization-level
lightness clamping.

**Remaining after fixes 1-3 (37 failures)**: calc-in-color (26) — `hsl(calc(...),
...)` / `hwb(calc(...), ...)` do not parse because the hsl/hwb parsers do not
evaluate calc() in their components (the rgb() parser DOES: `rgb(calc(1+1),0,0)`
→ `rgb(2,0,0)`); the fix is to evaluate calc() (with `sign()`, font-relative
units) in the hsl/hwb component parsers. Plus nuanced lab rounding/clamping (11):
hwb→sRGB off-by-one rounding (`rgb(77,127,...)` vs `rgb(77,128,...)` — the
double-rounding trap), hue precision (`73.33859777674536` vs `73.3386`), negative
chroma clamp (`lch(20 -20 0)` → `lch(20 0 0)`), color-mix precision. These are
per-component nuances; each risks a regression, so pin each against the WPT.

All of the above were REVERTED to keep the tree green (the extraction is blocked
until calc-in-color and the lab nuances land). Re-land fixes 1-3 + the ternary
extraction together with the calc-in-color evaluator support and the lab
nuances. The tree is clean at 12631/12631.

### calc-in-color FIXED: 79 → 23 failures (M15 step 5, verified, no regressions)

A later session landed the calc-in-color evaluator support and drove the
color-computed failures from 79 to **23** with NO regression to any other file
(every fix verified against the WPT; the count fell step by step 79 → 40 → 39 →
25 → 23):

1. **calc() in hsl/hwb components** (the largest cluster): `parseHue`,
   `parseHSLComponent`, and `parseHWBComponent` now evaluate a `calc()` token
   via `evaluateCalc(..., exact: true)` and route the result back through
   themselves; the hsl/hwb modern-syntax token split uses `splitColorTokens`
   (calc-aware, balanced parens) instead of a plain whitespace split. The calc
   evaluator already handles `sign()`, angle units, and font-relative units, so
   `hsl(calc(50deg + (sign(1em - 10px) * 10deg)), 100%, 37.5%)` →
   `rgb(191, 191, 0)`. The rgb() and hsl() color-computed files are now FULLY
   fixed (0 failures).
2. **`sign(<percentage>)` rejected** (regression guard): the evaluator's `sign()`
   accepted `sign(50%)`, but sign() takes a `<number>` (Values 4 §sign), so
   `sign(50%)` is invalid. `percentage-without-context.html` pins
   `hsl(calc(sign(50%) * 1deg) 82% 43%)` as invalid. Fixed by rejecting a "%"
   unit in the evaluator's `sign()` case.
3. **hwb() has no legacy comma syntax**: `parseHWB` now rejects any comma up
   front (Color 4 §8.4.9; `color-invalid-hwb.html` pins `hwb(90deg, 50%, 50%)`
   as invalid) — needed once the token split became calc-aware.
4. **lightness clamped at PARSE time for specified lab/lch/oklab/oklch** (NOT in
   serialization): `parseLabLike` clamps the first component to [0, 100] for
   lab()/lch() and [0, 1] for oklab()/oklch() (`lab(calc(50 * 3) ...)` →
   `lab(100 ...)`). This is the parse-time clamp the serialization-level clamp
   could NOT be (it broke color-mix's tiny negative lightness); a color-mix
   result is produced by interpolation, not this parser, so it is untouched.

**Remaining 23 failures** (all deep edge cases, each with regression risk):
- **hwb→sRGB off-by-one rounding** (4 + the hsl/hwb rounding group): `hwb(calc(...))`
  → `rgba(77, 127, 77)` but the WPT wants `rgba(77, 128, 77)` — the
  double-rounding trap (the skill's known pitfall: round the float channel once,
  at rgb() serialization, not twice).
- **negative chroma clamp** (2): `lch(calc(50*3) calc(0.5-1) ...)` → chroma -0.5
  should clamp to 0 (`lch(100 0 40)`); add a chroma clamp for lch/oklch index 1
  at parse time (same parse-time-vs-serialization reasoning as lightness).
- **calc(infinity) / calc(-infinity) special floats** (8): `lch(50
  calc(infinity) 0)` should keep the unresolved text `calc(infinity)` (got `inf`);
  `lch(50 10 calc(infinity))` hue → 0 (got `nan`); `calc(-infinity)` hue → 0.
  These need special-float handling in the component serialization (infinity is
  not a valid component value, so it stays unresolved; a hue that is ±infinity
  or NaN resolves to 0).
- **lab/lch hue precision + color-mix precision** (the rest): `73.33859777674536`
  vs `73.3386`, color-mix interpolation rounding.

All REVERTED to keep the tree green. Re-land fixes 1-4 + the ternary extraction
together with the remaining edge cases (hwb rounding, chroma clamp, special
floats, hue precision). The tree is clean at 12631/12631.

### 79 → 4 color failures (M15 step 5, verified, no regressions)

A later session drove the color-computed failures from 23 to **4** with NO
regression to any other file (79 → 23 → 13 → 4, each step verified):

5. **negative chroma clamp** (parseLabLike): lch()/oklch()'s chroma (index 1)
   clamps its lower bound to 0 (`lch(calc(50*3) calc(0.5-1) ...)` → chroma -0.5
   → 0). Same parse-time-vs-serialization reasoning as lightness.
6. **non-finite hue resolves to 0** (serializeLabLike): a polar hue that is
   infinite or NaN (from calc(infinity)/calc(-infinity)) serializes as 0
   (`lch(50 10 calc(infinity))` → `lch(50 10 0)`); `truncatingRemainder` on an
   infinite hue yields NaN otherwise.
7. **8-bit channel rounding snaps float error** (the `channel` function in
   `serialize(color:)`'s sRGB path): a channel computed by a color conversion
   carries float error near a half-integer (hwb(120 30% 50%)'s green is
   127.49999999999999, mathematically 127.5), which tipped the round down to
   127. Snap to 10 decimal places first (`(v * 1e10).rounded() / 1e10`) to
   absorb the error (→ 127.5), then round to the nearest integer (→ 128). This
   fixed the whole hwb→sRGB off-by-one group (9 cases) with no regression.

**Remaining 4 failures** (all REAL; a later session corrected an earlier
misreading):
- **hue precision (2, REAL — exact comparison)**: `lch(10 20 1.28rad)` → the
  library computes `73.33859777674536`, the WPT expects `73.3386`. These cases
  come from `color-computed-lab.html`, whose loop calls `test_computed_value`
  (NOT `fuzzy_test_computed_color`), so the harness compares the computed string
  EXACTLY — the library must round the hue to match the browser's `73.3386`.
  (An earlier note wrongly called these false failures under fuzzy comparison;
  the lab file does not use the fuzzy helper. The rgb/hsl/hwb files DO use
  `fuzzy_test_computed_color`, which is why their hue/precision cases pass.)
  The fix: round the lch()/oklch() hue in `serializeLabLike` to the precision
  the browser serializes (4 decimal places for this case; `1.28rad` is the only
  decimal hue in the WPT, so rounding the hue is contained — verify no other
  hue case regresses).
- **calc(infinity) chroma preservation (2, REAL)**: `lch(50 calc(infinity) 0)`
  → the WPT expects the computed value `lch(50 calc(infinity) 0)` (the chroma
  stays as the UNRESOLVED calc text, because infinity is not a valid component
  value), but the library resolves it to `inf`. This needs an architectural
  change: CSSColor stores `ColorComponent` (number/percentage/none) with no way
  to carry unresolved calc text, so preserving `calc(infinity)` needs a new
  component form (or text storage). Note the per-component special-float rule
  the WPT pins: lightness calc(infinity) → clamps to the max (100), chroma
  calc(infinity) → PRESERVED as text, hue calc(infinity) → 0.

All REVERTED to keep the tree green (EF must be empty). Re-land fixes 5-7 + the
ternary extraction together with the hue rounding (for the 2 hue-precision
cases) and the calc-text preservation (for the 2 real ones). The tree is clean
at 12631/12631.

## Next path to the v0.3.3 tag: more out-of-scope take-backs

The color-computed milestone (9cec6e3 + 7417c30) took the list to 3244, but
the ROADMAP done condition wants it SHORTER than M14's 3238 by at least the
files taken back — so ~7+ more files must come back. The candidate groups and
their blockers, investigated:

- **minmax/clamp/hypot "dynamic arguments"** (`minmax-length-computed.html`,
  `minmax-angle-computed.html`, `clamp-length-computed.html`,
  `hypot-pow-sqrt-computed.html`): their `test_length_equals(value, expected,
  msgExtra)` wrapper calls `test_math_used(value, expected, {msgExtra})`. The
  `{msgExtra}` object SHORTHAND substitutes to invalid `{(undefined)}` when the
  call passes two arguments (the wrapper's third param is optional), so
  `expand_math_tests` cannot parse the options object and skips the call. The
  fix: handle the object shorthand (a bare `{msgExtra}` with no `:` is
  `{msgExtra: <value>}`), or drop the options argument when it carries no
  `type`/`prop` (the type defaults to "length"). NOTE: most of these cases are
  ALSO skipped for "property margin-left/flex-basis needs layout" — only the
  no-layout properties (scale, z-index, rotate, transition-delay,
  image-resolution, grid-template-rows) yield cases, so the take-back is
  partial. An optional-parameter pad in `expand_math_wrapper_calls` (pad a
  missing trailing arg with `undefined`) was tried and is neutral (no
  regression, no count change) because of the separate `{msgExtra}` shorthand
  blocker; it was reverted.
  - A LATER session found the sharper blocker for the ANGLE files
    (`minmax-angle-computed.html`, which uses `test_angle_equals` →
    `test_math_used(value, expected, {type: "angle"})`, property `rotate` — a
    no-layout property that SHOULD yield cases): `expand_math_wrapper_calls`
    MANGLES the output. The balanced-paren scan that extracts the wrapped
    `call_text` truncates `{type: "angle"}` to `{type: "angle"` (dropping the
    closing brace) and rewrites the wrapper's own function definition, so the
    expanded script is malformed and `expand_math_tests` skips every call. The
    fix is in `expand_math_wrapper_calls`: extract the wrapped call's text
    correctly (the `{...}` options object has no parens, so the scan must not
    stop early) and rewrite only the CALL SITES, never the wrapper's own
    definition. Until then the angle files stay out. The LENGTH files
    (`minmax-length-computed.html`, `clamp-length-computed.html`) use
    margin-left/flex-basis and are genuinely layout-skipped even once the
    wrapper works.
  - A LATER session FIXED the `expand_math_wrapper_calls` bug: the function
    body is now found by brace-depth scan (not a non-greedy `\{(.*?)\}` that
    stops at the `{type: "angle"}` inner brace), and the call-site rewrite
    skips the `function <name>(` definition. With the fix, the three
    no-layout-property files take back: `minmax-angle-computed.html` (rotate),
    `minmax-integer-computed.html` (z-index), `minmax-time-computed.html`
    (transition-delay) — 390 → 393 fixtures, 12867 → 12949 cases, out-of-scope
    3244 → 3242. BUT they expose 18 REAL library failures in computed-value
    serialization, all reverted to keep the tree green:
    - **z-index integer rounding** (8): `z-index: min(0.4)` → the WPT expects
      `0` (z-index is an integer; a non-integer rounds), the library returns
      `0.4`. Fix: round the z-index computed value to the nearest integer.
    - **angle unit preservation + precision** (6): `rotate: 90deg` → the WPT
      expects `90deg`, the library returns `0.26turn` (converts the unit);
      `rotate: 135deg` → expects `135deg`, returns `135.52733163067deg`
      (spurious precision). Fix: preserve the input angle unit and do not add
      precision the browser does not.
    - **time unit preservation** (4): `transition-delay: 1ms` → the WPT expects
      `1ms`, the library returns `0.001s` (converts ms to s). Fix: preserve the
      input time unit.
    Re-land the `expand_math_wrapper_calls` fix together with these three
    serialization fixes (z-index rounding, angle unit/precision, time unit).
    The tree is clean at 12867/12867.
  - A LATER session traced the angle/time failures to their real root cause:
    the math evaluator's MIXED-UNIT comparison. `evaluateValue("min(90deg)")`
    alone is correct (`90deg`), but the failing cases mix units —
    `min(90deg, 0.26turn)` expects `90deg` (90deg = 0.25turn < 0.26turn) and
    the evaluator returns `0.26turn` (it compares the raw numbers 90 vs 0.26
    instead of converting to a common unit); `max(91deg, 0.25turn)` expects
    `91deg`; `min(1ms)` returns `0.001s`. The fix is in the math evaluator's
    min/max/comparison: convert each operand to a common unit (per dimension)
    before comparing, and keep the winning operand's own unit and precision.
    The z-index cases (`min(0.4)` → `0`, `min(0.6)` → `1`) need the z-index
    computed value rounded to the nearest integer (a property-specific round,
    not a general one — only z-index is an integer). These are evaluator-level
    changes with regression risk across every math-function case, so pin each
    against the WPT. The tree is clean at 12867/12867.
  - A LATER session implemented the mixed-unit comparison (convert s/ms to
    seconds and deg/grad/rad/turn to degrees for the comparison, keep the
    winning operand's own unit) and it FIXED the computed cases
    (`min(90deg, 0.26turn)` → `90deg`, `min(1ms)` → `1ms`), but it BROKE 4
    `minmax-time-serialize.html` cases (and would break `minmax-angle-
    serialize.html`): the WPT has a GENUINE computed-vs-serialize conflict.
    The COMPUTED files (`minmax-time-computed.html`, `minmax-angle-computed.
    html`) expect the winning operand's unit PRESERVED (`min(1ms)` → `1ms`),
    but the SERIALIZE files (`minmax-time-serialize.html`,
    `minmax-angle-serialize.html`) expect conversion to a CANONICAL unit
    (`min(1ms)` → `0.001s`, `min(.25turn)` → `calc(90deg)`). The same input
    `min(1ms)` must compute to `1ms` AND serialize to `0.001s`, so one min/max
    behavior cannot satisfy both. The library would need to distinguish the
    computed-value path from the serialize path (the serialize tests run in a
    matrix/used-value context — `min(.25turn)` → `calc(90deg)` with a
    `rotateMatrix` argument). REVERTED to keep the tree green (12867/12867).
    The minmax take-back needs this computed-vs-serialize distinction first.
    The tree is clean at 12867/12867.
  - A LATER session refined the conflict: it is NOT a true contradiction but a
    USED-VALUE vs COMPUTED-SERIALIZATION distinction. `minmax-time-computed.
    html` uses `test_math_used(t, e, {type:"time"})`, which sets
    `style.transitionDelay = t` and reads `getComputedStyle(target).
    transitionDelay` — the USED value, which the browser returns with the unit
    preserved (`min(1ms)` → `1ms`). `minmax-time-serialize.html` uses
    `test_serialization(t, s, c, u, {prop})`, which calls
    `test_specified_serialization` (the specified value, `calc(0.001s)`),
    `test_computed_serialization` (the computed serialization, `0.001s`), and
    `test_used_serialization` (the used value). So the SAME input has a used
    value of `1ms` (getComputedStyle read) and a computed serialization of
    `0.001s` (canonical form) — both correct, just different stages. The
    library's cascade `computedValueString` produces ONE string; to take back
    both file kinds it would need to expose the used value (unit preserved) and
    the computed serialization (canonical unit) as distinct outputs, and the
    extractor would map `test_math_used` to the used value and
    `test_computed_serialization` to the serialization. That is a real API +
    extractor change, not a one-line evaluator fix. REVERTED; tree green at
    12867/12867.
- **"needs layout or metrics"** (`revert-val-*.html`, `calc-nesting.html`):
  genuinely layout-dependent (used width/height, or a revert to the UA
  stylesheet the library does not model). The reason is true.
- **scope-evaluation.html**: the deep CSS Scoping gaps (see the M15 step 4
  notes above) — a focused library effort.
- **color-valid files** (`color-valid-rgb/hsl/hwb/relative-color/
  color-mix-function.html`, "contains no test() calls"): they iterate a
  `tests` array calling `fuzzy_test_valid_color(test[0], test[1])`, a helper
  the extractor does not recognize. A faithful take-back needs a case that
  checks BOTH that the color parses AND that its parsed/serialized form matches
  the second argument (fuzzy, epsilon) — the existing `value_valid` kind only
  checks that the value parses (it ignores the expected parsed form), so
  mapping to it would test less than the WPT. The library's color parse +
  serialize already matches these (the color-computed milestone's none-component
  fix landed), so the work is an extractor mapping plus a parsed-form (fuzzy)
  harness kind — a contained but real change. Five files, part of the ~7+
  needed to bring the list under M14's 3238.
  - A LATER session implemented the mapping (added `fuzzy_test_valid_color` /
    `fuzzy_test_valid_color_property` to DIRECT_KINDS and to the
    `fuzzy_test_computed_color` handler in `call_to_case`, producing
    `value_computed` cases with fuzzy comparison — the harness's css-color
    `value_computed` path already parses + serializes + fuzzy-compares). It
    took back the five files (out-of-scope 3244 → 3239, +1752 cases) but
    exposed **1637 failures**, so it was REVERTED to keep the tree green
    (12867/12867). The failures are concentrated in
    `color-valid-relative-color.html` (906) and
    `color-valid-color-mix-function.html` (677) — the library does not handle
    the relative-color (`from <color>`) and color-mix PARSED forms these files
    assert — plus smaller groups in rgb (22), hsl (25), hwb (7). The mapping
    is correct; the library is not ready for these parsed forms. Re-land it
    together with relative-color and color-mix parsed-form support (and the
    rgb/hsl/hwb parsed-form gaps). The tree is clean at 12867/12867.
  - A LATER session examined the rgb/hsl/hwb subset (54 failures) and confirmed
    it is ALSO deep, not just relative-color/color-mix: negative-saturation
    clamping (`hsl(0 -50% 40%)` → `rgb(102, 102, 102)`, the library gives
    `rgb(51, 153, 153)`), special-float hue (`hsl(calc(infinity) 100% 50%)` →
    `rgb(255, 0, 0)`, the library gives `rgb(255, 0, nan)`; `calc(0 / 0)`), and
    calc-PRESERVATION when the calc needs layout —
    `hsl(calc(50deg + (sign(1em - 10px) * 10deg)) ...)` expects the calc kept
    as written (the `em` needs a font-size context the static extractor cannot
    resolve), but the library evaluates it to `rgba(0, 0, 0, 0.5)`. So the
    color-valid take-back needs negative-saturation clamping, special-float
    hue, AND a rule that a calc whose arguments need layout stays unresolved —
    a substantial library effort, not a quick fix. REVERTED; tree green at
    12867/12867.
  - A LATER session tried the negative-saturation clamp directly in
    `hslToSRGB` (clamp saturation/lightness to [0, 100%], Color 4 §8.4.5). It
    fixed the standalone cases (`hsl(0 -50% 40%)` → `rgb(102, 102, 102)`) but
    BROKE 39 `color-mix(in hsl, ...)` / out-of-gamut cases: `hslToSRGB` is used
    BOTH for a standalone hsl() color AND for the color-mix-in-hsl
    interpolation, and clamping the components during interpolation changes the
    mix result (the role-dependent normalization trap). The clamp belongs in
    the standalone hsl() parse/compute path but must NOT apply to the
    color-mix interpolation. REVERTED; tree green at 12867/12867. A proper fix
    needs the clamp confined to the standalone-hsl path (a flag or a separate
    conversion for color-mix), not a blanket clamp in `hslToSRGB`.

  - A LATER session landed the path-confined clamp (928ef55): `hslToSRGB`
    gained a `clamp: Bool = true` parameter; the standalone hsl() parse
    (`parseHSLish`, `plainHSLToSRGBColor`) clamps (the default), and the seven
    color-mix / relative-color / interpolation call sites pass `clamp: false`
    so they interpolate the components as written. This fixed the standalone
    negative-saturation cases (`hsl(0 -50% 40%)` → `rgb(102, 102, 102)`) with
    ZERO regressions (12867/12867, check.sh ok, CI green). It is a genuine,
    correct improvement landed on its own.
  - The color-valid mapping was re-tested against the landed clamp and still
    exposes 1633 failures (down only 4 from 1637 — the negative-saturation
    cases): relative-color (906), color-mix (677), and the remaining rgb/hsl/hwb
    special-float-hue and calc-preservation cases. So the clamp alone does not
    unblock the take-back; it still needs relative-color and color-mix parsed
    forms, special-float hue, and calc-preservation-when-layout-dependent. The
    mapping was reverted (EF must be empty); tree green at 12867/12867.
  - A LATER session identified and verified the special-float-hue fix: a
    non-finite hue (calc(infinity), calc(0 / 0), NaN) normalizes to 0 in
    `hslToSRGB` and `hwbToSRGB` (an infinite/NaN angle has no direction, as the
    lch hue fix does), so `hsl(calc(infinity) 100% 50%)` → `rgb(255, 0, 0)` and
    `hwb(calc(infinity) 20% 10%)` → `rgb(230, 51, 51)` instead of NaN channels.
    Verified regression-free (the color-valid failures dropped 1633 → 1629 and
    the existing suite stayed 12867/12867). BUT the fixes are UNTESTED without
    the color-valid extraction (no currently-extracted case exercises them), so
    per the TDD rule they were REVERTED rather than landed untested. Land them
    together with the color-valid extraction. The remaining color-valid work
    after the hue fix: relative-color (906), color-mix (677), calc-preservation
    (the `sign(1em - 10px)` cases that need a font-size context), and
    `calc(0 / 0)` (the evaluator does not handle division by zero). Tree green
    at 12867/12867.
  - A LATER session LANDED the special-float-hue fix with a TDD-compliant unit
    test (d851cc5): `hslToSRGB` and `hwbToSRGB` normalize a non-finite hue
    (calc(infinity), calc(-infinity)) to 0, covered by
    `ColorTests.testNonFiniteHueNormalizesToZero` (hsl/hwb calc(infinity) and
    calc(-infinity)). check.sh ok, 12867/12867, CI green. (calc(0 / 0) is a
    separate evaluator gap — division by zero — and does not parse yet; it is
    left out of the test and still open.) The color-valid take-back still needs
    relative-color (906), color-mix (677), calc-preservation, and the single-arg
    mapping fix. Tree green at 12867/12867.
  - A LATER session broke down the relative-color group (906 failures): 462 are
    a MAPPING bug — `fuzzy_test_valid_color(specified)` called with ONE argument
    (no `parsed`) should be a validity-only check (`value_valid`; the WPT
    helper does `if (!parsed) { test_valid_value("color", specified); return; }`),
    but the mapping produces `value_computed` with expected=None, which the
    harness rejects as "no expected value". The fix: a single-argument
    `fuzzy_test_valid_color` maps to `value_valid` (validity only), a
    two-argument one to `value_computed` (parse + serialize + compare). The
    other ~444 are relative-color PARSED-FORM serialization
    (`color(from color(srgb 0.7 0.5 0.3 / 0.4) srgb ...)`) the library does not
    produce, and color-mix is 677. So even with the mapping bug fixed, the
    relative-color serialization and color-mix parsed forms block the take-back.
    The mapping was reverted (EF must be empty); tree green at 12867/12867.

  - A LATER session investigated the `calc(0 / 0)` → `0px` gap: `normalizeNaNUnit("")`
    (a unitless NaN) falls through to `default: return "px"`, so `calc(0 / 0)`
    serializes as `0px`. Changing it to `case "": return ""` (a unitless NaN →
    a unitless 0, Values 4 §10.4) fixed the WPT color-valid hue cases
    (`hsl(calc(0 / 0) 100% 50%)` → `rgb(255, 0, 0)`, `hwb(calc(0 / 0) 20% 10%)`
    → `rgb(230, 51, 51)`) with no WPT regression — BUT it broke 4 existing unit
    tests in ValueMathTests.swift (`testExactCalcKeepsFullPrecision`,
    `testModAndRem`, `testPreExistingFunctionsStillWork`,
    `testRoundModRemZeroDivisorIsNaN`) that explicitly expect
    `evaluateCalc("0 / 0")` → `"0px"` (a deliberate prior design: "unitless
    resolves to px"). This is a genuine conflict between the existing unit tests
    and the WPT color-valid cases. REVERTED to keep the tree green (the
    color-valid take-back is blocked by 1629 other failures — relative-color,
    color-mix — so the `calc(0 / 0)` cases are a tiny subset that would not
    unblock it). Resolving the conflict needs a decision on whether
    `calc(0 / 0)` is `0` or `0px` in different contexts (a standalone unitless
    calc vs an angle/hue context), and updating the conflicting unit tests if
    the WPT-aligned `0` is correct. Tree green at 12867/12867.
  - A LATER session landed the single-arg mapping fix as part of the color-valid
    mapping: a single-argument `fuzzy_test_valid_color(specified)` (no `parsed`)
    maps to `value_valid` (validity only — the WPT helper does `if (!parsed)
    { test_valid_value("color", specified); return; }`), and a two-argument one
    maps to `value_computed`. This cut the color-valid failures from 1633 to
    1163 (470 single-arg validity checks now pass). The remaining 1163 are
    color-mix (673), relative-color (444), and a small rgb/hsl/hwb subset (46:
    calc-preservation and the special-float cases). The mapping was reverted
    (EF must be empty — color-mix and relative-color are deep library gaps that
    block the take-back). The color-valid take-back now needs ONLY relative-color
    parsed-form serialization (444) and color-mix parsed forms (673) plus the
    small rgb/hsl/hwb subset; the single-arg mapping fix and the special-float-hue
    fix are ready to land with them. Tree green at 12867/12867.
  - A LATER session traced the color-mix group (673 failures) to a FUNDAMENTAL
    semantic difference: the WPT expects a `color-mix(in srgb, red, blue)`
    computed value to PRESERVE the color-mix form (`color-mix(in srgb, red,
    blue)`), but the library RESOLVES it to a single color (`color(srgb 0.5 0
    0.5)`). The library computes color-mix() to a resolved color; the WPT's
    parsed-form check expects the color-mix() syntax preserved. This is a deep
    architectural question (does a color-mix() computed value resolve or stay a
    function?), not a quick fix — and it contradicts the library's current
    resolution behavior, so changing it risks every color-mix consumer. Combined
    with the relative-color parsed-form serialization gap (444), the color-valid
    take-back is fundamentally blocked by these computed-value semantics. The
    mapping was reverted (EF must be empty); tree green at 12867/12867. The
    color-valid take-back needs a deliberate decision on color-mix()/relative-
    color computed-value preservation before it can proceed.
  - A LATER session confirmed the relative-color group (444 failures) has the
    SAME root cause as color-mix: the library RESOLVES a relative color
    (`color(from red srgb 0.5 0 0)` → `color(srgb 0.5 0 0)`,
    `rgb(from rgb(255,0,0) r g b)` → `color(srgb 1 0 0)`), but the WPT's
    parsed-form check expects the `color(from ...)` / `rgb(from ...)` syntax
    PRESERVED. So both color-mix (673) and relative-color (444) — 1117 of the
    1163 remaining color-valid failures — are blocked by ONE architectural
    decision: whether color-mix()/relative-color computed values resolve to a
    concrete color or preserve their function form. The library resolves (its
    current behavior, which every consumer depends on); the WPT color-valid
    parsed-form check expects preservation. This is a deliberate design decision,
    not a quick fix, and changing it risks every color-mix/relative-color
    consumer. The color-valid take-back is fundamentally blocked on this decision.
    Tree green at 12867/12867.

## Blocked on

- Nothing.
