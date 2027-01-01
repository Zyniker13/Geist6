# STATUS

M15 (Check the new reasons, 0.3.3). M14 done; v0.3.2 tagged 2026-12-27.

## Counts

- WPT cases: 12938/12938 passed across 392 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3240 files (M14's final was 3245; scope-evaluation's take-back
  brought it to 3240). The M15 step-1 reason refinement reclassified reasons
  (adding 113 lines) while the take-backs removed 118, netting -5.
- scripts/check.sh: ok. CI green on main.

## Landed this session

- scope-evaluation.html taken back (8fb8a4f): the test_scope cascade cases
  (63 cases) extract with the @scope stylesheet and the template's static
  tree; six CSS Scoping library fixes make them pass. Out-of-scope 3243 →
  3240.
- absolute-length-units-001.html taken back (ac19298 + c6f9f09): absolute
  length units (cm, mm, q, in, pc, pt) resolve to px at computed-value time
  (CSS Values 3 §4.3, 96dpi), and a computed-vs-computed extractor shape
  handles `getComputedStyle(e).width == getComputedStyle(e).height`. 7 cases.
- Six CSS Scoping containment fixes, each unit-tested (CascadeResolveTests):
  - 10e5a99: a scope rule's selector does not match its own scope root unless
    the selector's subject uses :scope (CSS Scoping 1 §scope-at-rule).
  - 1373e4f: a declaration inside nested @scope blocks applies only within
    EVERY enclosing scope — CascadeInputDeclaration now carries the full
    scopeChain and the cascade checks containment against each scope root.
  - 669f4e8: a :scope scope-end (@scope (.a) to (:scope)) matches the scope
    root even when the root has ancestors — crossesScopeEnd threads the scope
    root into the match.
  - 512cbc1: a relative selector (leading combinator) inside @scope is relative
    to the scope root (@scope (.a) { > span } matches a direct-child span).
  - 4093a5e: an element is in scope if inside ANY scope from one @scope rule
    (resolveAllScopeRoots; the cascade checks containment against each candidate
    root).
  - e2952f4: a nested @scope's :scope binds to the enclosing scope's root, and
    the inner scope root must be inside the enclosing scope.
  - f97390a: a relative selector inside @scope counts its specificity (a nil
    specificity would sort it below every selector and lose the cascade).

## Next step

scope-evaluation.html is taken back (63 cases pass). The ROADMAP done
condition needs the out-of-scope list under M14's count by at least the files
taken back, the three named files to yield cases, a CHANGELOG 0.3.3 entry, and
the v0.3.3 tag.
- color-valid (5 files): blocked on whether color-mix()/relative-color
  computed values resolve to a concrete color or preserve their function form
  (1117 of the 1163 remaining failures).
- minmax (3 files): blocked on a used-value-vs-computed-serialization API
  distinction.
- The rest are genuinely out (reftests, dynamic state, CSSOM mutation, await/
  fetch, layout, external @import) or within-file dedup (left as-is).

## Blocked on

Nothing.
