# Status

- **Current milestone:** M5 (colors)
- **Last done:** 2026-12-14: wide-gamut color() sources (display-p3, xyz, xyz-d50, xyz-d65) convert to gamma-encoded sRGB wherever sRGB channels are needed — EF 1168 → 1092 (76 fixed, 0 regressions); WPT 9707 → 9783/10875.
- **Next step:** follow the prioritized plan in `docs/FAILURES.md`: color-computed-powerless (327 — `calc()` scaling + HWB achromatic), color-computed-none (318), color-computed-relative-color (143 — the re-annotated entries point at hueless hue serializing as `none` for achromatic lch/oklch sources and a unit bug in the xyz-d50/xyz-d65 `x y z` round-trip), color-computed-color-mix-function (50). Then M6-M10.
- **Deferred (2026-12-14):** color-computed-none single (cross-family, 78) and two-color (122) groups — both need per-family-pair `none`-aware conversions; deferred in favor of smaller clusters (step 6 of the plan).
- **Blocked on:** nothing.

## Remaining failures (EF 1092)

Full cluster breakdown, root causes, derived `none`-conversion math, and the prioritized fix plan
are in `docs/FAILURES.md`. Largest color clusters: color-computed-powerless
(327 — `calc()` scaling + HWB achromatic), color-computed-none (318 — two-color
mixes with `none` across spaces and relative-color `none` propagation),
color-computed-relative-color (143), color-computed-color-mix-function (50).
Also outstanding: the sRGB → xyz `x y z` direction (nested relative-color
round-trips), ~12 near-gray/quantization precision cases, cross-space color-mix, and
`alpha()`. Non-color (viewport-units 66, opacity-valid 24, url-request-modifiers 23,
random-item 19) is M6-M10.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-14: wide-gamut color() sources (display-p3, xyz, xyz-d50, xyz-d65) convert to gamma-encoded sRGB wherever sRGB channels are needed: cmToSRGB gained the wide-gamut cases (ccP3ToSrgb/ccXyzD65ToSrgb/ccXyzD50ToSrgb via cmNumericTriple) and srgbComponents now delegates non-sRGB sources to cmToSRGB (before: nil → invalid); fixes the 2 relative-color-out-of-gamut + 2 color-mix-out-of-gamut cases plus the color-mix(in hsl/hwb, lab-family-source) cluster; unit test testWideGamutColorSourcesConvertToSRGB (4 fixture cases); EF 1168 → 1092 (76 fixed, 0 regressions, 28 already-failing entries re-annotated); WPT 9707 → 9783/10875. check.sh green.
- 2026-12-14: lab-family relative-color sources (lab/lch/oklab/oklch) now convert to gamma-encoded sRGB when an r/g/b keyword resolves them (rcSRGBKeyword gained the lab-family cases; new rcLabFamilySRGBComponent normalizes percentages per space and keeps the none-at-position rule); before, the raw L/a/b passed through as r/g/b; unit test testRelativeColorLabFamilySourceConvertsToSRGB (8 fixture cases + all-none control); EF 1180 → 1168 (12 fixed: 8 relative-color-out-of-gamut + 4 color-computed-relative-color, 0 regressions); WPT 9695 → 9707/10875. check.sh green.
- 2026-12-14: hwb() double-rounding fix in hwbToSRGB: the pure-hue triangle (HSL(H, 100%, 50%)) is computed unrounded instead of via the 8-bit-rounded hslToSRGB output (hsl 90 is rgb(127.5, 255, 0); rounding before the mix gave 192 instead of 191); unit test testHWBMixDoesNotDoubleRound (6 cases); EF 1184 → 1180 (4 fixed: color-computed-hwb, 0 regressions — one relative-color entry only re-annotated, still failing on its alpha bug); WPT 9691 → 9695/10875. check.sh green.
- 2026-12-14: color() syntax rules in parseColorFunction: top-level commas rejected (Color 4: "Using commas inside this function is an error"; commas nested in calc()/clamp() stay legal) and lab-family spaces (lab/oklab/lch/oklch) restricted to number/none components in color() notation (rgb-family keeps mixed %/number); unit test testColorFunctionSyntaxRules (8 cases); EF 1187 → 1184 (3 fixed: color-invalid-lab 2 + color-invalid-color-function 1, 0 regressions); WPT 9688 → 9691/10875. check.sh green.
- 2026-12-14: relative-color angle validity in isRelativeComponentValid: angles (deg/grad/rad/turn) only in hue positions of hue families (hsl/hwb index 0, lch/oklch index 2); never valid in rgb()/lab()/oklab() targets; unit test testRelativeColorAngleRules (12 cases); EF 1193 → 1187 (6 color-invalid-relative-color fixed, 0 regressions); WPT 9682 → 9688/10875. check.sh green.
- 2026-12-14: legacy comma hsl()/hsla() grammar in parseHSLish: saturation and lightness must be percentages (bare number or `none` rejected; modern space syntax unchanged); unit test testLegacyHslSyntaxRules (11 cases); EF 1199 → 1193 (6 fixed, 0 regressions); WPT 9676 → 9682/10875. check.sh green.
- 2026-12-14: legacy comma rgb()/rgba() grammar rules in parseRGBish: reject the `none` keyword and mixed number/percentage components (alpha exempt from uniformity); unit test testLegacyRgbSyntaxRules (12 cases); EF 1207 → 1199 (8 fixed: 6 color-invalid-rgb + 2 color-invalid, 0 regressions); WPT 9668 → 9676/10875. check.sh green.
- 2026-12-14: strip CSS comments in parseColor (cssStripComments) so `/* … */` doesn't break color parsing; unit test testCommentsDoNotAffectColorParsing (3 cases); EF 1209 → 1207 (2 fixed, 0 regressions); WPT 9666 → 9668/10875. check.sh green.
- 2026-12-14: `calc()` ±infinity/NaN components clamp in rgb()/rgba()/color()/lab-family parses (stripTrailingUnit + parseAlpha) + 2 unit tests; EF 1232 → 1209 (23 fixed, 0 regressions); WPT 9643 → 9666/10875. check.sh green.
- 2026-12-14: color-mix() single all-`none` color yields the mix space with all-`none` (Color.swift single-color mix path) + 2 unit tests; EF 1257 → 1232 (25 fixed, 0 regressions); WPT 9618 → 9643/10875. check.sh green.
- 2026-12-14: color-mix() single hwb() source into hsl (ColorMix.swift `cmHWBToHSLComponents` + Color.swift single-color mix path) + 3 unit tests; EF 1264 → 1257 (7 fixed, 0 regressions); WPT 9611 → 9618/10875. check.sh green.
- 2026-12-13: color-mix() lab-family none-aware conversion (ColorConvert.swift `ccLabToOklab`/`ccOklabToLab`, ColorMix.swift `cmLabFamilyComponentsInSpace` + mix/single paths) + EF regen; EF 1368 → 1264 (104 fixed, 0 regressions); WPT 9507 → 9611/10875.
- 2026-12-13: color-mix() into srgb none-aware conversion (ColorMix.swift `cmToSRGBNoneAware` + Color.swift mix/single paths) + 7 unit tests; EF 1425 → 1368 (57 fixed, 0 regressions); WPT 9450 → 9507/10875.
- 2026-12-13: `docs/FAILURES.md`: prioritized fix plan for the remaining 1425 EF lines — cluster sizes (color-computed-none 505, powerless 379, relative-color 149, color-mix 58), root causes, and the derived HWB→HSL `none` math. Docs only; WPT unchanged at 9450/10875.
- 2026-12-13: `1d94e96`: wide-gamut relative-color r/g/b sources convert to sRGB (Color.swift) + 2 unit tests; EF 1446 → 1425 (21 fixed, 0 regressions); WPT 9429 → 9450/10875. check.sh green.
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