# Status

- **Current milestone:** M6 (Values and calc()); M1-M5 done (M5's residual css-color EF is out of scope — needs real layout).
- **Last done:** 2026-12-26: attr() resolves against the fixture's static data-* attributes, EF 5 -> 4 (WPT 11384/11388). The extractor records the #target element's data-* attributes per computed-value case (target_attributes, a markup scan — no layout); the harness substitutes attr(<name>) with the attribute's value, type-checked when a type() is given (substituteAttr). The WPT attr-serialization case (attr(data-foo type(<length>)) on width -> 10px) now passes. The attr-fallback-braces cases (a missing attribute + a {…} fallback) are unaffected — they keep their evaluator fallback path. Commit pending; check.sh green.
- **Next step:** the remaining 4 EF cases — calc-mix-serialize 4 (text-indent: calc() with a nested calc-mix() must serialize the unresolved mixed length+percentage sum, % first, e.g. calc(10px + calc-mix(10% 50%, 30% 50%)) -> calc(20% + 10px); a zero operand drops and resolves). Then M7-M10.
- **Blocked on:** nothing.

### calc-mix-serialize 4 — the unresolved-calc rule (derived, safe to implement)

Investigated 2026-12-26. The evaluator collapses a calc() to a single
(Double, unit), so a mixed length+percentage sum returns nil; it must instead
serialize the sum unresolved. The rule is fully determined by the WPT data
points (calc-mix-serialize.tentative + getComputedStyle-calc-mixed-units-001/002),
confirmed by probe — the earlier "asymmetry trap" resolves into one coherent
rule:

THE RULE — drop zero LENGTH terms, keep zero PERCENTAGE terms:
- a zero length term (0px, 0em, …) is "nothing" and drops out of the sum;
- a zero percentage term (0%) is meaningful relative to the container and is KEPT.

This explains every data point:
- calc(10px + calc-mix(10% 50%, 30% 50%)) -> calc(20% + 10px)
    (calc-mix = 20%; mixed len+% stays unresolved, percentage term FIRST)
- calc(10px + calc-mix(1% 0%, 3px 0%))   -> calc(0% + 10px)
    (calc-mix all-zero-weight -> 0% in the first item's unit; the 0% is kept)
- calc(10% + calc-mix(1px 0%, 3% 0%))    -> 10%
    (calc-mix -> 0px; the zero LENGTH drops, leaving 10%, which resolves)
- calc(10px + calc-mix(10% * sibling-index() 50%, 30% 50%)) -> calc(20% + 10px)
    (sibling-index() -> 1)
- calc(100% - 100% + 1px) -> calc(0% + 1px)   (the 0% percentage is kept)
- calc(67% - 54% + 4em) -> calc(13% + 64px)   (percentages combine; em->px)

SERIALIZATION ORDER — percentages first, then lengths, each group combined
with its own sign; join the groups with " + " (a negative length group would
carry its own sign, but no fixture pins that yet). Combine percentages among
themselves and lengths among themselves (em/rem -> px); never add a percentage
to a length.

SAFETY (verified, so this is implementable without regression risk):
- getComputedStyle-calc-mixed-units-001/002 are NOT extracted, and no extracted
  fixture has a resolving mixed len+% calc — every mixed len+% case currently
  returns nil (fails), so no passing case depends on that nil. The change can
  only convert failures toward passes.
- The color path resolves via evaluateCalc(exact: true) and never carries a
  top-level mixed len+% sum (calc(50% + (sign(1em - 10px) * 10%)) reduces to
  60% inside sign()), so gate the unresolved serialization on the NON-exact
  path (exact: false) and leave the color path untouched.

IMPLEMENTATION PLAN (next iteration, TDD):
1. Add a failing test in CalcMixTests covering all six data points above plus
   the resolving/same-category regressions (calc(20cqw - 10px) -> 10cqw,
   calc(10px + 5em) -> 90px, calc(10% + 20%) -> 30%).
2. In parseExpression / evaluateCalcTokens, when a + or - mixes a percentage
   and a length (dimensionCategory "length-percentage" on both but one unit is
   "%"), do NOT return nil: collect the sum's terms (value, unit, sign) and
   serialize unresolved — drop zero-length terms, keep zero-percentage terms,
   combine percentages and lengths separately, emit calc(<pct> + <len>) with
   percentages first.
3. Run the whole suite (swift test) as the regression gate; regenerate EF via
   WPT_DUMP_EXPECTED_FAILURES; confirm the 4 cases pass and nothing else moves.
4. Update STATUS.md / docs/FAILURES.md, commit, push, verify CI.

## Remaining failures (EF 4)

Cluster breakdown and the fix plan are in `docs/FAILURES.md`. Split: 4 value_computed; 4 css-values; no selector or css-color cases remain. Top cluster: calc-mix-serialize 4 (text-indent unresolved calc serialization). The 3 viewport-units files (69 cases), the container-query computed-value cases, and the width calc-mix used-value cases are out of scope, not failures.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-26: **attr() static resolution, EF 5 -> 4:** commit 6588824. The extractor records the #target element's data-* attributes per computed-value case (target_attributes, a markup scan — no layout); the harness substitutes attr(<name>) with the attribute's value, type-checked when a type() is given (substituteAttr, with isStaticLength/normalizeStaticLength for <length> and <number>). The WPT attr-serialization case (attr(data-foo type(<length>)) on width -> 10px) now passes. The attr-fallback-braces cases (a missing attribute + a {…} fallback) are unaffected — they keep their evaluator fallback path, since substituteAttr leaves an unresolvable attr() call verbatim. EF 5 -> 4 (WPT 11384/11388); 0 regressions. Test: testSubstituteAttr. check.sh green.

- 2026-12-26: **width calc-mix computed-value cases skipped, EF 15 -> 5:** commit 1b9f4f3. A width computed-value case whose value uses calc-mix() asserts the USED value: getComputedStyle().width resolves the mixed lengths and percentages against the container (the WPT's own fixture comment: "width computed value resolves all the way down to px", against #parent{width:100px}). Resolving a calc-mix() percentage against a known container width needs layout, so the ROADMAP's no-layout boundary puts these in out-of-scope.txt. The extractor skips them (value_computed, prop width, value has calc-mix); the 17 value_valid (specified serialization) width cases are unaffected. The text-indent twins keep their <length-percentage> computed value and stay in the fixtures. The 10 width EF cases move to out-of-scope.txt; the denominator drops 11405 -> 11388 (WPT 11383/11388); 0 regressions. Remaining EF: calc-mix-serialize 4 (text-indent unresolved calc serialization), attr-serialization 1. check.sh green.

- 2026-12-26: **calc() length-unit addition, EF 16 -> 15:** commit d056609. parseExpression's + and - required identical units, so calc(20cqw - 10px) (two length dimensions) was rejected. Values 4 §10.2 defines no conversion between length units, but every length unit is a <length>, so a new calcAdditiveUnitsCompatible lets two length-percentage dimensions combine as-is, keeping the left operand's unit. That unblocks the WPT contrast-color-function-calc-container case: contrast-color(color(srgb calc(0.5) calc(1 + (sign(20cqw - 10px) * 0.5)) 1 / .5)) now parses. The rule is deliberately narrow — a percentage, unitless number, angle, or time does not combine with a length under it — so the color-invalid-relative-color cases (calc(r + 1%), calc(h + 1%)) stay invalid and 10px + 1deg stays invalid. Test: testLengthUnitsCombineAcrossUnits. check.sh green.

- 2026-12-26: **sibling-index() static resolution, EF 25 -> 16:** commit 06d35d7. The extractor computes the 1-based position of #target among its element siblings (target_sibling_index, a tag-stack scan) and records it as siblingIndex on every computed-value case whose input uses sibling-index(); the harness substitutes the call with that number before parsing (substituteSiblingIndex), the way it substitutes font sizes and currentcolor. value_valid round-trips keep the original function text. 9 cases pass: 3 calc(pow(…, sibling-index())) on orphans, 5 calc-mix() scale cases with sibling-index() in a value or weight, 1 LCH(from …) relative color with calc(h + 180 * sibling-index()). The remaining calc-mix EF are width/text-indent used-value cases (percentages resolve against the parent's width — layout) and zero-weight unit bugs. Tests: testSubstituteSiblingIndex. check.sh green.

- 2026-12-25: **container-query computed-value cases skipped, EF 42 -> 25:** commit 248b564. The extractor skips computed-value cases whose value uses a container-query length unit (cqw, cqh, cqi, cqb, cqmin, cqmax), recorded in out-of-scope.txt with the reason. These units resolve against the layout engine's query container, so a computed value that uses one needs layout; the ROADMAP extracts computed-value fixtures only where the computation needs no layout. Parsing cases are unaffected (recognizing a unit needs no layout). The 17 color-computed-*/contrast-color cases move out of the fixtures (the 3 viewport-units files stay out of scope as before); the denominator drops 11422 -> 11405. Remaining EF: calc-mix-serialize 19, calc-complex-unresolved-serialize 3, color-computed-relative-color 1, contrast-color-function-calc-container 1 (value_valid), attr-serialization 1. Tests: testWptVendoredFileCount unchanged (skips are per-case, files still extracted). check.sh green; CI pending.

- 2026-12-25: **ident() rejecting non-number function arguments, EF 43 -> 42:** commit 3aa2394. `evaluateIdent`'s function-argument case evaluated the argument and concatenated its serialization unconditionally, so `ident(rgb(1, 2, 3))` leaked the color into the computed value instead of rejecting it (the WPT ident-function-computed case). It now requires the evaluated result to be a single plain number token (re-parsed with `parseComponentValueList`); a color or any other non-number result makes the whole `ident()` none, matching the existing dimension/url rejection. The 1 case passes (WPT 11379 -> 11380/11422); 0 regressions (EF dump diff: 1 line removed, 0 added). Test: testIdentRejectsFunctionArgumentsThatAreNotNumbers. check.sh green; pushed, CI green (3aa2394).

- 2026-12-24: **calc-size() basis and calc-sum validation, EF 44 -> 43:** commit ab8090a. calc-size() (css-sizing-4) had no dedicated validation: it fell through to the default case, so calc-size(), calc-size(30px), and calc-size(banana, 10px) were accepted, while calc-size(10px, sign(size) * size) failed to parse because sign()'s argument validator rejected the size keyword. A new validateCalcSize — dispatched at the top of validateFunction, before the recursive pre-validation that would reject sign(size) — enforces the two-argument form: the basis is a size keyword, any, a nested calc-size(), or a calc-sum without size, and the second argument is a calc-sum where size is a valid operand. An allowSize flag threaded through validateNumericExpression and validateFunction scopes size to calc-size()'s calc-sum, so a bare sign(size) outside it is still rejected. The 1 calc-size-parsing case passes (WPT 11378 -> 11379/11422); 0 regressions (EF dump diff: 1 line removed, 0 added). Tests: CalcSizeTests (sign(size) parses, valid values and nested bases parse, invalid bases and arity rejected, size scoped to calc-size()). check.sh green; pushed, CI green (ab8090a).
- 2026-12-24: **calc constants pi/e, EF 46 -> 44:** commit b56e601. `validateCalcContents` (calc() contents) and `validateNumericExpression` (top-level math functions) allowed only the special float keywords (infinity, NaN) as ident operands, so `calc(sibling-index() * 2rad * pi)` and `calc(sibling-count() * 1rad * pi)` failed to parse even though `CalcParser` has resolved `pi` and `e` (Values 4 §10.5, calc-constant) since M3; both validators now accept them. The test also exposed a latent early return in `validateCalcContents`: its ident case returned instead of continuing, so validation stopped at the first ident and never checked the tokens after it (`calc(pi r)` was accepted); every ident is now checked. `r` stays accepted everywhere by the context-free validator — it is a relative-color component keyword the color parser confines to a relative color. The 2 calc-sibling-function-parsing cases pass (WPT 11376 -> 11378/11422); 0 regressions (EF dump diff: 2 lines removed, 0 added). Test: testCalcConstantsParse. check.sh green; pushed, CI green (b56e601).
- 2026-12-24: **opacity auto, EF 48 -> 46:** commit c22fedc. The tentative opacity-auto keyword `auto` is a valid opacity value and computes to 1 (the WPT opacity-auto fixtures). The harness's opacity routing accepts the bare ident `auto` (the multi-value and calc(auto) forms still reject: calc(auto) fails the value parser's calc-content validation), and clampOpacity maps `auto` to `1` on the computed path. The 2 opacity-auto cases pass (WPT 11374 -> 11376/11422); 0 regressions (EF dump diff: 2 lines removed, 0 added). Test: testOpacityAutoParsesAndComputesToOne. check.sh green; pushed, CI green (c22fedc).
- 2026-12-24: **symbolic alpha() in alpha(), EF 52 -> 48:** commit 95e126a. The alpha() alpha position accepts a symbolic alpha (Color 5): a bare sibling-index()/sibling-count(), var(--…), or a math function (calc, min, max, clamp, round) whose contents include one of those. These resolve at substitution/layout time, so the text is kept unresolved on a new CSSColor.symbolicAlpha field (alpha nil) and serialized as written in the `/ ` position; resolved alphas are unaffected. Non-symbolic junk (r, l, red, calc(r * 0.5), alpha alpha, 0.5 0.5) still rejects. The 4 alpha-color-parsing-valid cases pass (WPT 11370 -> 11374/11422); 0 regressions (EF dump diff: 4 lines removed, 0 added). Tests: AlphaFunctionTests (parse, serialize round-trip, junk rejection). check.sh green; pushed, CI green (95e126a).

Older entries: docs/LOG.md ("M6 status history" and "M5 status history").