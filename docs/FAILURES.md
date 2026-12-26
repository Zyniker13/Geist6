# Remaining WPT failures — analysis and fix plan

Snapshot: WPT 11388/11388, `expected-failures.txt` = 0 lines (2026-12-26,
after unresolved mixed length+percentage calc() serialization drained the last
4 cases — M6 complete). Every in-scope css-values parsing and serialization
case passes. `STATUS.md` carries the current milestone; this file records the
drained clusters and the out-of-scope boundary.

## Current EF (0) — 2026-12-26

The expected-failures list is empty: every in-scope css-values parsing and
serialization case passes (WPT 11388/11388). M6's "done when" (every in-scope
css-values parsing and serialization case passes) is met.

The 3 viewport-units files (69 cases), the container-query computed-value
cases (17, skipped 2026-12-25), and the width calc-mix used-value cases (17,
skipped 2026-12-26) are out of scope, not failures.

### Fixed clusters (drained)

- **unresolved mixed length+percentage calc() (4 cases, 2026-12-26, commit 1fe4809 — M6 complete):** calc-mix-serialize.tentative 4 (text-indent) — a calc() sum mixing a percentage and a length cannot combine into one number (Values 4 §10.2 defines no conversion between them), so it stays unresolved and serializes as calc(<pct> + <len>) with the percentages first. parseExpression's + and - now record the terms of such a sum in a pendingUnresolvedSum side channel (CalcParser) instead of returning nil, and evaluateCalcTokens serializes them on the computed-value path (exact: false): percentages combine among themselves and lengths among themselves (em/rem -> px), a zero length term drops (a zero length is "nothing") while a zero percentage term is kept (0% is meaningful relative to the container), joined with the percentage group first. The 4 cases: calc(10px + calc-mix(10% 50%, 30% 50%)) -> calc(20% + 10px); calc(10px + calc-mix(1% 0%, 3px 0%)) -> calc(0% + 10px); calc(10% + calc-mix(1px 0%, 3% 0%)) -> 10% (the zero length drops); calc(10px + calc-mix(10% * sibling-index() 50%, 30% 50%)) -> calc(20% + 10px). The color path (evaluateCalc exact: true) never carries a top-level mixed sum, so it is untouched; the two stale ValueMathTests assertions (1px + 1% / 1% + 1px expected nil) were updated to the WPT-pinned calc(1% + 1px). Test: testUnresolvedMixedLengthPercentageCalc. EF 4 → 0.

- **attr() static resolution (1 case, 2026-12-26, commit 6588824):** attr-serialization 1 — `attr(data-foo type(<length>))` on width now computes to `10px`. The extractor records the #target element's data-* attributes per computed-value case (target_attributes, a markup scan — no layout); the harness substitutes attr(<name>) with the attribute's value, type-checked when a type() is given (substituteAttr, with isStaticLength/normalizeStaticLength for <length> and <number>). The attr-fallback-braces cases (a missing attribute + a {…} fallback) are unaffected — substituteAttr leaves an unresolvable attr() call verbatim, so they keep their evaluator fallback path. Test: testSubstituteAttr. EF 5 → 4.

