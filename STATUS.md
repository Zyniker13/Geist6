# Status

- **Current milestone:** M12 (Finish the scope gaps, 0.3.0), added after the 0.2.0 review; ROADMAP M11 steps 4-6 were never done. Read ROADMAP M12 first.
- **Last done:** 2026-12-27: M12 step 6 complete — all 5 EF cases fixed. contrast-color/light-dark/color-mix with currentcolor resolve through the cascade context (the keyword form survives inheritance and re-resolves per element; the harness resolves it for the read); var() substitution at computed-value time resolves the typed_arithmetic_cycle case (the cycle invalidates font-size, which inherits 228px). WPT 11759/11759 across 236 files; expected-failures.txt empty.
- **Next step:** tag v0.3.0 on a green commit.

## Needs the Maintainer

- **Move the repository to BITS-Freeware** (after M12 and `v0.3.0`): the move is the maintainer's; record it here, do not perform it.

## Log

- 2026-12-27: **M12 step 1:** recorded the current counts per reason (above) and moved the older M6/M7/M8 log entries to docs/LOG.md ("M11 status history"). No code change.
