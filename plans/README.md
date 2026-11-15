# Animation plans

| # | Plan | Severity | Status |
|---|---|---|---|
| 001 | Fluid motion pass: digit rolls, card spring, smooth graph flow | MEDIUM | DONE |
| 002 | Card collapse reads as one piece: fade rides the shrink, content never reflows | HIGH | DONE |

## Execution order

1. `001-fluid-motion-pass.md` — DONE.
2. `002-card-collapse-one-piece.md` — single pass over `UI/Motion.swift`,
   `IslandModel.swift`, `UI/IslandView.swift`, `IslandWindow.swift`; no
   dependencies on 001 (it is already merged).

Execute with `improve-animations execute 002-card-collapse-one-piece.md`.
