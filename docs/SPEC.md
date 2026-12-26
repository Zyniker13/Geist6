# Specification snapshots

Every algorithm in this library comes from a W3C CSS specification. The exact
snapshots are recorded here so that a behavior change can always be traced to
the text it implements. Section numbers in comments refer to these snapshots.

| Specification | Snapshot | URL |
| --- | --- | --- |
| CSS Syntax Module Level 3 | 2026-11-29 | https://drafts.csswg.org/css-syntax/ |
| Selectors Level 4 | 2026-11-10 | https://drafts.csswg.org/selectors/ |
| CSS Color Module Level 4 | 2026-12-04 | https://drafts.csswg.org/css-color/ |
| CSS Color Module Level 5 (`color-mix()`) | 2026-12-04 | https://drafts.csswg.org/css-color-5/ |
| CSS Values and Units Module Level 4 | 2026-08-24 | https://drafts.csswg.org/css-values/ |
| Media Queries Level 4 | 2026-11-04 | https://drafts.csswg.org/mediaqueries-5/ |
| CSS Cascading and Inheritance Module Level 5 | 2026-04-13 | https://drafts.csswg.org/css-cascade-5/ |
| CSS Object Model (CSSOM) Module Level 1 | 2026-07-31 | https://drafts.csswg.org/cssom/ |

Note: the Media Queries Level 4 text is published at the
`mediaqueries-5` path; the "4" in the roadmap and in test names refers to
this document.

## The test viewport

The WPT runner evaluates media queries in a fixed **800×600** viewport
(800 CSS pixels wide, 600 tall). The conformance harness evaluates a
`matchMedia` assertion against `MediaEnvironment(mediaType: "screen",
width: 800, height: 600)`, so a query whose answer follows from the viewport
alone — `(min-width: 100px)`, `(max-width: 1000px)`, an `aspect-ratio` — has
the same answer here as in the WPT run. A query whose answer depends on a
user preference or a device capability (`prefers-color-scheme`,
`prefers-contrast`, `prefers-reduced-motion`, `prefers-reduced-data`,
`prefers-reduced-transparency`, `inverted-colors`, `forced-colors`,
`dynamic-range`, `display-mode`, `update`, `scripting`, and the rest) needs
the real device and stays out of scope.

Source: the WPT runner's fixed viewport is recorded in the `css/mediaqueries`
test files themselves, for example
`css/mediaqueries/aspect-ratio-001.html` ("The test runner will run this test
in a 800/600 viewport"), which cites
<https://github.com/web-platform-tests/wpt/pull/12695>.