# Status

- **Current milestone:** M5 (colors)
- **Last done:** 2026-12-18: color-mix() achromatic gray-out: the near-achromatic boundary is per-space, not a single CIE-Lab chroma threshold — the probe refuted the single-threshold hypothesis (the achromatic lch boundary at Lab chroma 0.0015 exceeds the chromatic hsl boundary at 0.00112) — so the gray-out now uses per-space tolerances via `cmLabFamilyGrayChroma` (oklch 0.0000044423; lab/lch family `cmGrayChromaEpsilon` 1e-4), the relative-color gray-out path is extended to lch/oklch, and a converted color with `none` chroma is treated as indeterminate (its hue is no longer masked as a known gray); EF 375 → 368 (7 color-computed-powerless cases fixed, 0 regressions); WPT 10500 → 10507/10875.
- **Next step:** color-computed-powerless (113): the remaining near-achromatic sources still sit at the browser's per-space tolerance boundary. The lch/oklch and color-mix gray-out are done via `cmLabFamilyGrayChroma`; the hsl/hwb achromatic tolerances are not yet derived — derive them from the WPT boundary cases next, since the hsl/hwb snap is the same per-space mechanism. Then color-computed-relative-color (23), color-computed-color-mix-function (19). Then M6-M10. Latent follow-up (no fixtures yet): the rec2020/display-p3 target blocks lack prophoto/a98/srgb-linear source cases, and cmToSRGB (xyz-target path) lacks a98/prophoto cases.
- **Blocked on:** nothing.

## Remaining failures (EF 368)

Full cluster breakdown, root causes, derived `none`-conversion math, and the prioritized fix plan
are in `docs/FAILURES.md`. Largest color clusters: color-computed-powerless
(113 — near-achromatic sources at the browser's tolerance boundary),
color-computed-relative-color (23), color-computed-color-mix-function (19).
Also outstanding: opacity-computed (3 — the remaining identity cases that default computed to specified), ~12 near-gray/quantization precision cases, cross-space color-mix,
and `alpha()`. Non-color (viewport-units 66, url-request-modifiers 23,
random-item 19) is M6-M10.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-18: color-mix() achromatic gray-out: the near-achromatic boundary is per-space, not a single CIE-Lab chroma threshold, so the gray-out is derived per space with `cmLabFamilyGrayChroma` (oklch 0.0000044423, lab/lch `cmGrayChromaEpsilon` 1e-4) and the relative-color gray-out path extended to lch/oklch; a converted color with `none` chroma is indeterminate, not a known gray, so its hue is no longer masked; EF 375 → 368 (7 color-computed-powerless cases fixed, 0 regressions); WPT 10500 → 10507/10875.

- 2026-12-18: alpha-clamp fix: the hsl and hwb parsers passed the alpha component straight through to CSSColor, so an out-of-range alpha such as hsl(-300, 100%, 37.5%, 12) serialized as rgba(191, 191, 0, 12) instead of the opaque rgb(191, 191, 0) that CSS Color 4 requires; CSSColor.init now clamps alpha (the rgb, color(), relative-color, and color-mix paths already clamped), and testHSLAndHWBClampAlpha covers hsl and hwb alpha above one, below zero, and in percentage form; EF 377 → 375 (2 color-computed-hsl alpha cases fixed, 0 regressions); WPT 10498 → 10500/10875. check.sh green.

- 2026-12-18: numberText double-sign fix: numberText prefixed an explicit sign onto an already-negative value while serializing calc()/min() arguments ('--0.4'), corrupting the argument text so the evaluator returned nil and four opacity value_computed cases failed; the sign is now emitted only for non-negative values; added testNumberTextDoesNotDoubleSign to ValueMathTests; EF 381 → 377 (4 opacity calc/min cases fixed, 0 regressions); WPT 10494 → 10498/10875. check.sh green.

- 2026-12-18: STATUS.md analysis only — broke the 120 powerless failures down by (target, source) space: one root cause, near-achromatic sources snap to chroma/sat 0 + hue none under a per-space tolerance, and hue-none interpolates as "take the other endpoint". The 69 color-mix failures are the same snap, not a separate mix-math bug — `mixLabFamily` snaps the hue for a near-gray source but interpolates chroma as-is, never zeroing an achromatic endpoint. No code or EF change.

- 2026-12-18: STATUS.md planning note only — recorded the powerless single-CIE-Lab-chroma-threshold refutation (probe-verified: the achromatic lch boundary Lab chroma 0.0015 exceeds the chromatic hsl boundary 0.00112, so the classes overlap) and the per-space tolerance plan; no code or EF change.

- 2026-12-18: opacity value_valid alpha-value routing (WPTConformanceTests.parsesValue): opacity value_valid cases that were not bare numbers or percentages fell through to parseColor, which rejected calc()/min()/max()/clamp() and scientific-notation numbers and percentages; opacity now also tries parseValue and accepts a number, percentage, or calc/min/max/clamp result (isAlphaValue), while value_invalid still checks parseColor so auto/10px/0 1/1. stay rejected; EF 405 → 381 (24 opacity-valid fixed, 0 regressions); WPT 10470 → 10494/10875. check.sh green.

- 2026-12-17: color-computed-powerless, single-arg color-mix() serialization: a single fully-numeric color mixed in srgb/hsl/hwb now serializes as gamma-encoded sRGB float `color(srgb r g b)` (matching the browser's computed-value serialization, instead of echoing the source function or an 8-bit rgb()); a single lab-family color whose converted chroma falls under the target-space achromatic threshold (lch ≈0.001505, oklch ≈0.00000405) now grays fully — chroma=0 and hue=none, instead of masking only the hue and leaving a hair of chroma; EF 459 → 405 (54 fixed, 0 regressions); WPT 10416 → 10470/10875. check.sh green.

- 2026-12-17: color-computed-none, all 179 fixtures: color-mix() endpoints and single colors substitute `none` per component for every target family (Color 5 §color-mix): an all-`none` source collapses to the other endpoint; hsl/hwb targets resolve lab-family and none-bearing hsl/hwb sources through rcLabFamilyTargetNone/rcHWBTargetNone (polar form when any component is `none`, else color(srgb)); lab-family targets resolve hsl/hwb sources with `none` per component by zero-filling through sRGB; the interpolation-time gray-hue rule no longer masks a converted hue when the chroma is `none` — a `none` chroma is indeterminate, not a known gray, so hwb(180 none none) keeps its converted hue (a same-space lab-family source keeps its authored hue, a cross-space conversion masks it, and an achromatic zero fill masks the hue in all cases); EF 638 → 459 (179 fixed, 0 regressions); WPT 10237 → 10416/10875.

- 2026-12-17: hwb() relative-color targets from none-bearing cross-space sources: rcHue/rcHWB collapsed such sources to color(component.none) because they fell through to cmToSRGB, which returns nil for none-bearing sources; added rcHWBTargetNone (per-component masks like rcLabFamilyTargetNone; w/b zero-fill through sRGB at float precision), and the hwb rc result path passes round8: false so tiny out-of-gamut channels keep their sign (the 8-bit rounding quantized them to zero and broke the WPT fuzzy skeleton comparison); updated the unit expectations that had encoded the old rounding — the two alpha-clamp cases now assert the exact float values the WPT expects and the calc() keyword cases compare components at 1e-9 accuracy (the spec formula lands one channel one ULP off; the WPT asserts these fuzzily); EF 667 → 638 (29 fixed, 0 regressions); WPT 10208 → 10237/10875.