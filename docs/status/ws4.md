# WS4 — Unified Matter at Every Size ("Alchemist") — status

## Handover (read this first)

Updated: 2026-12-23 15:40 UTC

- **Done:** plan (`docs/plans/ws4-exact-solver-and-levels.md`); `shaders/matter/{layout,law,particle,walls}.glsl` and
  `bricks.comp` compile, not run yet
- **Next:** `step.comp` (grid and particles), `src/matter/solver.goose` (buffers, one tick), first test `tests/matter/reference`
- **Resume:** `cd /workspace/chats/e03de48a209090c1c3fb042b && git log --oneline -3 && python3 scripts/test.py --show matter`
- **Bring work to GitHub:** `python3 /workspace/homes/e03de48a209090c1c3fb042b/ws4/push.py` after each commit (own branch
  `freebuff/e03de48a209090c1c3fb042b`; `freebuff git push` says this chat has no connected repository)

## State

- **State:** running
- **Plan:** `docs/plans/ws4-exact-solver-and-levels.md`
- **Needs:** exact distance of WS3 for walls (a short list of shapes until then)
- **Gives to others:** `matter`, `MaterialRecipe`, `law.glsl`, `layout.glsl`, the kind `matter`, `hook_matter`
- **Requests to other workstreams:** none yet
- **Blockers:** none
