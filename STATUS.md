# Status

- **Current milestone:** M5 (colors)
- **Last done:** bare-number scaling in relative-color components (2026-12-12): a bare number in an r/g/b position of an rgb()/rgba() target is 0-255 and now normalizes to [0, 1] (25 → 0.098, 255 → 1); component keywords are not divided again. ColorTests.swift covers it; EF regenerated: 23 cases removed. WPT total 8470/10875.
- **Next step:** the 52 remaining surfaced failures (see below), then the M6/M5 remainders (the space-to-space conversion matrices for the lab-family/xyz clusters, property-aware validation) and the M8 cascade.
- **Blocked on:** nothing.

## The WPT fuzzy comparison rewrite (LANDED) and the 52 remaining surfaced failures

The harness compared fuzzy cases by parsing both sides to sRGB channels and
comparing within 1.5/255 — which only works for sRGB colors and masks
serialization differences. It now runs the WPT's own comparison
(`fuzzy_compare_colors`: the numbers within epsilon, the format identical)
from `Tests/Conformance/WPTFuzzyCompare.swift`, the same code the probe uses.
Gained 483 cases (443 relative-color, 34 none, 6 powerless).

The rewrite surfaced 75 cases the channel comparison masked. 23 are fixed
(bare-number scaling, landed above; ColorTests.swift covers the model).
The remaining 52 are listed in expected-failures.txt with their exact
reasons, in three clusters:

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
- **`color(from ...)` keyword resolution (4):** `color(from color(srgb 1.7
  1.5 1.3) srgb r g b)` resolves the keywords through `sourceComponent`,
  whose `v > 1` range detection misreads an out-of-gamut `color()` value
  (1.7) as 0-255. The fix should key on `isColorFunction` instead of the
  value's range — but check how `color-mix` results store their components
  first, since they also carry `isColorFunction`.

## Needs the Maintainer

- Nothing yet.

## Log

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