# STATUS

M13 done; v0.3.1 tagged on green CI (2026-12-27).

## Counts

- WPT cases: 12114/12114 passed across 348 fixture files.
- expected-failures.txt: empty (0 lines).
- Out-of-scope entries: 3231 (reftests + document-tree matching; no blanket
  reason). The "matches against a document tree" blanket reason is gone:
  every scripted .xml/.xht/.xhtml file is classified or extracted.
- CI on main: green (runs 52118764278, 52118755376).

## v0.3.1 contents (M12 + M13)

- M12: XML/XHTML/matchMedia/computed-style files extracted; the
  document-tree reason removed; the extractor test over the M13-named
  files; @scope walking; currentcolor/light-dark nesting; border !important;
  XML case sensitivity; sequence backtracking; prefixed-attribute namespaces.
- M13: :root under the synthetic root; :lang stops at the nearest language;
  nth-of-type counts hidden siblings; unstyled reads the initial value;
  :target follows the fragment identifier (hashTargetId).

## Next milestone

- M14 (per ROADMAP.md): the remaining out-of-scope files are reftests and
  document-tree matching — a rendering engine's job. Look at what M14
  names in ROADMAP.md.

## Blocked on

- Nothing.
