# Status

- **Current milestone:** M5 (colors)
- **Last done:** 2026-12-21: var() resolution in the WPT harness, commit 5841316: the extractor now collects custom-property declarations from each test's style blocks into a `vars` map on the fixture, and the harness substitutes var() references into each case input at load time — recursively, with a 64-pass budget to break cycles, and honoring fallbacks. 11 var() cases now evaluate (9 color-computed-relative-color, 2 color-computed-rgb). EF 148 -> 137; WPT 10658 -> 10669/10806. check.sh green; pushed, CI green.
- **Next step:** continue M5 color clusters: color-computed-lab 8 (need container-query context for sign(2cqw - 10px)), alpha-color 8 (4 computed need the element's color for currentcolor; 4 parsing-valid need symbolic alpha so the parser accepts var()/sibling-index()), relative-color 4 (lab-from-orchid x2 and lch-from-peru look like serialization precision — check our fuzzy epsilon against WPT's; 1 is sibling-index()), then the 2-case pairs (rgb, hsl, hwb, named-color, color-function, and contrast-color-calc-container) and the 3 currentcolor singles; then M6-M10. Re-baseline docs/FAILURES.md (stale header). Latent follow-up (no fixtures yet): rec2020/display-p3 target blocks lack prophoto/a98/srgb-linear source cases.
- **Blocked on:** nothing.

## Remaining failures (EF 137)

Cluster breakdown, root causes, and the fix plan are in `docs/FAILURES.md`
(its header is stale — re-baseline it). Color (M5), 35: color-computed-lab 8,
color-computed-relative-color 4, alpha-color-computed 4,
alpha-color-parsing-valid 4, color-computed-rgb/hsl/hwb/named-color/
color-function 2 each, contrast-color-function-calc-container 2, and 3
currentcolor singles. Non-color (M6-M10), 102: url-request-modifiers 23 (the
url() host template), random-item 19, parse-state 12, parse-slotted 10,
using-font-relative-units 9, parse-part 6, calc-infinity-nan 4, and ~20 more
singles. The 3 viewport-units files (69 cases) are out of scope, not failures.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-21: **var() resolution in the WPT harness, EF 137:** commit 5841316. The extractor collects custom-property declarations from each test's style blocks into a vars map on the fixture; the harness substitutes var() references into each case input at load time (recursive, 64-pass cycle budget, fallbacks honored). 11 var() cases now evaluate (9 color-computed-relative-color, 2 color-computed-rgb); the 3 remaining relative-color var cases need sibling-index() or hit serialization precision. EF 148 -> 137, WPT 10658 -> 10669. Unit test testSubstituteVars; check.sh green; pushed, CI green.

Older entries: docs/LOG.md ("M5 status history").