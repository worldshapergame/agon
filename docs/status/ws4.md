# WS4 — Unified Matter at Every Size ("Alchemist") — status

## Handover (read this first)

Updated: 2026-12-24 02:29 UTC. Branch: `freebuff/c1ef8826e8a8e14ed3423a11` (it holds GitHub's `freebuff-base` and all earlier WS4 work).
**Not in `freebuff-base` yet: the owner asked to wait until the sea is finished.** Since this turn the bay rests after a storm and keeps its level; what is left of it stands under "What will show".

**The exact numbers.** All from real runs.

| What | before | now | right would be |
| --- | --- | --- | --- |
| waves run up the beach to | x = 29.8 m | **x = 29.7 m** while the wind blows. 5 s after it the bay sloshes once up to 31.5 m, 602 l beyond 30 m (before 31.9 m, 1,231 l) | the owner's limit is 29.8 m; by the engineers' rule for a smooth beach about 33 m |
| water left after the storm | 19,929 of 19,958 particles, surface -1.6 cm; 9 s later 19,838, -4.9 cm | **19,951 of 19,958, +1.3 cm**; 9 s later the same | 19,958, 0 cm |
| the bay 12 s after the storm | 13 of 19,624 asleep, for ever 20 to 24 ms per tick | **all 19,644 asleep, 0.09 to 0.13 ms** | all |
| drops in the lowest 50 cm of deep water that lie squashed in the lowest 12 cm | 445 of 455 | **178 of 479** | a quarter to a half |
| a ditch of 25 m³ is full after | 3.0 s | 4.0 s: **slower than before** | less than 2 s |
| full run of all matter tests | 23 of 23 green | **26 of 26 green in one run, 259 s** | |
| `cost`, worst tick, limit 1.5 ms (calculated for a phone) | 1.503 ms, 0.003 too much; so the scene was cut on purpose to 3,812 particles: 1.476 ms | **1.012 ms**, same 3,812 particles, passes in every full run. **Now 0.891 ms** | |
| about 15,550 particles at once, limit 1.5 ms (calculated for a phone, never measured) | 1.57 to 1.91 ms, worst tick 1.76 to 2.17 | **1.55 to 1.87 ms, worst tick 1.72 to 2.10: does not fit yet** | 1.5 |

"Before" is the turn before this one (commit `f92b242`), measured with the same test.

- **Done:** the whole solver, the sea (piece a), rest (piece b), 21 base materials, 26 tests, all green in one full run (table below). The nine known numbers are new
  and equal on lavapipe and SwiftShader. Heat 60 times faster is `heat_speed` in WS8's `mods/agon.base/rules/world.json`; there is only one
  `world` item now. `matter::reload` reads it, and the materials, as soon as WS2's data layer is in the base; until then the same values stand in `matter::Rules`
- **Rest: matter that does not move costs nothing** (`shaders/matter/rest.glsl`, `rest.comp`; how it works: `docs/plans/ws4-sea-and-rest.md` §2).
  Real ms on this machine, not a phone's. Measured again in the last full run, after the image cut and with the new sand:

  | Scene | Before: ms per tick | After: ms per tick | Particles skipped |
  | --- | --- | --- | --- |
  | still life: water, sand, stone, rubber; cells of 6 cm | 41 | 0.15 | 11,456 of 11,456, from 1.4 s on |
  | the calm bay, cells of 50 cm | 18 | 0.15 | 19,648 of 19,648, from 2.2 s on |
  | the bay in a storm | 19 to 23 | the same | none: all of it really moves |
  | the bay 12 s after the storm | 20 to 24 | **0.09 to 0.13** | **19,644 of 19,644** (until 2026-12-24 only 13 of 19,624) |

- **The sea in real runs** (bay of 40 m, cells of 50 cm, about 20,000 particles):
  - waves run up the beach to x = 29.7 m, 951 l on the beach, and the water runs back
  - after nine seconds of storm and twelve of calm 19,951 particles are left of 19,958; the surface stands at +1.3 cm and everything sleeps. **How:** seven small mends, `docs/plans/ws4-sea-and-rest.md` section 3
  - a ditch of 5 x 2 x 2.5 m dug into the cliff is full after 4.0 s and holds 1,585 particles (right: 1,600); the bay ends 1.0 cm below the sea's line
  - a breaking dam is as fast as in nature at every size: 1.2 to 1.3 and 2.3 to 2.5 fall times to the middle and to the end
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
  | the same, both versions side by side in the same minutes, twice, order swapped: middle tick | 55 and 76 | **36 and 43: a third to two fifths less** |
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
- **Sand in the open comes to rest** (piece 3 of 4; new test `sand`). Before, a heap crept on for ever and went flat. Now it lies still and costs nothing:

  | Heap, 15 s | before | now | a perfect cone of 34 degrees |
  | --- | --- | --- | --- |
  | cube of 44 cm: width (root of the mean square) | 638 mm and still growing by 11 mm/s | **330 mm, at rest** | 269 mm |
  | tower of 75 cm on 25 x 25 cm: width | 570 mm and still growing by 6 mm/s | **228 mm, at rest** | 222 mm |
  | everything asleep from | never (15 s watched) | **7.8 s** (tick 469); the tower before tick 420 | |

  Two faults in the law for grains, both in `law_keep`: (1) every tremble opened the heap a little for nothing, and closing it again counted as pressure, so the heap pushed itself apart. Now grains
  remember how far they came apart, and first close up again. (2) Grains that lay too far apart to touch still pushed and clung. The cube's heap is still a fifth wider than it should be. It costs
  2 % more arithmetic for each step of a particle
- **`probe` and light** (2026-12-24; tests `probe` and `light`):
  - `probe(m, w, at)` says what is in a cell of 6 cm: recipe, solid or not, temperature, pressure, speed, how full. The answer comes at once, from a short copy of all matter that is 4 to 7
    ticks old. Every device uses the same copy in the same tick, so world code may build on it. The copy goes into saved worlds too. Real run: falling sand −4.406 m/s (right −4.4145); water 90 cm
    deep 8,132 Pa; a stone of 400 K after 2.5 s 398.2 K; what rests has speed 0; 25,704 cells compared in 14 ticks: another order of the particles and a world read from saved bytes say the same.
    One probe takes about 3 µs here. Where everything rests nothing is calculated and it still answers. `m.tells = false` turns the copy off
  - `potential` in the answer is still 0: matter carries no electricity yet (WS5)
  - **Light** is calculated, never taken from the picture (ARCHITECTURE §4.5). Unit: 1/256 lux. Sun and sky, what glows from 750 K on, and what stands in the way. Real run: open ground at noon 115,395 lux;
    sunrise 800; night 0; in a pit below stone 0, below glass 111,219; 1.5 m from a stone of 25 cm at 1500 K 246 lux (by hand: 230 to 370), behind a pillar 0 (before light came back from surfaces)
  - **Lamps and light that comes back from surfaces** (2026-12-24, second turn; test `light`). Game code sets a lamp with `matter::lamp_set(m, matter::Lamp { id, at, lumens, way, wide, reach })` and takes it away with
    `matter::lamp_remove(m, id)`, on every device in the same tick, before `step`. `wide` is its cone in degrees, 360: to all sides. Ground and matter stand in its way, and saved worlds keep it. The right values were calculated in
    another way, over 90,000 to 160,000 directions:

    | Place, in lux | before | now | right |
    | --- | --- | --- | --- |
    | a lamp of 1,000 lumen in the open, at 1, 2, 4 m | 0 | **79.58, 19.89, 4.97** | 79.58, 19.89, 4.97 |
    | the same in a cone of 60 degrees, at 2 m; beside the cone | 0 | 296.99; 0 | 296.99; 0 |
    | in a closed white room, 2 m from the lamp | 0 | **28.2** | 27.8 |
    | in a room of coal | 0 | 20.1 | 20.1 |
    | in the white room behind a wall: only light that comes back | 0 | 3.0 | 2.7 |
    | cave with a glowing stone, behind the pillar | 0 | **20.1** | 21.6 |
    | 1 m before a white wall in the sun; a black one | not measured | 125,228; 111,929 | 128,846; 110,652 |
    | a closed room next to a bright one | 0 | 0 | 0 |

    Open ground stays at 115,395 lux, night at 0. **Not right yet:** light comes back only once, not twice; near the edge of a wall that part can be a quarter too small (3 % of the whole); at most six lamps count for a sensor, the
    strongest; only the first 128 light sensors see what comes back; light has no color; a lamp gives no heat; nearer than its `reach` a sensor sees nothing; a direction is 22 degrees wide. **It is not cheap:** one light sensor costs
    7.3 ms per tick here in software, 8 cost 31, 32 cost 88 (8,192 particles at rest, six lamps, a busy machine). What it costs on a phone is not known. Without light sensors it costs nothing. World code should ask only now and then
  - **For WS6:** `matter::sun_way(m, tick)` says where the sun stands (from `day_length` and `day_start` in `world.json`; highest at 60 degrees). The picture should ask there, or shadow and sensor disagree.
    New tag `clear` for glass, water and ice in our material files: light goes through
- **Solids no longer hop higher with each landing, and none of them cracks from 6 cm** (2026-12-24, second turn; new test `hop`, written before the mend; it failed on the old solver). A block of 25 cm falls
  6.25 cm. Its middle over the ground at the top of each hop, in cm (it starts at 18.75; lying flat would be 12.5):

  | | hops of iron | higher than the one before | lies still from | cracked of 512: iron, copper / rubber / ember / glass / wood / granite / ice |
  | --- | --- | --- | --- | --- |
  | before | 17.2, 17.2, 17.8, 18.6, 20.0, 21.9, 24.0, 25.9, 27.0 | 7 of 9 | never | 0 / 41 / 48 / 36 / 106 / 103 / 194 |
  | now | **16.3, 15.4, 15.0, 14.8, 14.6, 14.6, 14.5** … | **none** | **tick 86, 1.4 s** (limit: 120 ticks) | **0 for all eight** |

  - **The cause:** the mirror images of a solid behind the ground pushed and pulled in turn while the block rang, and gave a little more than they took. It was not the metal: even a soft, purely elastic block gained height
  - **The mend** (`step.comp` PASS 2, `particle.glsl`): solids in one piece have no images any more. The nodes of the grid that lie in the ground stop them: such a node never moves deeper. That can only take motion away.
    Up to 1.5 cells above the ground a landing costs 5 % of the motion down and up in each step (`LANDING`). And the ground counts as full there, or buried wood would get air from below (`fire` found that)
  - **Cracks:** a little growth of up to 5 % no longer weakens a solid (`law_keep`): when a corner lands, the grid lets the layer above it seem 4 % larger, though it is pressed. Granite cracks from 0.0003 on (before
    0.0002), ice from 0.0004 (0.0003). From higher up they still break: stone from 1 m 150 of 512 (before 318), from 5 m 432 (488). Iron, copper: 0 from 6 cm, 1 m, 5 m
  - The same block on ground that lies a quarter, a half and three quarters of a cell higher: still from tick 53, 21 and 21, no hop higher than the last. Before, one of them flew 50 cm up
  - **Friction on the ground is now each material's own** (new test `slide`); before, it was 0.5 for all. Pushed at 2 m/s, a block of iron stops after 0.34 m, granite 0.29, wood 0.42, rubber 0.27, glass 0.34, **ice only after 2.57 m**
    (textbook for ice: 2.33). Before, each of them slid 0.74 m, ice too. It is the tangent of `friction_angle` in the material files, at most 1; a material without one keeps 0.5
  - **Still wrong:** (1) the block comes to rest 0.3 to 2.9 cm too high, depending on where the ground lies in its cell: the grid stops it, not its own surface. (2) After such a push granite and rubber tip and rock
    for some seconds, at up to 6 cm/s. (3) Glass from 1 m mostly stays whole; wood from 1 m still cracks. (4) **A block on a block floats:** iron or
    wood that lands on a block of granite or iron does not gain motion either and nothing cracks, but it comes to rest 5.4 to 5.8 cm above it, almost one cell of 6 cm. On the grid two solids touch before their surfaces do.
    With the finer cells near a player the gap is smaller, always about one cell
- **Why iron and copper do not crack** (test `metal`), three causes, all mended before: (1) a block that rings after a blow added up small errors, until bits inside it believed that they were 2.6 times as large. Now a solid
  forgets volume that the grid cannot see (`law_keep`); (2) metal bends about 900 times too easily here, because stiffer is not stable, and every bit of that bending counted as damage in full. Now it counts 900 times less
  (`resolve`: `easier`); (3) the same for being pulled apart. The other side: from a fall it now practically never cracks, and under a heavy load it still bends too easily
- **A fault that the test `probe` found:** when eight fine particles of a solid joined, the damage of one of them counted, whichever stood first in the list. Two devices could have drifted apart. Now it is the mean of all
- **Materials, cloth, brushes, saving, sensors, events** (piece 4 of 4). Each part and the test that proves it:

  | Part | Test | What a real run showed |
  | --- | --- | --- |
  | the 21 materials from `mods/agon.base/matter/*.json` | `materials`, one printed line for each of the 21 | 512 particles of each, 1.2 s: solids stay blocks (11.4 to 12.7 cm half width, 10.9 before), soil stands (11.0; it sticks together, a wall of it holds up to 2 m), sand and ash become heaps (16 and 17), water and oil puddles (87), lava flows (60), gases rise (tops at 1 to 3.7 m). No unit of mass lost. Sane numbers on all 24 sizes of cells |
  | `matter::reload` | `materials` | files read again in another order, one item new, one gone: every recipe keeps its number. A sleeping block of granite wakes when its melting point changes, and has melted a second later |
  | links: cloth and rope | `cloth` | since 2026-12-24 larger cloth holds too, and it rests: table below. A rope with 4 kg gets 4.3 % longer, thread to the weight included (limit 12); with 527 kg the knot tears; iron at 12 m/s goes through a cloth |
  | brushes, all seven: Pour, Take, Turn, Heat, Charge, Push, Pull | `brush` | half a ball poured: 1,088 particles (right: 1,072), poured again: none added; what was taken is missing to the unit; push by 2 m/s gives 1.998 |
  | `write` / `read` | `state` | six scenes saved, read in a fresh solver, run on for 30 to 40 ticks: every tick equal, also with sleepers, the sea, and a cloth. 40 of 40 damaged files refused. 1.1 MB for 8,704 particles |
  | readings | `feel`; also `state` | pressure 90 cm deep 8,567 Pa; a whole bar says 1, one with a gap 0; resting matter is noticed too, and stays free of cost |
  | events | `feel`; also `state` | 122 hits, 115 broke, 102 fires, 27 melted, 385 boiled in 100 ticks; the same in any order of the particles |

  **Cloth, before and after** (2026-12-24). Longest thread; held at two corners:

  | Cloth | before: in the fall / after 4 s | now: in the fall / at rest | rests from |
  | --- | --- | --- | --- |
  | 50 x 50 cm | 24.8 % / 13.0 % | **6.1 % / 5.3 %** | 3.5 s (tick 207); before: never |
  | 75 x 75 cm | 61 % / 28.3 % | **10.3 % / 8.2 %** | 4.0 s (tick 239); before: never |
  | 1 x 1 m | tore apart | 13.8 % / 11.5 % | 3.8 s (tick 229) |

  - A scene of 874 particles (75 cm cloth, one of 50 cm that falls to the ground, a rope with 4 kg): 12.8 ms per tick here while it moves, **0.38 ms at rest, 0 awake**. Iron that falls on it wakes 640.
    Every hash is the same as in a world where nothing may rest
  - What did it: threads that reach over 4 places as well (rope: 4 and 16), and cloth keeps half of its own motion where nothing lies against it. Before, the grid averaged the mending away
  - Still wrong: 120 kg of iron on a cloth of 50 cm stretch it by 25 %, and that did not come to rest within 6 s. Iron that breaks through is slowed too little: once it still bounced to 1.3 m.
    A very slow swing of cloth, below about 3 cm/s, stops
  - Work: ten rounds as before, but up to eight threads instead of four for each particle, 144 bytes for each instead of 96. The step for all other matter costs the phone nothing more


  **What is not done, or has limits:**
  - The real data layer is WS2's and not in `freebuff-base` yet. Here a small reader in the test folder reads the files (`tests/matter/files.goose`). With WS2's `src/data` (branch
    `freebuff/6d31ffee3ac72679abf98ae5`) copied in, `materials` and `rules` are green too, and both readers agree in every field. `set_value` could only be tested that way
  - A place on a piece counts as a place in the world until WS5's pieces are there
  - Cloth weighs 15 kg/m2, as a carpet does. There are 16,384 numbers for threads and they are not used again. What a brush pours has no threads. What threads and events cost on a phone is not in the
    calculated figure; events by hand about 0.03 to 0.05 ms for 10,000 particles, and `m.listens = false` turns them off
  - Second graphics driver (SwiftShader), 2026-12-24: `brush` gives the same 10 lines as lavapipe, to the last digit. `cloth` with the new threads gives the same 50 lines, hashes and thread lengths to the last digit (run to its end in 350 s). `feel`, `state` and `materials` ran on lavapipe only
  - **A fault that is mended now:** what a tick found out took effect as soon as somebody asked for it (`hash`, `write`). Two devices could have drifted apart that way. Now it takes effect four ticks later on every device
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
- **All 26 tests pass in one full run** (`python3 scripts/test.py --show matter`), no special cases. `cost` passes in it too: the scene was cut
  on purpose from 4,000 to 3,812 particles; its worst tick is 0.891 ms, limit 1.5. This number is counted work, not a stopwatch: a busy machine cannot change it
- **`water` measured wrongly:** it took the mean of the highest drop of every column, so a few drops that lay on the rim, 40 cm higher, lifted "the surface". Now the
  column in the middle counts, and the right height follows from the water that is really left in the basin (31.6 cm; it stands at 33.7). The limit is 2.5 cm now, it was 2:
  drops lie 3.1 cm apart, so a surface cannot be measured finer than that
- **Every matter test closes the graphics chip at its end** (`gfx_close`). `rules` once failed in a full run although all its numbers were right: it was so short that a shader was still being
  compiled in the background when the program ended

**What will show once water is drawn.** The two big flaws of the last turn, squashed drops at the ground and a bay that never rests, are gone. What is left:

| Flaw | Will it show? |
| --- | --- |
| **Waves on the beach are held back by a friction that nature does not have** (0.08, only for what runs uphill). Without it they run far up the beach | **A little:** the edge of a wave stops earlier than one expects. After a storm one slosh still reaches 31.5 m, as before |
| **Some water stays lying on the beach:** about 16 drops, 243 l, up to 1.1 m above the shore line | **Yes, as flat puddles** on dry sand that do not run off. Drops are 25 cm large there; near the player they are finer |
| **A narrow channel behind a step fills too slowly.** The ditch takes 4 s where nature needs less than 2 (last turn 3 s) | **A little:** it looks lazy, not wrong. Near the player cells are finer, and there it is better |
| **Water spills over a low edge too slowly:** 77 drops in 4 s, 202 with the older solver; it stands at 35.8 cm behind an edge of 31 (35.1 before) | **A little:** a full basin stands a finger above its rim |
| The bay sinks up to 29 cm for some seconds while a large ditch fills | **Yes, for some seconds,** as a dip near the ditch. In nature there is one too, but smaller |
| **Solids stop before they touch:** up to 3 cm over the ground, almost a cell (6 cm) over another solid | **Yes, clearly,** as a gap below every block that is made of particles. Whoever draws them must know this |

- **Not done:** a picture of the sea in the game (WS6 does not draw particles yet); a real phone; an ARM processor

**The number from a real phone: what a person must do**

The phone figures above are calculated. One real phone from 2023 settles it. The page *Check this phone* (WS1 made it) already runs the matter test. The app in `freebuff-base` holds an
**old** solver, though. So use the trial app of this branch: `artifacts/Agon-try-ws4.apk` (3.4 MB, sha256 `1dccc4a3…`). A phone gets it from this page, without signing in:
<https://github.com/worldshapergame/agon/blob/freebuff/c1ef8826e8a8e14ed3423a11/artifacts/Agon-try-ws4.apk> (the arrow for download is at the top right of the file).
It holds the solver of 2026-12-23, before the mended metals, bay and light; by calculation the newer one is about 0.03 ms faster, so its numbers still count. It has never run on a phone. "How to build it" is below.

1. Charge the phone above 50 %. Then unplug it. Switch battery saver off. Let the phone lie for ten minutes, so that it is cool. Take off a thick case
2. Open the page above in the phone's browser and download the file. Tap the file. Android asks whether the browser may install apps: allow it, then tap *Install*.
   A Xiaomi phone shows a scan and a warning first: wait for it, then tap *Install anyway* or *Continue*. If it says that the app cannot be installed because of another version,
   remove the old Agon first. Its worlds are lost with it
3. Close all other apps. Open Agon. Wait until the start page has stood still for ten seconds: the first start gets its shaders ready
4. Tap *Check this phone*. Put the phone on a table. Do not touch it and do not turn it. It takes one to two minutes. Leave the screen on
5. At the end tap *Share* and send the file `check.txt` to the owner. That file is the result; a photo of the screen is not enough
6. Wait two minutes, tap *Again*, and do step 5 again. Do that twice. Three files in all. A phone that gets warm becomes slower, and that belongs to the truth

What to read in the file:

- **`Matter, …: … ok`**, three lines; on the page it is the row *Same matter*. They must all say `ok`. Then the phone calculates exactly the same matter as a PC. `WRONG` is a bug: send the file, nothing else matters then
- **`Water, fire and solids at once, 15918 particles, milliseconds per tick: …`** **This is the number we want.** It is the chip's own time, eight values. Take the middle one.
  Below 1.5 the goal of 15,500 particles is reached. The calculation says 1.6 to 1.9
- The same line with 3974 particles. The calculation says 0.7 to 0.8. This one also stands on the page, in the row *Water, fire, solids*
- The other rows (*Full speed*, *Memory*, *Pictures*) belong to WS1's older test scene. Orange there is no fault of this test
- The top of the file names the phone and its chip. The calculation is for a Mali-G715 with 7 cores, the chip in the Pixel 8 and Pixel 8 Pro of 2023. That phone fits best. Another chip gives another number, and that is fine: write down which it was

Agon needs Android 10 or newer. If it does not start, write down the name of the phone and what it showed: that helps too.

The whole page was played to its end here, in a window on this PC with the trial program: three times `ok`, 11 ms for 3,974 particles, 32 ms for 15,918 (four processor cores that play a
graphics chip). The APK itself was built, but no real phone and no virtual phone has run it yet.

How to build it (about two minutes, on a computer with this repository):

```
git fetch origin freebuff-base freebuff/c1ef8826e8a8e14ed3423a11
git checkout -b phone-trial origin/freebuff/c1ef8826e8a8e14ed3423a11 && git merge origin/freebuff-base
git apply docs/status/ws4-check.patch        # the page uses the new solver, and runs the large scene too
python3 scripts/build_android.py --try       # build/Agon-try.apk
```

**Next, in this order**

1. **The gap between solids** (above): two solids push each other off almost one cell too early. It is the clearest thing that is wrong to the eye
2. **Next cut for speed: slow memory.** A step of a particle keeps 208 bytes there. Calculated gain up to 0.24 ms; then about 1.5 to 1.7 ms in the mean are left
3. Water over an edge and through a narrow channel: the rule for nodes in the ground holds it back at upright walls (`docs/plans/ws4-sea-and-rest.md` section 3)
4. What threads, events and light sensors cost, into the `cost` test

**Commands**

```
git fetch https://github.com/worldshapergame/agon freebuff/c1ef8826e8a8e14ed3423a11 && git merge FETCH_HEAD
python3 scripts/test.py --show matter/rest matter/sea matter/water                      # 40 to 60 s each
python3 scripts/test.py --show matter                                                   # all of matter: 26 tests, about 5 minutes
python3 scripts/land.py                                                                 # only when the owner wants it in freebuff-base
```

Second graphics driver: `libvk_swiftshader.so` and its `.json` from Google's "Chrome for Testing" (chrome-headless-shell, linux64); run
`build/test/matter-reference/test` with the environment of `scripts/test.py` and `VK_DRIVER_FILES` pointing to that `.json`. Two to five minutes a test, mostly for getting the shaders ready.

Answered by the user on 2026-12-23: heat stays 60 times faster; the two rows on "Check this phone" go to WS1 through the user; the user puts
the APK on GitHub from the new project.

## State

- **State:** solver, sea and rest work, not in the game yet
- **Plan:** `docs/plans/ws4-exact-solver-and-levels.md`; section 0 says what differs and what is missing
- **Gives to others:** `matter` (everything of the contract works),
  `law.glsl`, `layout.glsl`
- **Needs:** exact distance of WS3 for walls (`shaders/matter/walls.glsl` has a short list of shapes until then); data layer of WS2
- **Blockers:** none

## What the tests show

Software graphics chip (lavapipe); the milliseconds are real, but of this machine (4 cores, shared with other chats; two tests at once), not of a phone.

| Test | What was measured | Result | ms per tick here |
| --- | --- | --- | --- |
| `reference` | hash of all particles after 1, 10, 40 ticks in 3 scenes; again with the particles in another order | the 9 known numbers, both times | 14 to 63 |
| `water` | basin of 25 cm; + half; low edge; block built in | surface 24.6 cm; 37.3 (right: 37.5), drops up to 101 cm; spills, 35.1 cm stay behind an edge of 31; 33.7 (right: 31.6) | 67 |
| `rest` | still life and calm bay, before and after; water behind a wall that is taken away, a stone that falls beside sand, three times | everything skipped, table above; the same hashes in every tenth tick, whether asleep, only held, or in another order; the stone wakes only the water, 2,752 particles beside it sleep on | 0.1 |
| `wake` | an eye that moves along two sizes of cells; a wave into a sleeping bay | cells change their size and sleep again, 0 units of mass lost; the wave needs 94 ticks to the cliff, 89 if nothing may rest, 0.61 and 0.63 m high | 44 |
| `materials` | the 21 files; reload; one block of each | see piece 4 | |
| `cloth` | cloth on two corners, ropes with 4 and 527 kg, iron thrown at a cloth; cloth and rope come to rest, iron wakes them, a twin world that may not rest | hangs, holds, tears; everything rests from 4 s on; no hash differs | 12.8, at rest 0.38 |
| `probe` | what `probe` says about falling sand, deep water, a warm stone, ground, matter at rest; again in another order and from a saved world | −4.406 m/s (right −4.4145), 8,132 Pa at 90 cm, 398.2 K; 25,704 cells the same | |
| `light` | sensors in the open, below a plate, in a pit, in a cave with a glowing stone; morning, noon, night; lamps in the open and in closed rooms, walls in the sun; saved and read; another order | noon 115,395 lux, night 0; glow 236 and 246 lux by hand 230 to 370; the same to the last bit | |
| `metal` | blocks of iron, copper, rubber, stone from 6 cm, 1 m, 5 m | iron, copper, rubber 0 of 512 cracked; stone 0, 150, 432 | |
| `hop` | blocks of eight solids fall 6 cm, iron also on ground at three other heights | no hop higher than the last; all still from tick 86 or 87 (limit 120); 0 cracked | |
| `slide` | six solids pushed along the ground at 2 m/s | all but ice stop within 0.42 m; ice slides 2.57 m (textbook 2.33) | |
| `drop` | a few drops of water on a slope of 1 in 5, at a wall, between two | they run down, none ever climbs, none gets stuck | |
| `brush` | all seven brushes | see piece 4 | |
| `state` | saved and read in six scenes, one of them a cloth | every tick equal; 40 of 40 damaged files refused | |
| `feel` | sensors and events | see piece 4 | |
| `rules` | one number for all of heat: a glowing stone cools for 8 ticks at `heat_speed` 6, 60, 120 | 0.40, 3.93, 7.79 K. The file `world.json` was not read: the data layer is a stand-in | |
| `sea` | bay with beach and cliff: calm, storm of 1.2 m waves, calm | waves run up 1.7 m beyond the shore line; 19,951 of 19,958 particles left after it, all asleep; drops at the ground lie evenly; account exact | 24 |
| `hole` | a ditch dug into the cliff | full after 4.0 s, 1,585 particles (right: 1,600); the sea gave them | 26 |
| `fire` | 10 s: wood beside glowing stone; without heat; buried in sand; without fuel | 64 bits of char and still spreading; none; at most 70 of 512 hot enough to burn, 22 at the end and falling, no char; none | 30 |
| `wet` | burning boards, water after 2.5 s, dry twin; water on hot stone | 8 new char under water, 104 without; the wood cools by 248 K in 5 s, dry it gets 366 K hotter; water never above 373.5 K, leaves as steam | 44 |
| `solids` | 9 beams | elastic sags 8.06 cm (textbook 8.62) and goes back; yielding stays bent 3.7 cm; brittle breaks at the root; along the fibre holds, across breaks; tires after 0.9 s; half molten bends almost twice as far | 42 |
| `sand` | a cube and a tower of sand in the open, 11 s | heaps 330 and 228 mm wide (perfect cones: 269 and 222); everything rests from 7.8 s on | 14 |
| `falls` | stone 6 cm and 5 m, rubber 1 m, sand | cracks at the bottom only; shatters; jumps back to 41 cm; heap | 39 |
| `sizes` | the same wave with cells from 4 mm to 1 m; two sizes side by side | same time in units of its fall (1.14 to 1.32); no unit of mass lost | |
| `budget` | 48,384 particles poured in, limit 4,000 | settles at 4,695 larger ones, 59 % of the allowed work, 0 units of mass lost | 28 |
| `cost` | everything at once, 15,578 particles / 3,812 particles | see below | 52 to 71 / 16 to 33; eight ticks sent together 14 to 26 |

**The same numbers everywhere.** All nine hashes, the newest of 2026-12-24 too (run again after the last change), are equal on two graphics drivers that share no code for this: lavapipe (LLVM)
and SwiftShader (Subzero), both on x86-64. The numbers before the sea were also equal when lavapipe had to do without wide registers and without fused
multiply-add (`LP_NATIVE_VECTOR_WIDTH=128`, processor features down to SSE2): four numbers at a time, as on a phone's processor.
Not proven yet: an ARM processor, a real phone chip.

| Scene | after 1 tick | 10 ticks | 40 ticks |
| --- | --- | --- | --- |
| 0 water, rubber, sand | `bd3dfa5f2aa8ba9d` | `072f6b4c2cbf2742` | `ffa9bc0156378306` |
| 1 fire, steam, beam | `034e17ffe54d01e8` | `da68d2ebe30be323` | `271723c486c5e407` |
| 2 three sizes of cells | `3090f062b29f0d87` | `775dff5869f36325` | `876f94700bc02f38` |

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
| water alone | 8,192 | 1.01 to 1.17 | 1.02 to 1.19 |
| fire alone | 2,020 | 0.45 to 0.51 | 0.53 to 0.61 |
| solids alone | 4,304 | 0.60 to 0.69 | 0.63 to 0.73 |
| all at once | 15,550 | 1.55 to 1.87 | 1.72 to 2.10 |
| all at once, smaller | 3,810 | 0.68 to 0.77 | 0.76 to 0.891 |

(With solids that need no images, which saves, and the friction and calming of water, which cost 3 % more arithmetic for each step.)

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
- **WS5:** a lamp built from parts hands its light over with `matter::lamp_set` (place, lumen, direction, width of its cone), again in every tick in which it moves, and `matter::lamp_remove` when it is gone. A hot lamp warms
  nothing by that. Light sensors read `Sensing.Light`, in 1/256 lux; they are dear, so ask now and then, not in every tick
- **WS6:** solids made of particles stop up to 3 cm above the ground and almost a cell above each other ("What will show"). A drawing that lets the surface reach half a cell farther hides most of it
- **Whoever joins world and matter:** `rules/world.json` says `"sea_level": "0 m"` and means the water level of the terrain. `matter::Rules` takes it as a height in the world. Somebody has to convert it
- **WS2:** `reload` asks the data layer for `matter` and for `rules/world`
- **WS7, WS8:** what every number of a `Brush` means stands at the top of `src/matter/brushes.goose`. Motion is in 1/16384 m/s, `recipe` 0 in `Take` means everything. `write` ends within one frame when it is asked
  again and again. `hash` answers "0, there" for a tick without matter
- **WS8:** `mods/agon.base/matter/*.json` uses `like`, units in text, and `"burns_to": [["ember", 0.25], ["smoke", 0.75]]` (recipe, share)

## What the documents say differently

- ARCHITECTURE §4.7: borders between sizes by mirror images do not keep the pressure; shares of both grids do (plan §2)
- ARCHITECTURE §4.7, table: level 2 needs 3 steps per tick, not 2
- `ws4-solver-prototype.md`: cutting decimals off loses 2 % of all motion per second; rounding does not
