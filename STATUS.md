# STATUS

v0.3.2 tagged on green CI (2026-12-27). M14 (Read the scripts) done.

## Counts

- WPT cases: 12357/12357 passed across 373 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3240 files. The two "no assertion" file reasons: 241
  (under the 300 target); before M14: 924.
- The 241: 151 "no statically extractable assertion calls" (115
  getComputedStyle — 58 in the invalidation/ directory, the rest dynamic;
  36 test()-no-assertion-shape) + 90 "contains no test() calls".
- CHANGELOG.md has the 0.3.2 entry.

## Done (M14 + follow-ups)

- Steps 1-4 (9ecd7e8 .. bdcc81e): constant fold, the named files in the
  sample, the reason renames.
- Follow-ups (f026936, c55bf7d, 52ce831, 48a2354, 28519e7, dfce2d1):
  renamed the run-time-tree-build, live-layout/timing/style-mutation, and
  referrer-policy groups; querySelector selector subjects in cascade
  assertions; reject unknown pseudo-elements; selector-resolved targets
  with no id. The two reasons fell 277 -> 241.

## Needs the Maintainer

- Move to BITS-Freeware (the repository is public under MIT; it moves to
  BITS-Freeware when the project is done).

## Next milestone

- ROADMAP.md has no M15 yet. The remaining out-of-scope files are reftests,
  document-tree matching, and the running-script groups — a rendering
  engine's job. The next wakeup picks up M15 when the maintainer adds it.

## Blocked on

- Nothing.
