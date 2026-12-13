# Status

- **Current milestone:** M5 (colors)
- **Last done:** `214c44b` (2026-12-13): display-p3 and xyz-d50 conversions to and from sRGB added to ColorConvert.swift, verified against the WPT color-computed-none fixtures and round-tripped, with five new unit tests. Building block for the wide-gamut cluster; not wired into color-mix or relative-color yet, so WPT is unchanged at 9429/10875.
- **Next step:** wire the new display-p3/xyz-d50 conversions (214c44b) into `cmToSRGB` (ColorMix.swift) and the relative-color conversion path: add the wide-gamut cases to the switch, resolving `none` the way `cmNumericTriple` does, then regenerate EF. After that the large remaining css-color clusters: `none` propagation for partially-`none` sources (color-computed-none, ~522), `calc()` scaling inside relative-color components (color-computed-powerless), cross-space color-mix, and the `alpha()` function. Then M6-M10.
- **Blocked on:** nothing.

## Remaining css-color failures (EF now 1446 lines)

- Relative color: target-space component resolution, all-`none`-source
  preservation, and non-hsl sources via sRGB are fixed. A partially-`none`
  source (e.g. `hwb(none 25% 25%)`) still yields all-`none`; it needs
  per-component `none` propagation through the conversion (~522 in
  color-computed-none). ~12 near-gray/quantization precision cases remain
  (8-bit hslToSRGB rounding; exact-zero achromatic detection).
- `calc()` inside a relative-color component mis-scales
  (color-computed-powerless).
- Wide-gamut sources (display-p3/rec2020/xyz) are not converted to sRGB, so
  out-of-gamut relative-color and color-mix cases fail (negative / >1 values).
- Cross-space color-mix (e.g. `in hsl` with a display-p3 endpoint) and the
  `alpha()` function remain.
- Non-color clusters (viewport-units, opacity-valid, url-request-modifiers,
  parse-state/slotted) are lower priority.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-13: `214c44b`: display-p3 and xyz-d50 conversions to and from sRGB (ColorConvert.swift) + 5 fixture-verified unit tests; not wired yet, WPT unchanged at 9429/10875.
- 2026-12-13: `e6a83ee`: hsl()/hwb() from non-hsl sources convert through sRGB (cmToSRGB); achromatic sources serialize hue as none. EF 1474 → 1446 (28 fixed, 0 regressions). WPT 9401 → 9429/10875.
- 2026-12-13: `f8bbf12`: relative-color resolves components in the target space (lab/lch/oklab/oklch/hwb families), preserves `none` across spaces, fixes the Optional.none-vs-ColorComponent.none bug. EF 1771 → 1474 (297 fixed, 0 regressions). WPT 9401/10875.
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