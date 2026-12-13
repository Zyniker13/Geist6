# Status

- **Current milestone:** M5 (colors)
- **Last done:** CSS Color 4 conversion layer `Sources/CSS/ColorConvert.swift`
  (2026-12-12): sRGB↔linear↔XYZ D65↔Bradford D50↔lab↔lch and ↔oklab↔oklch,
  transcribed from the spec §19 reference and validated against it and the WPT
  fixtures (white→oklab/lab exact; blue→lab and the no-space
  `color-mix(white, blue)`=oklab(0.726 -0.016 -0.156) match). 11 unit tests
  (ColorConvertTests). Not wired into `mixColors()` yet, so behavior is
  unchanged: check.sh green, 68 XCTest, WPT 8568/10875.
- **Next step:** wire ColorConvert into `mixColors()` for same-space
  `in lab`/`lch`/`oklab`/`oklch` interpolation, the no-space→oklab default, and
  `none`-component substitution; add lab/oklab/lch/oklch serializers; then
  regenerate EF. Then the near-gray hwb edge case and the M6/M5 remainders.
- **Blocked on:** nothing.

## Remaining color-mix failures (in expected-failures.txt with exact reasons)

- The two-color `in hwb` cluster is fixed by the native hwb mixing path.
- **Near-gray edge case (1 case):** `color-mix(in hwb, hsl(180 0.001% 50%),
  hwb(11 33 44))`. The browser treats the near-gray endpoint as gray and
  takes the other hue, but separates `0.001%` from its `0.0011%`, `49.998%`,
  and `49.999%` siblings only via full-precision saturation. Our sRGB
  components are rounded to 8 bits, so all four are identical here; fixing
  it needs a full-precision path. Left as a known failure.
- The `in lch`/`in oklch`/`in lab`/`in oklab` clusters and the no-space
  (default oklab) cases are the next step's target: ColorConvert.swift now has
  the matrices, but `mixColors()` does not use them yet (it falls back to sRGB
  and rejects no-space input), so they remain expected failures.

Note for later: `sourceHSL`'s channel helper carries a `v > 1` range
heuristic; no WPT case covers it yet, so it stays until one does.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-12: CSS Color 4 conversion layer ColorConvert.swift (sRGB, XYZ,
  lab, lch, oklab, and oklch per the §19 reference, validated against the
  fixtures) plus 11 unit tests; not wired into mixColors() yet, so WPT is
  unchanged at 8568/10875. check.sh green.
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