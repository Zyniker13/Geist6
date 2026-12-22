# Status

- **Current milestone:** M6 (Values and calc()); M1-M5 done (M5's residual css-color EF is out of scope — needs real layout).
- **Last done:** 2026-12-22: progress() evaluation (Values 5), EF 222 -> 206: new Sources/CSS/Progress.swift — (value - start) / (end - start), clamped to [0, 1] unless the no-clamp keyword; the three arguments must share one type family (number, angle, or length/percentage; em/rem resolve to px first, angles compare in degrees); a NaN argument computes to 0; a zero-length range gives 0 at the start and an unclamped infinity beyond it (clamped: 0). Wired into the validator (validateProgress), the evaluator (evaluateProgress), and the calc()/math-function parser (parseProgress). 16 progress-serialize WPT cases pass (30 -> 14 EF; the rest are transform context, which needs real layout); 0 regressions. ProgressTests (6). check.sh green; pushed.
- **Next step:** biggest exposed cluster first: calc-mix-serialize (26 EF, layout-dependent), url-request-modifiers (23), random-item (19), minmax-number-serialize (12). The remaining 14 progress-serialize cases are transform context (needs layout). Then M7-M10.
- **Blocked on:** nothing.

## Remaining failures (EF 206)

Cluster breakdown and the fix plan are in `docs/FAILURES.md`. Top clusters:
calc-mix-serialize 26, url-request-modifiers-computed 23,
random-item-computed 19, progress-serialize 14,
minmax-number-serialize 12, parse-state 12, parse-slotted 10,
round-mod-rem-serialize 9, using-font-relative-units 9, color-computed-lab 8,
hypot-pow-sqrt-serialize 6, parse-part 6, calc-complex-unresolved 5,
and the rest singles.
The 3 viewport-units files (69 cases) are out of scope, not failures.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-22: **progress() evaluation (Values 5), EF 222 -> 206:** new Progress.swift (formula, type-family check, no-clamp, NaN and zero-length-range rules), Value.swift wiring in validateFunction, evaluateFunction, and parseMathFunction. 16 progress-serialize WPT cases pass (30 -> 14 EF, the rest transform context); 0 regressions. ProgressTests: 6 unit tests covering the formula, clamping, zero-length ranges, validation, and progress() inside calc(). check.sh green; pushed.
- 2026-12-22: **calc-mix() evaluation (Values 5), EF 261 -> 222:** new CalcMix.swift (item parsing, weight extraction with matching-paren calc() blocks, weight normalization, unit checks), Value.swift dispatch in evaluateFunction plus the min/max/clamp validator exception. 39 calc-mix-serialize WPT cases pass (65 -> 26 EF); 0 regressions. CalcMixTests: 7 unit tests covering weighted mixes, mixed explicit/omitted weights, calc()-wrapped weights (the trailing-whitespace regression case), zero weights, clamping, invalid mixes, and calc-mix inside min(). check.sh green; pushed, CI green (2317097).
- 2026-12-22: **An+B selector parsing fix (Selectors 4), EF 325 -> 261:** commit f9fe720. :nth-child(), :nth-last-child(), :nth-of-type(), and :nth-last-of-type() now reject an argument that is not a valid An+B instead of keeping raw values; parsePseudoArgument returns nil and the strict-argument gate covers the whole nth-* family. 64 parse-anplusb invalid-selector WPT cases pass; 0 regressions. check.sh green; pushed, CI green.

Older entries: docs/LOG.md ("M6 status history" and "M5 status history").