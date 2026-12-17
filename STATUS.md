# Status

- **Current milestone:** M5 (colors)
- **Last done:** 2026-12-17: color-computed-none, all 179 fixtures: color-mix() endpoints and single colors now substitute `none` per component for every target family (Color 5 §color-mix). An all-`none` source collapses to the other endpoint; hsl/hwb targets resolve lab-family and none-bearing hsl/hwb sources through rcLabFamilyTargetNone/rcHWBTargetNone (polar form when any component is `none`, else color(srgb)); lab-family targets resolve hsl/hwb sources with `none` per component by zero-filling through sRGB (rcHWBTargetNone for hwb targets); the interpolation-time gray-hue rule no longer masks a converted hue when the chroma is `none` — a `none` chroma is indeterminate, not a known gray, so hwb(180 none none) keeps its converted hue (a same-space lab-family source keeps its authored hue, a cross-space conversion masks it, and an achromatic zero fill masks the hue in all cases); EF 638 → 459 (179 fixed, 0 regressions); WPT 10237 → 10416/10875.
- **Next step:** follow the prioritized plan in `docs/FAILURES.md`: color-computed-powerless (171 — near-achromatic sources at the browser's tolerance boundary), color-computed-color-mix-function (22), color-computed-relative-color (23). Then M6-M10. Latent follow-up (no fixtures yet): the rec2020/display-p3 target blocks lack prophoto/a98/srgb-linear source cases, and cmToSRGB (xyz-target path) lacks a98/prophoto cases.
- **Blocked on:** nothing.

## Remaining failures (EF 459)

Full cluster breakdown, root causes, derived `none`-conversion math, and the prioritized fix plan
are in `docs/FAILURES.md`. Largest color clusters: color-computed-powerless
(171 — near-achromatic relative-color sources at the browser's tolerance
boundary), color-computed-color-mix-function (22),
color-computed-relative-color (23).
Also outstanding: ~12 near-gray/quantization precision cases, cross-space color-mix, and
`alpha()`. Non-color (viewport-units 66, opacity-valid 24, url-request-modifiers 23,
random-item 19) is M6-M10.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-17: color-computed-none, all 179 fixtures: color-mix() endpoints and single colors substitute `none` per component for every target family (Color 5 §color-mix): an all-`none` source collapses to the other endpoint; hsl/hwb targets resolve lab-family and none-bearing hsl/hwb sources through rcLabFamilyTargetNone/rcHWBTargetNone (polar form when any component is `none`, else color(srgb)); lab-family targets resolve hsl/hwb sources with `none` per component by zero-filling through sRGB; the interpolation-time gray-hue rule no longer masks a converted hue when the chroma is `none` — a `none` chroma is indeterminate, not a known gray, so hwb(180 none none) keeps its converted hue into lch/oklch (a same-space lab-family source keeps its authored hue, a cross-space conversion masks it, an achromatic zero fill masks the hue in every case); EF 638 → 459 (179 fixed, 0 regressions); WPT 10237 → 10416/10875. check.sh green.

- 2026-12-17: hwb() relative-color targets from none-bearing cross-space sources: rcHue/rcHWB collapsed such sources to color(component.none) because they fell through to cmToSRGB, which returns nil for none-bearing sources; added rcHWBTargetNone (per-component masks like rcLabFamilyTargetNone; w/b zero-fill through sRGB at float precision), and the hwb rc result path passes round8: false so tiny out-of-gamut channels keep their sign (the 8-bit rounding quantized them to zero and broke the WPT fuzzy skeleton comparison); updated the unit expectations that had encoded the old rounding — the two alpha-clamp cases now assert the exact float values the WPT expects and the calc() keyword cases compare components at 1e-9 accuracy (the spec formula lands one channel one ULP off; the WPT asserts these fuzzily); EF 667 → 638 (29 fixed, 0 regressions); WPT 10208 → 10237/10875. check.sh green.
