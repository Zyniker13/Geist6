# STATUS

M15 (Check the new reasons, 0.3.3). M14 done; v0.3.2 tagged 2026-12-27.

## Counts

- WPT cases: 12638/12638 passed across 384 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3263 files. The numeric-testcommon files yield cases.

## Done (M15 steps 1-2)

- Step 1: counts recorded (ae35d61).
- Step 2 (library, 82316e5 + 551e70b + 488fe4a + 32d6323): the computed-value
  walk evaluates a math function; the value evaluator gains log() with two
  arguments, round() with a rounding strategy (ties toward +inf), pi/e in a
  trig argument, atan2 with a length argument, special-float operands, round/
  mod/rem with an infinite step/divisor, and parenthesized expressions;
  special floats serialize as calc(infinity)/calc(-infinity)/calc(NaN).
- Step 2 (expander, cb57ba4): the numeric-testcommon helpers
  (test_math_used/test_math_computed) are read as assertion helpers; each call
  becomes a cascade case. Cases the evaluator cannot resolve yet (mixed s/ms
  units, calc(-0)/calc(NaN) operand forms, nested progress, round()-with-step
  on z-index) stay out with a specific reason.

## Step 3 (template trees): attempted and reverted

- The named-template expander (main.append(<name>.content.cloneNode(true)))
  was built and REVERTED: it created 60 failing cases because the template
  tests rely on cascade features the library does not resolve yet (@scope
  scoping, inherit() with a var(), registered custom properties). The cases
  need the cascade to resolve the template's @scope/inherit/var before they
  can pass; the expander returns once those are fixed.

## Next step

- Step 3 (template trees): fix the cascade's @scope/inherit()/var() resolution
  for template-cloned trees, then rebuild the template expander.
- Steps 4-5: review the reasons that grew in M14, fix every failure.
- CHANGELOG 0.3.3 entry; tag v0.3.3 on a green commit.

## Blocked on

- Nothing.
