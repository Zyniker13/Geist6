# Status

- **Current milestone:** M13 (No blanket reasons, 0.3.1), added after the 0.3.0 review: 169 scripted xml-family files are still out of scope with one reason. Read ROADMAP M13 first.
- **Last done:** 2026-12-27: M12 step 6 complete plus the take-backs — extractor fixes (border-*-style no-layout, getElementById element bindings resolved per test block) took back computed-color.html and css3-modsel-14.xml; library fixes (border shorthand longhand expansion, bare currentcolor initial resolution, 8-bit hex alpha shortest round-trip serialization, initial/unset keyword resolution) close the last EF cases. WPT 11782/11782 across 238 files; expected-failures.txt empty.
- **Next step:** M13 step 1, record the current counts per directory and per reason. (M12 is done; v0.3.0 is tagged on 227f3bb.)

## Needs the Maintainer

- **Move the repository to BITS-Freeware** (after M13 and `v0.3.1`): the move is the maintainer's; record it here, do not perform it.

## Log

- 2026-12-27: **M12 step 1:** recorded the current counts per reason (above) and moved the older M6/M7/M8 log entries to docs/LOG.md ("M11 status history"). No code change.
