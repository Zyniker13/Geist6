# STATUS

M14 (Read the scripts, 0.3.2). M13 done; v0.3.1 tagged 2026-12-27.

## Counts

- WPT cases: 12344/12344 passed across 366 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3251 files. The two "no assertion" file reasons: 906
  (583 "no statically extractable assertion calls" + 323 "contains no
  test() calls"); target under 300.
- Before M14: 924 (601 + 323).

## Done (M14 steps 1-4, partial)

- Step 1: counts recorded (9ecd7e8).
- Step 2: constant fold before extraction — numeric loops, array loops,
  template literals, style bindings (window. prefix, variable-bound
  elements, per test block), in-file selector helpers, sibling-index in
  cascade, constant-calc fold (6bd07b5, 7eb938f, 88d8085).
- Step 3: the milestone's named files in the extractor sample (60 files)
  (e72d96a).
- Step 4 (partial): documentElement/body targets, inherit resolves to the
  initial value, window.getComputedStyle fold, rem/em resolution in
  cascade (fe92d99, 1565ea9).

## Next step

- Step 4 (rest): review the 906 remaining files by group and rename the
  reason for groups that truly need a running script. Current breakdown of
  the 583: 221 getComputedStyle, 95 test()-no-assertion-shape, 93 style
  mutation, 86 await/async, 40 CSSOM, 22 events, 13 template/clone, 10
  shadow DOM, 4 timer. The await/async, timer, events, style mutation,
  CSSOM, template/clone, and shadow groups (~268 files) genuinely need a
  running script or a live tree — rename them to precise reasons. The 221
  getComputedStyle and 95 no-assertion-shape groups need case-by-case
  review.
- Step 5: fix every new failure, largest group first.
- CHANGELOG 0.3.2 entry; tag v0.3.2 on a green commit.

## Blocked on

- Nothing.
