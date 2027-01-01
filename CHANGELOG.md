# Changelog

All notable changes to swift-css are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.3.3] - 2027-01-01

The check-the-new-reasons milestone. The WPT conformance run is green end
to end: 12953/12953 cases across 398 fixture files, with no expected
failures. The numeric-testcommon helpers (test_math_used, test_math_computed)
are read as assertion helpers, so the math-function files yield cascade cases.
Custom properties keep their token form, always inherit, and attr() resolves
to the attribute's value when present. A declaration inside @scope applies to
the scope root's subtree. getPropertyValue custom-property reads extract from
static blocks, with per-block run-time mutation analysis skipping the reads
that depend on a run-time change.

The @import scope() WPT files are taken back: an `@import url(f) scope((sel))`
brings in f's content scoped to the selector (CSS Cascade 6 §at-import, CSS
Scoping 1 §scope-at-rule), and the extractor resolves the local import and
wraps its content in the matching @scope block. A relative selector's `&`
anchor is the scope root, the same element `:scope` matches inside an @scope
block, so the extractor rewrites each `&` to `:scope`; an unset custom property
computes to the empty string, so getPropertyValue reads "" rather than a
missing value.

The scope-evaluation WPT file is taken back: its test_scope calls append a
<template>'s content into <main> before each check, a static tree for that
test, and the @scope block is static, so the assert_green / assert_not_green
checks become 63 cascade cases. Six CSS Scoping containment fixes make them
pass (CSS Scoping 1 §scope-at-rule): a scope rule's selector does not match
its own scope root unless the selector's subject uses :scope; a declaration
inside nested @scope blocks applies only within EVERY enclosing scope; a :scope
scope-end matches the scope root even when the root has ancestors; a relative
selector (leading combinator) inside @scope is relative to the scope root and
counts its specificity; an element is in scope if inside ANY scope from one
@scope rule; and a nested @scope's :scope binds to the enclosing scope's root,
with the inner scope root required to be inside the enclosing scope.

The absolute-length-units-001 WPT file is taken back: absolute length units
(cm, mm, q, in, pc, pt) resolve to px at computed-value time (CSS Values 3
§4.3, 96dpi), and a computed-vs-computed extractor shape handles
`getComputedStyle(e).width == getComputedStyle(e).height`.

The color-computed WPT files (rgb, hsl, hwb, lab) are taken back: their
`for (const test of tests)` loop calls `fuzzy_test_computed_color`/
`test_computed_value` with an optional-title ternary (`test[2] ? ... :
undefined`), which the extractor now reads as a static case. Their computed
values exercise the color-computation path end to end: calc() in hsl/hwb
components, sign() rejecting a percentage, hwb() having no legacy comma
syntax, lightness and chroma clamping for specified lab/lch/oklab/oklch, a
none component serializing in the color(srgb ...) form, a none alpha keeping
the hsl/hwb polar form, polar-hue normalization and rounding, and 8-bit
channel rounding that snaps float error near a half-integer.

## [0.3.2] - 2026-12-27

The read-the-scripts milestone. The WPT conformance run is green end to
end: 12353/12353 cases across 369 fixture files, with no expected
failures. The extractor constant-folds each file's script before reading
it, so the assertions inside loops and helper functions become
straight-line code the extractors can read.

### Added

- **Constant folding before extraction** (ROADMAP M14): a C-style for loop
  with numeric or array-index literal bounds is unrolled into
  straight-line calls with each template literal folded (under a step
  budget); `let style = getComputedStyle(<elem>)` bindings fold per test
  block, resolving a variable-bound element and a `window.` prefix;
  in-file helper functions whose element argument is a selector expand
  through `document.querySelector`; a querySelector element binding
  resolves against the static tree with combinator matching (`>` requires
  the direct parent to match the previous compound).
- **documentElement/body computed-style targets**: a case reading
  `getComputedStyle(document.documentElement)` or `document.body` carries
  a root-element target the harness finds by tag; a fragment file's
  synthetic root stands for the document element.
- **sibling-index() and constant-calc resolution in the cascade**: a
  cascade case whose property the file computes with sibling-index()
  resolves the index in the computed value and folds the exposed calc().
- **rem/em resolution in the cascade**: a cascade case reading a
  font-relative unit resolves it against the font-size anchor the
  extractor records, or the 16px default root.

### Changed

