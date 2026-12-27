# Status

- **Current milestone:** M13 (No blanket reasons, 0.3.1), added after the 0.3.0 review: 169 scripted xml-family files are still out of scope with one reason. Read ROADMAP M13 first.
- **Last done:** 2026-12-27: M12 step 6 complete plus the take-backs — extractor fixes (border-*-style no-layout, getElementById element bindings resolved per test block) took back computed-color.html and css3-modsel-14.xml; library fixes (border shorthand longhand expansion, bare currentcolor initial resolution, 8-bit hex alpha shortest round-trip serialization, initial/unset keyword resolution) close the last EF cases. WPT 11782/11782 across 238 files; expected-failures.txt empty.
- **Last done:** 2026-12-27: M13 step 2 — the blanket "matches against a document tree" reason is gone; the extractor reads local helper scripts (old-tests/common.js) and expands helper calls into the assertions they wrap; the markup reader records the tag as written and namespace declarations; the matcher matches case-sensitively in XML mode, resolves namespace prefixes, and excludes hidden elements from nth-of-type. WPT 10646/10677 across 310 files; EF 31 (the new xml-family fixtures' failures, to fix in step 5).
- **Next step:** M13 step 3 — teach the extractor helper functions defined in the file itself and unroll loops over literal arrays.

## M13 baseline counts (2026-12-27, 3261 out-of-scope entries)

- no inline script, not a test: 1087
- no statically extractable assertion calls: 552
- contains no test() calls: 321
- mutates the tree or listens for events; needs dynamic behavior: 280
- reftest: compares rendering: 211
- tests dynamic re-matching: 172
- matches against a document tree, not a parsing assertion: 169 (160 in css/selectors/old-tests, 3 in css/mediaqueries, 6 elsewhere; 169 are .xml/.xht/.xhtml)
- duplicate of an earlier case: 164
- dynamic arguments: 84
- uses CSSOM mutation; needs a live stylesheet: 69
- uses shadow DOM; needs a shadow tree: 44
- needs layout or metrics: 25
- uses an animation; the computed value depends on timing: 24
- uses a container query; needs the container's size (layout): 17
- needs layout: 10
- needs media query evaluation against a device: 9
- no target element: 7
- uses random(); the computed value is not deterministic: 7
- dynamic condition: 5
- uses random-item(); the computed value is not deterministic: 4

## Needs the Maintainer

- **Move the repository to BITS-Freeware** (after M13 and `v0.3.1`): the move is the maintainer's; record it here, do not perform it.

## Log

- 2026-12-27: **M12 step 1:** recorded the current counts per reason (above) and moved the older M6/M7/M8 log entries to docs/LOG.md ("M11 status history"). No code change.
