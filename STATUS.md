# STATUS

M13 (No blanket reasons, 0.3.1).

## Counts

- WPT cases: 12114/12114 passed across 348 fixture files (2026-12-27).
- expected-failures.txt: empty (0 lines).
- Out-of-scope entries: 3231 (reftests + document-tree matching; no blanket reason).
- The "matches against a document tree" blanket reason is gone: every
  scripted .xml/.xht/.xhtml file is classified or extracted.

## Done this push (M13 step 5, continued)

- `6022ac5` :root matches the element under the fixture's synthetic root
  (the synthetic #root is transparent to the parent chain).
- `45f1c18` :lang stops at the nearest language declaration (a nearer
  lang fixes the language even when it does not match the query).
- `f55d792` nth-of-type counts hidden siblings in the sequence.
- `3232ea8` an unstyled property computes to its initial value (the
  cascade keeps its contract; the harness fills the initial values).
- `302349c` :target follows the fragment identifier (hashTargetId);
  unstyled computed values read the initial values.

## Next step

- Tag v0.3.1 on the green commit (stop condition: expected-failures.txt
  empty + tag). Check CI on main first.

## Blocked on

- Nothing.
