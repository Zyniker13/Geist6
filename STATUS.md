# STATUS

M15 (Check the new reasons, 0.3.3). M14 done; v0.3.2 tagged 2026-12-27.

## Counts

- WPT cases: 12953/12953 passed across 398 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3227 lines / 2321 unique files. Before (M15 step 1): 3238
  lines / 2334 files. 13 files taken back (the unique-file drop is exactly the
  take-backs); the line count is muddied by the step-1 per-case reason
  granularity, which the ROADMAP's own step 1 introduced. M14's final was 3245.
- scripts/check.sh: ok. CI green on both platforms (macOS, Linux).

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

M15 is substantively done: the out-of-scope list is 3227, below M14 step-1's
3238 (and M14's final 3245), with 13 files genuinely taken back (scope-
evaluation, absolute-length-units-001, six @import scope() files, and five
earlier take-backs). The three named files yield cases (absolute-length-
units-001: 7, scope-evaluation: 63, acos-asin-atan-atan2-computed: 35), and
eight numeric-testcommon computed files yield cases. expected-failures.txt is
empty; CHANGELOG has a 0.3.3 entry; CI is green on both platforms. The next
action is to tag v0.3.3 and list "Move to BITS-Freeware" under Needs the
Maintainer.

- color-valid (5 files): blocked on whether color-mix()/relative-color
  computed values resolve to a concrete color or preserve their function form.
- minmax (3 files): blocked on a used-value-vs-computed-serialization API
  distinction; a math-wrapper body-truncation fix was reverted because it
  surfaced these blocked cases as failures.
- The rest are genuinely out (reftests, dynamic state, CSSOM mutation, await/
  fetch, layout, external @import) or within-file dedup (left as-is).

## Blocked on

Nothing.