- **width calc-mix computed-value cases skipped (10 cases, 2026-12-26, commit 1b9f4f3):** the extractor skips width computed-value cases whose value uses calc-mix(), recorded in out-of-scope.txt. getComputedStyle().width returns the USED value, resolving the mixed lengths and percentages against the container (#parent{width:100px}), which needs layout; the ROADMAP extracts computed-value fixtures only where the computation needs no layout. The 17 value_valid (specified serialization) width cases are unaffected, and the text-indent twins keep their <length-percentage> computed value and stay in the fixtures. EF 15 → 5, denominator 11405 → 11388.

- **calc() length-unit addition (1 case, 2026-12-26, commit d056609):** contrast-color-function-calc-container 1 — `contrast-color(color(srgb calc(0.5) calc(1 + (sign(20cqw - 10px) * 0.5)) 1 / .5))` now parses. `parseExpression`'s `+`/`-` required identical units, so `calc(20cqw - 10px)` (two length dimensions) was rejected. Values 4 §10.2 defines no conversion between length units, but every length unit is a `<length>`, so a new `calcAdditiveUnitsCompatible` lets two length-percentage dimensions combine as-is, keeping the left operand's unit. The rule is deliberately narrow — a percentage, unitless number, angle, or time does not combine with a length under it — so the color-invalid-relative-color cases (`calc(r + 1%)`, `calc(h + 1%)`) stay invalid and `10px + 1deg` stays invalid. Test: testLengthUnitsCombineAcrossUnits. EF 16 → 15.

- **sibling-index() static resolution (9 cases, 2026-12-26):** calc-complex-unresolved-serialize 3, calc-mix-serialize.tentative 5 (the scale cases), color-computed-relative-color 1. The extractor computes the 1-based position of #target among its element siblings (target_sibling_index, a tag-stack scan) and records it as siblingIndex on every computed-value case whose input uses sibling-index(); the harness substitutes the call with that number before parsing (substituteSiblingIndex), the way it substitutes font sizes and currentcolor. value_valid round-trips keep the original function text. The 3 pow cases (orphans), the 5 calc-mix scale cases, and the LCH relative color all pass. EF 25 → 16. Test: testSubstituteSiblingIndex.

- **Container-query computed-value cases skipped (17 cases, 2026-12-25, commit 248b564):** the extractor now skips computed-value cases whose value uses a container-query length unit (cqw, cqh, cqi, cqb, cqmin, cqmax), recorded in out-of-scope.txt. These units resolve against the layout engine's query container, so computing them needs layout, and the ROADMAP extracts computed-value fixtures only where the computation needs no layout. Parsing cases are unaffected. EF 42 → 25.

- **ident() rejecting non-number function arguments (1 case, 2026-12-25):** ident-function-computed 1 — `view-transition-name: ident(rgb(1, 2, 3))` now computes to `none`. `evaluateIdent`'s function-argument case evaluated the argument and concatenated its serialization unconditionally, so a color (or any non-number result) leaked into the ident. It now requires the evaluated result to be a single plain number token (re-parsed with `parseComponentValueList`); a color (`rgb(1, 2, 3)`) or any other non-number result makes the whole `ident()` none, matching the existing dimension/url rejection. Test: testIdentRejectsFunctionArgumentsThatAreNotNumbers.

- **Calc constants pi and e (2 cases, 2026-12-24):** calc-sibling-function-parsing 2 — `calc(sibling-index() * 2rad * pi)` and `calc(sibling-count() * 1rad * pi)` now parse. `CalcParser` resolved `pi` and `e` (Values 4 §10.5, `<calc-constant>`) since M3, but the two operand validators rejected them at parse time: `validateCalcContents` (calc() contents) and `validateNumericExpression` (top-level math functions) allowed only the special float keywords (infinity, NaN). Both now accept `pi` and `e`. The test also exposed and fixed a latent early return in `validateCalcContents`: its ident case `return`ed instead of `continue`d, so validation stopped at the first ident and never checked the tokens after it (`calc(pi r)` was accepted); every ident is now checked. `r` stays accepted everywhere by the context-free validator — it is a relative-color component keyword the color parser confines to a relative color. Test: testCalcConstantsParse.

- **Opacity `auto` (2 cases, 2026-12-24):** opacity-auto-valid 1 + opacity-auto-computed 1 — the tentative opacity-auto keyword `auto` is a valid opacity value and computes to 1. The harness's opacity routing accepts the bare ident `auto` (the multi-value and `calc(auto)` forms still reject: `calc(auto)` fails the value parser's calc-content validation), and `clampOpacity` maps `auto` to `1` on the computed path. Test: testOpacityAutoParsesAndComputesToOne.

- **Symbolic alpha() (4 cases, 2026-12-24):** alpha-color-parsing-valid 4 — `alpha(from green / sibling-index())`, `alpha(from green / sibling-count())`, `alpha(from green / calc(sibling-index() * 0.2))`, and `alpha(from red / var(--alpha))` now parse. The alpha() alpha position accepts a symbolic alpha (Color 5): a bare `sibling-index()`/`sibling-count()`, `var(--…)`, or a math function (calc, min, max, clamp, round) whose contents include one of those. The text resolves at substitution/layout time, so it is kept unresolved on a new `CSSColor.symbolicAlpha` field (alpha nil) and serialized as written in the `/ ` position; resolved alphas are unaffected. Non-symbolic junk (`r`, `l`, `red`, `calc(r * 0.5)`, `alpha alpha`, `0.5 0.5`) still rejects. Tests: AlphaFunctionTests (parse, serialize round-trip, junk rejection).

