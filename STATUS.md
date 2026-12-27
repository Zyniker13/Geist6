# STATUS

M14 (Read the scripts, 0.3.2). M13 done; v0.3.1 tagged 2026-12-27.

## Counts (before, 2026-12-27)

- WPT cases: 12114/12114 passed across 348 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3231 files, by reason:
  - 1095 no inline script, not a test (file)
  - 601 no statically extractable assertion calls (file)
  - 323 contains no test() calls (file)
  - 295 mutates the tree or listens for events (cascade)
  - 211 reftest: compares rendering (file)
  - 172 tests dynamic re-matching (cascade)
  - 115 uses CSSOM mutation (cascade)
  - 44 uses shadow DOM (cascade)
  - 25 needs layout or metrics (cascade)
  - 24 uses an animation (cascade)
  - 17 uses a container query (cascade)
  - 109 value_computed color(...) one-offs
  - remainder: small per-file reason groups
- The two "no assertion" file reasons together: 601 + 323 = 924 files.
- The 601: 446 define helper functions, 155 loop over literals, most of the
  rest bind local variables. The 323: 120 other, 109 helper fn, 45 local
  var, 42 loop, 7 getComputedStyle.

## Step 1 (this commit)

- Counts per reason and per directory recorded above and in docs/LOG.md.

## Next step

- Step 2: constant-fold the script before extracting (const/let bindings,
  getComputedStyle results, elements by id, template literals, loops with
  literal bounds, forEach over literal arrays, helper functions defined in
  the file), with a step budget.

## Blocked on

- Nothing.
