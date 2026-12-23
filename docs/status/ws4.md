# WS4 — Unified Matter at Every Size ("Alchemist") — status

## Handover (read this first)

Updated: 2026-12-23 17:20 UTC

- **Done and run:** the whole solver on the chip (`shaders/matter/*.comp`, driven by `src/matter/solver.goose`): water, rubber, sand,
  wood, stone and gas in one box; bending, staying bent, cracking, breaking, tiring, softening; heat, fire with char, boiling; splitting
  and joining over the size levels; one budget number; mass equal to the unit. Nine tests in `tests/matter/`, all with asserts.
  21 base materials in `mods/agon.base/matter/`
- **Where it is:** landed three times in the local `freebuff-base` (last `ba64124`: 23 tests of all chats passed, APK 1.81 MB);
  on GitHub in `freebuff-base` too, without the APK (too large for the only way that works from this chat)
- **Next, in this order:** 1. page "Check this phone" shows matter (WS1, see Requests): the proof on a real phone; 2. water runs over an
  edge without standing a cell high (cause and first try: plan §0, known limit 1); rest and sleep, so that still matter costs nothing; 3. the sea below the sea line; 4. `law_bond` for WS5; 5. links (cloth, rope); 6. brushes,
  `write`/`read`, readings, events; 7. materials from WS8's data layer (`matter::reload`)
- **Resume:** `cd /workspace/chats/e03de48a209090c1c3fb042b && git log --oneline -3 && git status --short && python3 scripts/test.py --show matter`
- **Bring work to GitHub:** `python3 /workspace/homes/e03de48a209090c1c3fb042b/ws4/push.py` after each commit (own branch
  `freebuff/e03de48a209090c1c3fb042b`; `freebuff git push` says this chat has no connected repository)

## State

- **State:** solver works, not in the game yet
- **Plan:** `docs/plans/ws4-exact-solver-and-levels.md`; section 0 says what differs and what is missing
- **Gives to others:** `matter` (`create`, `step`, `late`, `hash`, `find`, `recipe`, `new_recipe` work; the rest is still neutral),
  `law.glsl`, `layout.glsl`
- **Needs:** exact distance of WS3 for walls (`shaders/matter/walls.glsl` has a short list of shapes until then); data layer of WS8
- **Blockers:** none

## What the tests show

Software graphics chip (lavapipe) on 4 processor cores; the milliseconds are real, but of this machine, not of a phone.

| Test | What was measured | Result | ms per tick here |
| --- | --- | --- | --- |
| `reference` | hash of all particles after 1, 10, 40 ticks in 3 scenes; again with the particles in another order | the 9 known numbers, both times | 24 to 105 |
| `water` | basin of 25 cm; + half; low edge; block built in | surface 24.9 cm; 37.7 (right: 37.5), drops up to 101 cm; spills, but one cell stays above the edge; 34.0 (right: 33.3) | 92 |
| `fire` | 10 s: wood beside glowing stone; without heat; buried in sand; without fuel | 53 bits of char and still spreading; none; 2 and going out; none | 73 |
| `wet` | burning boards, water after 2.5 s, dry twin; water on hot stone | 10 new char under water, 71 without; water never above 373.5 K, leaves as steam | 73 |
| `solids` | 9 beams | elastic sags 8.16 cm (textbook 8.62) and goes back; yielding stays bent 4.1 cm; brittle breaks at the root; along the fibre holds, across breaks; tires after 0.9 s; half molten bends almost twice as far | 120 |
| `falls` | stone 6 cm and 5 m, rubber 1 m, sand | cracks at the bottom only; shatters; jumps back to 41 cm; heap | 59 |
| `sizes` | the same wave with cells from 4 mm to 1 m; two sizes side by side | same time in units of its fall (1.15 to 1.32); no unit of mass lost | |
| `budget` | 48,384 particles poured in, limit 4,000 | settles at 4,730 larger ones, 59 % of the allowed work, 0 units of mass lost | 44 |
| `cost` | everything at once, 15,500 particles / 4,000 particles | see below | 102 to 122 / 38; eight ticks sent together 35 |

