# Status

- **Current milestone:** M5 (colors)
- **Last done:** M5 WPT fuzzy comparison rewrite (2026-12-12): the harness now compares fuzzy color cases the way the WPT's `fuzzy_compare_colors` does (numbers within 0.01, format identical) in `Tests/Conformance/WPTFuzzyCompare.swift`, replacing the sRGB-channel comparison; the EF-exact test gained a `WPT_DUMP_EXPECTED_FAILURES` dump for regenerating the list; expected-failures.txt regenerated: 483 cases removed, 75 newly-surfaced failures added (WPT total 8447/10875, up from 8039).
- **Next step:** the 75 newly-surfaced failures, in three clusters (see below), then the M6/M5 remainders (the space-to-space conversion matrices for the lab-family/xyz clusters, property-aware validation) and the M8 cascade.
- **Blocked on:** nothing.

## The WPT fuzzy comparison rewrite (LANDED) and the 75 surfaced failures

The harness compared fuzzy cases by parsing both sides to sRGB channels and
comparing within 1.5/255 — which only works for sRGB colors and masks
serialization differences. It now runs the WPT's own comparison
(`fuzzy_compare_colors`: the numbers within epsilon, the format identical)
from `Tests/Conformance/WPTFuzzyCompare.swift`, the same code the probe uses.
Gained 483 cases (443 relative-color, 34 none, 6 powerless).

The rewrite surfaced 75 cases the channel comparison masked; they are now
listed in expected-failures.txt with their exact reasons, in three clusters:

- **Bare-number scaling (27):** `rgb(from rebeccapurple 25 g b / alpha)`
  serializes `color(srgb 25 ...)` but a bare number in an rgb()/hwb()
  component position is 0-255 and must normalize to 25/255 = 0.098. The
  normalization is bare-number-specific: a component KEYWORD (r/g/b) resolves
  to the source's already-[0, 1] value and must NOT be divided again. The fix
  distinguishes a bare-number token from a keyword token in
  `parseRelativeNotation`'s component loop.
- **color-mix / relative serialization form (29):** `color-mix(in srgb, red)`
  serializes `rgb(255, 0, 0)` but the WPT expects `color(srgb 1 0 0)`; the
  computed form and unit scale need to match the WPT's expectations (check
  color-computed-powerless.html and the color-mix fixtures for the exact
  rule before changing the serializer).
- **`none` component preservation (19):** `hsl(from hsl(none 50% 50%) h s l)`
  and `color-mix(in hsl, hsl(none 50% 50%))` expect `hsl(none 50% 50%)` — a
  `none` component stays `none` in the target function's notation instead of
  resolving to 0 and converting to sRGB.

## Needs the Maintainer

- Nothing yet.

## Log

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