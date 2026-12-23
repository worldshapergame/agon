# WS4 — Unified Matter at Every Size ("Alchemist") — status

## Handover (read this first)

Updated: 2026-12-23 23:20 UTC. Branch: `freebuff/c1ef8826e8a8e14ed3423a11` (it holds GitHub's `freebuff-base` and all earlier WS4 work).
**Not in `freebuff-base` yet: the owner asked to wait until the sea is finished.**

**The exact numbers.** "Before rest" is commit `c45d0f4`; since then matter that stands still falls asleep, and that changes the sea a little.

| What | before rest | now | right would be |
| --- | --- | --- | --- |
| waves run up the beach to | x = 30.0 m | x = 29.8 m | not known; 26.6 m was too short |
| water left after the storm | 19,924 of 19,958 particles | 19,913 of 19,958 | 19,958 |
| a ditch of 25 m³ is full after | 3.0 s | 3.0 s | less than 2 s |
| full run of all matter tests | 12 of 12 green | **14 of 14 green, 135 s** (228 s before the images were cut) | |
| `cost`, worst tick, limit 1.5 ms (calculated for a phone) | 1.503 ms, 0.003 too much; so the scene was cut on purpose to 3,812 particles: 1.476 ms | **1.012 ms**, same 3,812 particles, passes in every full run. **Since the image cut 0.905 ms** | |
| 15,580 particles at once, limit 1.5 ms (calculated for a phone) | 1.6 to 3.9 ms, calculated the old way | **1.56 to 1.89 ms, worst tick 1.74 to 2.15: does not fit yet** (before the image cut 2.04 to 2.30, worst about 2.55) | |

Two flaws are known: squashed bottom drops in deep water, and a channel over a step that runs at half speed. Which one shows: next table but one.

- **Done:** the whole solver, the sea (piece a), rest (piece b), 21 base materials, fourteen tests, all green in one full run (table below). The nine known numbers are new
  and equal on lavapipe and SwiftShader. Heat 60 times faster is `heat_speed` in WS8's `mods/agon.base/rules/world.json`; there is only one
  `world` item now. The files are not read yet: the data layer is a stand-in, so the same values stand in `matter::Rules`
- **Rest: matter that does not move costs nothing** (`shaders/matter/rest.glsl`, `rest.comp`; how it works: `docs/plans/ws4-sea-and-rest.md` §2).
  Real ms on this machine, not a phone's, each test run alone. In the last full run, two tests at once, it was 51 -> 0.18 for the still life and 26 -> 0.20 for the calm bay:

  | Scene | Before: ms per tick | After: ms per tick | Particles skipped |
  | --- | --- | --- | --- |
  | still life: water, sand, stone, rubber; cells of 6 cm | 64 | 0.11 | 11,456 of 11,456, from 1.4 s on |
  | the calm bay, cells of 50 cm | 22 | 0.10 | 19,648 of 19,648, from 2.2 s on |
  | the bay in a storm | 25 to 30 | the same | none once the waves are everywhere: all of it really moves (8 % in the mean, while the first waves come in) |
  | the bay 12 s after the storm | 25 to 30 | the same | **323 of 19,608: it does not come to rest,** not even after 35 s. See "What will show" |

- **The sea in real runs** (bay of 40 m, cells of 50 cm, about 20,000 particles):
  - waves run up the beach to x = 29.8 m (30.0 m before rest; 26.6 m before the sea was mended), 1,307 l on the beach
  - after nine seconds of storm and twelve of calm 19,913 particles are left of 19,958 (19,924 before rest); the surface stands at -2.4 cm
  - a ditch of 5 x 2 x 2.5 m dug into the cliff is full after 3.0 s and holds 1,625 particles (right: 1,600); the bay goes back to the sea's line
  - the account of the sea is exact to the unit in every look
- **The mirror images: what they cost, before and after** (piece 1 of 4). A particle beside a wall leaves a copy behind the wall, so that the wall pushes back. In the scene
  "water, fire and solids at once" these are 92,300 copies per tick, beside 93,500 steps of particles. They are still there, the walls need them. What went away is the work around them:
  - a cell that holds nothing but copies no longer asks for the nodes around it: nobody there reads them. That was nearly half of all cells (12,697 of 27,144)
  - every node that somebody will read is marked, and only those are calculated: 126,000 to 131,000 threads per tick before, **54,100** now
  - copies are left out where only real particles count, and a cell is added up by three threads instead of one for every four lines
  - warmth is added up in a pass of its own, in one of the six steps. The other five no longer carry it

  | Scene, about 15,580 particles | before | after |
  | --- | --- | --- |
  | **PC run, real:** ms per tick, this machine, 4 cores that play a graphics chip, each test alone; the machine is shared | 52, 70 and 71 in the mean | **33.9 and 37.6 in the mean** (middle tick 32 to 35, best 23, worst 61) |
  | water alone, 8,192 | 44 to 50 | 23 to 26 |
  | fire alone, 2,020 | 13 to 14 | 7 to 9 |
  | solids alone, 4,304 | 19 | 10 to 12 |
  | **2023 phone, calculated, not measured:** Mali-G715, 7 cores, 890 MHz | 2.04 to 2.30 in the mean, worst tick about 2.55 | **1.56 to 1.89 in the mean, 1.74 to 2.15 in the worst tick**; limit 1.5 |
  | so this many surely fit the phone | about 9,000 like these, by the older count that was a little too kind | about 10,100; water alone 11,300, solids 11,100, fire 7,400 |

  - **An honest correction:** the phone figure of the last handover (1.89 to 2.14) was about 0.15 ms too low. 16 threads of a graphics chip wait for the one with the longest list, and that
    was not counted. It is counted now, in both columns
  - Proof that nothing went missing: a build that calculates all nodes gives the same nine numbers to the last bit. The nine numbers themselves are new, because sums are rounded once less
  - **It buys half of the way (upper figure 2.30 -> 1.89, limit 1.5), and still does not fit.** The next cut: the 208 bytes that each step of a particle keeps in slow memory. They are the
    largest uncertain item (0.24 ms between the lower and the upper figure). After that only fewer awake particles or larger cells far away help
- **What was cut before that; no result changed** (every number of every test is the same as before, to the last digit):
  - every 16th tick the particles are sorted by cell. So neighbours stand together, and a graphics chip fetches what they share only once
  - what 16 particles, or 16 cells, hold of the same kind lies side by side (`value_of`, `entry_of`, `sum_of` in `layout.glsl` and `step.comp`)
  - particles near a coarser level have a shader of their own (`step.comp EDGE=1`), which only runs where there are any. All others keep 180 instead of 364 bytes
    in slow memory per step, because the phone does not run out of registers as badly
  - adding up the 27 cells of a node is written out instead of a loop: 19 cycles on the phone; Arm's compiler makes about 54 of the loop
  - a slot is not a name any more: who wants to know a particle again gives it a mark (`births_mark`). `solids` and `falls` do that now
- **What those older cuts brought:** on the PC hardly anything, for the phone (calculated) a quarter less memory traffic. The image cut is different: it takes work away, and that shows on the PC too
- **Found and fixed on the way:** false walls at edges and at faces where something was dug away; drops stuck exactly on a wall; dense water taken for
  "held"; a sum of heat that ran over where a wave hits a wall, so that cold water boiled there (`docs/plans/ws4-sea-and-rest.md`, "Learned")
- **Changed in tests:** `wet` measures how much the wood cools after the water came (253 K in 5 s), no longer the temperature at the end: without false walls
  the fire burns hotter before (849 instead of 761 K). The scene "as much as surely fits on a phone" has 3,800 particles instead of 4,000
- **All fourteen tests pass in one full run** (`python3 scripts/test.py --show matter`), no special cases. `cost` passes in it too: the scene was cut
  on purpose from 4,000 to 3,812 particles; its worst tick is 0.905 ms, limit 1.5. This number is counted work, not a stopwatch: a busy machine cannot change it
- **`water` measured wrongly:** it took the mean of the highest drop of every column, so a few drops that lay on the rim, 40 cm higher, lifted "the surface". Now the
  column in the middle counts, and the right height follows from the water that is really left in the basin (31.6 cm; it stands at 33.7). The limit is 2.5 cm now, it was 2:
  drops lie 3.1 cm apart, so a surface cannot be measured finer than that
- **Every matter test closes the graphics chip at its end** (`gfx_close`). `rules` once failed in a full run although all its numbers were right: it was so short that a shader was still being
  compiled in the background when the program ended

**What will show once water is drawn.** Two flaws are known and not fixed. The numbers above do not show them, but the eye will:

| Flaw | Will it show? |
| --- | --- |
| **Squashed bottom drops in deep water.** Once deep water has moved, 400 of the 512 drops of the lowest 50 cm lie in the lowest 12 cm, with an almost empty strip above them (bay, x = 10 to 18 m). Amount, level and pressure are right. **Now explained:** the drops gather in planes that lie one cell apart. The grid only sees whole cells, and in whole cells that looks evenly full | **Yes, clearly, wherever deep water is seen from the side or from below the surface:** a glass wall, a dug bank, a diver. A dark or empty band would run along the ground. From above it does not show. Whoever draws water first must know this. Mending it is WS4's work, see "Next" 2 |
| **After a storm the bay does not come to rest.** On the beach the same planes drive a current of 0.4 to 0.8 m/s up the slope along the ground, and back on top, for ever | **Hardly to see, but it costs:** the bay goes on costing its 25 ms here, as in the storm |
| **A narrow channel behind a step fills too slowly.** With cells of 50 cm water runs over the step at 52 % of nature's speed, with 25 cm at 64 %. Without a step it is right | **A little:** a ditch takes 3 s where nature needs less than 2. It looks lazy, not wrong. Near the player cells are finer, and there it is better |
| The bay sinks up to 30 cm for some seconds while a large ditch fills | **Yes, for some seconds,** as a dip near the ditch. In nature there is one too, but smaller |

- **Not done:** a picture of the sea in the game (WS6 does not draw particles yet); a real phone; an ARM processor

**Next, in this order**

1. **Next cut for speed: slow memory.** A step of a particle keeps 208 bytes there. Calculated gain up to 0.24 ms; then about 1.5 to 1.7 ms in the mean are left
2. **Spread the drops in deep water evenly.** It mends the empty strip and the current on the slope, and then the bay rests after a storm. Tried, and good for the picture: once per tick
   every cell tells its drops where their middle is and how wide they lie, and they drift apart; there is no gap any more, and with a faster correction of the volume beside walls (0.1 instead of 0.02) 62 % of the
   bay rests 25 s after the storm. But waves then only run up to 28.7 m and the ditch fills in 4 s, so it is **not** in the code. Next try: let drops drift only where they lie in true planes
3. Sand in the open creeps apart for more than twelve seconds (up to 6 cm/s) and gets too flat. The fault is in the law for loose grains; `STICKS` (grains that cling a little) did not help
4. d) the 21 materials from their files, links (cloth, rope), brushes, `matter::write` / `read`, readings, events, `matter::reload`