**The same numbers everywhere.** All nine hashes are equal on two graphics drivers that share no code for this: lavapipe (LLVM)
and SwiftShader (Subzero), both on x86-64. They are also equal when lavapipe has to do without wide registers and without fused
multiply-add (`LP_NATIVE_VECTOR_WIDTH=128`, processor features down to SSE2): four numbers at a time, as on a phone's processor.
Not proven yet: an ARM processor, a real phone chip.

| Scene | after 1 tick | 10 ticks | 40 ticks |
| --- | --- | --- | --- |
| 0 water, rubber, sand | `0bcf92816e3db143` | `f17a3fd93256127e` | `22ca4bc3c30f0e8f` |
| 1 fire, steam, beam | `d93588abd8336fa3` | `9cbe2e7852b50a7c` | `d33beb191f8e0587` |
| 2 three sizes of cells | `5c96783c79ac2bf7` | `6278328d9d737b61` | `f9823cdd817ac093` |

**Cost on a phone: a calculation, not a measurement.** Work is counted exactly in the running solver; accesses to memory per thread
come from Arm's offline compiler (Mali-G715, 7 cores at 890 MHz), inside loops counted by hand. The upper figure is for threads
that never share a line of memory, the lower one for neighbours that do. The limit is 1.5 ms per frame.

| Scene | particles | ms per tick, calculated |
| --- | --- | --- |
| water alone | 8,192 | 0.8 to 2.0 |
| fire alone | 2,017 | 0.2 to 0.5 |
| solids alone | 4,304 | 0.4 to 1.0 |
| all at once | 15,542 | 1.5 to 3.8 |
| all at once, smaller | about 4,000 | 0.5 to 1.2, worst tick 1.48 |

Before this session's work on memory traffic the big pass kept 848 bytes per thread in slow memory, now 352, and the grid passes wrote 15
values where they now write 4; no number changed. So about 4,000 particles of 3 cm surely fit, 10,000 fit only if the lower figure is the true one. `limits.awake_matter` has to come from
a time that the phone itself measures.

## Requests to other workstreams

- **WS1:** two rows on the page "Check this phone". They are the proof that phone and PC compute the same matter, and the first real
  milliseconds of a phone. Everything for it is ready in `src/matter/scenes.goose` and tested in `tests/matter/cost_test.goose`:

  ```goose
  var m = matter::Matter { .. };
  matter::create(m, 10000);
  var same = true;                                              // row 1: "Matter is the same as on the PC"
  for scene in 0..matter::SCENES { if matter::check_in(m, scene, 40, false).hash != matter::check_known(scene) { same = false; } }
  matter::cost_start(m);                                        // row 2: "Water, fire and solids at once: … ms", limit 1.5
  let start = host::now_ms();
  matter::cost_run(m, 8, 8);
  let ms = (host::now_ms() - start) / 8.0;
  matter::solver_close(m);
  ```
- **WS3:** `ground_at(p)` with exact distance and recipe, only `+ - *`; then `shaders/matter/walls.glsl` goes away
- **WS5:** solid blocks have to look like walls to matter (distance and speed), and give back the push; `law_ask`/`law_keep` in
  `law.glsl` already work for a bond, `law_bond` will only wrap them
- **WS8:** `mods/agon.base/matter/*.json` uses `like`, units in text, and `"burns_to": [["ember", 0.25], ["smoke", 0.75]]` (recipe, share)

## What the documents say differently

- ARCHITECTURE §4.7: borders between sizes by mirror images do not keep the pressure; shares of both grids do (plan §2)
- ARCHITECTURE §4.7, table: level 2 needs 3 steps per tick, not 2
- `ws4-solver-prototype.md`: cutting decimals off loses 2 % of all motion per second; rounding does not
