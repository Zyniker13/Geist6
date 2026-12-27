# STATUS

Current milestone: M14 (Read the scripts, 0.3.2), added after the 0.3.1 review: M13 steps 3 and 4 were not done. Read ROADMAP M14 first. (v0.3.1 is tagged on green CI, 2026-12-27.)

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

- M14 (per ROADMAP.md): fold the scripts (bindings, loops, helpers) so the
  "no assertion" files yield their cases; start with step 1.

## Blocked on

- Nothing.
