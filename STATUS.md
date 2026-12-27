# STATUS

M15 (Check the new reasons, 0.3.3). M14 done; v0.3.2 tagged 2026-12-27.

## Counts (before, 2026-12-27)

- WPT cases: 12358/12358 passed across 374 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3238 files. The two "no assertion" file reasons: 240.
- The M15 review found the M14 count fell by renaming more than it took back:
  "mutates the tree" grew 295 -> 574, "uses CSSOM mutation" 115 -> 201,
  "needs layout or metrics" 25 -> 99. Some new reasons aren't true.

## Done (M15 steps 1-2, library)

- Step 1: counts recorded (ae35d61).
- Step 2 (library, 82316e5): the computed-value walk evaluates a math function
  to its resolved value; the value evaluator gains log() with two arguments,
  round() with a rounding strategy (halves away from zero), pi/e in a trig
  argument, atan2 with a length argument; a fuzzy cascade case compares within
  the tolerance.
- The numeric-testcommon expander (test_math_used/test_math_computed) was
  built and then REVERTED: it created 45 failing cases (atan2 lengths, pow
  infinity, round with expressions, mod/rem time units, nested progress,
  template-literal loop cases) that are deep evaluator gaps. The library fixes
  are committed and green; the expander returns in a later step once those
  gaps are fixed.

## Next step

- Step 2 (expander): rebuild the numeric-testcommon expander after fixing the
  evaluator gaps it exposed (atan2 lengths in the validator, pow/sign with
  infinity, round with an expression argument, mod/rem with time units, nested
  progress, for-of loop unrolling for template-literal test strings).
- Steps 3-5: template/innerHTML trees, the reason reviews, fix every failure.

## Blocked on

- Nothing.
