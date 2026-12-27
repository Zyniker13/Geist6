# STATUS

M15 (Check the new reasons, 0.3.3). M14 done; v0.3.2 tagged 2026-12-27.

## Counts (before, 2026-12-27)

- WPT cases: 12358/12358 passed across 374 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope: 3238 files, by reason:
  - 1095 no inline script, not a test
  - 574 mutates the tree or listens for events (grew from 295 in M14)
  - 211 reftest: compares rendering
  - 201 uses CSSOM mutation (grew from 115)
  - 172 tests dynamic re-matching
  - 164 duplicate of an earlier case
  - 159 uses await or a fetch; needs a running script
  - 150 no statically extractable assertion calls
  - 128 dynamic arguments
  - 99 needs layout or metrics (grew from 25)
  - 90 contains no test() calls
  - 64 uses shadow DOM
  - 40 uses an animation
  - 27 uses a timer
- The M14 review found the count fell by renaming more than it took back:
  "mutates the tree" grew 295 -> 574, "uses CSSOM mutation" 115 -> 201,
  "needs layout or metrics" 25 -> 99. Some new reasons aren't true.

## Step 1 (this commit)

- Counts per reason recorded above.

## Next step

- Step 2: read the helpers in numeric-testcommon.js, computed-testcommon.js,
  and parsing-testcommon.js as assertion helpers; treat a computed-value
  read that needs no layout as a cascade case.

## Blocked on

- Nothing.
