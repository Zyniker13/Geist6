# Status

- **Current milestone:** M5 (colors)
- **Last done:** 2026-12-21: currentcolor resolution + function-body guard fix, commit 7675e37: the extractor records the element color each case resolves currentcolor against; the harness substitutes the keyword at load (after var()). The interpreter's function-span guard was comparing body-fragment offsets against whole-file spans, silently skipping for-of/handler bodies whenever offsets collided — nested bodies now run unguarded. 583 cases restored (WPT 10839 -> 11422, passed 10704 -> 10919). EF 135 -> 503: the restored cases expose real gaps (color-layers parsing, math-function serialization, an+B parsing). check.sh green; pushed, CI green.
- **Next step:** biggest exposed cluster first: color-layers() parsing (170 EF cases, M5), then calc-mix serialization (65), an+B selector parsing (64), and the math-serialize files (progress 30, minmax 16, round/mod/rem 12, hypot/pow/sqrt 9, exp/log 6). Re-baseline docs/FAILURES.md (stale header). Then M6-M10.
- **Blocked on:** nothing.

## Remaining failures (EF 503)

Cluster breakdown and the fix plan are in `docs/FAILURES.md` (its header is
stale — re-baseline it). Top clusters: color-valid-color-layers-function 170
(color-layers() parsing), calc-mix-serialize 65, parse-anplusb 64,
progress-serialize 30, url-request-modifiers 23, random-item 19,
minmax-number-serialize 12, round-mod-rem-serialize 12, parse-state 12,
parse-slotted 10, hypot-pow-sqrt-serialize 9, using-font-relative-units 9,
color-computed-lab 8, exp-log-serialize 6, parse-part 6, and the rest singles.
The 3 viewport-units files (69 cases) are out of scope, not failures.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-21: **currentcolor + function-body guard fix, EF 503:** commit 7675e37. Extractor records each case's currentcolor (style color the interpreter saw, or the file's unambiguous <style> color); harness substitutes at load after var(). Interpreter span guard no longer skips body statements; 583 cases restored. check.sh green; pushed, CI green.
- 2026-12-21: **merged function-definition fix, EF 135:** commit b7107bf. The extractor's function map keyed definitions by name, so a later definition hid an earlier one; merged by position instead. 33 cases restored. check.sh green; pushed, CI green.
- 2026-12-21: **WPT fuzzy-color tolerance fix, EF 134:** commit 4dbc451. Harness now uses each case's own epsilon (WPT's set_up_fuzzy_color_test fallback is 0.01 only when unspecified). Three relative-color precision cases pass. check.sh green; pushed, CI green.
- 2026-12-21: **var() resolution in the harness, EF 137:** commit 5841316. Extractor collects custom-property declarations into a vars map; harness substitutes var() references into each case input at load (recursive, 64-pass cycle budget, fallbacks honored). 11 var() cases now evaluate. check.sh green; pushed, CI green.

Older entries: docs/LOG.md ("M5 status history").