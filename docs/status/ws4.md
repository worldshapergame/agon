# WS4 — Unified Matter at Every Size ("Alchemist") — status

## Handover (read this first)

Updated: 2026-12-23 16:33 UTC

- **Done and run:** the whole solver on the chip (`shaders/matter/*.comp`, driven by `src/matter/solver.goose`): water, rubber,
  sand, wood, stone, gas in one box; bending, staying bent, cracking, breaking, fatigue, softening; heat, fire with char, boiling;
  splitting and joining over the size levels; mass equal to the unit. Tests in `tests/matter/`: reference, solids, falls, sizes,
  fire, wet
- **Next, in this order:** 1. hashes on a second driver (SwiftShader), page "Check this phone" (WS1) calls `matter::check`;
  2. test `cost` with water, fire and solids at once, stack use of `step.comp PASS=3`, budget number that also counts bricks;
  3. test `water` (keeps its level, rises, spills); 4. base materials, contract functions, pictures;
  5. `python3 scripts/land.py -m "WS4: exact matter solver"`
- **Resume:** `cd /workspace/chats/e03de48a209090c1c3fb042b && git log --oneline -3 && git status --short && python3 scripts/test.py --show matter`
- **Bring work to GitHub:** `python3 /workspace/homes/e03de48a209090c1c3fb042b/ws4/push.py` after each commit (own branch
  `freebuff/e03de48a209090c1c3fb042b`; `freebuff git push` says this chat has no connected repository)

## State

- **State:** running
- **Plan:** `docs/plans/ws4-exact-solver-and-levels.md`
- **Needs:** exact distance of WS3 for walls (a short list of shapes until then)
- **Gives to others:** `matter`, `MaterialRecipe`, `law.glsl`, `layout.glsl`, the kind `matter`, `hook_matter`
- **Requests to other workstreams:** none yet
- **Blockers:** none
