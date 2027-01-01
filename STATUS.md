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
- Two CSS Scoping containment fixes, each unit-tested (CascadeResolveTests):
  - 10e5a99: a scope rule's selector does not match its own scope root unless
    the selector's subject uses :scope (CSS Scoping 1 §scope-at-rule).
  - 1373e4f: a declaration inside nested @scope blocks applies only within
    EVERY enclosing scope — CascadeInputDeclaration now carries the full
    scopeChain and the cascade checks containment against each scope root.

## Next step

The ROADMAP done condition needs the out-of-scope list under M14's 3238 AND
the three named files to yield cases. Two of three named files now yield cases
(numeric-testcommon, absolute-length-units-001); scope-evaluation does not yet.

- scope-evaluation.html: the test_scope expander extracts 59 cases; the two
  containment fixes above lifted it 43 → 48 passing. The remaining 11 are
  :scope target resolution in the harness (3) and scope-end / nested
  containment edge cases (8). The expander also has a case-duplication bug:
  the WPT never asserts `#above` green, but the fixture grows two
  `above|...|rgb(0, 128, 0)` cases (scopes `(.a) to (.b)` and
  `(.a) to (.b > *)`) alongside the three correct black ones — the walk
  visits those templates' scripts twice or misreads the assertion kind. The
  walk itself (skip templates inside <script>, pair each template with the
  script that immediately follows it in the ORIGINAL html) is correct in
  isolation; the duplication is unresolved. Landing it needs that bug fixed
  AND the 11 library cases green (EF must stay empty for the tag). Reverted
  to keep green.
- color-valid (5 files): blocked on ONE architectural decision — whether
  color-mix()/relative-color computed values resolve to a concrete color or
  preserve their function form. 1117 of the 1163 remaining failures.
- minmax (3 files): blocked on a used-value-vs-computed-serialization API
  distinction.
- The rest are genuinely out (reftests, dynamic state, CSSOM mutation, await/
  fetch, layout, external @import) or within-file dedup (left as-is).

## Blocked on

- Nothing.
