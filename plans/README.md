# Animation plans

| # | Plan | Severity | Status |
|---|---|---|---|
| 001 | Fluid motion pass: digit rolls, card spring, smooth graph flow | MEDIUM | DONE |
| 002 | Card collapse reads as one piece: fade rides the shrink, content never reflows | HIGH | DONE |
| 003 | Wire the split-flank digit roll | MEDIUM | DONE |
| 004 | Gate hover and dodge motion on Reduce Motion and snapshots | MEDIUM | DONE |
| 005 | Re-open during collapse: cancel and reverse instead of dropped input | MEDIUM | DONE |
| 006 | Motion truth pass: docs match code, dead tokens retired | MEDIUM | DONE |
| 007 | Card rows stop teleporting: entrances and the "Copied" swap animate | MEDIUM | DONE |

Executed 2026-11-30 in an isolated worktree off ac91e09 (concurrent S-038
work stayed untouched), merged back line-wise. Verification: release build
clean, 92 Kit unit tests pass, self-test 52/53 (the one FAIL is the
pre-existing AX-grant check — a scratch-path binary loses its TCC grant),
grid-lint PASS, layout probes PASS, light/dark Settings snapshots reviewed.
Island/card PNG captures need the installed app's screen-recording grant;
re-run `tools/snap.sh` after the next `./build.sh` install.

## Execution order

1. `003-split-flank-digit-roll.md` — one line, no dependencies.
2. `004-reduce-motion-snapshot-gates.md` — no dependencies. **007 depends
   on this** (it calls `Motion.quick(reduceMotion:)`, the gated function
   004 introduces).
3. `005-reopen-during-collapse.md` — no code dependencies; run before 006
   so 006's doc text can state the reversal behavior as fact.
4. `007-card-row-entrances.md` — after 004. Wires `Motion.appear`, which
   006 deliberately keeps alive for it.
5. `006-motion-truth-pass.md` — LAST: its doc rewrites describe the end
   state of 004/005/007 (its conditionals cover running early, but running
   last removes them).

003 and 004 touch disjoint lines of `IslandView.swift`/`Motion.swift` and
may run in either order or in parallel worktrees; 005 touches
`IslandModel.swift`/`IslandWindow.swift` only.

## Audit provenance

Plans 003–007 come from the 2026-11-29 full audit (commit ac91e09) against
the eight AUDIT.md categories. No HIGH findings remained after 001/002.
Rejected as settled/by-design (do not re-report): expand bounce 0.4/0.82,
width-wipe hover wing, bloom staging at 0.18 s, one-piece collapse visuals,
digit-roll/units contract, velocity reset on spring retarget, region-text
pure fade into its reserved slot, no press-scale on the notch surface,
card headline no-roll, graph flow existence and its per-tick micro-costs.
Not selected by the user this round: fullscreen-hidden-panel spring waste
(folded into 005), `display:false` per-tick experiment, step-aside opacity
exit, card totals roll.

Execute with `improve-animations execute <plan>`.