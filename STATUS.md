# Status

- **Current milestone:** M5 (colors)
- **Last done:** 2026-12-21: color-layers() parsing (CSS Color 6), EF 503 -> 333: the parser accepts color-layers([blend-mode,]? color#+) onto a placeholder color carrying the layer stack (ColorLayers payload, like system colors), serializes the stack with the default `normal` blend mode omitted, and color-mix endpoints / relative-color sources reject the unresolved stack. 170 WPT cases pass; the 93 invalid shapes still fail to parse. Unit tests + decision 0001. check.sh green; pushed, CI green.
- **Next step:** biggest exposed cluster first: calc-mix serialization (65 EF cases, M5), then an+B selector parsing (64), progress-serialize (30), and the math-serialize files (minmax 12, round/mod/rem 12, hypot/pow/sqrt 9, exp/log 6). Re-baseline docs/FAILURES.md (stale header). Then M6-M10.
- **Blocked on:** nothing.

## Remaining failures (EF 333)

Cluster breakdown and the fix plan are in `docs/FAILURES.md` (its header is
stale — re-baseline it). Top clusters: calc-mix-serialize 65,
parse-anplusb 64, progress-serialize 30, url-request-modifiers 23,
random-item 19, minmax-number-serialize 12, round-mod-rem-serialize 12,
parse-state 12, parse-slotted 10, hypot-pow-sqrt-serialize 9,
using-font-relative-units 9, color-computed-lab 8, exp-log-serialize 6,
parse-part 6, and the rest singles.
The 3 viewport-units files (69 cases) are out of scope, not failures.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-21: **color-layers() parsing, EF 333:** commit 5710576. ColorLayers payload on CSSColor, parseColorLayers, serializer keeps the stack (omits `normal`), guards in color-mix/relative-color. 170 cases pass, 93 invalid shapes stay rejected. check.sh green; pushed, CI green.
- 2026-12-21: **currentcolor + function-body guard fix, EF 503:** commit 7675e37. Extractor records each case's currentcolor (style color the interpreter saw, or the file's unambiguous <style> color); harness substitutes at load after var(). Interpreter span guard no longer skips body statements; 583 cases restored. check.sh green; pushed, CI green.
- 2026-12-21: **merged function-definition fix, EF 135:** commit b7107bf. The extractor's function map keyed definitions by name, so a later definition hid an earlier one; merged by position instead. 33 cases restored. check.sh green; pushed, CI green.
- 2026-12-21: **WPT fuzzy-color tolerance fix, EF 134:** commit 4dbc451. Harness now uses each case's own epsilon (WPT's set_up_fuzzy_color_test fallback is 0.01 only when unspecified). Three relative-color precision cases pass. check.sh green; pushed, CI green.

Older entries: docs/LOG.md ("M5 status history").