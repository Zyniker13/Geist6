# STATUS

M15 (Check the new reasons, 0.3.3). M14 done; v0.3.2 tagged 2026-12-27.

## Counts (before, 2026-12-27)

- WPT cases: 12358/12358 passed across 374 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3238 files. The two "no assertion" file reasons: 240.

## Done (M15 steps 1-2, library)

- Step 1: counts recorded (ae35d61).
- Step 2 (library, 82316e5 + 551e70b): the computed-value walk evaluates a
  math function; the value evaluator gains log() with two arguments, round()
  with a rounding strategy (halves away from zero), pi/e in a trig argument,
  atan2 with a length argument (validator + evaluator); a fuzzy cascade case
  compares within the tolerance.
- The numeric-testcommon expander (test_math_used/test_math_computed) was built
  and REVERTED twice: it creates cases the evaluator cannot resolve yet —
  special floats as standalone arguments (abs(infinity), round(up, 1, Infinity),
  mod(-0, Infinity)), pow/sign with infinity, round with an expression
  argument, mod/rem with time units, nested progress, and the for-of loop
  template-literal cases. The library fixes are committed and green; the
  expander returns once those evaluator gaps are fixed.

## Next step

- Step 2 (expander): fix the evaluator's special-float operands (Infinity/NaN
  as a standalone math argument), round with an expression argument, mod/rem
  with time units, and the for-of loop unrolling for template-literal test
  strings; then rebuild the expander.
- Steps 3-5: template/innerHTML trees, the reason reviews, fix every failure.

## Blocked on

- Nothing.
