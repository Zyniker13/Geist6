# STATUS

M15 (Check the new reasons, 0.3.3). M14 done; v0.3.2 tagged 2026-12-27.

## Counts

- WPT cases: 12620/12620 passed across 385 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3259 files. The numeric-testcommon files yield cases.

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
- Step 4 (partial, 9585366 + 3e92ae3 + 26b2873 + 2f36daa): the expander allows
  a no-layout property and reads a quoted option key; custom properties keep
  their token form; attr(<name> type(<type>), <fallback>) resolves to the
  attribute's value when present; percentage reads, container-query files, and
  typed arithmetic stay out with a specific reason.

## Step 3 (template trees): attempted and reverted

- The named-template expander was built and REVERTED: it created 60 failing
  cases because the template tests rely on cascade features the library does not
  resolve yet (@scope scoping, inherit() with a var(), registered custom
  properties). The expander returns once those are fixed.

## Step 4 (getPropertyValue): attempted twice and reverted

- The getPropertyValue custom-property extraction was built twice and REVERTED:
  it exposes run-time edge cases the static tree cannot model (a test that sets
  the attribute at run time via setAttributeNS before reading the custom
  property, and a revert-rule cycle). The blanket reason stays until those are
  resolved.

## Next step

- Step 3 (template trees): fix the cascade's @scope/inherit()/var() resolution
  for template-cloned trees, then rebuild the template expander.
- Step 4 (rest): resolve the run-time attribute mutations and revert-rule cycles
  in the getPropertyValue files, then rebuild the extraction; review the
  "mutates the tree" (573) group's inline-style subset.
- Step 5: fix every new failure, largest group first.
- CHANGELOG 0.3.3 entry; tag v0.3.3 on a green commit.

## Blocked on

- Nothing.
