# STATUS

v0.3.2 tagged on green CI (2026-12-27). M14 (Read the scripts) done.

## Counts

- WPT cases: 12353/12353 passed across 369 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3245 files. The two "no assertion" file reasons: 245
  (under the 300 target); before M14: 924.
- The 245: 155 "no statically extractable assertion calls" (119
  getComputedStyle — 58 in the invalidation/ directory, 31 with no oos
  reason but run-time expected values, the rest dynamic; 36 test()-no-
  assertion-shape) + 90 "contains no test() calls" (helper/local-var
  scripts with no test() wrapper).
- CHANGELOG.md has the 0.3.2 entry.

## Done (M14 + follow-ups)

- Steps 1-4 (9ecd7e8 .. bdcc81e): constant fold, the named files in the
  sample, the reason renames.
- Follow-ups (f026936, c55bf7d, 52ce831): renamed the run-time-tree-build,
  live-layout/timing/style-mutation, and referrer-policy groups; the two
  reasons fell 277 -> 245.

## Needs the Maintainer

- Move to BITS-Freeware (the repository is public under MIT; it moves to
  BITS-Freeware when the project is done).

## Next milestone

- ROADMAP.md has no M15 yet. The remaining out-of-scope files are reftests,
  document-tree matching, and the running-script groups — a rendering
  engine's job. The next wakeup picks up M15 when the maintainer adds it.

## Blocked on

- Nothing.