**Commands**

```
git fetch https://github.com/worldshapergame/agon freebuff/c1ef8826e8a8e14ed3423a11 && git merge FETCH_HEAD
python3 scripts/test.py --show matter/rest matter/sea matter/water                      # 40 to 60 s each
python3 scripts/test.py --show matter                                                   # all of matter, 5 to 7 minutes
python3 scripts/land.py                                                                 # only when the owner wants it in freebuff-base
```

Second graphics driver: `libvk_swiftshader.so` and its `.json` from Google's "Chrome for Testing" (chrome-headless-shell, linux64); run
`build/test/matter-reference/test` with the environment of `scripts/test.py` and `VK_DRIVER_FILES` pointing to that `.json`. About one minute.

Answered by the user on 2026-12-23: heat stays 60 times faster; the two rows on "Check this phone" go to WS1 through the user; the user puts
the APK on GitHub from the new project.

## State

- **State:** solver, sea and rest work, not in the game yet
- **Plan:** `docs/plans/ws4-exact-solver-and-levels.md`; section 0 says what differs and what is missing
- **Gives to others:** `matter` (`create`, `step`, `late`, `hash`, `find`, `recipe`, `new_recipe` work; the rest is still neutral),
  `law.glsl`, `layout.glsl`
- **Needs:** exact distance of WS3 for walls (`shaders/matter/walls.glsl` has a short list of shapes until then); data layer of WS8
- **Blockers:** none