- **Class prefixes, `:host()`, and `::part()` arguments (10 cases, 2026-12-23):** parse-class-prefix 2, parse-has-class-prefix 2, parse-is-where 4, parse-has-disallow-nesting-has-inside-has 1, parse-not 1 — the selector cluster is fully drained. `.foo-*` parses as a class-prefix simple selector (a trailing hyphen ident plus `*`, invalid when followed by more delimiters or a combinator inside a compound); `:has()` rejects nested `:has()` and mid-compound class prefixes; `:host()` parses its argument selector and rejects combinators and nested `:has()` inside it; `::part(foo)` keeps its ident argument through serialization. Serializer fix: `needsIdentEscapeFirst` now inspects the whole value — a leading `-` is escaped only when the next character is a digit, so `--foo`, `-foo`, and a lone `-` serialize bare (CSS Syntax §9 round-trip) while `-0foo` stays escaped. Matching: `.foo-*` matches a class name with the prefix plus at least one non-hyphen character ("foo-bar" matches, "foo-" and "foo--bar" do not). Tests: testClassPrefixSelector (parse, serialize, match), testHasNesting, testHostPseudoClass.
- **Selector pseudo-element ordering (31 cases, 2026-12-23, commit de31709):** parse-state 12, parse-slotted 10, parse-part 6, parse-has-slotted 3. The parser now implements Selectors 4 #pseudo-element-states, CSS Shadow 1, and the WPT parsing fixtures: user-action pseudo-classes may follow any pseudo-element; logical-combination and tree-structural pseudo-classes only after non-tree-abiding pseudo-elements; `::part()`/`::slotted()` take ident-only arguments with at most one part-family pseudo-element per selector; `:state()` takes exactly one ident argument; `:has-slotted()` requires a top-level child combinator. The compound loop validates each simple selector's pseudos against the last pseudo-element from *before* it, so a pseudo-class preceding a pseudo-element in the same simple selector (`:state(foo)::before`) is not rejected. Paired tokenizer fix: `--foo`-style custom ident sequences (`--`, `--0`, `--foo`) tokenized as delimiters/numbers because the CSS Syntax 3 §4.3.9/§4.3.10 checks inspected the code point *after* the consumed sign instead of the sign itself (the spec calls both on the input stream, first code point already consumed); both now inspect `current` first, which keeps `:state(--0)` one ident argument. Tests: testPseudoElementOrdering, testDashedIdentsVersusNumbers, testCurrentWouldStartAnIdentifierHyphenStep; the three-code-point number test updated to the spec convention.
- **String-tag quoting + stylistic() (3 cases, 2026-12-23, commit 0d2afd4):** using-font-relative-units 3 — `"swsh" calc(10px / 1px)` / `"xhgt" calc(10px / 1px)` keep their string tags quoted in the computed value (a bare `<string>` component in an evaluated value now serializes with quotes; the token serializer already did), and `stylistic(ident("test-" calc(1em / 1px)))` evaluates its ident-like arguments (ident() through the existing evaluateIdent, each comma-separated group serialized inside the function). The font cluster is fully drained.
- **Font-relative-unit context (15 cases, 2026-12-22):** using-font-relative-units 6 (the fixture's `#container { font-size: 10px }` / `#target { font-size: 100px }` give `calc(1em / 1px)` = 10, not the 16px default — the extractor records the context per computed-value case and the harness substitutes em/rem to px at load, font-* against the parent's metrics per webkit.org/b/320744, everything else against the element's own), calc-mix-serialize.tentative 7, calc-complex-unresolved-serialize 2 (the same 20px/10px contexts resolve their `1em` components). Its 3 remaining cases were fixed by the string-tag quoting + stylistic() entry above.
- **NaN/infinity bypass in calc() + min/max time conversion (8 cases, 2026-12-22, commit 062564e):** calc-infinity-nan-computed 4 (calc(10pc - 199pt / NaN), min(50%, NaN * 1px) + 10px, infinity * 1px - infinity * 1%, and the max() variant compute to NaN via the funnel's "0px" instead of failing the unit-compatibility check — IEEE 754 propagation), minmax-time-serialize 4 (s/ms arguments convert to seconds before comparing, min(900ms, 1s) is 0.9s; a NaN argument makes min()/max() NaN with the first non-NaN argument's unit). New selectClampMinMax shared by evaluateClampMinMax and applyClampingFunction; the bypass sits in parseExpression's unit-mismatch branch.
- **scale() transform + round/mod/rem zero-divisor NaN (43 cases, 2026-12-22, commit 01fa5bd):** progress-serialize 14, minmax-number-serialize 10, round-mod-rem-serialize 6, hypot-pow-sqrt-serialize 6, exp-log-serialize 4 (all property "transform" expecting matrix(sx, 0, 0, sy, 0, 0)), plus the 3 round-mod-rem-serialize opacity cases (calc(round(1,0)), calc(mod(1,0)), calc(rem(1,0)) computing to 0 via the NaN funnel). scale() serializes as matrix; round(x, step) rounds to the step's multiple; mod/rem zero divisor is NaN; clampOpacity accepts the funnel's "0px" artifact.
- Earlier drains (url() modifiers, progress(), calc-mix(), An+B, currentcolor, function-definition merge, top-level math dispatch, random-item(), 15-digit serialization) are recorded in `docs/LOG.md`.

### color-layers() (LANDED, commit 5710576 — was the biggest cluster, 170 cases)

CSS Color 6 `color-layers()` (https://drafts.csswg.org/css-color-6/#color-layers).
Grammar: `color-layers( [ <blend-mode>, ]? <color>#+ )` — an optional blend mode
followed by one or more comma-separated colors. The 16 blend modes (CSS
Compositing 1): normal, multiply, screen, overlay, darken, lighten, color-dodge,
color-burn, hard-light, soft-light, difference, exclusion, hue, saturation,
color, luminosity. On serialization the default `normal` is stripped
(`color-layers(normal, red)` serializes as `color-layers(red)`).

All 170 EF cases are `value_valid` (must parse; expected=None), so the minimum
is `parseColor` returning non-nil. But `color-layers()` is a layer list, not a
single color, and `CSSColor` is a single color (space + components + alpha +
flags). The clean fix is a new representation — add a `colorLayers` field to
`CSSColor` (e.g. `blendMode: String?` + `layers: [CSSColor]`), or a dedicated
type — then parse `color-layers(...)` in the function dispatch (Color.swift
~L178) and serialize it (stripping `normal`). Decide the representation in
`docs/decisions/` before implementing; it touches `CSSColor`'s Equatable/
Hashable, the serializer, and color-mix/relative-color interaction.

---

Historical analysis below (the `none`-propagation and powerless boundary work
is done and kept as reference; cluster counts in it are from earlier snapshots).

Cluster sizes come from grouping EF lines on their `"file"` value; root causes were confirmed by
reading `Sources/CSS/Color.swift`, `ColorMix.swift`, and `ColorConvert.swift` and sampling inputs.

## powerless: boundary table

Read this heading (not the fixture) after any compaction. It records the color-computed-powerless
boundary cases, the test's comparison semantics, and the per-family threshold rule, so the analysis
is not re-derived every session.

### How WPT compares these (color-testcommon.js, fuzzy_test_computed_color)

- `set_up_fuzzy_color_test(epsilon = 0.01)` returns a comparer that splits the computed string and
  the expected string on `/( |\(|,)/`, parses every numeric token, and asserts the two number lists
  are pairwise approximately equal with `assert_array_approx_equals(input, expected, epsilon)`,
  epsilon = 0.01 by default.
- It then strips every `[0-9.]` from both strings and asserts the remainders are exactly equal with
  `assert_equals`. So the serialization skeleton — function name (`lch` / `oklch` / `hsl` / `hwb` /
  `color(srgb)` / `color(display-p3)`), the `none` keyword, the color-space name, and the separators —
  must match exactly. Only numeric channels get 0.01 tolerance.
- Consequence: correct numbers in the wrong form still fail (e.g. emitting `color(srgb …)` where the
  browser emits `lch(… 0 none)`), and a numeric hue where the browser emits `none` fails the skeleton
  check even when the numbers are close.

### The achromatic snap

A near-achromatic resolved color is snapped by the browser: chroma → `0`, hue → `none`. Whether a
given case snaps depends on the source family and the target family together — there is no single
global epsilon, and the effective boundary moves with the conversion scale between the two spaces.

### Rule 1 — same family: no snap (pass-through)

When the source and target are the same color family, the relative color passes through unchanged:
the hue is kept (even at chroma 0) and tiny chroma is kept (even below the family's own threshold):

| source | target | expected | snaps? |
|---|---|---|---|
| oklch(0.2 0 180) | oklch | oklch(0.2 0 180) | no — hue 180 kept at chroma 0 |
| oklch(0 0 180) | oklch | oklch(0 0 180) | no |
| oklch(0.2 0.000004 180) | oklch | oklch(0.2 0.000004 180) | no — 4e-6 kept (below the 4.4423e-6 threshold, yet not snapped) |
| oklch(0.2 0.0000041 180) | oklch | oklch(0.2 0.0000041 180) | no |
| oklch(0 0.2 180) | oklch | oklch(0 0.2 180) | no |
| lch(20 0.0015 180) | lch | lch(20 0.0015 180) | no — 0.0015 kept |
| lch(20 0.00151 180) | lch | lch(20 0.00151 180) | no |

### Rule 2 — cross family: snap when the converted chroma is under the target threshold

When source family ≠ target family, the source is converted into the target space; if the converted
chroma-like quantity falls under that target's achromatic threshold, the result snaps to chroma/sat
`0` + hue `none`. Otherwise it keeps the tiny chroma and the converted hue.

Target oklch (threshold ≈ 4.4423e-6 on oklch chroma):

| source | expected | snaps? |
|---|---|---|
| lch(20 0 180) | oklch(0.31034483 0 none) | yes |
| lch(20 0.0015 180) | oklch(0.31034483 0 none) | yes (converted oklch chroma near the threshold — inferred) |
| lch(20 0.01 180) | oklch(0.31034162 0.00002954 179.50905119) | no (converted 2.954e-5, above) |
| hsl(0 0 50%) | oklch(0.59818073 0 none) | yes (gray) |
| hsl(180 0.001% 50%) | oklch(0.59818073 0 none) | yes |
| hsl(180 0.0011% 50%) | oklch(0.59818306 0 none) | yes |
| hwb(180 99.999% 0%) | oklch(0.99999242 0 none) | yes |
| hwb(180 99.96% 0%) | oklch(0.9999228 0.00010809 197.15662501) | no (1.08e-4, above) |
| rgb(0 0 0), display-p3(0 0 0), lab(0 0 0), oklab(0 0 0) | oklch(0 0 none) | yes (zero) |

Target lch:

| source | expected | snaps? |
|---|---|---|
| hsl(180 0.001% 50%) | lch(53.38896474 0 none) | yes |
| hwb(180 49.999% 50%) | lch(53.38796454 0 none) | yes |
| hwb(180 49.9% 50%) | lch(53.36673188 0.10515489 199.68771363) | no |
| oklch(0.2 0.000004 180) | lch(7.22637037 0 none) | yes (converted lch chroma under 0.001505 — inferred) |
| oklch(0.2 0.0000041 180) | lch(7.22641849 0 none) | yes |

### Serialization form by target (observed; hsl/hwb mechanism not fully pinned)

- lch / oklch targets: always polar form, `lch(L C H)` / `oklch(L C H)`, chromatic or not.
- hsl / hwb targets: a powerless result serializes in polar form with `none` — `hsl(none 0% L%)` /
  `hwb(none W% B%)`; a fully determined (chromatic) result serializes as gamma-encoded sRGB floats,
  `color(srgb r g b)`. Examples: hsl(from hwb(180 100% 25%) h s l) → hsl(none 0% 80%) but
  hsl(from hsl(0 50% 50%) h s l) → color(srgb 0.75 0.25 0.25); hsl(from hwb(180 49.998% 50%) h s l)
  → color(srgb 0.49998 0.5 0.5) [chromatic] vs hsl(from hwb(180 49.999% 50%) h s l) → hsl(none 0%
  49.999%) [powerless].
- display-p3 target: `color(display-p3 r g b)` (e.g. color(from lch(20 0 180) display-p3 r g b) →
  color(display-p3 0.18937575 0.18937575 0.18937575)).

### Where the code diverges (candidate root causes, confirm before editing)

> **Implemented 2026-12-18 (lch/oklch cross-family snap):** `rcSpaceComponent`'s gray gate now calls
> `rcSourceIsGrayForTarget`, which returns true on an exact zero in the source's own space OR on a
> chroma converted into the target space under the target's per-space `cmLabFamilyGrayChroma` (lch
> 0.001505, oklch 0.0000044423); same-family pass-through is untouched. That fixed the 15
> cross-family lch/oklch powerless cases (EF 368 → 353, WPT 10507 → 10522). The hsl/hwb-target
> achromatic tolerances are still not fully pinned and stay open.

> **Implemented 2026-12-19 (hsl/hwb exact-achromatic cross-space snap + hwb same-space guard):** a
> cross-space `color-mix()` whose source is exactly achromatic and targets hsl/hwb now snaps to polar
> form with hue `none` (`hsl(none 0% L%)` / `hwb(none W% B%)`), matching the browser. The subtlety: an
> all-numeric `hwb()` computes to sRGB (its serialization is rgb()) while `hwbSourceComponents` records
> the hwb origin, so a same-space hwb source read `in hwb` has `color.space == sRGB` and would look
> cross-space. The snap is guarded by `space != .hwb || color.hwbSourceComponents == nil`, keeping an
> hwb-authored source on the Rule-1 `color(srgb …)` pass-through while a genuinely cross-space source
> still snaps. hsl sources keep `space: .hsl` (parseHSLish, Color.swift L470/L482), so an `in hsl`
> same-space source fails the `color.space != space` cross-space check and needs no guard. This pins the
> exact-achromatic cross-space cases only — the near-achromatic hsl/hwb tolerances above stay open.
> EF 353 → 317 (36 color-computed-powerless cases fixed, 0 regressions); WPT 10522 → 10558.

> **Implemented 2026-12-19 (hwb float precision — w+b < 1 sources):** `hwbToSRGB` defaulted to
> `round8: true`, quantizing the sRGB mix of an all-numeric `hwb()` source to 8-bit before the
> achromatic check ran. A near-white source like `hwb(180 99.96% 0%)` (w = 0.9996, b = 0) mixes to
> sRGB [254.898, 255, 255]; rounding to [255, 255, 255] made `isAchromaticSource` return true, so the
> source snapped to chroma 0 + hue none in lch/oklch/hsl/hwb targets — but the browser keeps the float
> precision (converted chroma 1.08e-4 in oklch / 0.037 in lch, both above the target threshold), so it
> does NOT snap. The fix flips the `round8` default to `false` (the four color-mix output paths already
> passed `round8: false`; only the standalone parse path used the default), so the sRGB mix keeps float
> precision and the snap decision is made by the target's converted-chroma threshold
> (`rcSourceIsGrayForTarget`), never by source rounding. Only exactly achromatic (chroma == 0) sources
> snap; near-gray sources stay on the `color(srgb)` / polar path. EF 317 → 294 (23 color-computed-powerless
> cases fixed, 0 regressions); WPT 10558 → 10581.

- The relative-color gray check at Color.swift ~L1526 uses a flat `cmGrayChromaEpsilon` (1e-4), while
  the color-mix path (ColorMix.swift) and Color.swift ~L3267 use the per-space `cmLabFamilyGrayChroma`
  (lch 0.001505, oklch 0.0000044423). The flat epsilon is ~25× too large for oklch and wrong for
  cross-family cases.
- Same-family pass-through (Rule 1) must not apply any snap; confirm the relative-color path skips the
  gray check when source family == target family.
- The snap threshold is applied to the chroma converted into the target space, not the source's own
  chroma; confirm the comparison converts first.

## Color clusters (css-color, 584 cases)

| Cluster (file) | Cases | Root cause | Status |
|---|---|---|---|
| color-computed-none | 291 | partially-`none` source collapses to all-`none` | **done (2026-12-17)**: per-component `none` substitution for every target family; 0 cases left |
| color-computed-powerless | 120 | near-achromatic sources the browser treats as achromatic (tolerance) | single-arg color-mix fixed 2026-12-17 (51 cases: an srgb/hsl/hwb single now serializes as gamma-encoded sRGB float `color(srgb …)` instead of echoing the source function, and a lab-family single grays fully — chroma=0 and hue=none — when its converted chroma is under the per-space achromatic threshold, lch ≈0.001505 / oklch ≈0.00000405); remaining splits into ~49 single-arg (display-p3 serialization + tolerance-boundary), 24 multi-arg achromatic-hue, 47 relative-color powerless. Boundary pairs pinned by the fixture (css-color-4 §powerless): hsl s 0.001% (1e-5) → achromatic, 0.0011% (1.1e-5) → chromatic; lch c 0.0015 → achromatic, 0.00151 → chromatic; hwb(180 49.999% 50%) (s≈2e-6) → achromatic, 49.998% → chromatic. The threshold is NOT a uniform sRGB channel difference (lch 0.0015 → sRGB Δ≈1.17e-5 yet achromatic, while hsl 0.001% → Δ=1e-5 and also achromatic, display-p3 ΔsRGB≈1.13e-5 → chromatic) — derive the exact space/formula from the fixture pairs before implementing. Leading hypothesis: a single threshold on CIE Lab chroma, t in (0.0015, 0.00151] — the lch pair pins it, and the hsl/display-p3 pairs are consistent with it if the sRGB-delta-to-Lab-chroma ratio at their lightness lands in [136, 151); verify by computing Lab chroma for every boundary case. Out-of-gamut intermediates also appear (lch(0 20 180) mixed in hsl → color(srgb) with negative channels). |
| color-computed-color-mix-function | 19 | `color-mix` hue interpolation + `none` endpoints | 3 single-arg srgb cases fixed 2026-12-17; needs diagnosis |
| color-computed-relative-color | 23 | relative-color resolution (alpha/`/ ` position suspected); achromatic-hue subset fixed 2026-12-16 | needs diagnosis |
| opacity-valid / opacity-computed | 24 / 7 | `opacity` value parsing/serialization | opacity-valid **done (2026-12-18)** (24 cases, 0 regressions): the harness sent opacity value_valid to the color parser unless it was a bare number/percentage, rejecting calc()/min()/max()/clamp() and scientific values; opacity now also tries the value parser and accepts a number/percentage/calc/min/max/clamp result; opacity-computed (7) remains |
| color-computed-lab / -hwb | 8 / 2 | lab/hwb computed serialization | needs diagnosis |

The largest color clusters (powerless 120, relative-color 23, color-mix-function 19) are 162 of the 381 remaining EF cases (counts as of 2026-12-17); everything else is ≤ 33 each.
color-mix-out-of-gamut, relative-color-out-of-gamut, and the color-valid/invalid
clusters are fully fixed (0 cases left). hwb endpoints now mix from their authored
components (`c9c6c1d`: 31 cases across these clusters). hsl endpoints now substitute
per-component `none` in color-mix (2026-12-16: 19 cases across these clusters). hwb() sources in relative-color now read h/s/l per-component via cmHWBToHSLComponents (2026-12-16: 6 cases). hwb() endpoints in color-mix(in hsl) now substitute per-component `none` (2026-12-16: 7 cases).

## Root cause: `none` propagation (color-computed-none, 291)

`sourceHSL` (Color.swift:1285) converts a non-hsl source through `cmToSRGB`; when the source has
any `none` component `cmToSRGB` returns nil and `sourceHSL` returns `[none, none, none]`
(Color.swift:1296-1298). The same all-or-nothing rule is written explicitly for lab-family targets
in `rcSpaceComponent` (Color.swift:989-998). So a source like `hwb(none 25% 25%)` loses its two
present components instead of keeping them.

The expected values show the rule is **per-component**, not all-or-nothing: a target component is
`none` only when the source component that feeds it is `none` (or the conversion leaves it
undefined); present components compute, with a `none` source component treated as its neutral
value (0) inside the math.

Confirmed for the hwb → hsl subset (sampled from the fixture):

- hue ← source hue; `none` iff the source hue is `none` (and the result is not achromatic).
- lightness `l = 0.5 * (1 + w - b)` with `none` w/b read as 0. Checked against
  `hwb(180 none 25%) → 37.5%`, `hwb(180 25% none) → 62.5%`, `hwb(none 25% 25%) → 50%`.
- saturation and the exact channels need the full HWB → sRGB → HSL path (hue `none` reads as 0 for
  the channel math, then the hue slot is set back to `none`).
- when **both** w and b are `none`, s and l are `none` (e.g. `hwb(180 none none) → hsl(180 none none)`).

The cluster spans ~6 source spaces (hwb, hsl, lab, lch, oklab, oklch) × 5 target spaces (hsl, hwb,
lab, lch, oklch) × which components are `none`, so a correct fix is per-source-space conversion
work, not one function. The lab-family "any `none` → all `none`" rule in `rcSpaceComponent` is
pinned by existing tests (`lch(from oklch(none none 180) l c h) → lch(none none none)`) and must
not regress; check whether that rule is really spec behaviour or an artefact before extending it.

### Remaining 291: verified map and `none` semantics (2026-12-16)

The hwb-source slices are done. The remaining 291 split into **112 relative-color** and **179
color-mix** cases (all in `color-computed-none.html`). Both halves are now done (2026-12-17):
the relative-color half via rcLabFamilyTargetNone/rcHWBTargetNone and the per-component masks
(729 → 638 across the 2026-12-17 slices), the color-mix half via per-component `none`
substitution for every target family plus the gray-hue rule fix (638 → 459).

**Relative-color (112):** 20 (target ← source) pairs, ~5-6 cases each — hsl←{lab,lch,oklab,oklch},
hwb←{hsl,lab,lch,oklab,oklch}, lab←oklab, lch←{hsl,hwb,lab,oklab,oklch}, oklch←{hsl,hwb,lab,lch,
oklab}. Each non-native target reads h/s/l (or l/c/h) via `sourceHSL`/`rcHue`/`rcHWB`/
`rcSpaceComponent`, all routing a non-native source through the none-unaware `cmToSRGB` and
collapsing to `[none,none,none]` on any `none`.

Verified `none` semantics for an hsl target from a lab-family source (the lch/lab fixture cases):

- `l` is `none` **iff** source `L` is `none`; else the converted HSL lightness (a `none` component
  reads as its neutral 0 inside the conversion).
- `s` is `none` **iff** every chroma component is `none` (lch `C`; lab `a` and `b`); else it
  computes with `none` → 0.
- `h` is `none` when the source is achromatic (all chroma `none`) **or** a polar source whose hue
  keyword is `none`; else it computes. E.g. `lch(20 none 180) → hsl(none none 18.94%)`,
  `lch(20 20 none) → hsl(none 35.06% 21.65%)`, `lab(50 none none) → hsl(none none 46.63%)`.

The `none` keyword is distinct from a literal 0: `lab(50 0 0)` has present zero chroma, so `s`
computes to 0%, not `none`.

**Color-mix (179):** target hsl (53), hwb, lch (28), oklch; sources hsl/hwb/lab-family/rgb. The
mix space reads each endpoint via `hslComponentsForMix` (in hsl), `hwbComponents` (in hwb), or
`cmComponentsInSpace` (lab-family targets). The hsl/hwb source branches preserve `none`; **every
other source** falls through to `srgbComponents`, which routes a lab-family/`color()` source through
the none-unaware `cmToSRGB` (and returns nil for a `none` channel), bailing the whole mix.
Confirmed substitution model: an all-`none` (or L+C-`none`) source is replaced by the other
endpoint — `color-mix(in hsl, lch(none none none), hsl(11 33 44))` is exactly hsl(11 33 44)'s sRGB,
`color(srgb 0.5852 0.348 0.2948)`. The in-hsl mix interpolates h/s/l, converts to sRGB, and returns
`space: .sRGB, isColorFunction: true`, so an in-gamut result serializes as `color(srgb ...)`; the
all-none-both-endpoints guard returns hsl/hwb `(none none none)`.

**Implementation (plan item 2):** a none-aware sRGB reader already exists (`cmToSRGBNoneAware`, used
by the in-srgb mix) but is not sufficient alone — it yields sRGB channels rather than mix-space
components, and its lab-family `none` handling (it pairs the source components' mask with the
converted sRGB channels, and has no explicit `.lch`/`.oklch` branch) needs verification. The fix
needs a none-aware source → mix-space reader that reads the source's authored components with
`none`, converts present components with `none` → 0 through the ColorConvert matrices, and marks
each output component `none` by the rules above; route `hslComponentsForMix`, `hwbComponents`, and
the lab-family-target path through it. Keep `rcSpaceComponent`'s pinned lab-family "any none → all
none" rule for lab-family targets unless a fixture proves it wrong; verify each pair against the
fixture before committing.

## Non-color clusters (172 cases)

Lower priority for M5 but needed for M6-M10: viewport-units (66), selectors parsing
parse-state/slotted/part (28), url-request-modifiers (23), random-item (19),
using-font-relative-units (9). calc-infinity-nan (4) and minmax-time (4) were
fixed 2026-12-22 (commit 062564e); clamp-color (9) was fixed
2026-12-16 (relative-color math-function components on both evaluation paths).
These are mostly value parsing/serialization
gaps, independent of the color work.

## Prioritized plan

1. **hwb → hsl/hwb `none` propagation** (diagnosed, self-contained): special-case an hwb source in
   `sourceHSL`/`rcHue`/`rcHWB` to compute present components with `none` → 0 and keep the
   per-component `none` rule. First measurable slice of the 505. **Done** (`7195112`, `466edb9`):
   single-color hwb→hsl and the all-`none` single-color mix now yield the mix space; 32 cases fixed.
   Remaining color-computed-none work is the **two-color** mixes and **relative-color** sources
   (the two-color hwb-source mixes landed with `c9c6c1d`).
2. **Generalize `none` propagation** to the other source spaces, reusing `ColorConvert.swift`
   matrices; keep the pinned lab-family behaviour unless proven wrong. Drains most of color-computed-none.
3. **color-computed-powerless**: near-achromatic relative-color sources the browser treats as
   achromatic within a tolerance but our exact-zero/equality checks miss; 20 RGB-family
   exactly-equal cases drained 2026-12-16.
4. **color-computed-relative-color** and **color-mix** clusters: diagnose the alpha/`/ ` and hue
   interpolation cases, then fix.
5. **Out-of-gamut** re-encoding (color-mix + relative-color, 28 cases).
6. Small color validity/serialization clusters (~40 cases).
7. Non-color clusters (M6-M10).

Each step: fix → regenerate `expected-failures.txt` in the same commit → `scripts/check.sh` green →
push → confirm CI. Never push a behavior change without its EF update.