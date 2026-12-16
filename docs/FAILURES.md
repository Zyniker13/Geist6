# Remaining WPT failures — analysis and fix plan

Snapshot: WPT 10119/10875, `expected-failures.txt` = 756 lines (2026-12-16).
Split: **584 css-color**, **172 non-color**. Nearly all color failures are in
`css/css-color/parsing`, so closing M5 is almost entirely a css-color problem. `STATUS.md` carries the current
milestone; this file is the work plan for draining the list (M10's "done when" is an empty EF).

Cluster sizes come from grouping EF lines on their `"file"` value; root causes were confirmed by
reading `Sources/CSS/Color.swift`, `ColorMix.swift`, and `ColorConvert.swift` and sampling inputs.

## Color clusters (css-color, 584 cases)

| Cluster (file) | Cases | Root cause | Status |
|---|---|---|---|
| color-computed-none | 291 | partially-`none` source collapses to all-`none` | diagnosed (below); single-color + hwb-source relative-color + hwb-in-hsl color-mix slices done |
| color-computed-powerless | 172 | near-achromatic sources the browser treats as achromatic (tolerance) | partly diagnosed |
| color-computed-color-mix-function | 22 | `color-mix` hue interpolation + `none` endpoints | needs diagnosis |
| color-computed-relative-color | 28 | relative-color resolution (alpha/`/ ` position suspected); achromatic-hue subset fixed 2026-12-16 | needs diagnosis |
| opacity-valid / opacity-computed | 24 / 7 | `opacity` value parsing/serialization | needs diagnosis |
| color-computed-lab / -hwb | 8 / 2 | lab/hwb computed serialization | needs diagnosis |

The first four clusters are 513 of the 584 color failures; everything else is ≤ 33 each.
color-mix-out-of-gamut, relative-color-out-of-gamut, and the color-valid/invalid
clusters are fully fixed (0 cases left). hwb endpoints now mix from their authored
components (`c9c6c1d`: 31 cases across these clusters). hsl endpoints now substitute
per-component `none` in color-mix (2026-12-16: 19 cases across these clusters). hwb() sources in relative-color now read h/s/l per-component via cmHWBToHSLComponents (2026-12-16: 6 cases). hwb() endpoints in color-mix(in hsl) now substitute per-component `none` (2026-12-16: 7 cases).

## Root cause: `none` propagation (color-computed-none, 291)

`sourceHSL` (Color.swift:1285) converts a non-hsl source through `cmToSRGB`; when the source has
any `none` component `cmToSRGB` returns nil and `sourceHSL` returns `[none, none, none]`
(Color.swift:1296-1298). The same all-or-nothing rule is written explicitly for lab-family targets
in `rcSpaceComponent` (Color.swift:989-998). So a source like `hwb(none 25% 25%)` loses its two
present components instead of keeping them.

The expected values show the rule is **per-component**, not all-or-nothing: a target component is
`none` only when the source component that feeds it is `none` (or the conversion leaves it
undefined); present components compute, with a `none` source component treated as its neutral
value (0) inside the math.

Confirmed for the hwb → hsl subset (sampled from the fixture):

- hue ← source hue; `none` iff the source hue is `none` (and the result is not achromatic).
- lightness `l = 0.5 * (1 + w - b)` with `none` w/b read as 0. Checked against
  `hwb(180 none 25%) → 37.5%`, `hwb(180 25% none) → 62.5%`, `hwb(none 25% 25%) → 50%`.
- saturation and the exact channels need the full HWB → sRGB → HSL path (hue `none` reads as 0 for
  the channel math, then the hue slot is set back to `none`).
- when **both** w and b are `none`, s and l are `none` (e.g. `hwb(180 none none) → hsl(180 none none)`).

The cluster spans ~6 source spaces (hwb, hsl, lab, lch, oklab, oklch) × 5 target spaces (hsl, hwb,
lab, lch, oklch) × which components are `none`, so a correct fix is per-source-space conversion
work, not one function. The lab-family "any `none` → all `none`" rule in `rcSpaceComponent` is
pinned by existing tests (`lch(from oklch(none none 180) l c h) → lch(none none none)`) and must
not regress; check whether that rule is really spec behaviour or an artefact before extending it.

## Non-color clusters (172 cases)

Lower priority for M5 but needed for M6-M10: viewport-units (66), selectors parsing
parse-state/slotted/part (28), url-request-modifiers (23), random-item (19),
using-font-relative-units (9), calc-infinity-nan (4). clamp-color (9) was fixed
2026-12-16 (relative-color math-function components on both evaluation paths).
These are mostly value parsing/serialization
gaps, independent of the color work.

## Prioritized plan

1. **hwb → hsl/hwb `none` propagation** (diagnosed, self-contained): special-case an hwb source in
   `sourceHSL`/`rcHue`/`rcHWB` to compute present components with `none` → 0 and keep the
   per-component `none` rule. First measurable slice of the 505. **Done** (`7195112`, `466edb9`):
   single-color hwb→hsl and the all-`none` single-color mix now yield the mix space; 32 cases fixed.
   Remaining color-computed-none work is the **two-color** mixes and **relative-color** sources
   (the two-color hwb-source mixes landed with `c9c6c1d`).
2. **Generalize `none` propagation** to the other source spaces, reusing `ColorConvert.swift`
   matrices; keep the pinned lab-family behaviour unless proven wrong. Drains most of color-computed-none.
3. **color-computed-powerless**: near-achromatic relative-color sources the browser treats as
   achromatic within a tolerance but our exact-zero/equality checks miss; 20 RGB-family
   exactly-equal cases drained 2026-12-16.
4. **color-computed-relative-color** and **color-mix** clusters: diagnose the alpha/`/ ` and hue
   interpolation cases, then fix.
5. **Out-of-gamut** re-encoding (color-mix + relative-color, 28 cases).
6. Small color validity/serialization clusters (~40 cases).
7. Non-color clusters (M6-M10).

Each step: fix → regenerate `expected-failures.txt` in the same commit → `scripts/check.sh` green →
push → confirm CI. Never push a behavior change without its EF update.