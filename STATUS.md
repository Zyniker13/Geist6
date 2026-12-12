# Status

- **Current milestone:** M5 (colors)
- **Last done:** none-component preservation in the polar notations
  (2026-12-12): `hsl()` keeps its form when any component is none (including
  a none hue with numeric s/l, `9ade052`); `hwb()` keeps its components when
  any is none and serializes as `hwb(...)` (`8512eb5`), with bare-number
  wh/bl accepted as percentages. EF regenerated: 2362. WPT total
  8513/10875.
- **Next step:** the remaining color-mix failures (the two-color `in hwb`
  cluster needs a hwb-space mixing path; the `in lch`/`in oklch` single-color
  forms), then the M6/M5 remainders (the space-to-space conversion matrices
  for the lab-family/xyz clusters, property-aware validation) and the M8
  cascade.
- **Blocked on:** nothing.

## Remaining color-mix failures (in expected-failures.txt with exact reasons)

- **color-mix serialization form:** the two-color `in hwb` cluster needs a
  hwb-space mixing path; the `in lch`/`in oklch` single-color forms are
  still wrong. Check color-computed-powerless.html and the color-mix
  fixtures for the exact rule before changing the mixer.
- The `none` component preservation cluster is fixed (the two polar-notation
  commits above).

Note for later: `sourceHSL`'s channel helper carries a `v > 1` range
heuristic; no WPT case covers it yet, so it stays until one does.

## Needs the Maintainer

- Nothing yet.

## Log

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