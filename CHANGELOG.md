# Changelog

All notable changes to swift-css are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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
