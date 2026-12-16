# Status

- **Current milestone:** M5 (colors)
- **Last done:** 2026-12-16: hsl() endpoints in color-mix() substitute per-component `none` (Color 5 §color-mix), mirroring the hwb() path — the hsl mix branch preserves `none` when reading components, substitutes each `none` from the other endpoint, returns hsl(none none none) when both endpoints are all-`none`, and otherwise mixes the authored hsl components; EF 788 → 769 (19 fixed, 0 regressions); WPT 10087 → 10106/10875.
- **Next step:** follow the prioritized plan in `docs/FAILURES.md`: color-computed-none (304 — per-family-pair `none`-aware conversions), color-computed-powerless (172 — near-achromatic sources at the browser's tolerance boundary), color-computed-color-mix-function (22), color-computed-relative-color (28). Then M6-M10.
- **Deferred (2026-12-14):** color-computed-none single (cross-family, 78) and two-color (122) groups — both need per-family-pair `none`-aware conversions; deferred in favor of smaller clusters (step 6 of the plan).
- **Blocked on:** nothing.

## Remaining failures (EF 769)

Full cluster breakdown, root causes, derived `none`-conversion math, and the prioritized fix plan
are in `docs/FAILURES.md`. Largest color clusters: color-computed-none
(304 — two-color mixes with `none` across spaces and relative-color `none`
propagation), color-computed-powerless (172 — near-achromatic relative-color
sources at the browser's tolerance boundary), color-computed-color-mix-function
(22), color-computed-relative-color (28).
Also outstanding: ~12 near-gray/quantization precision cases, cross-space color-mix, and
`alpha()`. Non-color (viewport-units 66, opacity-valid 24, url-request-modifiers 23,
random-item 19) is M6-M10.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-16: hsl() endpoints in color-mix() substitute per-component `none` (Color 5 §color-mix): the hsl mix branch read components with hslComponents, which returned nil for any `none` component and bailed the whole mix to sRGB, so `color-mix(in hsl, hsl(none ...), ...)` cases failed; it now reads them with hslComponentsForMix (preserving `none`), substitutes each `none` from the other endpoint per component, short-circuits an all-`none` pair to hsl(none none none), and otherwise mixes the authored hsl components through the same premultiplied-alpha interpolation and gray-hue-borrow logic as before (the .hwb branch already did this); unit test testColorMixHslNoneSubstitutedPerComponent; EF 788 → 769 (19 fixed: color-computed-none 7, color-computed-color-mix-function 11, color-computed-relative-color 1; 0 regressions); WPT 10087 → 10106/10875. check.sh green.

- 2026-12-16: RGB-family achromatic relative-color sources (Color 4 §13.4): isAchromaticSource() now returns true for an sRGB, sRGB-linear, display-P3, display-P3-linear, a98, proPhoto, or rec2020 source whose three channels are exactly equal (any gray, black, and white included), so its hue keyword resolves to `none` and its chroma to `0` like the hsl()/lch()/lab() achromatic cases; the comparison is exact channel equality in the source space (no sRGB round trip, so float noise cannot invent a hue), and a `none` channel keeps the source chromatic; unit test testRelativeColorRGBFamilyAchromaticSourceHasNoHue; EF 810 → 788 (22 fixed, 0 regressions); WPT 10065 → 10087/10875. check.sh green.

- 2026-12-16: achromatic relative-color sources resolve hue to `none` and chroma to `0` (Color 4 §13.4): an hsl() source with zero saturation or black/white lightness, an lch()/oklch() source with zero chroma, and a lab()/oklab() source with zero a and b have no hue or chroma to read, but the sRGB round trip turned them into nearly-gray colors whose float-noise saturation hid the zero — rcHue() now snaps an achromatic source's hue to none before the round trip, rcSpaceComponent() resolves a cross-space achromatic source's c keyword to 0 and h to none for polar targets (same-space sources keep their stored components), and sourceHSL() returns [none, 0%, l] for achromatic lab-family sources; the check is on exact zeros only (hsl(180 0.001% 50%) keeps its hue); unit test testRelativeColorAchromaticSourceHasNoHueOrChroma; EF 852 → 810 (39 fixed, 0 regressions); WPT 10026 → 10065/10875. check.sh green.

- 2026-12-16: 87d9dc0: hwb() relative-color w/b keywords read the source components as written — rcHWB() only read the authored [h, w, b] for a .hwb-space source, but an all-numeric hwb() is stored as sRGB with the components in hwbSourceComponents, so w/b fell through to the sRGB round trip (overflow w + b became a gray, 8-bit rounding destroyed near-gray precision); read hwbSourceComponents first, the same way color-mix() does; unit test testRelativeColorHwbKeywordsReadSourceComponentsAsWritten; EF 852 → 849 (3 fixed, 0 regressions); WPT 10023 → 10026/10875. check.sh green.

- 2026-12-16: c9c6c1d: hwb() endpoints in color-mix() mix from their authored components (Color 5 §color-mix): numeric hwb() stores its hue/w/b in hwbSourceComponents (the .sRGB storage is untouched, so serialization and testHWBComponents are unchanged), cmSubstituteNoneComponents preserves the field when it rebuilds a color, and the hwb mix branch reads components as written, substitutes a none component from the other endpoint per component, returns hwb(none none none) when both endpoints are all-none, and converts the mixed components with round8: false so the result keeps float precision (the hwb() serializer rounds, the color() serializer does not); the gray-hue rule and hue interpolation are unchanged; unit tests testColorMixHwbSourceMixesInAuthoredComponents + testColorMixHwbNoneSubstitutedPerComponent; EF 883 → 852 (31 fixed, 0 regressions); WPT 9992 → 10023/10875. check.sh green.

- 2026-12-16: lab-family target keywords in calc() read the target space (Color 5 §relative-color): resolveKeywordNative resolves a lab-family target's l/lightness, a/b, c/chroma, and h/hue against the source converted into the target space (rcSpaceComponent), mirroring the WPT-pinned non-calc resolveComponent — so `oklch(from green pow(l, 1) c h)` gets green's oklch L 0.519752 instead of its HSL lightness (25.098, clamped to 1 by the oklch target), `lch(from blue calc((49.44 - l) * infinity) 0 0)` gets blue's lch L, and `oklch(from lch(20 0.01 180) l calc(c * 1000) h)` converts through; the alpha check now only sees non-lab-family targets, so `a` is the a* channel in every position for them; unit test testRelativeColorTargetSpaceKeywordsInMathFunctions (RED first: calc path returned oklch(1 ...), direct path oklch(0.51975183 ...)); EF 886 → 883 (3 fixed, 0 regressions; 14 powerless calc(c * 1000) entries re-annotated — c now resolves in the target space, still failing on c/h); WPT 9989 → 9992/10875.

- 2026-12-16: relative-color math-function components on both evaluation paths (Color 5 §relative-color, Values 4 §10): the color parser accepts any math function as a relative-color component (isMathFunctionComponent routes it through resolveCalcComponent wrapped as calc(), so the calc evaluator does the work; a none bound is ±infinity); the value evaluator's numeric-expression validator accepts the component keywords (r, g, b, a, h, s, l, c, w) as operands, and evaluateFunction falls back to the color parser for functions it does not compute, so `rgb(from red clamp(r, 30, 300) g b)` evaluates to `color(srgb 1 0 0)` through parseValue/evaluateValue (the css-values fixtures' path); unit tests testRelativeColorMathFunctionComponents + testRelativeColorThroughValueEvaluator; EF 895 → 886 (9 fixed, 0 regressions; the oklch pow case re-annotated — it now parses and evaluates, failing on the keyword-resolution scale bug instead); WPT 9980 → 9989/10875.