- **An `inherit` with no parent value resolves to the initial value**
  (Cascade 5 §6.3: the root element's parent is the initial value), so
  the root's `background-color: inherit` computes to transparent and
  `z-index: inherit` to auto. The initial-value fallback runs only when
  the parent declares nothing.
- **The two "no assertion" out-of-scope reasons hold only files that
  truly have no statically readable assertion** (ROADMAP M14 step 4): a
  group whose script uses an await or fetch, a timer, a canvas pixel read,
  a CSSOM rule read, a layout-property read, a getPropertyValue read, an
  animation, a run-time tree mutation, an async test after load, a
  used-value math helper, an animatability helper, or a registerProperty
  registration carries the reason that says so. The two reasons fell from
  924 files to 277.

### Fixed

- WPT 12353/12353 across 369 files; expected-failures.txt empty.

## [0.3.0] - 2026-12-27

The scope-gap milestone. The WPT conformance run is green end to end:
11782/11782 cases across 238 fixture files, with no expected failures.

### Added

- **@scope support in the element-level cascade** (CSS Scoping 1
  §scope-at-rule): the scope stack carries the scope-start and scope-end
  selector text of each enclosing `@scope (...)` block, declarations carry
  them, and the matcher threads a scope root so `:scope` matches the element
  the scope-start selector matches. Containment is enforced: a scoped
  declaration applies only within the scope root's subtree and not past a
  scope-end element.
- **var() substitution at computed-value time** (CSS Values 5
  §using-css-variables): a `var(--x)` reference resolves to the computed
  custom property before the value is resolved; a reference with no
  definition and no fallback invalidates the declaration.
- **currentcolor/light-dark cascade context** (Color 5 §contrast-color,
  §color-mix, §light-dark): a color-bearing property whose value contains a
  currentcolor outside light-dark() keeps the keyword form as its computed
  value, so an inheriting element re-resolves it against its own color;
  currentcolor inside a color function resolves to the inherited color before
  the outer function resolves; light-dark() resolves fully against the
  element's color scheme.
- **initial/unset CSS-wide keywords** (Cascade 5 §6.1): `initial` computes to
  the property's initial value; `unset` inherits for an inherited property.
- **border shorthand longhand expansion**: the `border` shorthand's color and
  line-style land on the per-side `border-color`/`border-style` longhands a
  computed-style assertion reads.
- **8-bit hex alpha serialization**: an 8-bit hex alpha serializes with the
  shortest decimal that round-trips to the same 8-bit value (`#00800080` ->
  `rgba(0, 128, 0, 0.5)`).
- **WPT scope-gap take-backs**: every `.xml`, `.xht`, and `.xhtml` file is
  classified (reftests stay out; document-tree matching files stay out;
  computed-style files with no-layout assertions become fixtures); the
  matchMedia grammar assertions extract from the query alone; the extractor
  test over a 42-file sample pins the extraction; the >20-file out-of-scope
  reasons are reviewed and recorded.

## [0.1.0] - 2026-12-26

The first release. swift-css is a dependency-free CSS library for Swift that
behaves the same everywhere: the CSS Syntax tokenizer and parser, Selectors
Level 4 with matching and specificity, colors, values and `calc()`, media
queries, and the cascade with layers. It is held to the web-platform-tests and
the CSS specifications themselves, and works on macOS, iOS, and Linux.

### Added

- **CSS Syntax tokenizer and parser** (M1-M2): the tokenizer (CSS Syntax §4)
  and the parser (CSS Syntax §5), with the public entry points
  `tokenizeAll(_:)`, `Parser.parseStyleSheet(_:)`, `parseComponentValueList`,
  and `serialize(rules:)`. Held to the css-parsing-tests oracles and the §9
  round-trip requirement.
- **Colors** (M3): `parseColor(_:)` and `serialize(color:)` for every CSS
  color notation — named, hex, `rgb()`, `hsl()`, `hwb()`, `lab()`, `lch()`,
  `oklab()`, `oklch()`, `color()`, `color-mix()`, `contrast-color()`, system
  colors, and relative colors — with the Color 4 conversions and the
  `color-layers(...)` representation.
- **Selectors Level 4** (M4): `parseSelector(_:)`, the selector tree, matching
  (`matches(_:_)`, `querySelectorAll(_:from:)`), and specificity
  (`Specificity.of(_:)`), including `:has()`, `:is()`, `:where()`, `:not()`,
  the structural pseudo-classes, and attribute selectors.
- **Values and `calc()`** (M5): `parseValue(_:)` and `evaluateValue(_:)` for
  the value syntax — numbers, dimensions, percentages, `calc()`, the math
  functions (`min()`, `max()`, `clamp()`, `round()`, `mod()`, `rem()`,
  `pow()`, `sqrt()`, and the trigonometric family), `random()`,
  `random-item()`, `sibling-index()`, `sign()`, `abs()`, and the
  length-percentage and angle resolutions.
- **Media queries** (M7): `mediaQueryMatches(_:environment:)` and
  `MediaEnvironment` for evaluating a media query against a width, height,
  resolution, and the `prefers-*` / `hover` / `pointer` / `display-mode`
  features (Media Queries 4), with the range syntax and the `not`/`and`/`or`/
  comma logic.
- **The cascade** (M8): `cascadeSorted`/`cascadeWinner` (the cascade sort,
  Cascade 5 §6.4, with origin and importance, layers — named, anonymous, and
  nested via layer paths — specificity, and order of appearance),
  `cascadeDeclarations` (the stylesheet walker), the property-inheritance
  table (`cssPropertyInherits`, generated from the @webref/css property
  index), `inheritedValues` (the inheritance walk), and `cascadeForElement`
  (element-level cascade resolution).
- **Limits, API, and performance** (M9): `ParseLimits` (configurable limits on
  input size, nesting depth, token count, and selector-list length — past a
  limit comes a parse error, never a crash or a hang), the hostile-input limit
  tests, the 50 MB benchmark (`css-bench`, running in quick mode from
  `scripts/check.sh`), the 4x<8x scaling test, and the 10,000 seeded-input
  round-trip invariants.
- **Documentation** (M10): this README API guide, with every example verified
  against the real API by `Tests/Conformance/ReadmeAPITests.swift`, and this
  changelog.

### Fixed

- The serializer dropped the `%` from percentages and mangled hex colors with
  a leading digit (`#000` serialized as `#\000`); both are fixed (found by the
  M9 seeded-input invariants).

[Unreleased]: https://github.com/Zyniker13/Geist6/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/Zyniker13/Geist6/releases/tag/v0.1.0
