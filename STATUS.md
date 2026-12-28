# STATUS

M15 (Check the new reasons, 0.3.3). M14 done; v0.3.2 tagged 2026-12-27.

## Counts

- WPT cases: 12628/12628 passed across 388 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3252 files. The numeric-testcommon and getPropertyValue files
  yield cases.

## Done (M15 steps 1-2, 4 partial)

- Step 1: counts recorded (ae35d61).
- Step 2 (library, 82316e5 + 551e70b + 488fe4a + 32d6323): the computed-value
  walk evaluates a math function; the value evaluator gains log() with two
  arguments, round() with a rounding strategy (ties toward +inf), pi/e in a
  trig argument, atan2 with a length argument, special-float operands, round/
  mod/rem with an infinite step/divisor, and parenthesized expressions;
  special floats serialize as calc(infinity)/calc(-infinity)/calc(NaN).
- Step 2 (expander, cb57ba4): the numeric-testcommon helpers
  (test_math_used/test_math_computed) are read as assertion helpers.
- Step 3 (library, 37b16d2): inherit(<custom-property>) resolves to the
  inherited value of the named custom property (CSS Values 5 §inherit).
- Step 4 (6a20270): position joins the no-layout properties and its initial
  value (static) resolves, so inherit-initial.html's position: inherit on the
  root element extracts.
- Step 4 (9585366 + 3e92ae3 + 26b2873 + 2f36daa + 21aa1f9 + 57e9d34 + bc5fc7d):
  the expander allows a no-layout property and reads a quoted option key; custom
  properties keep their token form; attr(<name> type(<type>), <fallback>)
  resolves to the attribute's value when present; custom properties always
  inherit (a revert-rule cycle resolves to unset, inheriting from the parent);
  a declaration inside @scope applies to the scope root's subtree; and
  getPropertyValue custom-property reads extract. Percentage reads,
  container-query files, and typed arithmetic stay out with a specific reason.

## Step 3 (template trees): attempted three times and reverted

- The named-template expander was built and REVERTED: it created 60 failing
  cases because the template tests rely on cascade features the library does not
  resolve yet (@scope scoping, inherit() with a var(), registered custom
  properties).
- After the @scope (57e9d34) and inherit() (37b16d2) fixes, the expander was
  rebuilt and emitted cases for scope-declarations.html. Two issues surfaced:
  (1) a bare declaration inside @scope must tie with a :where(:scope) rule at
  zero specificity and win by source order (fixed in the cascade walk, then
  reverted with the expander); (2) the harness's cascadeForElementInTree returns
  no value for a bare declaration inside @scope even though cascadeForElement
  resolves it — a path-walking bug in the harness. The expander returns once the
  harness's path-walking cascade resolves a bare @scope declaration.

## Step 4 (getPropertyValue): extracted (bc5fc7d)

- A getComputedStyle(<elem>).getPropertyValue("--x") assertion in a static block
  now extracts as a cascade case, reading the custom property's computed value.
  The per-block run-time mutation analysis (ce00e96) skips a read in a block
  that mutates the tree or an attribute at run time; a custom property defined
  inside an implicit @scope (no prelude) or with a transition stays out.
- The revert-rule-cycle sample grows from 2 to 4 cases: the custom-property
  inherit fix (21aa1f9) resolves the --x revert-rule-cycle cases.
- WPT 12626/12626 across 387 files; expected-failures.txt empty.

## The @scope gap: resolved (57e9d34 + 7df789e)

- A declaration directly inside an `@scope` block is carried with the enclosing
  scope's scope-start/scope-end, and the cascade's containment check applies it to
  the scope root's subtree (57e9d34): `@scope (.a) { color: red; }` resolves for an
  element in `.a`'s subtree.
- An implicit `@scope` (no prelude) now resolves (7df789e): the extractor finds the
  `<style>` containing the @scope, records its parent's id as the case's scopeRoot,
  and the harness resolves that id in the tree and passes it to the cascade.
  scope-implicit-remove-sheet.html yields its case.

## Next step

- Step 3 (template trees): fix the cascade's @scope/inherit()/var() resolution
  for template-cloned trees, then rebuild the template expander.
- Step 4 (rest): review the "mutates the tree" (573) group's inline-style subset.
- Step 5: fix every new failure, largest group first.
- Tag v0.3.3 on a green commit (CHANGELOG 0.3.3 entry added, 4e8bbf4).

## Blocked on

- Nothing.
