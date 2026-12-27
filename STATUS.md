# Status

- **Current milestone:** M12 (Finish the scope gaps, 0.3.0), added after the 0.2.0 review; ROADMAP M11 steps 4-6 were never done. Read ROADMAP M12 first.
- **Last done:** 2026-12-27: M12 step 6 part 1 — @scope support in the element-level cascade: the scope stack carries scope-start and scope-end text, declarations carry them, the matcher threads a scopeRoot so `:scope` matches the scope-start element, and @scope containment (subtree + scope-end boundary) filters declarations. Both scope WPT files pass (2/2 each); WPT 11756/11759, EF 3.
- **Next step:** M12 step 6 part 2 — fix the 3 remaining EF cases (contrast-color-currentcolor-inherited, nested-color-mix-with-currentcolor, typed_arithmetic_cycle), then tag v0.3.0.

## Needs the Maintainer

- **Move the repository to BITS-Freeware** (after M12 and `v0.3.0`): the move is the maintainer's; record it here, do not perform it.

## Log

- 2026-12-27: **M12 step 1:** recorded the current counts per reason (above) and moved the older M6/M7/M8 log entries to docs/LOG.md ("M11 status history"). No code change.