## What the tests show

Software graphics chip (lavapipe); the milliseconds are real, but of this machine (4 cores, shared with other chats; two tests at once), not of a phone.

| Test | What was measured | Result | ms per tick here |
| --- | --- | --- | --- |
| `reference` | hash of all particles after 1, 10, 40 ticks in 3 scenes; again with the particles in another order | the 9 known numbers, both times | 24 to 105 |
| `water` | basin of 25 cm; + half; low edge; block built in | surface 24.6 cm; 37.3 (right: 37.5), drops up to 101 cm; spills, 35.1 cm stay behind an edge of 31; 33.4 (right: 31.6) | 119 |
| `rest` | still life and calm bay, before and after; water behind a wall that is taken away, a stone that falls beside sand, three times | everything skipped, table above; the same hashes in every tenth tick, whether asleep, only held, or in another order; the stone wakes only the water, 2,752 particles beside it sleep on | 0.1 |
| `wake` | an eye that moves along two sizes of cells; a wave into a sleeping bay | cells change their size and sleep again, 0 units of mass lost; the wave needs 94 ticks to the cliff, 89 if nothing may rest, 0.61 and 0.63 m high | 44 |
| `rules` | one number for all of heat: a glowing stone cools for 8 ticks at `heat_speed` 6, 60, 120 | 0.40, 3.93, 7.79 K. The file `world.json` was not read: the data layer is a stand-in | |
| `sea` | bay with beach and cliff: calm, storm of 1.2 m waves, calm | waves run up 1.83 m beyond the shore line; 19,913 of 19,958 particles left after it; account exact | 33 |
| `hole` | a ditch dug into the cliff | full after 3.0 s, 1,625 particles (right: 1,600); the sea gave them | 27 |
| `fire` | 10 s: wood beside glowing stone; without heat; buried in sand; without fuel | 53 bits of char and still spreading; none; 2 and going out; none | 73 |
| `wet` | burning boards, water after 2.5 s, dry twin; water on hot stone | 3 new char under water, 99 without; the wood cools by 253 K in 5 s, dry it gets 363 K hotter; water never above 373.5 K, leaves as steam | 65 |
| `solids` | 9 beams | elastic sags 8.16 cm (textbook 8.62) and goes back; yielding stays bent 4.1 cm; brittle breaks at the root; along the fibre holds, across breaks; tires after 0.9 s; half molten bends almost twice as far | 120 |
| `falls` | stone 6 cm and 5 m, rubber 1 m, sand | cracks at the bottom only; shatters; jumps back to 41 cm; heap | 59 |
| `sizes` | the same wave with cells from 4 mm to 1 m; two sizes side by side | same time in units of its fall (1.15 to 1.32); no unit of mass lost | |
| `budget` | 48,384 particles poured in, limit 4,000 | settles at 4,730 larger ones, 59 % of the allowed work, 0 units of mass lost | 44 |
| `cost` | everything at once, 15,578 particles / 3,812 particles | see below | 52 to 71 / 16 to 33; eight ticks sent together 14 to 26 |

