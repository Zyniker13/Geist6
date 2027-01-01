# STATUS

M15 (Check the new reasons, 0.3.3). M14 done; v0.3.2 tagged 2026-12-27.

## Counts

- WPT cases: 12867/12867 passed across 390 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3244 files (M14's baseline was 3238; M15 step 1 grew it to
  3251, the color-computed take-backs brought it to 3244).
- scripts/check.sh: ok. CI green on main.

## Milestone: the color-computed files taken back (9cec6e3)

The four `css/css-color/parsing/color-computed-*.html` files (rgb, hsl, hwb,
lab) were out of scope as "dynamic arguments", but the reason was false: their
`for (const test of tests)` loop calls `fuzzy_test_computed_color`/
`test_computed_value` with an optional-title ternary (`test[2] ? ... :
undefined`), which the extractor now reads as a static case. Their computed
values exposed 79 color-computation failures, all fixed (79 → 0, no
regressions). Also landed and tested: the path-confined hsl saturation clamp
(928ef55), the non-finite hsl/hwb hue → 0 fix (d851cc5), and the lowercase `q`
unit (cc5e5b8).

## Next step

Take back ~7+ more out-of-scope files to bring the list under M14's 3238 (the
ROADMAP done condition), then tag v0.3.3. Every remaining group is blocked by
substantial work (details in docs/LOG.md, "M15 status history"):

- color-valid (5 files): blocked on ONE architectural decision — whether
  color-mix()/relative-color computed values resolve to a concrete color or
  preserve their function form (the library resolves; the WPT parsed-form check
  expects preservation). 1117 of the 1163 remaining failures.
- minmax (3 files): blocked on a used-value-vs-computed-serialization API
  distinction (the computed cases preserve the unit, the serialize cases
  convert to canonical).
- scope-evaluation.html: deep CSS Scoping (5 verified fixes built, untested
  without the extraction, reverted).
- absolute-length-units-001.html: 1 line only; parts 2+3 assessed as not worth
  it for the threshold.
- The rest are genuinely out (reftests, dynamic state, CSSOM mutation, await/
  fetch, layout, external @import) or within-file dedup (left as-is).

## Blocked on

- Nothing.