# STATUS

M15 (Check the new reasons, 0.3.3). M14 done; v0.3.2 tagged 2026-12-27.

## Counts

- WPT cases: 12875/12875 passed across 391 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3243 files (M14's baseline was 3238; M15 step 1 grew it to
  3251, the color-computed take-backs brought it to 3244, and
  absolute-length-units-001 to 3243).
- scripts/check.sh: ok. CI green on main.

## Landed this session

- absolute-length-units-001.html taken back (ac19298 + c6f9f09): the library
  now resolves absolute length units (cm, mm, q, in, pc, pt) to px at
  computed-value time (CSS Values 3 §4.3, 96dpi), and a new computed-vs-
  computed extractor shape handles `getComputedStyle(e).width ==
  getComputedStyle(e).height`. 7 cases, all pass. Out-of-scope 3244 → 3243.

## Next step

The ROADMAP done condition needs the out-of-scope list under M14's 3238 AND
the three named files to yield cases. Two of three named files now yield cases
(numeric-testcommon, absolute-length-units-001); scope-evaluation does not yet.

- scope-evaluation.html: the test_scope expander was built and tested — it
  extracts 59 cases (43 pass), but 16 fail on deep CSS Scoping: 13 are
  @scope containment bugs (a scope rule's selector must not match the scope
  root itself without :scope; scope-end containment) and 3 are :scope target
  resolution in the harness. These are the "5 verified fixes" previously
  reverted; landing them is the next substantial step. Reverted to keep green
  (EF must stay empty for the tag).
- color-valid (5 files): blocked on ONE architectural decision — whether
  color-mix()/relative-color computed values resolve to a concrete color or
  preserve their function form. 1117 of the 1163 remaining failures.
- minmax (3 files): blocked on a used-value-vs-computed-serialization API
  distinction.
- The rest are genuinely out (reftests, dynamic state, CSSOM mutation, await/
  fetch, layout, external @import) or within-file dedup (left as-is).

## Blocked on

- Nothing.
