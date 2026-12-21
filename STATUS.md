# Status

- **Current milestone:** M5 (colors)
- **Last done:** 2026-12-21: color-mix out-of-gamut HSL, commit b78faf5: `hslComponentsForMix` now canonicalizes each endpoint's HSL through the new `hslCanonicalize` helper ((h,-s) == (h+180,s)) — the normalization `sourceHSLLabFamilyNone` already did, extracted for sharing. Out-of-gamut sources (negative sRGB max+min) got a negative saturation from `rgbToHSL` and interpolated to the wrong sRGB. Fixed the 2 color-computed-powerless cases; unit test `testColorMixOutOfGamutLabFamilyCanonicalHSL`. EF 150 -> 148; WPT 10658/10806. check.sh green.
- **Next step:** continue M5 color clusters: color-computed-relative-color 13 — 12 need `var(--…)` source resolution (harness must substitute the custom property; evaluator reports "does not handle var(…)"), 1 is `lch(from peru calc(l*0.8) c h)` off by ~0.012 chroma; then color-computed-lab 8, alpha-color 8, color-computed-rgb 4, then singles; then M6-M10. Re-baseline `docs/FAILURES.md` (header stale at 294/10581). Latent follow-up (no fixtures yet): rec2020/display-p3 target blocks lack prophoto/a98/srgb-linear source cases.
- **Blocked on:** nothing.

## Remaining failures (EF 148)

Cluster breakdown, root causes, and the fix plan are in `docs/FAILURES.md`
(its header is stale — re-baseline it). Color (M5): color-computed-relative-color
13, color-computed-lab 8, alpha-color 8 (4 computed + 4 parsing-valid),
color-computed-rgb 4, ~12 scattered single color cases. Non-color (M6-M10):
url-request-modifiers 23 (the url() host template), random-item 19,
parse-state 12, parse-slotted 10, using-font-relative-units 9, parse-part 6,
calc-infinity-nan 4, ~25 more singles. The 3 viewport-units files (69 cases)
are now out of scope, not failures.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-21: **color-mix out-of-gamut HSL, EF 148:** commit b78faf5. color-mix in hsl converts each endpoint with rgbToHSL, which returns a negative saturation for out-of-gamut colors (negative sRGB max+min); interpolating that lands on the wrong sRGB. Folded the sign into the hue ((h, -s) == (h + 180, s)) via a new hslCanonicalize helper extracted from sourceHSLLabFamilyNone (which already did it). Fixed color-mix(in hsl, lch(0 20 180), hsl(11 33 44)) and the oklch source (WPT color-computed-powerless). EF 150 -> 148, WPT 10656 -> 10658. Unit test testColorMixOutOfGamutLabFamilyCanonicalHSL; check.sh green; pushed, CI green.

Older entries: docs/LOG.md ("M5 status history").