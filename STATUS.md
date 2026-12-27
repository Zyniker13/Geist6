# STATUS

v0.3.2 tagged on green CI (2026-12-27). M14 (Read the scripts) done.

## Counts

- WPT cases: 12353/12353 passed across 369 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3245 files. The two "no assertion" file reasons: 277
  (under the 300 target); before M14: 924.
- CHANGELOG.md has the 0.3.2 entry.

## v0.3.2 contents (M14)

- Constant fold before extraction: numeric/array loops, template literals,
  style bindings (window. prefix, variable-bound elements, per test block),
  in-file selector helpers, sibling-index in cascade, constant-calc fold.
- documentElement/body targets; inherit resolves to the initial value;
  rem/em resolution in cascade; selector-resolved targets with combinator
  matching.
- The two "no assertion" reasons renamed to precise reasons (await/fetch,
  timer, canvas, CSSOM-rule, layout, getPropertyValue, animation,
  run-time-mutation, async-after-load, used-value-math, animatability,
  registerProperty): 924 -> 277 files.
- WPT 12353/12353 across 369 files; expected-failures.txt empty.

## Needs the Maintainer

- Move to BITS-Freeware (the repository is public under MIT; it moves to
  BITS-Freeware when the project is done).

## Next milestone

- M15 (per ROADMAP.md): read what it names. The remaining out-of-scope
  files are reftests, document-tree matching, and the groups renamed in
  M14 — a rendering engine's job. Look at ROADMAP.md for M15.

## Blocked on

- Nothing.
