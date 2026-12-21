# Status

- **Current milestone:** M5 (colors)
- **Last done:** 2026-12-21: extractor correctness, commit 2028ba1: `test_computed_value` with no computed arg now defaults expected to the input (mirroring the WPT helper's `computed = specified`), fixing 77 "no expected value" cases; file-local helper shadows of DIRECT_KINDS names now win and their calls go out-of-scope (3 viewport-units fixtures deleted, 69 fake passes removed). EF 227 → 150; WPT 10656/10806. check.sh green.
- **Next step:** continue M5: the 2 remaining color-computed-powerless cases (hsl-mix with lch/oklch sources Z2/Z3); then M6-M10. Re-baseline `docs/FAILURES.md` (its header is stale at 294 lines / 10581). After any compaction read the boundary-table heading instead of re-reading the fixture. Latent follow-up (no fixtures yet): the rec2020/display-p3 target blocks lack prophoto/a98/srgb-linear source cases.
- **Blocked on:** nothing.

## Remaining failures (EF 150)

Cluster breakdown, root causes, and the fix plan are in `docs/FAILURES.md`
(its header is stale — re-baseline it). Color: color-computed-relative-color
13, color-computed-lab 8, alpha-color 8 (4 computed + 4 parsing-valid),
color-computed-rgb 4, color-computed-powerless 2 (the Z2/Z3 hsl-mix with
lch/oklch sources), ~12 scattered single color cases. Non-color (M6-M10):
url-request-modifiers 23 (the url() host template), random-item 19,
parse-state 12, parse-slotted 10, using-font-relative-units 9, parse-part 6,
calc-infinity-nan 4, ~25 more singles. The 3 viewport-units files (69 cases)
are now out of scope, not failures.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-21: **extractor correctness, EF 150:** two `scripts/extract-wpt.py` fixes (harness data only, no Swift changes). (1) `test_computed_value(property, value)` with no computed arg now extracts `expected = value`, mirroring the WPT helper's `if (!computed) computed = specified` default in computed-testcommon.js; those cases carried no expected value and failed as "no expected value" — 77 now have a real expected and pass (opacity-computed 33/33, position 28/28, interpolate-size 2/2, and friends). (2) A file-local function that redefines a DIRECT_KINDS helper name now wins over the imported helper and its calls are recorded out of scope; the three viewport-units-*.html files define a local `test_computed_value(value, expected)` that measures via iframe + getComputedStyle (needs layout), and their 69 cases were mis-routed through the standard-helper path as fake passes — fixtures deleted, cases moved to out-of-scope (+6). Regenerated: 5 fixtures gain expected values, 3 deleted. EF 227 -> 150, WPT 10648/10875 -> 10656/10806. Commit 2028ba1; check.sh + push pending.

Older entries: docs/LOG.md ("M5 status history").
