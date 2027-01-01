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

- scope-evaluation.html: the test_scope expander extracts 60 cases; the two
  containment fixes above plus the duplication fix lifted it 43 → 50 passing.
  The duplication bug is root-caused and FIXED in the expander: query_first's
  combinator handling is unreliable (`.a > div` wrongly resolved to #above),
  so the expander now records a target id only for a SIMPLE selector and
  carries a combinator selector as targetSelector for the harness. The
  remaining 10 failures are NOT library scope-end bugs — the scope-end
  containment is correct (pinned by testScopeEndExcludesTheScopeEndElement and
  testScopeEndScopeExcludesEverything, d4e5bd1, both pass). They are
  extraction/harness target-resolution issues: the case points at the wrong
  element or the harness resolves the target/scope root differently than the
  direct cascade (the `to (:scope > .b)` and `to (:scope)` scope-ends, and the
  `.b`/`inner`/`.a > div`/`.a > span` targets). Landing it needs the harness
  target/scope resolution fixed so the extracted cases match the direct-cascade
  result (EF must stay empty for the tag). The expander is reverted to keep
  green; re-apply it with the harness fix.
- color-valid (5 files): blocked on ONE architectural decision — whether
  color-mix()/relative-color computed values resolve to a concrete color or
  preserve their function form. 1117 of the 1163 remaining failures.
- minmax (3 files): blocked on a used-value-vs-computed-serialization API
  distinction.
- The rest are genuinely out (reftests, dynamic state, CSSOM mutation, await/
  fetch, layout, external @import) or within-file dedup (left as-is).

## Blocked on

- Nothing.