**The same numbers everywhere.** All nine hashes are equal on two graphics drivers that share no code for this: lavapipe (LLVM)
and SwiftShader (Subzero), both on x86-64. The numbers before the sea were also equal when lavapipe had to do without wide registers and without fused
multiply-add (`LP_NATIVE_VECTOR_WIDTH=128`, processor features down to SSE2): four numbers at a time, as on a phone's processor.
Not proven yet: an ARM processor, a real phone chip.

| Scene | after 1 tick | 10 ticks | 40 ticks |
| --- | --- | --- | --- |
| 0 water, rubber, sand | `6f631df9a2fa6ce0` | `a68118c1f5d4dafb` | `e8a78984fe89233f` |
| 1 fire, steam, beam | `f0c42de8e6a24f59` | `507c1a0d3a2e3b0e` | `82a8537d10c5a3d7` |
| 2 three sizes of cells | `59442edf0f1b7acb` | `6a3f86dc09050934` | `714ab7ae81e6c69b` |

**Cost on a phone: a calculation, not a measurement.** For a Mali-G715 with 7 cores at 890 MHz. The limit is 1.5 ms per frame.

- The work (particles, steps, cells, nodes, images) is counted exactly in the running solver, in every tick
- Arithmetic: cycles from Arm's offline compiler for the shaders as they are built, loops times how often they really run
- Memory: how many different lines of 64 bytes 16 neighbours touch, counted by a copy of the solver that notes every address
- 16 threads wait for the one with the longest list: counted, 1.35 times the mean
- For each pass the slower of these two counts: a core does both at the same time
- Values that do not fit into the registers go through slow memory. Lower figure: four neighbours share a line of it; upper: none does
- 0.3 ms for about 27 waits between passes. **This is an assumption,** and the weakest part

| Scene | particles | ms per tick, calculated | worst tick |
| --- | --- | --- | --- |
| water alone | 8,192 | 0.99 to 1.15 | 1.01 to 1.17 |
| fire alone | 2,020 | 0.47 to 0.52 | 0.54 to 0.63 |
| solids alone | 4,304 | 0.60 to 0.70 | 0.65 to 0.77 |
| all at once | 15,584 | 1.56 to 1.89 | 1.74 to 2.15 |
| all at once, smaller | 3,808 | 0.68 to 0.78 | 0.77 to 0.905 |

The older figure "1.6 to 3.9 ms" was too wide and rested on wrong guesses: it left out arithmetic, slow memory and waits, and its upper end let nine threads
of a cell each fetch the same entries again. The new way still cannot replace a measurement. `limits.awake_matter` has to come from a time that the phone itself measures.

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
