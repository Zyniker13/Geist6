# Status

- **Current milestone:** M12 (Finish the scope gaps, 0.3.0), added after the 0.2.0 review; ROADMAP M11 steps 4-6 were never done. Read ROADMAP M12 first.
- **Last done:** 2026-12-27: M12 step 2 (commit c73fc8a) — the xml-family files are classified: reftests stay out ("reftest: compares rendering"), script assertions become fixtures (CDATA stripped, camelCase normalized). Three library fixes landed: `inherit` copies the parent's value (Cascade 5 §6.2), the `background` shorthand expands onto `background-color`, dynamic pseudo-classes/template trees stay out with per-file reasons. Fixtures 187→196, cases 11535→11552; EF 0→3. check.sh green; pushed, CI pending.
- **Next step:** M12 step 3 — extract the matchMedia assertions that follow from the query or the fixed viewport (21 css/mediaqueries files). Then fix the 3 EF cases (largest group first) and add the extractor test (step 5).

## M12 baseline counts (before the scope-gap change)

Recorded 2026-12-27 from `Tests/Conformance/fixtures/wpt/out-of-scope.txt`
(3279 lines) and the fixture JSON files. In scope now: 11535 cases across 187
files.

### Per reason (all 3279 out-of-scope lines)

- 1087 "no inline script, not a test"
- 485 "asserts through computed style or layout" — M12 step 4 target
  (selectors 190, css-cascade 77+, incl. layers-basic.html)
- 400 xml-family (.xml/.xht/.xhtml) "matches against a document tree, not a
  parsing assertion" — M12 step 2 target (selectors 329, css-color 57,
  css-values 6, mediaqueries 5, css-cascade 2, css-syntax 1)
- 278 "contains no test() calls"
- 260 "mutates the tree or listens for events; needs dynamic behavior"
- 164 duplicate of an earlier case
- 138 "tests dynamic re-matching"
- 128 "no statically extractable assertion calls"
- 84 dynamic arguments
- 68 "uses CSSOM mutation; needs a live stylesheet"
- 51 "needs layout or metrics" — re-check per ROADMAP (a layout read no
  assertion uses does not need layout, e.g. important-vs-inline-001)
- 44 "uses shadow DOM; needs a shadow tree"
- 24 "uses an animation; the computed value depends on timing"
- 21 "needs media query evaluation against a device" — M12 step 3 target
  (all css/mediaqueries)
- 17 "uses a container query; needs the container's size (layout)"
- 10 "needs layout"
- 7 random() + 5 dynamic condition + 4 random-item() + 3 "no target element"

- **Blocked on:** nothing.

## Remaining failures (EF 0)

The expected-failures list is empty: every in-scope css-values parsing and serialization case passes (WPT 11388/11388). The 3 viewport-units files (69 cases), the container-query computed-value cases (17), and the width calc-mix used-value cases (17) are out of scope, not failures. M6's "done when" (every in-scope css-values parsing and serialization case passes) is met.

## Needs the Maintainer

- **Move the repository to BITS-Freeware** (after M12 and `v0.3.0`): the move is the maintainer's; record it here, do not perform it.

## Log

- 2026-12-27: **M12 step 1:** recorded the current counts per reason (above) and moved the older M6/M7/M8 log entries to docs/LOG.md ("M11 status history"). No code change.
