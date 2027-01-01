# STATUS

M15 (Check the new reasons, 0.3.3). M14 done; v0.3.2 tagged 2026-12-27.

## Counts

- WPT cases: 12631/12631 passed across 389 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3251 files. The numeric-testcommon, getPropertyValue, and
  template files yield cases.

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
- Step 3 (library 37b16d2 + expander 5148684): inherit(<custom-property>)
  resolves to the inherited value of the named custom property (CSS Values 5
  §inherit); template trees extract as static, with the implicit @scope's scope
  root resolved.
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

## Step 3 (template trees): extracted (5148684)

- A <template> whose content a test clones before asserting getComputedStyle is
  read as a static tree: the extractor parses the template's own <style> as the
  stylesheet and its literal markup as the tree, keeping the <style> element so
  its parent is findable.
- Two @scope fixes land with it: a declaration directly inside @scope carries
  zero specificity (tying with a :where() rule and winning by source order), and
  the implicit @scope's scope root is the parent of the <style> whose body holds
  the implicit `@scope {` (recorded as an id or `.class` label, resolved by the
  harness).
- scope-declarations.html yields its three cases. WPT 12631/12631 across 389
  files; expected-failures.txt empty.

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
