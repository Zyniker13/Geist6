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
- Step 4 (partial, 9585366 + 3e92ae3): the expander allows a no-layout property
  the cascade extractor reads (a color) and reads a quoted option key
  ({"prop": "color"}), so the color files yield cases; a percentage read, a
  container-query file, and typed arithmetic stay out with a specific reason.

## Step 3 (template trees): attempted and reverted

- The named-template expander was built and REVERTED: it created 60 failing
  cases because the template tests rely on cascade features the library does not
  resolve yet (@scope scoping, inherit() with a var(), registered custom
  properties). The expander returns once those are fixed.

## Next step

- Step 3 (template trees): fix the cascade's @scope/inherit()/var() resolution
  for template-cloned trees, then rebuild the template expander.
- Step 4 (rest): review the "mutates the tree" (573) and "uses CSSOM mutation"
  (201) groups; take back any whose reason isn't true.
- Step 5: fix every new failure, largest group first.
- CHANGELOG 0.3.3 entry; tag v0.3.3 on a green commit.

## Blocked on

- Nothing.
