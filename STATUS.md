# STATUS

M14 (Read the scripts, 0.3.2). M13 done; v0.3.1 tagged 2026-12-27.

## Counts

- WPT cases: 12353/12353 passed across 369 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3245 files. The two "no assertion" file reasons: 277
  (under the 300 target); before M14: 924.
- The 277: 163 "no statically extractable assertion calls" (121
  getComputedStyle — mostly the invalidation/ directory and dynamic
  re-matching; 42 test()-no-assertion-shape) + 114 "contains no test()
  calls" (helper/local-var scripts with no test() wrapper).

## Done (M14 steps 1-4)

- Step 1: counts recorded (9ecd7e8).
- Step 2: constant fold before extraction — numeric loops, array loops,
  template literals, style bindings (window. prefix, variable-bound
  elements, per test block), in-file selector helpers, sibling-index in
  cascade, constant-calc fold (6bd07b5, 7eb938f, 88d8085).
- Step 3: the milestone's named files in the extractor sample (60 files)
  (e72d96a).
- Step 4: documentElement/body targets, inherit resolves to the initial
  value, window.getComputedStyle fold, rem/em resolution, selector-resolved
  targets with combinator matching, and the reason renames (await/fetch,
  timer, canvas, CSSOM-rule, layout, getPropertyValue, animation,
  run-time-mutation, async-after-load, used-value-math, animatability,
  registerProperty) (fe92d99, 1565ea9, 2dd3e76, 8731356, ac0abca, 240a3f5,
  f8edbd0, bdcc81e).

## Next step

- Step 5: fix every new failure, largest group first. The remaining 277
  files in the two reasons are the invalidation/ directory (dynamic
  re-matching), the test()-no-assertion-shape group (querySelector
  equality, css-syntax), and the helper/local-var group. The largest
  actionable group is the 42 test()-no-assertion-shape files (querySelector
  equality assertions the matcher could read).
- CHANGELOG 0.3.2 entry; tag v0.3.2 on a green commit.

## Blocked on

- Nothing.
