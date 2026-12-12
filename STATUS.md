# Status

- **Current milestone:** M5 (colors)
- **Last done:** native hwb-space color-mix path (2026-12-12): `color-mix(in
  hwb, ...)` now interpolates hue (gray-hue rule plus the four hue methods)
  and whiteness/blackness in hwb space instead of falling back to sRGB, and
  the hue weight is fixed (`t = w2/(w1+w2)`). EF regenerated: 2307. WPT total
  8568/10875 (+55; one near-gray edge case regressed, see below).
- **Next step:** the `in lch`/`in oklch`/`in lab` color-mix clusters (need
  the conversion matrices, parked with row sums ≠ 1), the near-gray hwb edge
  case (needs full-precision sRGB), then the M6/M5 remainders (space-to-space
  matrices, property-aware validation) and the M8 cascade.
- **Blocked on:** nothing.

## Remaining color-mix failures (in expected-failures.txt with exact reasons)

- The two-color `in hwb` cluster is fixed by the native hwb mixing path.
- **Near-gray edge case (1 case):** `color-mix(in hwb, hsl(180 0.001% 50%),
  hwb(11 33 44))`. The browser treats the near-gray endpoint as gray and
  takes the other hue, but separates `0.001%` from its `0.0011%`, `49.998%`,
  and `49.999%` siblings only via full-precision saturation. Our sRGB
  components are rounded to 8 bits, so all four are identical here; fixing
  it needs a full-precision path. Left as a known failure.
- The `in lch`/`in oklch`/`in lab` clusters still return nil (no conversion
  matrices yet).

Note for later: `sourceHSL`'s channel helper carries a `v > 1` range
heuristic; no WPT case covers it yet, so it stays until one does.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-12: gated docs/PERF.md recording behind RECORD_PERF; ordinary swift
  test runs no longer rewrite or dirty the tracked perf file (ScalingTests gate
  test added).
- 2026-12-12: native hwb-space color-mix path + hue-weight fix (EF -55, +1
  near-gray regression): WPT total 8568/10875.
- 2026-12-12: `8512eb5`: hwb() keeps its components when any is none,
  serializes as hwb(...), bare-number wh/bl as percentages (EF -20):
  WPT total 8513/10875.
- 2026-12-12: `9ade052`: hsl() keeps its form when any component is none
  (EF -3): WPT total 8493/10875.
- 2026-12-12: `sourceComponent` range detection keyed on `isColorFunction`
  (ColorTests.swift, EF -20): WPT total 8490/10875.
- 2026-12-12: bare-number scaling in relative-color components fixed
  (ColorTests.swift, EF -23): WPT total 8470/10875.
- 2026-12-12: WPT fuzzy comparison rewrite (WPTFuzzyCompare.swift), EF dump
  feature, EF regenerated: WPT total 8447/10875. History in docs/LOG.md.
- 2026-12-11: repository set up with README, AGENTS, ROADMAP, and STATUS.
- 2026-12-11: M0: package CSS, vendored tests (wpt@1fdcb979,
  css-parsing-tests@203ce36b, licenses confirmed), scripts/extract-wpt.py
  (167 fixtures, 10637 cases, 2677 out-of-scope entries), harness with
  expected-failures.txt, check.sh, CI on ubuntu+macOS. check.sh green.
- 2026-12-11: M1: tokenizer (every Syntax §4 algorithm), component-value
  layer, oracle and per-algorithm tests, split-anywhere invariant.
  check.sh green.