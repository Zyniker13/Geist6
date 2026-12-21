# 0001 — color-layers() representation

## Context

CSS Color 6 `color-layers( [ <blend-mode>, ]? <color>#+ )` is a `<color>`
value holding a stack of layers and an optional blend mode, resolved by
compositing against a backdrop at render time. The computed value keeps the
function form: the WPT parsing tests require `color-layers(normal, red)` to
serialize as `color-layers(red)` (the default `normal` is omitted) and the
stack to round-trip. Our `CSSColor` models a single resolved color (space +
components + alpha + flags), and the WPT tests judge `color-layers()` with the
color parser.

## Decision

Follow the existing pattern for unresolved colors (system colors: a placeholder
sRGB color carrying an opaque payload). Add an optional `colorLayers` payload
to `CSSColor`:

- `ColorLayers { blendMode: String?, layers: [CSSColor] }` — the blend mode as
  written (nil when omitted), the layers as parsed colors.
- `CSSColor.colorLayers: ColorLayers?` (default nil). When set, the color's own
  space/components are an sRGB placeholder, like a system color's.
- `serialize(color:)` checks `colorLayers` first and emits
  `color-layers([<blendMode>, ]<layer>, …)`, omitting the blend mode when it is
  nil or `normal`; each layer serializes in its computed form.
- Parsing (`parseColorLayers`): split on top-level commas; empty items are
  invalid. With two or more items and a first item that is one of the 16 CSS
  Compositing 1 blend-mode keywords, that item is the blend mode. Every
  remaining item must parse as a color, and at least one color is required.
  This rejects `color-layers(multiply)` (no colors), leading/trailing empty
  items, unknown blend modes (plus-lighter, foo-bar, calc(), 50%, "in srgb",
  display-p3), repeated blend modes, and space-separated layers — matching the
  WPT invalid tests.
- `color-mix()` endpoints and relative-color sources reject a color-layers
  color (`parseColorMixColor`, `parseRelativeNotation`,
  `parseRelativeColorFunction`): an unresolved stack has no components to
  interpolate, and mixing the placeholder would silently treat it as black.
  `light-dark()` passes the payload through (it selects one of two `<color>`s
  without reading components).

## Consequences

- Equatable/Hashable pick up the payload automatically; two color-layers values
  are equal exactly when their blend mode and layers match.
- Code that reads `space`/`components` sees a placeholder for a color-layers
  color; the three guards above are the audit point for any new
  component-reading feature.
- The 170 WPT color-valid-color-layers-function cases pass; the 93
  color-invalid-color-layers-function cases must keep failing to parse.
- Open question (not EF-gated; the harness checks parse only for these cases):
  whether a relative-color layer (`rgb(from black r g b / 0.5)`) serializes in
  computed form or is kept as written inside color-layers(). Layers currently
  serialize in computed form via `serialize(color:)`.