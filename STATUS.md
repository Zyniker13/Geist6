# Status

- **Current milestone:** M6 (Values and calc()); M1-M5 done (M5's residual css-color EF is out of scope — needs real layout).
- **Last done:** 2026-12-22: An+B selector parsing fix (Selectors 4), EF 325 -> 261: :nth-child(), :nth-last-child(), :nth-of-type(), and :nth-last-of-type() now reject an argument that is not a valid An+B instead of falling back to raw values; parsePseudoArgument returns nil and the strict-argument gate covers the whole nth-* family, so an invalid argument invalidates the pseudo-class. 64 parse-anplusb invalid-selector WPT cases pass; 0 regressions. check.sh green; pushed, CI green.
- **Next step:** biggest exposed cluster first: calc-mix serialization (65 EF cases), then progress-serialize (30), url-request-modifiers (23), random-item (19). The math-serialize files now hold only scale()-wrapped / matrix-serialization cases (minmax-number 12, round-mod-rem 9, hypot-pow-sqrt 6, exp-log 4). Then M7-M10.
- **Blocked on:** nothing.

## Remaining failures (EF 261)

Cluster breakdown and the fix plan are in `docs/FAILURES.md`. Top clusters:
calc-mix-serialize 65, progress-serialize 30,
url-request-modifiers 23, random-item 19, minmax-number-serialize 12,
parse-state 12, parse-slotted 10, round-mod-rem-serialize 9,
using-font-relative-units 9, color-computed-lab 8, hypot-pow-sqrt-serialize 6,
exp-log-serialize 4, parse-part 6, and the rest singles.
The 3 viewport-units files (69 cases) are out of scope, not failures.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-22: **An+B selector parsing fix (Selectors 4), EF 325 -> 261:** commit f9fe720. :nth-child(), :nth-last-child(), :nth-of-type(), and :nth-last-of-type() now reject an argument that is not a valid An+B instead of keeping raw values; parsePseudoArgument returns nil and the strict-argument gate covers the whole nth-* family. 64 parse-anplusb invalid-selector WPT cases pass; 0 regressions. check.sh green; pushed, CI green.
- 2026-12-21: **top-level math-function dispatch (M6), EF 333 -> 325:** commit 7246a93. evaluateFunction routes the 19 bare math functions to the existing applyMathFunction via a new evaluateMathFunctionValue helper; before, only calc()-wrapped math evaluated. 8 WPT value_computed cases pass (round(1.1,1), mod(1,1), rem(1,1), sqrt(1), pow(1,1), hypot(1), exp(0), log(1)); 0 regressions. calc(round(1,0)) still fails (pre-existing round-step gap). progress()/scale() deferred. Unit test testTopLevelMathFunctionDispatch. check.sh green; pushed, CI green.
- 2026-12-21: **color-layers() parsing, EF 333:** commit 5710576. ColorLayers payload on CSSColor, parseColorLayers, serializer keeps the stack (omits `normal`), guards in color-mix/relative-color. 170 cases pass, 93 invalid shapes stay rejected. check.sh green; pushed, CI green.
- 2026-12-21: **currentcolor + function-body guard fix, EF 503:** commit 7675e37. Extractor records each case's currentcolor (style color the interpreter saw, or the file's unambiguous <style> color); harness substitutes at load after var(). Interpreter span guard no longer skips body statements; 583 cases restored. check.sh green; pushed, CI green.
- 2026-12-21: **merged function-definition fix, EF 135:** commit b7107bf. The extractor's function map keyed definitions by name, so a later definition hid an earlier one; merged by position instead. 33 cases restored. check.sh green; pushed, CI green.
- 2026-12-21: **WPT fuzzy-color tolerance fix, EF 134:** commit 4dbc451. Harness now uses each case's own epsilon (WPT's set_up_fuzzy_color_test fallback is 0.01 only when unspecified). Three relative-color precision cases pass. check.sh green; pushed, CI green.

Older entries: docs/LOG.md ("M5 status history").