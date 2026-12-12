# Status

- **Current milestone:** M5 (colors)
- **Last done:** `sourceComponent` range detection keyed on `isColorFunction` (2026-12-12): a `color()` source or color-mix result stores [0, 1] components even out of gamut, so the r/g/b keywords resolve to the source's own values instead of reading 1.7 as 0-255. ColorTests.swift covers it; EF regenerated: 20 cases removed. WPT total 8490/10875.
- **Next step:** the 48 remaining surfaced failures (see below), then the M6/M5 remainders (the space-to-space conversion matrices for the lab-family/xyz clusters, property-aware validation) and the M8 cascade.
- **Blocked on:** nothing.

## The WPT fuzzy comparison rewrite (LANDED) and the 48 remaining surfaced failures

The harness compared fuzzy cases by parsing both sides to sRGB channels and
comparing within 1.5/255 — which only works for sRGB colors and masks
serialization differences. It now runs the WPT's own comparison
(`fuzzy_compare_colors`: the numbers within epsilon, the format identical)
from `Tests/Conformance/WPTFuzzyCompare.swift`, the same code the probe uses.
Gained 483 cases (443 relative-color, 34 none, 6 powerless).

The rewrite surfaced 75 cases the channel comparison masked. 27 are fixed
(bare-number scaling, 23; `sourceComponent` range detection, 4; both landed
above, ColorTests.swift covers the model). The same `sourceComponent` fix
also removed 16 older expected-failures entries: the out-of-gamut keyword
cases over a98-rgb, rec2020, prophoto-rgb, and display-p3 sources. The
remaining 48 surfaced failures are listed in expected-failures.txt with
their exact reasons, in two clusters:

- **color-mix / relative serialization form (38):** `color-mix(in srgb, red)`
  serializes `rgb(255, 0, 0)` but the WPT expects `color(srgb 1 0 0)`; nine
  `color-mix(in hsl, ...)` cases expect the `hsl(...)` form. The computed
  form and unit scale need to match the WPT's expectations (check
  color-computed-powerless.html and the color-mix fixtures for the exact
  rule before changing the serializer).
- **`none` component preservation (10):** `hsl(from hsl(none 50% 50%) h s l)`
  expects `hsl(none 50% 50%)` — a `none` component stays `none` in the
  target function's notation instead of resolving to 0 and converting to
  sRGB. The display-p3/xyz-source variants of the same shape are already
  listed from before.

A related note for later: `sourceHSL`'s channel helper carries the same
`v > 1` range heuristic; no WPT case covers it yet, so it stays until one
does (an out-of-gamut `color()` source read through h/s/l keywords would
misread the same way).

## Needs the Maintainer

- Nothing yet.

## Log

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