# Log

The history of milestones and investigations, moved out of STATUS.md to keep
it short. Newest first within each milestone.

## M6 status history

- 2026-12-23: **selector pseudo-element ordering + dashed-ident tokenization, EF 93 -> 62:** commit de31709. SelectorParser implements Selectors 4 #pseudo-element-states, CSS Shadow 1, and the WPT parsing fixtures: user-action pseudo-classes may follow any pseudo-element; logical-combination and tree-structural pseudo-classes only after non-tree-abiding ones; ::part()/::slotted() take ident-only arguments with at most one part-family pseudo-element per selector; :state() takes exactly one ident argument; :has-slotted() requires a top-level child combinator. The compound loop validates each simple selector's pseudos against the last pseudo-element from before it, so a pseudo-class preceding a pseudo-element in the same simple selector (:state(foo)::before) is not rejected. Paired Tokenizer fix: --foo-style custom ident sequences (--, --0, --foo) tokenized as delimiters/numbers because the CSS Syntax 3 §4.3.9/§4.3.10 checks inspected the code point after the consumed sign instead of the sign itself (both are called on the input stream, first code point already consumed); both now inspect current first (new currentWouldStartAnIdentifier, guarded to the HYPHEN-MINUS dispatch step), keeping :state(--0) one ident argument. The parse-state (12), parse-slotted (10), parse-part (6), and parse-has-slotted (3) clusters drain (WPT 11329 -> 11360/11422); 0 regressions (EF dump diff: 31 lines removed, 0 added). Tests: testPseudoElementOrdering, testDashedIdentsVersusNumbers, testCurrentWouldStartAnIdentifierHyphenStep; the three-code-point number test updated to the spec convention. check.sh green; pushed, CI green (f933944).
- 2026-12-23: **string-tag quoting + stylistic(), EF 96 -> 93:** commit 0d2afd4. A bare <string> component in an evaluated value now serializes with quotes (the token serializer already quoted string tokens; evaluateValue returned them bare), so font-feature-settings and font-variation-settings keep their string tags quoted in the computed value (`"swsh" 10`); and stylistic() (Fonts 5, font-variant-alternates) evaluates its ident-like arguments: each comma-separated group of custom idents or ident() calls is evaluated (ident() through the existing evaluateIdent) and serialized inside the function, while an argument outside that shape rejects the value. The 3 remaining font-relative-unit cases pass (WPT 11326 -> 11329/11422); 0 regressions. Tests: testStringTagsKeepTheirQuotes, testStylisticEvaluatesItsArguments (ValueMathTests). check.sh green; pushed, CI green (0d2afd4).
- 2026-12-22: **font-relative-unit context (extractor + harness), EF 111 -> 96:** commit 0295c2e. The extractor resolves the font size the cascade computes for the element under test in a #target file: a tag-stack scan of the vendored HTML gives the id chain around #target, each link's single #id rule font-size (plain px only) becomes the context — font-* cases resolve em/rem against the parent element's font metrics (webkit.org/b/320744), every other property against the element's own. The harness substitutes em/rem to px on value_computed cases at load (after var() and currentcolor); a serialization round-trip (value_valid) keeps the original units, and the EF key follows the substituted input like the var()/currentColor precedent. using-font-relative-units 6 (the fixture's 10px #container), calc-mix-serialize.tentative 7, calc-complex-unresolved-serialize 2 pass (WPT 11311 -> 11326/11422); 0 regressions (EF dump diff: 15 lines removed, 3 re-added with substituted inputs). Remaining font cases: 2 string-tag quoting cases (`"swsh" 10`) and 1 stylistic() evaluation case. Tests: testSubstituteFontRelativeUnits. check.sh green; pushed, CI green (0295c2e).
- 2026-12-22: **NaN/infinity bypass in calc() + min/max time conversion, EF 119 -> 111:** commit 062564e. NaN and +/-infinity propagate through calc arithmetic per IEEE 754 and bypass the unit-compatibility check (parseExpression's unit-mismatch branch checks isNaN/isInfinite before the angle-conversion fallback), so the 4 calc-infinity-nan-computed cases — calc(10pc - 199pt / NaN), min(50%, NaN * 1px) + 10px, infinity * 1px - infinity * 1%, and the max() variant — compute to NaN via the funnel's "0px" instead of failing the check. min()/max() convert s/ms arguments to seconds before comparing and serialize in seconds (min(900ms, 1s) is 0.9s), and a NaN argument makes min()/max() NaN with the first non-NaN argument's unit — the 4 minmax-time-serialize cases. New selectClampMinMax helper shared by evaluateClampMinMax and applyClampingFunction (WPT 11303 -> 11311/11422); 0 regressions (EF dump diff: 8 lines removed, 0 added). Tests: testNaNAndInfinityBypassUnitChecks, testMinMaxConvertsTimesToSeconds. check.sh green; pushed, CI green (062564e).
- 2026-12-22: **scale() transform + zero-divisor math NaN, EF 162 -> 119:** commit 01fa5bd. scale(x)/scale(x, y) compute to matrix(x, 0, 0, y, 0, 0) in evaluateFunction (missing y defaults to x; NaN factors compute to 0; a nonzero dimensioned factor stays an expected failure rather than serializing a wrong matrix); round(x, step) rounds to the nearest multiple of the step with a zero step NaN; mod/rem with a zero divisor are NaN per IEEE 754 instead of unhandled; clampOpacity treats a zero carrying any unit (the calc NaN funnel's "0px" artifact) as 0 — opacity is a <number> property and the WPT pins calc(NaN) as 0. Fixes all 40 scale-transform EF cases across five fixtures (progress-serialize 14, minmax-number-serialize 10, round-mod-rem-serialize 6, hypot-pow-sqrt-serialize 6, exp-log-serialize 4) plus the 3 calc(NaN) opacity cases (WPT 11260 -> 11303/11422); 0 regressions (EF dump diff: 43 lines removed, 0 added). Tests: TransformTests (new, 4 tests), testRoundModRemZeroDivisorIsNaN, testClampOpacityTreatsZeroDimensionAsZero; testModAndRem and testTopLevelMathFunctionDispatch updated to the WPT-pinned NaN behavior (top-level NaN serializes as "nan", like sqrt(-1) already does). check.sh green; pushed, CI green (01fa5bd).
- 2026-12-22: **15-significant-digit computed serialization, EF 164 -> 162:** commit b09b762. roundForSerialization in numberText (browsers do not surface full binary round-trip precision in computed values; WPT pins 0.3 for calc(min(.1) + min(.2)), not 0.30000000000000004); color-internal calc evaluations keep full round-trip precision (evaluateCalc(exact: true) + exactNumberText) — relative-color components, alpha, the color-mix weight, and calc color components are intermediate values re-serialized by the color serializer, and the rounding there dropped the last digit of a component. The 2 minmax-number-serialize cases pass (WPT 11258 -> 11260); 0 regressions; the EF list matches a fresh dump byte-for-byte. ValueMathTests: testComputedNumbersSerializeTo15SignificantDigits, testExactCalcKeepsFullPrecision, testConstants and testExpAndLog updated. check.sh green; pushed, CI green (b09b762).
- 2026-12-22: **An+B selector parsing fix (Selectors 4), EF 325 -> 261:** commit f9fe720. :nth-child(), :nth-last-child(), :nth-of-type(), and :nth-last-of-type() now reject an argument that is not a valid An+B instead of keeping raw values; parsePseudoArgument returns nil and the strict-argument gate covers the whole nth-* family. 64 parse-anplusb invalid-selector WPT cases pass; 0 regressions. check.sh green; pushed, CI green.
- 2026-12-22: **calc-mix() evaluation (Values 5), EF 261 -> 222:** commit 2317097. new CalcMix.swift (item parsing, weight extraction with matching-paren calc() blocks, weight normalization, unit checks), Value.swift dispatch in evaluateFunction plus the min/max/clamp validator exception. 39 calc-mix-serialize WPT cases pass (65 -> 26 EF); 0 regressions. CalcMixTests: 7 unit tests covering weighted mixes, mixed explicit/omitted weights, calc()-wrapped weights (the trailing-whitespace regression case), zero weights, clamping, invalid mixes, and calc-mix inside min(). check.sh green; pushed, CI green.
- 2026-12-22: **progress() evaluation (Values 5), EF 222 -> 206:** new Progress.swift (formula, type-family check, no-clamp, NaN and zero-length-range rules), Value.swift wiring in validateFunction, evaluateFunction, and parseMathFunction. 16 progress-serialize WPT cases pass (30 -> 14 EF, the rest transform context); 0 regressions. ProgressTests: 6 unit tests covering the formula, clamping, zero-length ranges, validation, and progress() inside calc(). check.sh green; pushed.
- 2026-12-22: **url() request modifiers (Values 4 §7), EF 206 -> 183:** new URLValue.swift (evaluateURL: modifier validation, canonical cross-origin/integrity/referrer-policy order, repeated-modifier rejection), Value.swift wiring in evaluateFunction. All 23 url-request-modifiers-computed WPT cases pass; 0 regressions. URLValueTests: 5 unit tests covering plain urls, single modifiers, canonical order, all eight referrer-policy keywords, and invalid/repeated modifiers. check.sh green; pushed.
- 2026-12-22: **random-item() evaluation (Values 5), EF 183 -> 164:** new RandomItem.swift (fixed-key index floor(fixed * count) clamped to the last item, calc() keys, first-item selection for the non-deterministic keys, font-list items serialized as families joined with ", "), Value.swift wiring in evaluateFunction, and list-expected support in the harness's evaluateComputedValue. All 19 random-item-computed WPT cases pass; 0 regressions. RandomItemTests: 6 unit tests. check.sh green; pushed, CI green (55395ef).
- 2026-12-22: **15-significant-digit computed serialization, EF 164 -> 162:** commit b09b762. roundForSerialization in numberText (browsers do not surface full binary round-trip precision in computed values); color-internal calc evaluations keep full round-trip precision (evaluateCalc(exact: true) + exactNumberText) — relative-color components, alpha, the color-mix weight, and calc color components are intermediate values re-serialized by the color serializer, and the rounding there dropped the last digit of a component. The 2 minmax-number-serialize cases pass (WPT 11258 -> 11260); 0 regressions. ValueMathTests: testComputedNumbersSerializeTo15SignificantDigits, testExactCalcKeepsFullPrecision, testConstants and testExpAndLog updated. check.sh green; pushed, CI green (b09b762).
- 2026-12-21: **currentcolor + function-body guard fix, EF 503:** commit 7675e37. Extractor records each case's currentcolor (style color the interpreter saw, or the file's unambiguous <style> color); harness substitutes at load after var(). Interpreter span guard no longer skips body statements; 583 cases restored. check.sh green; pushed, CI green.
- 2026-12-21: **merged function-definition fix, EF 135:** commit b7107bf. The extractor's function map keyed definitions by name, so a later definition hid an earlier one; merged by position instead. 33 cases restored. check.sh green; pushed, CI green.
- 2026-12-21: **top-level math-function dispatch (M6), EF 333 -> 325:** commit 7246a93. The evaluator only computed math functions wrapped in calc() (evaluateCalc -> applyMathFunction); a bare round(1.1, 1) or sqrt(1) at the top of a value fell through evaluateFunction's dispatch and was recorded as "the evaluator does not handle X yet". Added evaluateMathFunctionValue (Value.swift, next to groupIsNaN), which parses the argument list and reuses the already-complete applyMathFunction, plus a bare-name dispatch case in evaluateFunction (after "attr") routing the 19 math function names of Values 4 §12.2 — sign, abs, sqrt, round, floor, ceil, sin, cos, tan, asin, acos, atan, atan2, pow, exp, log, hypot, mod, rem — to it; min(), max(), and clamp() are dispatched separately above and never reach this case. This also unblocks math nested inside clamp/min/max and evaluateConstantNumber. 8 WPT value_computed cases flip to pass — round(1.1,1)->1, mod(1,1)->0, rem(1,1)->0 (round-mod-rem-serialize), sqrt(1)->1, pow(1,1)->1, hypot(1)->1 (hypot-pow-sqrt-serialize), exp(0)->1, log(1)->0 (exp-log-serialize) — with 0 regressions (verified by diffing the EF dump before/after). calc(round(1,0)) still fails ("expected 0, got 1"), a pre-existing round-step gap in applyMathFunction, not a regression. progress() and scale() deferred: progress needs base/range/unit logic, no-clamp handling, and matrix serialization; scale() needs matrix serialization. EF 333 -> 325, WPT 11089 -> 11097/11422. Unit test testTopLevelMathFunctionDispatch. check.sh green; pushed, CI green.

## calc() inside relative-color components (LANDED, M5)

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

## M5 status history

- 2026-12-21: **color-layers() parsing (CSS Color 6), EF 503 -> 333:** commit 5710576. color-layers( [ <blend-mode>, ]? <color>#+ ) parses onto a placeholder sRGB color carrying the layer stack: a new ColorLayers payload (blendMode + parsed layers) on CSSColor, the system-color pattern for unresolved values. parseColorLayers splits on top-level commas, takes a leading blend-mode keyword (the 16 CSS Compositing 1 keywords) when two or more items are present, and requires every remaining item to be a color; empty items, lone blend modes, unknown blend modes, repeated blend modes, and space-separated layers fail to parse (the 93 WPT invalid shapes). serialize(color:) emits the stack in function form with the default `normal` omitted, each layer in computed form. color-mix endpoints and relative-color sources reject the unresolved stack (no components to interpolate); light-dark passes the payload through. 170 WPT cases pass. Unit tests testColorLayersParsingAndSerialization / testColorLayersInvalidShapes / testColorLayersRejectedWhereComponentsAreNeeded; decision docs/decisions/0001-color-layers-representation.md (first decision record in this repo). check.sh green; pushed, CI green.
- 2026-12-21: **WPT fuzzy-color tolerance fix, EF 134:** commit 4dbc451. The conformance harness compared fuzzy colors with a fixed 0.01 tolerance, but web-platform-tests' set_up_fuzzy_color_test uses each test's own epsilon and falls back to 0.01 only when a test does not specify one. The extractor now reads the epsilon argument from each fuzzy helper call (index 2 for fuzzy_test_computed_color, index 3 for fuzzy_test_computed_color_property) and records it on the fixture; the harness's WPTCase carries it (excluded from the dedup key, so EF matching stays stable) and runWPTCase passes it to wptFuzzyColorEqual. 103 cases now carry an explicit tolerance (0.0001, 0.001, 0.02, 0.1). Three relative-color precision cases (lab-from-orchid x2, lch-from-peru) were off by just over 0.01 and now pass within WPT's 0.02 tolerance; the 82 stricter-tolerance cases (0.0001, 0.001) still pass, so nothing regressed. EF 137 -> 134, WPT 10669 -> 10672/10806. check.sh green; pushed, CI green.
- 2026-12-21: **var() resolution in the WPT harness, EF 137:** commit 5841316. The extractor now collects custom-property declarations from each test's style blocks into a `vars` map on the fixture (later declaration wins, comments stripped, and whitespace normalized); the harness substitutes var() references into each case input at load time — recursively, with a 64-pass budget to break cycles, and honoring fallbacks (an unknown name is left verbatim). Eleven var() cases now evaluate: 9 color-computed-relative-color (lch/lab/hsl from var(--…)) and 2 color-computed-rgb (rgb(var(--high), 0, 0) clamps to rgb(255 0 0), rgb(var(--negative), 64, 128) to rgb(0 64 128)). The 3 remaining relative-color var cases need sibling-index() or hit serialization precision (lab-from-orchid, lch-from-peru). EF 148 -> 137, WPT 10658 -> 10669/10806. Unit test testSubstituteVars; check.sh green; pushed, CI green.
- 2026-12-21: **color-mix out-of-gamut HSL, EF 148:** commit b78faf5. color-mix in hsl converts each endpoint with rgbToHSL, which returns a negative saturation for out-of-gamut colors (negative sRGB max+min); interpolating that representation lands on the wrong sRGB. Extracted the (h+180, -s) normalization sourceHSLLabFamilyNone already did into hslCanonicalize and applied it in hslComponentsForMix, so the endpoints use the canonical form the browsers use. Fixed color-mix(in hsl, lch(0 20 180), hsl(11 33 44)) and the oklch source (WPT color-computed-powerless). EF 150 -> 148, WPT 10656 -> 10658. Unit test testColorMixOutOfGamutLabFamilyCanonicalHSL; pushed, CI green.
- 2026-12-21: **extractor correctness, EF 150:** two `scripts/extract-wpt.py` fixes (harness data only, no Swift changes). (1) `test_computed_value(property, value)` with no computed arg now extracts `expected = value`, mirroring the WPT helper's `if (!computed) computed = specified` default in computed-testcommon.js; those cases carried no expected value and failed as "no expected value" — 77 now have a real expected and pass (opacity-computed 33/33, position 28/28, interpolate-size 2/2, and friends). (2) A file-local function that redefines a DIRECT_KINDS helper name now wins over the imported helper and its calls are recorded out of scope; the three viewport-units-*.html files define a local `test_computed_value(value, expected)` that measures via iframe + getComputedStyle (needs layout), and their 69 cases were mis-routed through the standard-helper path as fake passes — fixtures deleted, cases moved to out-of-scope (+6). Regenerated: 5 fixtures gain expected values, 3 deleted. EF 227 -> 150, WPT 10648/10875 -> 10656/10806. Commit 2028ba1; pushed, CI green.
- 2026-12-21: **M5 color-mix-missing-components 227:** fixed color-mix(in srgb, oklch(0 none none), white) → color(srgb 0.5 0.5 0.5). cmToSRGBNoneAware (the none-aware sRGB conversion used by the color-mix sRGB path and the single-color path) had no .lch/.oklch case, so it fell through to default: return nil and the whole mix was "the evaluator does not handle"; added .lch/.oklch cases converting polar→cartesian→sRGB (ccLchToLab/ccOklchToOklab then ccLabToSrgb/ccOklabToSrgb) and returning a fully-determined none mask [false, false, false] — a positional mask would substitute the wrong channels, because a polar source's none chroma/hue does not map 1:1 onto srgb channels and L=0 already determines black; the only srgb-space lch/oklch mix in the fixture set is this case (the color-computed-none lch/oklch cases mix in hsl space, via hslComponentsForMix, untouched). WPT: 10648/10875 (was 10647); EF: 227 (was 228). Commit f8b43f2, check.sh green, pushed, CI green.

- 2026-12-21: **M5 powerless 228:** fixed 6 color-computed-powerless cases (`hwb(from hsl(from hwb(180 99.999% none) h s l) h w b)`, `hwb(from hsl(from hwb(180 none 99.999%) h s l) h w b)`, `color-mix(in hwb, hsl(from hwb(180 99.999% none) h s l))`, `color-mix(in hwb, hsl(from hwb(180 none 99.999%) h s l))`, `color-mix(in hwb, hsl(from hwb(180 none 99.999%) h s l), hwb(11 33 44))`, `color-mix(in hwb, hsl(from hwb(180 99.999% none) h s l), hwb(11 33 44))`). The `.hwb` branch of `sourceHSL` (for hwb() sources with none components) converted to HSL without checking for near-achromatic; added the check using `rcSourceIsNearAchromaticForPolarTarget` (1 - w - b < 0.000015 with none treated as 0); the lightness still converts. WPT: 10647/10875 (was 10641); EF: 228 (was 234). Commit `94953ec`, check.sh green, pushed. Remaining powerless: 2 (sub-cluster Z: 2 hsl-mix with lch/oklch sources).

- 2026-12-21: **M5 powerless 234:** fixed 3 hwb-mix near-achromatic cases (`color-mix(in hwb, hsl(180 0.001% 50%), hwb(11 33 44))`, `color-mix(in hwb, lch(20 0.0015 180), hwb(11 33 44))`, `color-mix(in hwb, oklch(0.8 0.000004 180), hwb(11 33 44))`). The hwb mix path's gray detection (w+b >= 1-1e-6) missed converted near-achromatic sources whose hwb whiteness+blackness fall just short of 100% after the round trip; extended the gray rule to also check rcSourceIsNearAchromaticForPolarTarget; also treat `none` whiteness/blackness as 0 in the .hwb branch (the spec default). WPT: 10641/10875 (was 10638); EF: 234 (was 237). Commit `f4a834e`, check.sh green, pushed. Remaining powerless: 8 (sub-cluster X: 4 nested hwb-from-hsl-from-hwb cases; sub-cluster Y: 2 hwb-mix with hsl-from-hwb sources; sub-cluster Z: 2 hsl-mix with lch/oklch sources).

- 2026-12-21: **M5 powerless 237/238:** fixed 1 cross-family color-mix case (`color-mix(in hsl, hwb(180 49.999% 50%), hsl(11 33 44))`). The `cmIsHuelessForPolarMix` function only checked `rcSourceIsNearAchromaticForPolarTarget`, which looks at `color.space == .hwb`. But all-numeric `hwb()` colors are stored as `.sRGB` (their serialization is `rgb()`), so that branch never sees them. Added a check for `rcHwbAuthoredSourceIsNearAchromatic`, which examines the authored components (`hwbSourceComponents`) instead of the space. WPT: 10638/10875 (was 10637); EF: 237 (was 238). Commit `46b02ef`, check.sh green, pushed. Remaining powerless: 11 (sub-cluster X: 4 nested hwb-from-hsl-from-hwb cases; sub-cluster Y: 5 two-color hwb-mix cases; sub-cluster Z: 2 two-color hsl-mix cases).

- 2026-12-21: near-achromatic hsl() saturation detection in relative colors: parseHSLish was collapsing near-achromatic hsl() colors to sRGB before rcHue could apply the near-achromatic tolerance, so hwb(from hsl(180 0.001% 50%) h w b) produced color(srgb ...) instead of hwb(none 50% 50%); the fix preserves .hsl form for hsl() colors with saturation below the tolerance (0.0000105), so rcHue can detect the near-achromatic source and return .none for the hue; the two color-computed-powerless cases (hwb(from hsl(180 0.001% 50%) h w b) and color-mix(in hwb, hsl(180 0.001% 50%))) now pass; EF 240 → 238 (2 fixed, 0 regressions); WPT 10635 → 10637/10875. check.sh green.

- 2026-12-21: calc-derived numbers in hsl/hwb percentage slots serialize with a percent sign: resolveKeywordNative substitutes s/l/w/b into a calc() as bare 0-100 numbers, so calc(s * 1000) evaluates to a .number, and serializePolar printed a .number without a percent sign in any position, so an hsl() that keeps its function form (a none component) printed its saturation slot as 0 instead of 0%; serializePolar now renders the components after the hue with a percent sign when they are numbers (the hue and the alpha are unchanged); the three calc(s * 1000) cases (hsl from an hwb/lch/oklch source) now pass; EF 243 → 240 (3 color-computed-powerless cases fixed, 0 regressions); WPT 10632 → 10635/10875. check.sh green.

- 2026-12-20: near-achromatic hwb-authored sources snap to hueless in hsl targets: an all-numeric hwb() is stored in sRGB (serialization rgb()) yet authored as hwb, carrying hue/whiteness/blackness in hwbSourceComponents, so rcSourceIsNearAchromaticForPolarTarget's .hwb branch never saw it; added rcHwbAuthoredSourceIsNearAchromatic (reads 1 - whiteness - blackness under the hwb bound) and wired it into sourceHSL (hsl target) and the single-color color-mix path, whose `space != .hwb || hwbSourceComponents == nil` guard already keeps a same-space hwb mix as Rule 1 pass-through, so hwb targets and hwb mixes are untouched; hsl(from hwb(180 49.999% 50%) h s l) and color-mix(in hsl, hwb(180 49.999% 50%)) now pass; the calc(s * 1000) variant snaps but still fails because the calc-derived saturation serializes as a bare number instead of a percentage; EF 245 → 243 (2 fixed, 0 regressions); WPT 10630 → 10632/10875. check.sh green.

- 2026-12-20: color-mix() calc() weights and zero-sum N-color mixing: parseColorMixColor now flags calc() weights so the percent range check rejects only literal percentages (Color 5 permits calc() weights outside 0-100%); when all weights are given and sum to zero or less the raw weights are kept; mixManyColors() folds pairwise (progress b/(a+b) when the combined weight is positive, else 0.5), so all-zero weights give the fold of midpoints; the negative calc weight (color-mix(in oklch, teal calc(-10%), olive 0%)) and all-zero-weights (color-mix(in srgb, red 0%, green 0%, blue 0%)) cases now pass; EF 247 → 245 (2 fixed, 0 regressions); WPT 10628 → 10630/10875.
- 2026-12-20: color-mix() in hwb gray-hue rule: the gray-hue borrow rule (an endpoint whose whiteness + blackness reaches 100% borrows the other endpoint's hue) also fired for an endpoint authored as hwb() in the same interpolation space, discarding its meaningful authored hue; the rule now exempts hwb-authored endpoints (space == .hwb or hwbSourceComponents != nil), so only a converted gray borrows a hue; the hwb(0 50.0 50.0) + blue mix in hwb now keeps the authored hue 0 and computes to color(srgb 0.75 0.25 0.75); EF 248 → 247 (1 color-computed-color-mix-function case fixed, 0 regressions); WPT 10627 → 10628/10875.
- 2026-12-20: color-mix() in hsl/hwb with `none` alpha on both endpoints: the result converted to an sRGB color() value, which cannot carry a missing alpha, so the `none` was silently dropped (the hsl case serialized color(srgb 0.56 0.56 0.24) instead of hsl(60 40% 40% / none)); the hsl and hwb paths now return in the interpolation space when both endpoint alphas are `none`, and the sRGB and fallback paths use the resolved resultAlpha instead of re-deriving it from the clamped alpha (alpha clamped to 0..1, so alpha == 1 ⇔ resultAlpha opaque — single-none-alpha and opaque mixes serialize exactly as before); added 5 unit tests — the hsl/hwb polar-form tests use binary-exact endpoints because the parser stores non-gray hsl() as sRGB and the 40% round trip carries float noise (the WPT fixture compares those fuzzily); EF 250 → 248 (2 fixed, 0 regressions); WPT 10625 → 10627/10875.
- 2026-12-20: color-mix() with hue `none` on both endpoints: mixColors bailed out (returned nil) when both endpoint hues were `none` even though the other components resolved, because the hue-interpolation guard required both hues; added a hue-`none` branch to the hsl and hwb paths that interpolates the remaining components with premultiplied alpha and serializes in the interpolation space with hue `none` (hsl: s/l; hwb: w/b, back to as-written percentages); the four mixed hsl↔hwb hue-none cases and the nested color-mix case (whose inner mix previously could not be evaluated, so the outer mix never ran) now pass; EF 255 → 250 (5 color-computed-color-mix-function cases fixed, 0 regressions); WPT 10620 → 10625/10875.
- 2026-12-19: hwb() relative-color `h` from an hwb source: rcHue (the hue resolver for hwb targets) returned none for an all-numeric hwb() source, because such a source is stored in sRGB — an overflow w+b becomes a gray and 8-bit rounding flattens near-grays — so its sRGB form loses the authored hue, and the near-gray tolerance then read it as achromatic and `h` resolved to none, serializing `hwb(from hwb(180 100% 25%) h w b)` as hwb(none 100% 25%) instead of color(srgb 0.8 0.8 0.8); rcHue now returns the authored hue from hwbSourceComponents (the hue, whiteness, and blackness the value stores — exactly what rcHWB reads for the `w`/`b` keywords) before the achromatic checks; EF 261 → 255 (6 color-computed-powerless cases fixed: the w+b=100/125% and near-gray w+b=125% families; color-computed-powerless.html 545/570 → 551/570); 0 regressions. check.sh green.
- 2026-12-19: color-mix() `longer hue` with an achromatic endpoint: when one endpoint of color-mix(in hsl/hwb longer hue, …) is achromatic (no hue), the mix borrowed the other endpoint's hue and assigned it straight to the result, bypassing interpolateHue, so the `longer` hue-interpolation method never applied and the result took the short-way hue; the hsl and hwb single-achromatic-endpoint branches now run the borrowed hue through interpolateHue with the target's hue method, so `longer` applies; EF 267 → 261 (6 color-computed-color-mix-function longer-hue cases fixed, 0 regressions); WPT 10608 → 10614/10875. check.sh green.
- 2026-12-19: rgbToHSL near-achromatic saturation guard: the two remaining out-of-gamut color-mix(in hsl, lch/oklch(100% 0 0), blue) cases were failing because the sRGB conversion of these achromatic lab-family colors produced a floating-point spread of d ≈ 4e-8 (max ≈ 1.00000003, min ≈ 0.99999999), and the saturation formula d/(2-max-min) divided by a near-zero or negative denominator, giving huge negative saturation values that corrupted the mix; added a tolerance check in rgbToHSL (if d < 1e-6, return saturation 0) so these convert cleanly to achromatic HSL; EF 269 → 267 (2 fixed, 0 regressions); WPT 10606 → 10608/10875.
- 2026-12-19: color-mix() near-achromatic hueless detection for polar (hsl/hwb) mixing: the two-color hsl/hwb mix and the single-color achromatic snap gated "borrow the other endpoint's hue" on an exact `saturation == 0` (or an exact zero chroma in the source's own space), so a near-achromatic lch/oklch source whose chroma sits just under the target's gray threshold kept its own (usually noise) hue instead of borrowing; added `cmIsHuelessForPolarMix` and `rcSourceIsNearAchromaticForPolarTarget` (per-space near-achromatic detection via the same `cmLabFamilyGrayChroma` thresholds used for the gray-out) and wired them into the two-color hsl-mix `hueless1`/`hueless2`, the single-color achromatic snap, and the relative-color hsl/hwb target paths; EF 280 → 269 (11 color-computed-powerless/color-mix cases fixed, 0 regressions — the two pre-existing `color-mix(in hsl, lch/oklch(100% 0 0), blue)` cases changed output but still fail and stay listed); WPT 10595 → 10606/10875.

- 2026-12-19: cmToSRGB/displayP3Linear fix: cmToSRGB (the color-mix sRGB fallback and the relative-color conversion path) returned nil for srgb-linear, display-p3-linear, a98-rgb, and prophoto-rgb sources, so the nested-function relative-color identity cases (color-mix in xyz over linear-space and wide-gamut sources; the nested xyz-d50/d65 round trips) failed to parse; the four source cases, ccSrgbToP3Linear, and the rcSRGBKeyword display-p3-linear target block landed; EF 290 → 280 (10 color-computed-relative-color cases fixed, 0 regressions — the stale committed reasons on the two calc(s * 1000) powerless cases had looked like a regression); WPT 10585 → 10595/10875. check.sh green.

- 2026-12-19: color-computed-powerless hsl/hwb exact-achromatic cross-space snap: a cross-space color-mix() with an exactly achromatic source targeting hsl/hwb snaps to polar form with hue none (hsl(none 0% L%) / hwb(none W% B%)); an all-numeric hwb() computes to sRGB while hwbSourceComponents records the hwb origin, so a same-space hwb source read `in hwb` has color.space == sRGB and would look cross-space — the snap is guarded by `space != .hwb || color.hwbSourceComponents == nil` to keep Rule-1 pass-through for hwb-authored sources; hsl sources keep space: .hsl (parseHSLish) so an `in hsl` same-space source needs no guard. EF 353 → 317 (36 color-computed-powerless cases fixed, 0 regressions); WPT 10522 → 10558/10875. check.sh green.

- 2026-12-18: color-computed-powerless lch/oklch cross-family achromatic snap: rcSpaceComponent's gray gate used isAchromaticSource (an exact zero in the source's own space), so a near-achromatic cross-family source whose chroma converts under the target's threshold kept a hair of chroma instead of snapping; the gate now uses rcSourceIsGrayForTarget (exact zero, or converted chroma under the target's per-space cmLabFamilyGrayChroma), so hsl(180 0.001% 50%), oklch(0.2 0.000004 180), lch(20 0.0015 180), and a near-gray display-p3 source read as lch/oklch snap to chroma 0 + hue none (the calc(c * 1000) reads see the masked c = 0); same-space pass-through is untouched; EF 368 → 353 (15 color-computed-powerless cases fixed, 0 regressions); WPT 10507 → 10522/10875. check.sh green.

- 2026-12-18: color-mix() achromatic gray-out: the near-achromatic boundary is per-space, not a single CIE-Lab chroma threshold, so the gray-out is derived per space with `cmLabFamilyGrayChroma` (oklch 0.0000044423, lab/lch `cmGrayChromaEpsilon` 1e-4) and the relative-color gray-out path extended to lch/oklch; a converted color with `none` chroma is indeterminate, not a known gray, so its hue is no longer masked; EF 375 → 368 (7 color-computed-powerless cases fixed, 0 regressions); WPT 10500 → 10507/10875.

- 2026-12-18: alpha-clamp fix: the hsl and hwb parsers passed the alpha component straight through to CSSColor, so an out-of-range alpha such as hsl(-300, 100%, 37.5%, 12) serialized as rgba(191, 191, 0, 12) instead of the opaque rgb(191, 191, 0) that CSS Color 4 requires; CSSColor.init now clamps alpha (the rgb, color(), relative-color, and color-mix paths already clamped), and testHSLAndHWBClampAlpha covers hsl and hwb alpha above one, below zero, and in percentage form; EF 377 → 375 (2 color-computed-hsl alpha cases fixed, 0 regressions); WPT 10498 → 10500/10875. check.sh green.

- 2026-12-18: numberText double-sign fix: numberText prefixed an explicit sign onto an already-negative value while serializing calc()/min() arguments ('--0.4'), corrupting the argument text so the evaluator returned nil and four opacity value_computed cases failed; the sign is now emitted only for non-negative values; added testNumberTextDoesNotDoubleSign to ValueMathTests; EF 381 → 377 (4 opacity calc/min cases fixed, 0 regressions); WPT 10494 → 10498/10875. check.sh green.

- 2026-12-18: STATUS.md analysis only — broke the 120 powerless failures down by (target, source) space: one root cause, near-achromatic sources snap to chroma/sat 0 + hue none under a per-space tolerance, and hue-none interpolates as "take the other endpoint". The 69 color-mix failures are the same snap, not a separate mix-math bug — `mixLabFamily` snaps the hue for a near-gray source but interpolates chroma as-is, never zeroing an achromatic endpoint. No code or EF change.

- 2026-12-18: STATUS.md planning note only — recorded the powerless single-CIE-Lab-chroma-threshold refutation (probe-verified: the achromatic lch boundary Lab chroma 0.0015 exceeds the chromatic hsl boundary 0.00112, so the classes overlap) and the per-space tolerance plan; no code or EF change.

- 2026-12-18: opacity value_valid alpha-value routing (WPTConformanceTests.parsesValue): opacity value_valid cases that were not bare numbers or percentages fell through to parseColor, which rejected calc()/min()/max()/clamp() and scientific-notation numbers and percentages; opacity now also tries parseValue and accepts a number, percentage, or calc/min/max/clamp result (isAlphaValue), while value_invalid still checks parseColor so auto/10px/0 1/1. stay rejected; EF 405 → 381 (24 opacity-valid fixed, 0 regressions); WPT 10470 → 10494/10875. check.sh green.

- 2026-12-17: color-computed-powerless, single-arg color-mix() serialization: a single fully-numeric color mixed in srgb/hsl/hwb now serializes as gamma-encoded sRGB float `color(srgb r g b)` (matching the browser's computed-value serialization, instead of echoing the source function or an 8-bit rgb()); a single lab-family color whose converted chroma falls under the target-space achromatic threshold (lch ≈0.001505, oklch ≈0.00000405) now grays fully — chroma=0 and hue=none, instead of masking only the hue and leaving a hair of chroma; EF 459 → 405 (54 fixed, 0 regressions); WPT 10416 → 10470/10875. check.sh green.

- 2026-12-17: color-computed-none, all 179 fixtures: color-mix() endpoints and single colors substitute `none` per component for every target family (Color 5 §color-mix): an all-`none` source collapses to the other endpoint; hsl/hwb targets resolve lab-family and none-bearing hsl/hwb sources through rcLabFamilyTargetNone/rcHWBTargetNone (polar form when any component is `none`, else color(srgb)); lab-family targets resolve hsl/hwb sources with `none` per component by zero-filling through sRGB; the interpolation-time gray-hue rule no longer masks a converted hue when the chroma is `none` — a `none` chroma is indeterminate, not a known gray, so hwb(180 none none) keeps its converted hue (a same-space lab-family source keeps its authored hue, a cross-space conversion masks it, and an achromatic zero fill masks the hue in all cases); EF 638 → 459 (179 fixed, 0 regressions); WPT 10237 → 10416/10875.

- 2026-12-17: hwb() relative-color targets from none-bearing cross-space sources: rcHue/rcHWB collapsed such sources to color(component.none) because they fell through to cmToSRGB, which returns nil for none-bearing sources; added rcHWBTargetNone (per-component masks like rcLabFamilyTargetNone; w/b zero-fill through sRGB at float precision), and the hwb rc result path passes round8: false so tiny out-of-gamut channels keep their sign (the 8-bit rounding quantized them to zero and broke the WPT fuzzy skeleton comparison); updated the unit expectations that had encoded the old rounding — the two alpha-clamp cases now assert the exact float values the WPT expects and the calc() keyword cases compare components at 1e-9 accuracy (the spec formula lands one channel one ULP off; the WPT asserts these fuzzily); EF 667 → 638 (29 fixed, 0 regressions); WPT 10208 → 10237/10875.

- 2026-12-13: color-mix() lab-family none-aware conversion (ColorConvert.swift `ccLabToOklab`/`ccOklabToLab`, ColorMix.swift `cmLabFamilyComponentsInSpace` + mix/single paths) + EF regen; EF 1368 → 1264 (104 fixed, 0 regressions); WPT 9507 → 9611/10875.
- 2026-12-13: color-mix() into srgb none-aware conversion (ColorMix.swift `cmToSRGBNoneAware` + Color.swift mix/single paths) + 7 unit tests; EF 1425 → 1368 (57 fixed, 0 regressions); WPT 9450 → 9507/10875.
- 2026-12-13: `docs/FAILURES.md`: prioritized fix plan for the remaining 1425 EF lines — cluster sizes (color-computed-none 505, powerless 379, relative-color 149, color-mix 58), root causes, and the derived HWB→HSL `none` math. Docs only; WPT unchanged at 9450/10875.
- 2026-12-13: `1d94e96`: wide-gamut relative-color r/g/b sources convert to sRGB (Color.swift) + 2 unit tests; EF 1446 → 1425 (21 fixed, 0 regressions); WPT 9429 → 9450/10875. check.sh green.
- 2026-12-13: `214c44b`: display-p3 and xyz-d50 conversions to and from sRGB (ColorConvert.swift) + 5 fixture-verified unit tests; not wired yet, WPT unchanged at 9429/10875.
- 2026-12-13: `e6a83ee`: hsl()/hwb() from non-hsl sources convert through sRGB (cmToSRGB); achromatic sources serialize hue as none. EF 1474 → 1446 (28 fixed, 0 regressions). WPT 9401 → 9429/10875.
- 2026-12-13: `f8bbf12`: relative-color resolves components in the target space (lab/lch/oklab/oklch/hwb families), preserves `none` across spaces, fixes the Optional.none-vs-ColorComponent.none bug. EF 1771 → 1474 (297 fixed, 0 regressions). WPT 9401/10875.
- 2026-12-13: `6a98328`: achromatic hsl() kept in HSL form so its hue survives; the r/g/b component reads and the `in hsl` color-mix hue rule fixed for HSL sources. EF 1777 → 1771 (six `color-mix(in hsl, …)` cases fixed, no regressions).
- 2026-12-13: `eb66b79`: color-mix substitutes a `none` component from the other color within a shared space (ColorMix.swift `cmSubstituteNoneComponents`, wired into `mixColors`). WPT 9085 → 9098/10875 (+13). EF 1790 → 1777 lines.
- 2026-12-13: `0fd8385`: premultiplied-alpha interpolation for hsl/hwb color-mix. WPT 9050 → 9080/10875 (+30). EF 1825 → 1795 lines.
- 2026-12-13: `e50b9ea`: lab-family color-mix with premultiplied-alpha interpolation (ColorMix.swift, Color.swift changes, EF regen). WPT 8657 → 9050/10875 (+393). CI green.
- 2026-12-12: `6984b2d`: lab()/lch()/oklab()/oklch() serialize in function form (isColorNotation flag + serializeLabLike), +3 unit tests; WPT 8568 -> 8657/10875 (+89). check.sh green.
- 2026-12-12: CSS Color 4 conversion layer ColorConvert.swift (§19 matrices) + 11 unit tests; not wired into mixColors() yet, so WPT unchanged at 8568/10875.
- 2026-12-12: gated docs/PERF.md recording behind RECORD_PERF; ordinary swift test runs no longer dirty the tracked perf file (ScalingTests gate test added).
- 2026-12-12: native hwb-space color-mix path + hue-weight fix (EF -55, +1 near-gray regression): WPT total 8568/10875.
- 2026-12-12: `8512eb5`: hwb() keeps its components when any is none, bare-number wh/bl as percentages (EF -20): WPT total 8513/10875.
- 2026-12-12: `9ade052`: hsl() keeps its form when any component is none (EF -3): WPT total 8493/10875.
- 2026-12-12: `sourceComponent` range detection keyed on `isColorFunction` (EF -20): WPT total 8490/10875.
- 2026-12-12: bare-number scaling in relative-color components fixed (EF -23):
  WPT total 8470/10875.
- 2026-12-12: WPT fuzzy comparison rewrite (WPTFuzzyCompare.swift) + EF dump
  feature; WPT total 8447/10875.
- 2026-12-12: srgbChannels color() percentage range (9a96f74): a color()-form
  percentage is a [0, 1] fraction (200% = 2.0), not 0-255. WPT 8039/10875.
- 2026-12-12: color-mix calc weight with spaces (005b556), light-dark()
  (cf7e668), color(from ...) calc components (a9b8aa7), alpha() none alpha and
  calc alpha (061a515).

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

## Starting pass counts (M0)

- Vendored sources: web-platform-tests @ `1fdcb979`, css-parsing-tests @
  `203ce36b`, licenses confirmed and vendored with the fixtures.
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
## Push log (moved from STATUS.md, 2026-12-17)

- 2026-12-17: hue fix for the lab-family-target `none` masks: a missing chroma alone does not mask the target hue — hwb(180, none, none) zero-fills to hsl(180, 100%, 50%) (saturated cyan, not a gray), so lch/oklch(from hwb(180 none none) l c h) keeps its computed hue; the hue is masked only by a none source hue or an achromatic zero fill (which already covers hsl(180, none, 50%)); dropped chromaNone from the hue condition in rcLabFamilyTargetNone; unit test extended (RED: 2 hue cases); EF 669 → 667 (2 fixed, 0 regressions); WPT 10206 → 10208/10875. check.sh green.

- 2026-12-17: per-component `none` masks for lab-family relative-color targets (Color 4 §none; Color 5 §relative-color): rcSpaceComponent collapsed any `none` source component to an all-`none` result for cross-space lab-family targets, but the WPT fixtures show each `none` masks only the target components it feeds — a lab-family source converts directly through cmLabFamilyComponentsInSpace (color-mix's helper; L follows L, a cross-shape conversion carries the chroma pair together, a converted polar hue is `none` when its chroma is gray), and an hsl()/hwb() source converts through sRGB at float precision with `none` read as 0 (rcLabFamilyTargetNone + rcZeroFilledViaSRGB; hwb w/b via hwbPercentComponent, whose none-to-0 mapping is the zero fill); hwb() lightness is whiteness+blackness together, hsl() lightness is its L, and an achromatic zero-filled source masks the target hue; unit test testRelativeColorLabFamilyTargetNoneMasksPerComponent (RED first: 13 of 17 cases collapsed to all-none); EF 729 → 669 (60 fixed, 0 regressions); WPT 10146 → 10206/10875. check.sh green.

- 2026-12-17: prophoto-rgb relative-color conversions (Color 4 §relative-color): prophoto-rgb sources had no conversion path in rcSRGBKeyword (it returned the source components unchanged) and prophoto-rgb was not a relative-color target at all; ColorConvert now has ccSrgbToProPhoto/ccProPhotoToSrgb, built from the published ProPhoto matrix (lin prophoto ↔ XYZ D50) and its numeric inverse, routed through the Bradford-adapted sRGB ↔ XYZ path with prophoto-rgb's unclamped, sign-preserving power-1.8 transfer (reproduces the WPT fixtures to ~5e-5, well under the 0.01 fuzz); rcSRGBKeyword routes prophoto sources into the sRGB, srgb-linear, and a98-rgb target blocks and gains a full prophoto-rgb target block covering every source space; unit tests testProPhotoFixtureValues, testProPhotoSrgbRoundTrip, testProPhotoWhiteMapsToSrgbWhite, testProPhotoExtendedNegativeRoundTrip; EF 731 → 729 (2 fixed, 0 regressions); WPT 10144 → 10146/10875. check.sh green.

- 2026-12-16: srgb-linear and a98-rgb relative-color targets (Color 4 §relative-color): rcSRGBKeyword had no conversion path for either target and fell through to returning the source components unchanged, so color(from color(srgb 0.25 0.5 0.75) srgb-linear/a98-rgb ...) and the a98 → sRGB direction were wrong; ColorConvert now has the per-channel sRGB transfer helpers (srgb-linear is sRGB with the transfer function removed), the display-p3-linear → sRGB path, and the a98-rgb conversion matrices derived from its primaries plus its unclamped, sign-preserving 563/256 power transfer, and rcSRGBKeyword routes every source space (sRGB, display-p3, display-p3-linear, rec2020, a98, srgb-linear, XYZ, and the lab family) into the new srgb-linear and a98-rgb target blocks; unit tests testA98FixtureValues, testA98SrgbRoundTrip, testA98ExtendedNegativeRoundTrip, testSrgbLinearFixtureValues, and testSrgbLinearRoundTrip; EF 734 → 731 (3 fixed, 0 regressions); WPT 10141 → 10144/10875. check.sh green.

- 2026-12-16: hsl() relative-color targets from lab-family sources with per-component `none` (Color 4 §relative-color): sourceHSLLabFamilyNone zeroed the source's missing components and converted through sRGB, but an out-of-gamut result with negative max+min made rgbToHSL return a negative saturation and a non-complemented hue, so the hsl() serialization was 180 degrees off and sign-flipped versus the browsers; it now canonicalizes that form by folding the sign into the hue — (h, -s) denotes the same color as (h+180, s), and hslToSRGB is invariant under the swap, so the color(srgb) round-trip is unaffected — fixing all 22 hsl-from-lab-family `none` cases (the 6 all-none controls already passed); unit test testRelativeColorHSLSourceLabFamilyNonePropagation (RED first: 12 collapses to hsl(none none none), then 2 hue/sign mismatches); EF 756 → 734 (22 fixed, 0 regressions); WPT 10119 → 10141/10875. check.sh green.

- 2026-12-16: hwb() endpoints in color-mix(in hsl) substitute per-component `none` (Color 5 §color-mix): hslComponentsForMix read a source's HSL components for the in-hsl mix but routed non-hsl sources through the none-unaware sRGB conversion, which collapsed an hwb() endpoint's `none` components and lost its `none` hue; it now routes .hwb sources through cmHWBToHSLComponents, which preserves `none` per component, so the in-hsl mix substitutes them correctly; unit test testColorMixHwbNoneIntoHslSubstitutesHue; EF 763 → 756 (7 fixed, 6 re-annotated, 0 regressions); WPT 10112 → 10119/10875. check.sh green.

- 2026-12-16: hwb() sources in relative-color read h/s/l per-component (Color 4 §relative-color): sourceHSL converted every non-hsl source through cmToSRGB, which has no hwb case, so an hwb() source carrying a `none` component — kept in the hwb form because sRGB cannot carry a `none` — collapsed to hsl(none none none); it now converts hwb sources through cmHWBToHSLComponents, so a `none` stays `none` and the numeric components convert exactly (hsl(from hwb(none 25% 25%) h s l) → hsl(none 50% 50%)); unit test testRelativeColorHslFromHwbNoneSourceConvertsPerComponent; EF 769 → 763 (6 fixed, 0 regressions); WPT 10106 → 10112/10875. check.sh green.

- 2026-12-16: hsl() endpoints in color-mix() substitute per-component `none` (Color 5 §color-mix): the hsl mix branch read components with hslComponents, which returned nil for any `none` component and bailed the whole mix to sRGB, so `color-mix(in hsl, hsl(none ...), ...)` cases failed; it now reads them with hslComponentsForMix (preserving `none`), substitutes each `none` from the other endpoint per component, short-circuits an all-`none` pair to hsl(none none none), and otherwise mixes the authored hsl components through the same premultiplied-alpha interpolation and gray-hue-borrow logic as before (the .hwb branch already did this); unit test testColorMixHslNoneSubstitutedPerComponent; EF 788 → 769 (19 fixed: color-computed-none 7, color-computed-color-mix-function 11, color-computed-relative-color 1; 0 regressions); WPT 10087 → 10106/10875. check.sh green.

- 2026-12-16: RGB-family achromatic relative-color sources (Color 4 §13.4): isAchromaticSource() now returns true for an sRGB, sRGB-linear, display-P3, display-P3-linear, a98, proPhoto, or rec2020 source whose three channels are exactly equal (any gray, black, and white included), so its hue keyword resolves to `none` and its chroma to `0` like the hsl()/lch()/lab() achromatic cases; the comparison is exact channel equality in the source space (no sRGB round trip, so float noise cannot invent a hue), and a `none` channel keeps the source chromatic; unit test testRelativeColorRGBFamilyAchromaticSourceHasNoHue; EF 810 → 788 (22 fixed, 0 regressions); WPT 10065 → 10087/10875. check.sh green.

- 2026-12-16: achromatic relative-color sources resolve hue to `none` and chroma to `0` (Color 4 §13.4): an hsl() source with zero saturation or black/white lightness, an lch()/oklch() source with zero chroma, and a lab()/oklab() source with zero a and b have no hue or chroma to read, but the sRGB round trip turned them into nearly-gray colors whose float-noise saturation hid the zero — rcHue() now snaps an achromatic source's hue to none before the round trip, rcSpaceComponent() resolves a cross-space achromatic source's c keyword to 0 and h to none for polar targets (same-space sources keep their stored components), and sourceHSL() returns [none, 0%, l] for achromatic lab-family sources; the check is on exact zeros only (hsl(180 0.001% 50%) keeps its hue); unit test testRelativeColorAchromaticSourceHasNoHueOrChroma; EF 852 → 810 (39 fixed, 0 regressions); WPT 10026 → 10065/10875. check.sh green.

- 2026-12-16: 87d9dc0: hwb() relative-color w/b keywords read the source components as written — rcHWB() only read the authored [h, w, b] for a .hwb-space source, but an all-numeric hwb() is stored as sRGB with the components in hwbSourceComponents, so w/b fell through to the sRGB round trip (overflow w + b became a gray, 8-bit rounding destroyed near-gray precision); read hwbSourceComponents first, the same way color-mix() does; unit test testRelativeColorHwbKeywordsReadSourceComponentsAsWritten; EF 852 → 849 (3 fixed, 0 regressions); WPT 10023 → 10026/10875. check.sh green.

- 2026-12-16: c9c6c1d: hwb() endpoints in color-mix() mix from their authored components (Color 5 §color-mix): numeric hwb() stores its hue/w/b in hwbSourceComponents (the .sRGB storage is untouched, so serialization and testHWBComponents are unchanged), cmSubstituteNoneComponents preserves the field when it rebuilds a color, and the hwb mix branch reads components as written, substitutes a none component from the other endpoint per component, returns hwb(none none none) when both endpoints are all-none, and converts the mixed components with round8: false so the result keeps float precision (the hwb() serializer rounds, the color() serializer does not); the gray-hue rule and hue interpolation are unchanged; unit tests testColorMixHwbSourceMixesInAuthoredComponents + testColorMixHwbNoneSubstitutedPerComponent; EF 883 → 852 (31 fixed, 0 regressions); WPT 9992 → 10023/10875. check.sh green.

- 2026-12-16: lab-family target keywords in calc() read the target space (Color 5 §relative-color): resolveKeywordNative resolves a lab-family target's l/lightness, a/b, c/chroma, and h/hue against the source converted into the target space (rcSpaceComponent), mirroring the WPT-pinned non-calc resolveComponent — so `oklch(from green pow(l, 1) c h)` gets green's oklch L 0.519752 instead of its HSL lightness (25.098, clamped to 1 by the oklch target), `lch(from blue calc((49.44 - l) * infinity) 0 0)` gets blue's lch L, and `oklch(from lch(20 0.01 180) l calc(c * 1000) h)` converts through; the alpha check now only sees non-lab-family targets, so `a` is the a* channel in every position for them; unit test testRelativeColorTargetSpaceKeywordsInMathFunctions (RED first: calc path returned oklch(1 ...), direct path oklch(0.51975183 ...)); EF 886 → 883 (3 fixed, 0 regressions; 14 powerless calc(c * 1000) entries re-annotated — c now resolves in the target space, still failing on c/h); WPT 9989 → 9992/10875.

- 2026-12-16: relative-color math-function components on both evaluation paths (Color 5 §relative-color, Values 4 §10): the color parser accepts any math function as a relative-color component (isMathFunctionComponent routes it through resolveCalcComponent wrapped as calc(), so the calc evaluator does the work; a none bound is ±infinity); the value evaluator's numeric-expression validator accepts the component keywords (r, g, b, a, h, s, l, c, w) as operands, and evaluateFunction falls back to the color parser for functions it does not compute, so `rgb(from red clamp(r, 30, 300) g b)` evaluates to `color(srgb 1 0 0)` through parseValue/evaluateValue (the css-values fixtures' path); unit tests testRelativeColorMathFunctionComponents + testRelativeColorThroughValueEvaluator; EF 895 → 886 (9 fixed, 0 regressions; the oklch pow case re-annotated — it now parses and evaluates, failing on the keyword-resolution scale bug instead); WPT 9980 → 9989/10875.

## Push log (moved from STATUS.md, 2026-12-16)

- 2026-12-15: negative hue angle sign (Color 4): splitDimension skipped a leading + or - without recording it, so a negative dimension parsed as its absolute value — a relative-color hue of -400deg computed a hue of 40deg instead of 320deg (Color 4 positive modulo); keeping the sign as part of the parsed digits keeps negative dimensions negative for every caller; unit test testRelativeColorNegativeAngleDimension; EF 897 → 895 (2 fixed, 0 regressions); WPT 9978 → 9980/10875.
- 2026-12-15: hwb()'s calc() w/b keywords (Color 4 §8.4.9): resolveCalcComponent's substitution list gains whiteness, blackness, and w; resolveKeywordNative resolves an hwb target's w/b as whiteness/blackness (rcHWB) serialized as bare 0-100 numbers — the hwb() scale where a bare number is a percentage — so calc(w + 1) and calc((w / 100) * 100%) work in the source's native scale; for other target spaces w/whiteness/blackness stay unsubstituted (invalid, as in the browser) and "b" remains the sRGB blue channel; unit test testRelativeColorHWBCalcKeywords; EF 901 → 897 (4 fixed, 0 regressions); WPT 9974 → 9978/10875.
- 2026-12-15: relative-color `none` alpha keeps functional notation (Color 4 §8.5): an hsl(from ...)/hwb(from ...) result with a `none` alpha (or any `none` component) stays in hsl()/hwb() form instead of collapsing to color(srgb ...) — parseRelativeColorFunction's hsl/hwb target branches consult relativeColorKeepsPolarNotation (components + alpha), and plainHSLToSRGBColor returns nil for a `none` alpha so serialization falls through to serializePolar; unit test testRelativeColorNoneAlphaKeepsFunctionalNotation; EF 905 → 901 (4 fixed, 0 regressions; 2 hwb b-precision entries re-annotated — now failing as hwb(120 20% 49.8% / none), pending the HWB round-trip cluster); WPT 9970 → 9974/10875.
- 2026-12-15: calc() unit arithmetic (Values 4 §10.2): `+`/`-` between different angle units convert both to degrees (90deg + pi*0.5rad = 180deg, 0.25turn + 100grad = 180deg); `/` cancels angle/angle and same-unit dimension/dimension to a unitless number (50rad / (50deg * (180/pi)) = 1), dimension/number keeps the unit, number/dimension and dimension*dimension are invalid; unit tests testAngleAdditionAcrossUnits + testAngleDivisionCancelsUnits + testRelativeColorCalcAngleArithmetic; EF 908 → 905 (3 fixed, 0 regressions; 7 using-font-relative-units entries re-annotated — 1em/1px is now a unitless 16, still failing on the page's 10px font-size context); WPT 9967 → 9970/10875.
- 2026-12-15: relative-color alpha position (Color 5 §relative-color): a component keyword in the alpha position clamps its raw value on its native serialization scale to [0, 1] as a plain number — rawAlphaScale reads rgb()/named channels as stored (0-255), color() channels as stored ([0, 1]), percentages as their numeric value, hues in degrees — so `rgb(from rebeccapurple r r r / r)` is opaque (r = 102 → 1) and `hsl(from ... / s)` is opaque (s = 50% → 1); `alpha` in a component position resolves to the [0, 1] scale via alphaAsUnitRange (a percentage alpha becomes 0-1); lab/oklab targets read `a` in the alpha position as the a* channel (a* = 20 clamps to 1, a* = 0.2 stays 0.2); unit tests testRelativeColorAlphaKeywordInComponentPosition + testRelativeColorAlphaPositionComponentKeywordClamps; EF 923 → 908 (15 fixed, 0 regressions); WPT 9952 → 9967/10875. check.sh green.
- 2026-12-15: lab-family relative-color results now clamp and normalize their components (Color 5 §relative-color): lightness to [0,100] (lab/lch) or [0,1] (oklab/oklch), chroma to [0,∞), and the hue to [0,360); the a/b channels of lab()/oklab() are not clamped. normalizeLabFamilyComponents is applied to the resolved result in parseRelativeNotation, so keyword- and literal-component forms both clamp; unit test testRelativeColorLabFamilyClampsAndNormalizes. EF 944 → 923 (21 fixed, 0 regressions); WPT 9931 → 9952/10875.
- 2026-12-15: b37c2f8: two related lab-family fixes: percentage components resolve against each component's own reference range (lab a/b: 125, lch c: 150, oklab/oklch a/b/c: 0.4, polar hue: 360) instead of one lightness range — added labLikePercentRange and routed serializeLabLike, cmNumericTriple, cmNumericTripleOrZero, and cmResolve through it, applied as `v * range / 100` to avoid an IEEE 754 artifact (-20% chroma was 0.08000000000000002, not 0.08); and in a relative-color calc() over a lab/oklab source the `a` keyword is the a* component, not alpha (Color 5) — resolveKeywordNative now takes isAlpha so `a` stays alpha in the alpha position and for non-lab sources; unit tests testRelativeColorPercentageChromaInversion, testLabFamilyPercentageSerialization, testRelativeColorCalcAKeywordIsAChannel; EF 955 → 944 (11 fixed, 0 regressions); WPT 9920 → 9931/10875. check.sh green.
- 2026-12-15: c272e70: parseMathFunction matched `.delim(",")` for argument separators, but the tokenizer emits a dedicated `.comma` token, so every multi-argument math call (pow, hypot, mod, rem, min, max, clamp, atan2, and two-argument log) failed to parse; match `.comma` instead. Add ValueMathTests (13 tests: the whole math family, pi/e, unit handling, NaN/infinity contracts, invalid arguments) — they failed on the multi-argument forms before the fix. EF 957 → 955 (2 fixed: sin(clamp(0, l, 50)) and the min/max NaN/infinity width case; 3 entries re-annotated with new failure reasons — percentage-chroma inversion and angle-unit cancellation, now separate bugs); WPT 9918 → 9920/10875.
- 2026-12-15: 284a59f: calc() evaluates the full Values 4 math family — sin, cos, and tan take a number (radians) or any angle unit and return a unitless number; asin, acos, atan, and atan2 return degrees; pow, exp, log (natural or log(value, base)), hypot, mod (floored), rem (truncating), min, max, and clamp keep the chosen argument's unit; pi and e constants; a calc() result with an angle unit resolves as degrees in color components; EF 972 → 957 (15 fixed: 14 relative-color trig/pi/log/angle cases + calc(log(0)) opacity, 0 regressions); WPT 9903 → 9918/10875. check.sh green.
- 2026-12-15: 3f7a5ae: single-arg color-mix in a lab-family space (lch/oklch/lab/oklab) converts a fully-numeric source to the mix space — a lab-family source converts through the direct lab matrices and any other source through sRGB — applying the gray-hue rule to a derived polar component so a near-gray result serializes hue none; a same-space source keeps its authored components; EF 1028 → 972 (56 color-computed-powerless fixed, 0 regressions); WPT 9847 → 9903/10875. check.sh green.
- 2026-12-15: 2229211: rec2020 ↔ sRGB conversion (both directions) — rec2020 forward and reverse via a BT.1886 gamma 2.4 sign-preserving transfer chained through rec2020 ↔ XYZ-D65 and XYZ-D65 ↔ sRGB exact-fraction matrices (ccLin2020, ccGam2020, ccRec2020ToLinXyzD65, ccLinXyzD65ToRec2020, ccSrgbToRec2020, and ccRec2020ToSrgb); wired into the sRGB target component switch, rcSRGBKeyword (rec2020 target and source branches), and color-mix cmToSRGB; unit tests testRec2020FixtureValues, testRec2020SrgbRoundTrip, and testRec2020ExtendedNegativeRoundTrip; EF 1033 → 1028 (5 fixed: rec2020→srgb, srgb→rec2020, two nested xyz round-trips, and a color-mix in xyz, 0 regressions); WPT 9842 → 9847/10875. check.sh green.
- 2026-12-14: 3c94c70: parseAlpha accepts the `none` keyword so a `none` alpha parses in any color function's modern space-separated syntax (rgb/hsl/hwb ... / none), unblocking color-mix() and relative-color() sources written with a `none` alpha; the legacy comma rgb()/rgba()/hsl()/hsla() paths reject a `none` alpha (WPT color-invalid-rgb and color-invalid-hsl pin those as parse errors); unit tests testNoneAlphaParses + testColorMixSingleNoneAlpha; EF 1041 → 1033 (8 fixed: 4 single-`none`-alpha color-mix + 4 all-`none` relative-color, 0 regressions; 4 both-`none`-alpha / `none`-source cases re-annotated, still failing pending the none-aware mixColors work); WPT 9834 → 9842/10875. check.sh green.

## Push log (moved from STATUS.md, 2026-12-15)

- 2026-12-14: lab-family relative-color sources (lab/lch/oklab/oklch) now convert to gamma-encoded sRGB when an r/g/b keyword resolves them (rcSRGBKeyword gained the lab-family cases; new rcLabFamilySRGBComponent normalizes percentages per space and keeps the none-at-position rule); before, the raw L/a/b passed through as r/g/b; unit test testRelativeColorLabFamilySourceConvertsToSRGB (8 fixture cases + all-none control); EF 1180 → 1168 (12 fixed: 8 relative-color-out-of-gamut + 4 color-computed-relative-color, 0 regressions); WPT 9695 → 9707/10875. check.sh green.
- 2026-12-14: hwb() double-rounding fix in hwbToSRGB: the pure-hue triangle (HSL(H, 100%, 50%)) is computed unrounded instead of via the 8-bit-rounded hslToSRGB output (hsl 90 is rgb(127.5, 255, 0); rounding before the mix gave 192 instead of 191); unit test testHWBMixDoesNotDoubleRound (6 cases); EF 1184 → 1180 (4 fixed: color-computed-hwb, 0 regressions — one relative-color entry only re-annotated, still failing on its alpha bug); WPT 9691 → 9695/10875. check.sh green.
- 2026-12-14: color() syntax rules in parseColorFunction: top-level commas rejected (Color 4: "Using commas inside this function is an error"; commas nested in calc()/clamp() stay legal) and lab-family spaces (lab/oklab/lch/oklch) restricted to number/none components in color() notation (rgb-family keeps mixed %/number); unit test testColorFunctionSyntaxRules (8 cases); EF 1187 → 1184 (3 fixed: color-invalid-lab 2 + color-invalid-color-function 1, 0 regressions); WPT 9688 → 9691/10875. check.sh green.
- 2026-12-14: relative-color angle validity in isRelativeComponentValid: angles (deg/grad/rad/turn) only in hue positions of hue families (hsl/hwb index 0, lch/oklch index 2); never valid in rgb()/lab()/oklab() targets; unit test testRelativeColorAngleRules (12 cases); EF 1193 → 1187 (6 color-invalid-relative-color fixed, 0 regressions); WPT 9682 → 9688/10875. check.sh green.
- 2026-12-14: legacy comma hsl()/hsla() grammar in parseHSLish: saturation and lightness must be percentages (bare number or `none` rejected; modern space syntax unchanged); unit test testLegacyHslSyntaxRules (11 cases); EF 1199 → 1193 (6 fixed, 0 regressions); WPT 9676 → 9682/10875. check.sh green.
- 2026-12-14: legacy comma rgb()/rgba() grammar rules in parseRGBish: reject the `none` keyword and mixed number/percentage components (alpha exempt from uniformity); unit test testLegacyRgbSyntaxRules (12 cases); EF 1207 → 1199 (8 fixed: 6 color-invalid-rgb + 2 color-invalid, 0 regressions); WPT 9668 → 9676/10875. check.sh green.
- 2026-12-14: strip CSS comments in parseColor (cssStripComments) so `/* … */` doesn't break color parsing; unit test testCommentsDoNotAffectColorParsing (3 cases); EF 1209 → 1207 (2 fixed, 0 regressions); WPT 9666 → 9668/10875. check.sh green.
- 2026-12-14: `calc()` ±infinity/NaN components clamp in rgb()/rgba()/color()/lab-family parses (stripTrailingUnit + parseAlpha) + 2 unit tests; EF 1232 → 1209 (23 fixed, 0 regressions); WPT 9643 → 9666/10875. check.sh green.
- 2026-12-14: color-mix() single all-`none` color yields the mix space with all-`none` (Color.swift single-color mix path) + 2 unit tests; EF 1257 → 1232 (25 fixed, 0 regressions); WPT 9618 → 9643/10875. check.sh green.
- 2026-12-14: color-mix() single hwb() source into hsl (ColorMix.swift `cmHWBToHSLComponents` + Color.swift single-color mix path) + 3 unit tests; EF 1264 → 1257 (7 fixed, 0 regressions); WPT 9611 → 9618/10875. check.sh green.
- 2026-12-14: be6d35f (two fixes in one commit): relative-color xyz x/y/z keyword resolution (rcXYZComponent: same-space passthrough, otherwise sRGB → XYZ matrix per target white point; componentsIndexForKeyword extended) + srgbComponents notation detection (isColorFunction || v <= 1 replaces the v > 1 heuristic that mangled out-of-gamut [0,1] components). EF 1092 → 1072 (20 fixed: 16 xyz x/y/z + 4 srgb/rgb-inner sRGB round-trips, 0 regressions); WPT 9783 → 9803/10875. check.sh green.
- 2026-12-14: wide-gamut color() sources (display-p3, xyz, xyz-d50, xyz-d65) convert to gamma-encoded sRGB wherever sRGB channels are needed: cmToSRGB gained the wide-gamut cases (ccP3ToSrgb/ccXyzD65ToSrgb/ccXyzD50ToSrgb via cmNumericTriple) and srgbComponents now delegates non-sRGB sources to cmToSRGB (before: nil → invalid); fixes the 2 relative-color-out-of-gamut + 2 color-mix-out-of-gamut cases plus the color-mix(in hsl/hwb, lab-family-source) cluster; unit test testWideGamutColorSourcesConvertToSRGB (4 fixture cases); EF 1168 → 1092 (76 fixed, 0 regressions, 28 already-failing entries re-annotated); WPT 9707 → 9783/10875. check.sh green.
- 2026-12-14: d626240: relative-color hsl()/hwb() sources keep float precision — hwbToSRGB's w+b >= 1 gray path no longer rounds (hwb(180 100% 100%) is gray 127.5, so hsl(from hwb(180 100% 100%) h s l) is hsl(none 0% 50%), not 50.196%), and hslToSRGB keeps float channels; the w+b < 1 mix still rounds so a near-white hwb collapses to true gray for color-mix(); serializeNumber rewrites Swift's scientific notation as plain decimal and guards the integer path against the Int64 trap (serializeAlpha shares it); unit tests testTinyComponentsSerializeAsPlainDecimal + testRelativeColorHWBSourceKeepsFloatPrecision; EF 1062 → 1041 (21 fixed: 20 color-computed-powerless + 1 color-mix-function, 0 regressions); WPT 9813 → 9834/10875. check.sh green.
- 2026-12-14: 510fafc: wide-gamut r/g/b targets convert their sources — rcSRGBKeyword's display-p3 branch routes every convertible source (sRGB any notation, xyz-family, lab-family) through gamma-encoded sRGB then ccSrgbToP3; same-space display-p3 sources still pass through; EF 1072 → 1062 (10 fixed, 0 regressions); WPT 9803 → 9813/10875. check.sh green. a98/prophoto/rec2020 targets still need their sRGB matrices (4 rec2020 EF cases).

## M11 status history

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

## M12 scope-gap detail

## M12 baseline counts (before the scope-gap change)

Recorded 2026-12-27 from `Tests/Conformance/fixtures/wpt/out-of-scope.txt`
(3279 lines) and the fixture JSON files. In scope now: 11535 cases across 187
files.

### Per reason (all 3279 out-of-scope lines)

- 1087 "no inline script, not a test"
- 485 "asserts through computed style or layout" — M12 step 4 target
  (selectors 190, css-cascade 77+, incl. layers-basic.html)
- 400 xml-family (.xml/.xht/.xhtml) "matches against a document tree, not a
  parsing assertion" — M12 step 2 target (selectors 329, css-color 57,
  css-values 6, mediaqueries 5, css-cascade 2, css-syntax 1)
- 278 "contains no test() calls"
- 260 "mutates the tree or listens for events; needs dynamic behavior"
- 164 duplicate of an earlier case
- 138 "tests dynamic re-matching"
- 128 "no statically extractable assertion calls"
- 84 dynamic arguments
- 68 "uses CSSOM mutation; needs a live stylesheet"
- 51 "needs layout or metrics" — re-check per ROADMAP (a layout read no
  assertion uses does not need layout, e.g. important-vs-inline-001)
- 44 "uses shadow DOM; needs a shadow tree"
- 24 "uses an animation; the computed value depends on timing"
- 21 "needs media query evaluation against a device" — M12 step 3 target
  (all css/mediaqueries)
- 17 "uses a container query; needs the container's size (layout)"
- 10 "needs layout"
- 7 random() + 5 dynamic condition + 4 random-item() + 3 "no target element"

- **Blocked on:** nothing.

## Remaining failures (EF 5)

The expected-failures list has 5 entries, all singletons (WPT 11754/11759
across 236 files): scope-overlapping-has (@scope/:has not evaluated),
scope-start-mixed-case-type-selector, contrast-color-currentcolor-inherited
(contrast-color() always returns black), nested-color-mix-with-currentcolor
(child2), and typed_arithmetic_cycle (var(--length) unresolved). Each is a
library gap, listed in expected-failures.txt with its reason.

## Out-of-scope reasons covering >20 files (ROADMAP M12 step 5)

Why each is true of the files it covers, from out-of-scope.txt (3266 lines):

- **1087 "no inline script, not a test":** the file has no inline `<script>`
  body — a reference page, a support file, or a data file. Nothing to extract.
- **553 "no statically extractable assertion calls":** the file has script
  assertions, but none in a shape the extractor recognizes (a helper it does
  not know, a dynamic argument, or an assertion the per-case exclusions rule
  out). The extractors ran and yielded nothing.
- **321 "contains no test() calls":** the file has a script but no
  `test()`/`async_test()`/`promise_test()` call — a setup or helper file.
- **280 "mutates the tree or listens for events; needs dynamic behavior":**
  the script mutates the tree (className/classList/setAttribute/innerHTML/
  appendChild), listens for events, or uses requestAnimationFrame/setTimeout/
  MutationObserver — the computed value depends on a change the static harness
  cannot model.
- **211 "reftest: compares rendering":** a `rel="match"`/`rel="mismatch"`
  link, a `reference/` page, or a `-ref` file — the test compares its
  rendering against a reference page, which the harness cannot do.
- **172 "tests dynamic re-matching":** a dynamic pseudo-class (:hover,
  :active, :focus, :visited) or a template-driven tree — the element
  re-matches when interaction state changes, which the static harness cannot
  model.
- **170 "matches against a document tree, not a parsing assertion":** an
  xml-family file whose assertions are not statically extractable (the
  extractors ran and yielded nothing for it).
- **164 "duplicate of an earlier case":** the case's (kind, input, expected)
  key was already recorded for an earlier case in the same file.
- **84 "dynamic arguments":** an assertion's argument does not resolve to a
  static value (a variable, a computed expression, or a dynamic binding).
- **69 "uses CSSOM mutation; needs a live stylesheet":** insertRule/
  deleteRule/replaceSync/adoptedStyleSheets/cssRules/sheet — the stylesheet
  is mutated at run time, so the static sheet is not the one under test.
- **44 "uses shadow DOM; needs a shadow tree":** attachShadow/shadowRoot/
  `<slot>`/::part/::slotted — the assertions run inside a shadow tree the
  static harness cannot build.
- **26 "needs layout or metrics":** the property's computed value needs a box
  size or a font's metrics (a width, a height, a font metric).
- **24 "uses an animation; the computed value depends on timing":**
  @keyframes or an animation declaration — the computed value depends on
  animation timing, which is not reproducible statically.

## M15 status history (moved from STATUS.md, 2027-01-01)

M15 (Check the new reasons, 0.3.3). M14 done; v0.3.2 tagged 2026-12-27. The
WPT conformance run is green end to end: 12867/12867 cases across 390 fixture
files, expected-failures.txt empty. Out-of-scope: 3244 files (M14's baseline
was 3238; M15 step 1 grew it to 3251, the color-computed take-backs brought it
to 3244). The ROADMAP done condition wants the list SHORTER than 3238 by at
least the files taken back, so ~7+ more files must come back before v0.3.3.

### Landed (green, tested)

- **Color-computed milestone (9cec6e3 + 7417c30):** the four
  `css/css-color/parsing/color-computed-*.html` files (rgb, hsl, hwb, lab) were
  out of scope as "dynamic arguments", but the reason was false. Their
  `for (const test of tests)` loop calls `fuzzy_test_computed_color`/
  `test_computed_value` with an optional-title ternary (`test[2] ? ... :
  undefined`); the extractor's ternary fix (a condition that is an out-of-range
  list index is undefined, so the else branch is taken) makes them statically
  extractable. Their computed values exposed 79 color-computation failures, all
  fixed (79 → 0, no regressions): calc() in hsl/hwb components, sign()
  rejecting a percentage, hwb() having no legacy comma syntax, lightness/chroma
  clamping for specified lab/lch/oklab/oklch (at parse time, not serialization —
  a serialization-level lightness clamp broke color-mix's tiny negative
  lightness), a none component serializing in the color(srgb ...) form, a none
  alpha keeping the hsl/hwb polar form, polar-hue normalization/rounding, a
  positive-infinite chroma staying as `calc(infinity)`, and 8-bit channel
  rounding that snaps float error near a half-integer. WPT 12631 → 12867 cases
  across 390 files; out-of-scope 3251 → 3244.
- **Path-confined hsl clamp (928ef55):** `hslToSRGB` gained a
  `clamp: Bool = true` parameter; the standalone hsl() parse clamps saturation/
  lightness to [0, 100%] (Color 4 §8.4.5), and the seven color-mix/relative-
  color/interpolation call sites pass `clamp: false`. Fixed `hsl(0 -50% 40%)` →
  `rgb(102, 102, 102)` with zero regressions.
- **Special-float-hue fix (d851cc5):** `hslToSRGB` and `hwbToSRGB` normalize a
  non-finite hue (calc(infinity), calc(-infinity)) to 0, covered by
  `ColorTests.testNonFiniteHueNormalizesToZero`.
- **q unit (cc5e5b8):** the lowercase `q` quarter-millimetre length unit is
  accepted by the value parser (CSS Syntax 4.3.3 case-insensitivity), covered
  by `testQuarterMillimetreUnitIsCaseInsensitive`.
- **Harness crash fix (1dab2d4):** `findTargetBySelector` collapsed a
  selector's combinators per run, so a descendant-combinator target
  (`.first .a`) indexed past the end (Index out of range); a unit test pins it.

### Blocked take-back groups (each needs substantial work; none is a quick win)

- **color-valid** (`color-valid-rgb/hsl/hwb/relative-color/
  color-mix-function.html`, 5 files): they iterate a `tests` array calling
  `fuzzy_test_valid_color(test[0], test[1])`. A single-argument call (no
  `parsed`) is validity-only (`value_valid`); a two-argument one is
  `value_computed` (parse + serialize + fuzzy compare). The single-arg mapping
  fix cut the failures 1633 → 1163 (470 pass). The remaining 1163 are
  color-mix (673) + relative-color (444) + a small rgb/hsl/hwb subset (46).
  **Fundamental blocker:** the WPT expects a `color-mix(in srgb, red, blue)` /
  `color(from ...)` / `rgb(from ...)` computed value to PRESERVE its function
  form, but the library RESOLVES it to a concrete color (`color(srgb 0.5 0
  0.5)`). Both color-mix (673) and relative-color (444) — 1117 of the 1163 —
  are blocked by ONE architectural decision: whether color-mix()/relative-color
  computed values resolve or preserve their function form. The library resolves
  (its current behavior, which every consumer depends on); changing it risks
  every consumer. Needs a deliberate design decision. Also open: the
  `calc(0 / 0)` unitless-NaN serialization (`normalizeNaNUnit("")` → `0px`,
  conflicting with 4 ValueMathTests that expect `0px`; the WPT color-valid hue
  cases need `0`), and calc-preservation-when-layout-dependent
  (`sign(1em - 10px)` needs a font-size context).
- **minmax** (`minmax-angle/integer/time-computed.html`, 3 files): the
  `expand_math_wrapper_calls` bug (mangled `call_text`, rewriting the wrapper's
  own definition) was FIXED (brace-depth body scan, skip the definition), taking
  back the 3 files (12867 → 12949 cases) but exposing 18 REAL failures — all
  COMPUTED (used-value) cases needing the unit PRESERVED (`rotate: 90deg` →
  `90deg`, `1ms` → `1ms`, z-index integer rounding), the opposite of the
  SERIALIZE cases' canonical conversion (`min(1ms)` → `0.001s`,
  `min(.25turn)` → `calc(90deg)`). This is a USED-VALUE vs COMPUTED-SERIALIZATION
  distinction: the same input has a used value of `1ms` (getComputedStyle read)
  and a computed serialization of `0.001s` (canonical). The library's cascade
  `computedValueString` produces ONE string; taking back both file kinds needs
  it to expose the used value and the computed serialization as distinct
  outputs — a real API + extractor change. The mixed-unit comparison was tried
  (fixes the computed cases) but broke the serialize cases; reverted.
- **scope-evaluation.html:** deep CSS Scoping. Five correct fixes were built
  and verified (scope stack, `:scope` in scope-start/end, root-exclusion,
  `:scope` target = querySelector context) taking the failures 11 → 3, but they
  are untested without the extraction and were reverted. The remaining 3 need:
  `:scope` in a block selector, a relative selector in @scope (a leading
  combinator — a first attempt regressed 3 → 14; needs a narrower approach
  confined to the scoped rule's subtree), and a scope-end with `:scope`.
- **absolute-length-units-001.html:** asserts
  `getComputedStyle(el).width == getComputedStyle(el).height` for absolute-unit
  boxes. Part 1 (q unit) landed. Parts 2 (used-value px path) + 3
  (computed-value-comparison extraction shape) were assessed as NOT worth it:
  the file has only ONE out-of-scope line, so completing it removes 1 line
  (3244 → 3243), far short of the 7+ needed. Left for a future session that
  wants the capability for its own sake.
- **"no statically extractable assertion calls" (182):** dominated by
  scope-import files (external `@import url(...)` CSS the extractor does not
  fetch) and layer/keyframes cases — genuinely not statically extractable.
- **"needs layout or metrics" (revert-val-*, calc-nesting):** genuinely
  layout-dependent (used width/height, or a revert to the unmodeled UA
  stylesheet). Reason true.
- **"duplicate of an earlier case" (164):** within-file dedup (the case is
  covered by its first occurrence); correctly classified, left as-is (removing
  them would be metric-gaming, not a genuine take-back).

### Key pitfalls recorded

- Lightness/chroma clamping must be at PARSE time for a specified lab/lch value,
  NOT in serialization (serialization also covers color-mix results, whose tiny
  negative lightness/chroma must be preserved).
- `hslToSRGB` is used both for a standalone hsl() color AND for color-mix-in-hsl
  interpolation; a blanket saturation/lightness clamp breaks the interpolation
  (the role-dependent normalization trap) — confine the clamp to the standalone
  path.
- The minmax computed-vs-serialize unit conflict and the color-mix/relative-color
  computed-value preservation are both deliberate design decisions, not quick
  fixes.

## M15 (0.3.3) — the CSS Scoping containment fixes and the take-backs

The six CSS Scoping containment fixes behind scope-evaluation's 63 cases, each
unit-tested in CascadeResolveTests:

- 10e5a99: a scope rule's selector does not match its own scope root unless the
  selector's subject uses :scope (CSS Scoping 1 §scope-at-rule).
- 1373e4f: a declaration inside nested @scope blocks applies only within EVERY
  enclosing scope — CascadeInputDeclaration carries the full scopeChain and the
  cascade checks containment against each scope root.
- 669f4e8: a :scope scope-end (@scope (.a) to (:scope)) matches the scope root
  even when the root has ancestors — crossesScopeEnd threads the scope root.
- 512cbc1: a relative selector (leading combinator) inside @scope is relative to
  the scope root (@scope (.a) { > span } matches a direct-child span).
- 4093a5e: an element is in scope if inside ANY scope from one @scope rule
  (resolveAllScopeRoots; the cascade checks containment against each candidate).
- e2952f4: a nested @scope's :scope binds to the enclosing scope's root, and the
  inner scope root must be inside the enclosing scope.
- f97390a: a relative selector inside @scope counts its specificity (a nil
  specificity would sort it below every selector and lose the cascade).

The @import scope() take-back (54b5c4c): the extractor resolves a local
`@import url(f) scope((sel))` from disk and wraps the content in @scope,
rewrites a relative selector's `&` anchor to `:scope` (the scope root), reads an
unset custom property as "" (CSS Variables 3), and the harness resolves a
`#id > …` target selector through findTargetBySelector. An implicit `scope()`
stays unresolved (its scope root is the importing element). Six files, 15 cases;
out-of-scope 3240 → 3227.

A math-wrapper body-truncation fix (balanced-brace body extraction) was reverted:
it surfaced the minmax computed-vs-serialize conflict (min(1ms) → 1ms computed
vs 0.001s serialize) as failures, and minmax is blocked on that API decision.
