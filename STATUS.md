# Status

- **Current milestone:** M5 (colors)
- **Last done:** `4f70913` (2026-12-13): fix none alpha handling in mixColors. When a color has `none` alpha in a color-mix, substitute from the other color instead of treating it as opaque. WPT 9080 → 9083/10875 (+3). EF 1795 → 1792 lines.
- **Next step:** address remaining css-color failures (1609 total: ~744 color-mix + ~865 others including relative color syntax, alpha() function, and none-component handling in hsl/hwb paths). Then tackle M6-M10.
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
  (default oklab) cases are the next step's target: ColorConvert.swift has
  the matrices, but `mixColors()` does not use them yet (it falls back to sRGB
  and rejects no-space input), so they remain expected failures. `6984b2d`
  changed their `got` to function form but did not fix them — they need the
  conversion wiring.

Note for later: `sourceHSL`'s channel helper carries a `v > 1` range
heuristic; no WPT case covers it yet, so it stays until one does.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-13: `0fd8385`: premultiplied-alpha interpolation for hsl/hwb color-mix. WPT 9050 → 9080/10875 (+30). EF 1825 → 1795 lines.
- 2026-12-13: `e50b9ea`: lab-family color-mix with premultiplied-alpha interpolation (ColorMix.swift, Color.swift changes, EF regen). WPT 8657 → 9050/10875 (+393). CI green.
- 2026-12-12: `6984b2d`: lab()/lch()/oklab()/oklch() serialize in function form (isColorNotation flag + serializeLabLike), +3 unit tests; WPT 8568 -> 8657/10875 (+89). check.sh green.
- 2026-12-12: CSS Color 4 conversion layer ColorConvert.swift (§19 matrices) + 11 unit tests; not wired into mixColors() yet, so WPT unchanged at 8568/10875.
- 2026-12-12: gated docs/PERF.md recording behind RECORD_PERF; ordinary swift test runs no longer dirty the tracked perf file (ScalingTests gate test added).
- 2026-12-12: native hwb-space color-mix path + hue-weight fix (EF -55, +1 near-gray regression): WPT total 8568/10875.
- 2026-12-12: `8512eb5`: hwb() keeps its components when any is none, bare-number wh/bl as percentages (EF -20): WPT total 8513/10875.
- 2026-12-12: `9ade052`: hsl() keeps its form when any component is none (EF -3): WPT total 8493/10875.
- 2026-12-12: `sourceComponent` range detection keyed on `isColorFunction` (EF -20): WPT total 8490/10875.
- 2026-12-12: bare-number scaling in relative-color components fixed (EF -23): WPT total 8470/10875.
- 2026-12-12: WPT fuzzy comparison rewrite (WPTFuzzyCompare.swift) + EF dump feature; WPT total 8447/10875. History in docs/LOG.md.