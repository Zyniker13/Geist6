# Status

- **Current milestone:** M5 (colors)
- **Last done:** `6a98328` (2026-12-13): achromatic hsl() is kept in HSL form so its hue survives, and the r/g/b keywords plus `in hsl` color-mix read an HSL source's sRGB channels. EF 1777 → 1771 (six `color-mix(in hsl, …)` cases fixed, no regressions).
- **Next step:** address remaining css-color failures: relative color syntax via the `sourceHSL` non-sRGB bug, cross-space color-mix with `none`, and the `alpha()` function. Then tackle M6-M10.
- **Blocked on:** nothing.

## Remaining css-color failures (EF now 1771 lines)

- Same-space two-color color-mix with `none` components (srgb, hsl, hwb, lab
  family) is fixed: the `none` component is substituted from the other color
  before interpolating, and a component both leave `none` stays `none`.
- Cross-space color-mix with `none` (e.g. `color(display-p3 ...)` against an
  sRGB endpoint) still fails; the substitution only applies within one space.
- Relative color syntax: `sourceHSL()` returns `[.none, .none, .none]` for
  non-sRGB sources, so `hsl(from <p3/lab/...> ...)` computes wrong (~175 cases
  in color-computed-none.html, plus the relative-color/powerless files).
- The `alpha()` function and one near-gray hwb hue edge case remain.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-13: `6a98328`: achromatic hsl() kept in HSL form so its hue survives; the r/g/b component reads and the `in hsl` color-mix hue rule fixed for HSL sources. EF 1777 → 1771 (six `color-mix(in hsl, …)` cases fixed, no regressions).
- 2026-12-13: `eb66b79`: color-mix substitutes a `none` component from the other color within a shared space (ColorMix.swift `cmSubstituteNoneComponents`, wired into `mixColors`). WPT 9085 → 9098/10875 (+13). EF 1790 → 1777 lines.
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