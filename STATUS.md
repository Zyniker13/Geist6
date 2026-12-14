# Status

- **Current milestone:** M5 (colors)
- **Last done:** 2026-12-14: relative-color hsl()/hwb() sources keep float precision and numbers serialize without exponents (hwbToSRGB's w+b >= 1 gray path unrounded; serializeNumber rewrites scientific notation; d626240); EF 1062 → 1041 (21 fixed, 0 regressions); WPT 9813 → 9834/10875.
- **Next step:** follow the prioritized plan in `docs/FAILURES.md`: color-computed-powerless (327 — `calc()` scaling + HWB achromatic), color-computed-none (318), color-computed-relative-color (113 — hueless hue serializing as `none` for achromatic lch/oklch sources; 4 rec2020-target cases need the rec2020 sRGB conversion matrix), color-computed-color-mix-function (50). Then M6-M10.
- **Deferred (2026-12-14):** color-computed-none single (cross-family, 78) and two-color (122) groups — both need per-family-pair `none`-aware conversions; deferred in favor of smaller clusters (step 6 of the plan).
- **Blocked on:** nothing.

## Remaining failures (EF 1041)

Full cluster breakdown, root causes, derived `none`-conversion math, and the prioritized fix plan
are in `docs/FAILURES.md`. Largest color clusters: color-computed-powerless
(327 — `calc()` scaling + HWB achromatic), color-computed-none (318 — two-color
mixes with `none` across spaces and relative-color `none` propagation),
color-computed-relative-color (113), color-computed-color-mix-function (50).
Also outstanding: ~12 near-gray/quantization precision cases, cross-space color-mix, and
`alpha()`. Non-color (viewport-units 66, opacity-valid 24, url-request-modifiers 23,
random-item 19) is M6-M10.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-14: d626240: relative-color hsl()/hwb() sources keep float precision — hwbToSRGB's w+b >= 1 gray path no longer rounds (hwb(180 100% 100%) is gray 127.5, so hsl(from hwb(180 100% 100%) h s l) is hsl(none 0% 50%), not 50.196%), and hslToSRGB keeps float channels; the w+b < 1 mix still rounds so a near-white hwb collapses to true gray for color-mix(); serializeNumber rewrites Swift's scientific notation as plain decimal and guards the integer path against the Int64 trap (serializeAlpha shares it); unit tests testTinyComponentsSerializeAsPlainDecimal + testRelativeColorHWBSourceKeepsFloatPrecision; EF 1062 → 1041 (21 fixed: 20 color-computed-powerless + 1 color-mix-function, 0 regressions); WPT 9813 → 9834/10875. check.sh green.
- 2026-12-14: 510fafc: wide-gamut r/g/b targets convert their sources — rcSRGBKeyword's display-p3 branch routes every convertible source (sRGB any notation, xyz-family, lab-family) through gamma-encoded sRGB then ccSrgbToP3; same-space display-p3 sources still pass through; EF 1072 → 1062 (10 fixed, 0 regressions); WPT 9803 → 9813/10875. check.sh green. a98/prophoto/rec2020 targets still need their sRGB matrices (4 rec2020 EF cases).
- 2026-12-14: be6d35f (two fixes in one commit): relative-color xyz x/y/z keyword resolution (rcXYZComponent: same-space passthrough, otherwise sRGB → XYZ matrix per target white point; componentsIndexForKeyword extended) + srgbComponents notation detection (isColorFunction || v <= 1 replaces the v > 1 heuristic that mangled out-of-gamut [0,1] components). EF 1092 → 1072 (20 fixed: 16 xyz x/y/z + 4 srgb/rgb-inner sRGB round-trips, 0 regressions); WPT 9783 → 9803/10875. check.sh green.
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
