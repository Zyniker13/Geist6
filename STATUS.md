# STATUS

v0.3.2 tagged on green CI (2026-12-27). M14 (Read the scripts) done.

## Counts

- WPT cases: 12358/12358 passed across 374 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3238 files. The two "no assertion" file reasons: 240
  (under the 300 target); before M14: 924.
- The 240: 150 "no statically extractable assertion calls" (114
  getComputedStyle — 58 in the invalidation/ directory, the rest dynamic;
  36 test()-no-assertion-shape) + 90 "contains no test() calls".
- CHANGELOG.md has the 0.3.2 entry.

## Done (M14 + follow-ups)

- Steps 1-4 (9ecd7e8 .. bdcc81e): constant fold, the named files in the
  sample, the reason renames.
- Follow-ups (f026936 .. 8da0d9d): renamed the run-time-tree-build,
  live-layout/timing/style-mutation, and referrer-policy groups;
  querySelector selector subjects and element bindings in cascade
  assertions; reject unknown pseudo-elements; selector-resolved targets
  with no id. The two reasons fell 277 -> 240.

## Needs the Maintainer

- Move to BITS-Freeware (the repository is public under MIT; it moves to
  BITS-Freeware when the project is done).

## Next milestone

- ROADMAP.md has no M15 yet. The remaining out-of-scope files are reftests,
  document-tree matching, and the running-script groups — a rendering
  engine's job. The next wakeup picks up M15 when the maintainer adds it.

## Blocked on

- Nothing.
