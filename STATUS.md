# Status

- **Current milestone:** M5 (colors)
- **Last done:** 2026-12-21: WPT fuzzy-color tolerance fix, commit 4dbc451: the harness now compares fuzzy colors with each case's own tolerance (WPT's set_up_fuzzy_color_test falls back to 0.01 only when a test does not specify one) instead of a fixed 0.01, and the extractor records that epsilon on the fixture. Three relative-color precision cases now pass within WPT's 0.02 tolerance. EF 137 -> 134; WPT 10669 -> 10672/10806. The 82 stricter-tolerance cases (0.0001, 0.001) still pass — no regressions. check.sh green; pushed, CI green.
- **Next step:** continue M5 color clusters: color-computed-lab 8 (need container-query context for sign(2cqw - 10px)), alpha-color-computed 4 (need the element's color for currentcolor) + alpha-color-parsing-valid 4 (need symbolic alpha so the parser accepts var()/sibling-index()), the six 2-case pairs (rgb, hsl, hwb, named-color, color-function, and contrast-color-calc-container), the currentcolor and opacity-auto singles, and color-computed-relative-color 1 (sibling-index()); then M6-M10. Re-baseline docs/FAILURES.md (stale header). Latent follow-up (no fixtures yet): rec2020/display-p3 target blocks lack prophoto/a98/srgb-linear source cases.
- **Blocked on:** nothing.

## Remaining failures (EF 134)

Cluster breakdown, root causes, and the fix plan are in `docs/FAILURES.md`
(its header is stale — re-baseline it). Color (M5), 34: color-computed-lab 8,
alpha-color-computed 4, alpha-color-parsing-valid 4, six 2-case pairs (rgb, hsl,
hwb, named-color, color-function, and contrast-color-calc-container), and 6
singles (color-computed, color-computed-relative-color [sibling-index()],
opacity-auto-computed, opacity-auto-valid, and the 2 currentcolor-visited).
Non-color (M6-M10), 100: url-request-modifiers 23 (the url() host template),
random-item 19, parse-state 12, parse-slotted 10, using-font-relative-units 9,
parse-part 6, calc-infinity-nan 4, and 17 more singles. The 3 viewport-units
files (69 cases) are out of scope, not failures.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-21: **WPT fuzzy-color tolerance fix, EF 134:** commit 4dbc451. The harness compared fuzzy colors with a fixed 0.01 tolerance; WPT gives each test its own epsilon (0.01 only as a fallback). The extractor records each case's epsilon on the fixture and the harness uses it, matching set_up_fuzzy_color_test / fuzzy_compare_colors. Three relative-color precision cases now pass (within WPT's 0.02). EF 137 -> 134, WPT 10669 -> 10672. The 82 stricter-tolerance cases (0.0001, 0.001) still pass. check.sh green; pushed, CI green.
- 2026-12-21: **var() resolution in the WPT harness, EF 137:** commit 5841316. The extractor collects custom-property declarations from each test's style blocks into a vars map on the fixture; the harness substitutes var() references into each case input at load time (recursive, 64-pass cycle budget, fallbacks honored). 11 var() cases now evaluate (9 color-computed-relative-color, 2 color-computed-rgb). EF 148 -> 137, WPT 10658 -> 10669. Unit test testSubstituteVars; check.sh green; pushed, CI green.

Older entries: docs/LOG.md ("M5 status history").