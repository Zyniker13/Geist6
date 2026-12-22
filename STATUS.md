# Status

- **Current milestone:** M6 (Values and calc()); M1-M5 done (M5's residual css-color EF is out of scope — needs real layout).
- **Last done:** 2026-12-22: random-item() evaluation (Values 5), EF 183 -> 164: new Sources/CSS/RandomItem.swift — a `fixed <number>` key (number or calc()) selects the item at floor(fixed * count), clamped to the last item; the non-deterministic keys (auto, <custom-ident>, element-scoped, property-scoped, and combinations) pick the first item, which the WPT accepts because its expected value is a list of serializations. Brace-enclosed font-list items serialize as their families joined with ", ". The harness learned the list-expected shape in evaluateComputedValue (the css-color branch already handled it for contrast-color()). All 19 random-item-computed WPT cases pass (WPT 11239 -> 11258); 0 regressions. RandomItemTests (6). check.sh green; pushed, CI green (55395ef).
- **Next step:** biggest exposed cluster first: calc-mix-serialize (26 EF, layout-dependent), progress-serialize (14, transform context), minmax-number-serialize (12), parse-state (12). Then M7-M10.
- **Blocked on:** nothing.

## Remaining failures (EF 164)

Cluster breakdown and the fix plan are in `docs/FAILURES.md`. Top clusters:
calc-mix-serialize 26, progress-serialize 14,
minmax-number-serialize 12, parse-state 12, parse-slotted 10,
round-mod-rem-serialize 9, using-font-relative-units 9,
color-computed-lab 8, hypot-pow-sqrt-serialize 6, parse-part 6,
calc-complex-unresolved 5, and the rest singles.
The 3 viewport-units files (69 cases) are out of scope, not failures.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-22: **random-item() evaluation (Values 5), EF 183 -> 164:** new RandomItem.swift (fixed-key index floor(fixed * count) clamped to the last item, calc() keys, first-item selection for the non-deterministic keys, font-list items serialized as families joined with ", "), Value.swift wiring in evaluateFunction, and list-expected support in the harness's evaluateComputedValue (the shape the WPT uses for non-deterministic keys, already handled in the css-color branch for contrast-color()). All 19 random-item-computed WPT cases pass; 0 regressions. RandomItemTests: 6 unit tests covering the fixed-key indices, single items, calc() keys, font-list serialization, the non-deterministic keys, and invalid arguments. check.sh green; pushed, CI green (55395ef).
- 2026-12-22: **url() request modifiers (Values 4 §7), EF 206 -> 183:** new URLValue.swift (evaluateURL: modifier validation, canonical cross-origin/integrity/referrer-policy order, repeated-modifier rejection), Value.swift wiring in evaluateFunction. All 23 url-request-modifiers-computed WPT cases pass; 0 regressions. URLValueTests: 5 unit tests covering plain urls, single modifiers, canonical order, all eight referrer-policy keywords, and invalid/repeated modifiers. check.sh green; pushed.
- 2026-12-22: **progress() evaluation (Values 5), EF 222 -> 206:** new Progress.swift (formula, type-family check, no-clamp, NaN and zero-length-range rules), Value.swift wiring in validateFunction, evaluateFunction, and parseMathFunction. 16 progress-serialize WPT cases pass (30 -> 14 EF, the rest transform context); 0 regressions. ProgressTests: 6 unit tests covering the formula, clamping, zero-length ranges, validation, and progress() inside calc(). check.sh green; pushed.
- 2026-12-22: **calc-mix() evaluation (Values 5), EF 261 -> 222:** new CalcMix.swift (item parsing, weight extraction with matching-paren calc() blocks, weight normalization, unit checks), Value.swift dispatch in evaluateFunction plus the min/max/clamp validator exception. 39 calc-mix-serialize WPT cases pass (65 -> 26 EF); 0 regressions. CalcMixTests: 7 unit tests covering weighted mixes, mixed explicit/omitted weights, calc()-wrapped weights (the trailing-whitespace regression case), zero weights, clamping, invalid mixes, and calc-mix inside min(). check.sh green; pushed, CI green (2317097).
- 2026-12-22: **An+B selector parsing fix (Selectors 4), EF 325 -> 261:** commit f9fe720. :nth-child(), :nth-last-child(), :nth-of-type(), and :nth-last-of-type() now reject an argument that is not a valid An+B instead of keeping raw values; parsePseudoArgument returns nil and the strict-argument gate covers the whole nth-* family. 64 parse-anplusb invalid-selector WPT cases pass; 0 regressions. check.sh green; pushed, CI green.

Older entries: docs/LOG.md ("M6 status history" and "M5 status history").