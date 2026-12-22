# Status

- **Current milestone:** M6 (Values and calc()); M1-M5 done (M5's residual css-color EF is out of scope — needs real layout).
- **Last done:** 2026-12-22: 15-significant-digit computed-value serialization, EF 164 -> 162: roundForSerialization in numberText (browsers do not surface full binary round-trip precision; WPT pins 0.3 for calc(min(.1) + min(.2))); color-internal calc keeps full round-trip precision (evaluateCalc(exact: true) + exactNumberText) for relative-color components, alpha, the color-mix weight, and calc color components. The 2 minmax-number-serialize cases pass (WPT 11258 -> 11260); 0 regressions; the EF list matches a fresh dump byte-for-byte. check.sh green; pushed, CI green (b09b762).
- **Next step:** the scale() transform cluster: 40 EF lines (progress-serialize 14, minmax-number-serialize 10, round-mod-rem-serialize 6, hypot-pow-sqrt-serialize 6, exp-log-serialize 4), all property "transform" expecting matrix(sx, 0, 0, sy, 0, 0), plus the round/mod/rem zero-divisor -> NaN gap (calc(round(1,0)), calc(mod(1,0)), calc(rem(1,0))). Then calc-mix-serialize (26, layout-dependent). Then M7-M10.
- **Blocked on:** nothing.

## Remaining failures (EF 162)

Cluster breakdown and the fix plan are in `docs/FAILURES.md`. Top clusters:
calc-mix-serialize 26, progress-serialize 14,
parse-state 12, parse-slotted 10,
minmax-number-serialize 10, using-font-relative-units 9,
round-mod-rem-serialize 9, color-computed-lab 8,
parse-part 6, hypot-pow-sqrt-serialize 6,
calc-complex-unresolved 5, and the rest singles.
The 3 viewport-units files (69 cases) are out of scope, not failures.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-22: **15-significant-digit computed serialization, EF 164 -> 162:** commit b09b762. roundForSerialization in numberText (browsers do not surface full binary round-trip precision in computed values; WPT pins 0.3 for calc(min(.1) + min(.2)), not 0.30000000000000004); color-internal calc evaluations keep full round-trip precision (evaluateCalc(exact: true) + exactNumberText) — relative-color components, alpha, the color-mix weight, and calc color components are intermediate values re-serialized by the color serializer, and the rounding there dropped the last digit of a component. The 2 minmax-number-serialize cases pass (WPT 11258 -> 11260); 0 regressions; the EF list matches a fresh dump byte-for-byte. ValueMathTests: testComputedNumbersSerializeTo15SignificantDigits, testExactCalcKeepsFullPrecision, testConstants and testExpAndLog updated. check.sh green; pushed, CI green (b09b762).
- 2026-12-22: **random-item() evaluation (Values 5), EF 183 -> 164:** new RandomItem.swift (fixed-key index floor(fixed * count) clamped to the last item, calc() keys, first-item selection for the non-deterministic keys, font-list items serialized as families joined with ", "), Value.swift wiring in evaluateFunction, and list-expected support in the harness's evaluateComputedValue (the shape the WPT uses for non-deterministic keys, already handled in the css-color branch for contrast-color()). All 19 random-item-computed WPT cases pass; 0 regressions. RandomItemTests: 6 unit tests covering the fixed-key indices, single items, calc() keys, font-list serialization, the non-deterministic keys, and invalid arguments. check.sh green; pushed, CI green (55395ef).
- 2026-12-22: **url() request modifiers (Values 4 §7), EF 206 -> 183:** new URLValue.swift (evaluateURL: modifier validation, canonical cross-origin/integrity/referrer-policy order, repeated-modifier rejection), Value.swift wiring in evaluateFunction. All 23 url-request-modifiers-computed WPT cases pass; 0 regressions. URLValueTests: 5 unit tests covering plain urls, single modifiers, canonical order, all eight referrer-policy keywords, and invalid/repeated modifiers. check.sh green; pushed.
- 2026-12-22: **progress() evaluation (Values 5), EF 222 -> 206:** new Progress.swift (formula, type-family check, no-clamp, NaN and zero-length-range rules), Value.swift wiring in validateFunction, evaluateFunction, and parseMathFunction. 16 progress-serialize WPT cases pass (30 -> 14 EF, the rest transform context); 0 regressions. ProgressTests: 6 unit tests covering the formula, clamping, zero-length ranges, validation, and progress() inside calc(). check.sh green; pushed.
- 2026-12-22: **calc-mix() evaluation (Values 5), EF 261 -> 222:** new CalcMix.swift (item parsing, weight extraction with matching-paren calc() blocks, weight normalization, unit checks), Value.swift dispatch in evaluateFunction plus the min/max/clamp validator exception. 39 calc-mix-serialize WPT cases pass (65 -> 26 EF); 0 regressions. CalcMixTests: 7 unit tests covering weighted mixes, mixed explicit/omitted weights, calc()-wrapped weights (the trailing-whitespace regression case), zero weights, clamping, invalid mixes, and calc-mix inside min(). check.sh green; pushed, CI green (2317097).

Older entries: docs/LOG.md ("M6 status history" and "M5 status history").