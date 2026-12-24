# WS1 — Speed on a real phone (`src/gfx/check.goose`, `src/main/check.goose`, `shaders/common/check/`)

Owner: WS1. Began on 2026-12-23 with the first report of a real phone. Goals: `docs/PLAN.md` §5. How the test page works:
`docs/plans/ws1-check-this-phone.md`. **State: 2026-12-24, waits for a report of the phone; in software a tick takes less than half of what it took (§3, end).**

## 1. What was wrong

The first real phone (Xiaomi 2510ERA8BG, Adreno 810, Vulkan 1.3.284, 1280 x 2772, 120 Hz) ran an early APK. The world was right: all six
sums as known, so exact calculation holds on a real Adreno. But it was far too slow:

| | on the phone | goal |
| --- | --- | --- |
| Matter, one tick (six steps, 25,536 particles) | 78.87 ms | 3.8 ms |
| Drawing the scene | 23.65 ms | about 2 ms |
| Letters, boxes, and the picture onto the screen | 1.32 ms | |
| Time from picture to picture | 100.7 ms, slowest 117.4 | 16.7 ms |

78.87 + 23.65 + 1.32 is the whole 100.7 ms: the processor and the display do not add anything. The causes, with the shaders
compiled for exactly this chip by Mesa 26.3 (outside of the repository) and with times of each pass:

1. **Every page waited for the test scene.** The scene stands behind all pages, and each picture calculated up to two whole ticks
   of it and drew it. So the start page ran at the speed of the solver: ten pictures per second.
2. **Adding up the particles of a cell** followed a chain of particles in memory, once for each of 27 nodes: about 110
   instructions for each particle and node, in groups of 27 threads that leave more than half of a wave of 64 idle. 60 % of the
   time of a tick here.
3. **The nodes** looked at 27 sums each, for all 32,768 nodes, also the empty ones.
4. **Drawing** wrote every pixel of every ball straight into one picture with an atomic maximum: 4.3 million of them for each
   picture, most of them for balls that nobody sees, deep inside the water.

Ruled out: registers that spill into memory (none of the passes does), memory speed (15.6 GB a second, more than the goal).

## 2. What it is now

- **The scene behind the pages lives on what is left over:** 30 % of the time between two pictures for matter, 25 % for showing it (5
  and 4 ms at 60 Hz). The game measures what one step costs on this chip and calculates only as many as fit; one that is larger
  waits until some pictures have saved up for it. A slow chip shows the scene in slow motion and coarser. The pages never wait. The
  first times of a step may hold a wait for the driver (2.8 seconds on a virtual phone): they count only until there are three of them.
- **No page waits for a shader of the scene.** On the first start of a new version a phone compiles them, beside the game. Until they are
  there the page stands before the evening sky.
- **The solver scene, arranged for the chips of phones** (`fast.comp`). Same law, same bits, other order of work:
  - One group of 64 threads takes a block of 4 x 4 x 4 cells and adds up in its own fast memory; only the sums go to the big
    memory.
  - The work of a block is cut into lists of at most eight particles of one cell, and sorted: the longest first. A thread waits for the
    slowest one of its round, so all threads of a round should have about the same to do. With the real cells of this scene the chip
    was busy for 42 % of the time without it, and is for 65 % with it.
  - A particle stands in a fixed place of its cell (16 places, then a chain for the rest), in one record of 64 bytes, one line of
    the cache.
  - A node takes from its own block and from up to seven more. That are 216 numbers for the 64 nodes of a block, one to eight for each, so
    the threads share them out evenly.
  - **Nothing is calculated that nobody reads** (0.0.12): a block without matter ends at once; behind a wall lie only mirror images, and of
    their three planes of nodes only one or two reach a particle; walls and images cost only the particles that are near one.
  - **Once in a tick the particles are sorted** (`sort.comp`, 0.0.12): water and solids apart, then by the number of near walls, then by blocks.
    A group is as slow as its slowest thread, and neighbours read the same nodes.
  - **A step moves only what the next one needs** (0.0.13). The whole record of a particle is 112 bytes. Now a step reads and writes 16 of them for
    water (place, kind, mass, heat) and 48 for what remembers a shape, and the sort brings these small records into the order in which they are
    taken: neighbours in the world are neighbours in memory. The whole records are written once, in the last step before somebody looks (a picture, a hash).
  - A mirror image at a straight wall is one coordinate from the other side and some turned signs, without the whole formula; only the
    slope needs that. Factors that are powers of two are multiplied once and not for each node: they never change how a number is
    rounded.
  - 19 pauses in a tick instead of 36, no indirect calls and no copies in between.
  - Three ways to walk over the particles of a cell. Which one is fastest depends on the chip, so the game tries all and keeps
    the best: *nine nodes* at once, *three nodes* (fewer registers, more waves at once), *not sorted*. All give the same bits.
- **Drawing without atomics on the picture** (`view.comp`). What lies behind three layers of balls is left out. Each tile of the picture
  gets a list of its balls, and each pixel takes the nearest one from the list of its tile. Only the part of the screen where matter
  can be is calculated; the sky around it costs nothing extra (`show.frag`).
- **An even rhythm.** The setting *Pictures in a second* (60 without a word) had no effect until now, and a display with 120 Hz asked for
  120. Now each picture stays for a whole number of the display's own (`host::wish_hz`, `keep_rhythm` in `native/platform/window.c`), the
  wait is before the input is read, and Android 11 and later is told, so that it can slow the display down. Sixty even pictures look
  calmer than 120 of which some are late, and the phone stays cooler.
- **The page says what the chip can do** (0.0.12): products and sums in a second, exact and free; sums in the shared memory of a group; reading
  here and there, and one place after the other. The first report left open why the chip worked off its instructions so slowly. The next
  one answers that: slow arithmetic, dear exactness, or waiting for memory.
- **The page *Check this phone*** checks all three ways against the known world and reports the milliseconds of each way, of the
  first arrangement (from the same moment of the same scene), and of each pass. So the next report from a phone says by itself
  what helped and what is still slow.

## 3. Numbers

**The start page**, half of the pictures take at most:

| | before | now |
| --- | --- | --- |
| Window like a phone (1080 x 2400 pixels, 3 per point), software graphics on 3 processor cores | 167 to 189 ms, 5 pictures a second | 19 to 25 ms, 37 to 45 a second |
| of it: matter | 131 to 168 ms in each picture | one step of 13 ms in every second or third picture |
| of it: drawing the scene | 23.1 to 24.7 ms | 4.3 to 4.9 ms, coarser |
| Virtual phone (Android 16, same size, software graphics on 4 cores) | 255 to 279 ms, 4 a second | 43 to 50 ms, 20 to 22 a second |

**The test page**, where every picture calculates a whole tick (six steps) and nothing is saved up:

| | before | now |
| --- | --- | --- |
| Window: matter at full speed, one tick | 62.7 ms | 57 to 64 ms |
| Window: from picture to picture, half of them (longest) | 100.1 ms (154) | 79.4 ms (128) |
| Android 16: matter at full speed, one tick | 131 ms at first, 109 in the end | 77 to 85 ms |
| Android 16: from picture to picture, half of them (longest) | 174 ms (316) | 110 ms (163) |
| Android 16: drawing the scene | 35.5 ms | 4.3 ms |
| Android 11, the real APK, its machine code translated | 115.7 ms a tick, 196.7 a picture | 72 to 129 ms a tick, 132 a picture |

The solver in the window, all from the same moment of the same scene: nine nodes 63.1 ms for a tick, three nodes 66.1, not sorted 62.3,
first arrangement 63.2. On the virtual Android 16: 76.3, 80.5, 75.9, and 106.4 for the first arrangement. **A processor gains little from the new
order of work, so these numbers do not say what the real phone gains.** What can be said without a phone: Mesa's compiler for the Adreno 810 gives

| | instructions | registers | waves at once |
| --- | --- | --- | --- |
| Cells, first arrangement: 27 threads read the same particle | 191 | 12 | 16 |
| Cells, nine nodes / three nodes / not sorted | 1098 / 841 / 879 | 32 / 19 / 32 | 6 / 10 / 6 |
| Nodes, first / now (27 rounds / no loop) | 299 / 916 | 9 / 12 | 16 / 16 |
| Particles, first / now | 2910 / 2525 | 24 / 24 | 8 / 8 |
| Drawing a ball, first (every pixel an atomic) / list / nearest ball | 179 / 304 / 246 | 12 / 12 / 10 | 16 |

(27 nodes at once would need 48 registers and spill into memory 166 times, so that way was dropped.) With the real contents of the cells
(tick 40: 44,122 entries in 6,295 cells) the pass over the cells needs 5.0 million instructions of a whole wave for one step in the
first arrangement, 1.8 without sorting and 1.2 with it. It was 60 % of the time of a tick on the phone.

**0.0.12 against 0.0.11.** What one step costs an Adreno 810, in millions of instructions of a whole wave of 64 threads. Counted, not
measured: the machine code of Mesa's compiler for this chip, with the real contents of the cells at four moments of the scene.

| | cells | nodes | particles | together |
| --- | --- | --- | --- | --- |
| Tick 1 | 0.97, now 0.71 | 0.46, now 0.19 | 0.93, now 0.56 | 2.36, now 1.45 |
| Tick 40 | 1.46, now 1.08 | 0.46, now 0.20 | 0.97, now 0.65 | 2.90, now 1.93 |
| Tick 90 | 1.37, now 1.00 | 0.46, now 0.18 | 0.96, now 0.63 | 2.80, now 1.81 |
| Tick 180 | 1.38, now 0.99 | 0.46, now 0.16 | 0.99, now 0.64 | 2.83, now 1.79 |

A third less. About 1.5 is the floor: so many products, sums and rounded numbers does the law itself ask for (24 for each entry and node, 69 for
each row of nodes that a particle reads). Less than that needs another law, fewer steps or fewer particles, not another arrangement.

Measured in the window (1080 x 2400, software graphics, the whole page, one after the other):

| | 0.0.11 | 0.0.12 |
| --- | --- | --- |
| Matter at full speed, one tick, in four seconds | 57.2, 56.4, 79.5, 69.2 ms | 56.1, 51.3, 52.3, 53.3 ms |
| Nine nodes / three nodes / not sorted, from the same moment | 59.3 / 66.5 / 61.8 | 52.8 / 62.1 / 54.7 |
| First arrangement, for comparison | 62.7 | 61.1 |
| Picture to picture on the page, half (longest) | 86.1 (150) | 74.0 (98) |
| Picture to picture on the start page, half | 19.8 | 17.0 |

**0.0.13 against 0.0.12: memory.** After the third less of 0.0.12 the arithmetic is near its floor, and the memory comes to the front. Counted from
the real contents of the cells (`tools/ws1/traffic.py`), what one step moves through the memory of the phone, and how long that takes for the six steps
of a tick at the 15.6 GB in a second that the phone reported. Nothing else can be faster than this time:

| | a step, before | now | a tick, before | now |
| --- | --- | --- | --- | --- |
| Tick 1 | 10.9 MB | 7.8 MB | 4.2 ms | 3.0 ms |
| Tick 40 | 13.5 MB | 10.3 MB | 5.2 ms | 4.0 ms |
| Tick 90 | 12.8 MB | 9.6 MB | 4.9 ms | 3.7 ms |
| Tick 180 | 12.8 MB | 9.6 MB | 4.9 ms | 3.7 ms |

A quarter less. The goal of a tick is 3.8 ms, so before this it was out of reach whatever the chip can calculate. The arithmetic stays the same (the pass over the
particles has 4 % more instructions, 2,226 instead of 2,144, of which most waves of water skip a part).

Measured without a window, software graphics, 0.0.12 and 0.0.13 in turns, three times each, the mean of ten ticks:

| | nine nodes | three nodes | not sorted |
| --- | --- | --- | --- |
| 0.0.12 | 160.5 ms (135 to 177) | 136.0 (123 to 149) | 135.7 (123 to 145) |
| 0.0.13 | 146.5 ms (135 to 158) | 133.5 (115 to 159) | 128.7 (121 to 138) |

2 to 9 % less, but the runs differ more than that, so this only says: not slower. A processor has large caches and hardly waits for this memory. What the phone
gains, only the phone can tell; what is certain is the quarter less that it has to move.

**Reading a report since 0.0.13:** the row *first arrangement* takes over the particles as they lie, and now they lie sorted. That makes it about 9 % faster than it was (96 instead
of 105 ms here, the same particles sorted and shuffled). On a processor it can even win. Compare the three ways with older reports, not with this row.

**Tried and not taken: no stored mirror images** (`tools/ws1/solver-b.patch`). 36 % of the entries in the cells are mirror images behind straight walls. They
can be worked out from the particle on the other side, and all 25,536 particles stay the same bit for bit up to tick 180. That takes another 0.2 to 0.8 ms of memory
from a tick, but the pass over the cells then needs 7 to 19 % more instructions, about as much time again, and its shader is much harder to read. When the
report of the phone says that memory is the slow part, it is ready.

**What would take a third off the cells: a law that is the same in the mirror.** What an image gives to a node behind the wall is what the particle gives to the node
in front of it, with turned signs, except for two roundings: the middle weight is `1 - a - c` in one order, and the place of an image at a high wall is
rounded. With `1 - (a + c)` and places as whole numbers no image would be needed at all: the nodes at a wall add up both sides. That changes the known hashes, so it
is a question to WS4 (see `docs/status/ws1.md`), not to an arrangement.

**0.0.18 brought the land, and nobody sees it yet.** While `LAND` in `src/main/game.goose` is false the solver scene stands behind the pages, and `render` is not made. But every picture kept the
land's pages up to date (`world::prepare_frame`): 69 MB of graphics memory (a texture of 288 x 288 x 288 and 21 MB of lists), ten passes in every picture, and the two largest shaders of
the game, `world/bake.comp` and `world/blocks.comp`, before the first one. Now that begins together with the picture that shows it. The first start of a new version, window of 900 x 700, software graphics, with
nothing kept from before: the start page stood after 7.1 to 8.9 s and then did not move for another 23 s, while the software driver translated these shaders; now it stands after 2.1 s and takes the first tap.
WS3 landed `world::warm` for the same waste on the same day (0.0.19): it says when the land's shaders are ready. Both are joined, so the wait does not come back when `LAND` becomes true.

Measured on the virtual Android 11 (arm64 APK, 2 cores, graphics in software), a start with nothing kept from before, and a second one:

| | 0.0.18 | now |
| --- | --- | --- |
| First start: the page stands / it moves | 5.7 s / 24.0 s | 1.6 s / 1.6 s |
| Second start: the page stands and moves | 5.0 s | 2.5 s |
| Waited for the two shaders of the land, first / second start | 3,324 / 2,897 ms | 0 / 0 ms |
| Pictures of the start page, half of them, three times five seconds | 96.2, 87.6, 84.1 ms | 88.4, 78.5, 83.0 ms |

A picture is not quicker by more than the numbers jump anyway.

**The tick did not change, and this virtual phone cannot show small steps any more.** *Check this phone* with 0.0.18, then the new one, then 0.0.18 again, milliseconds per tick in each of four seconds:
75 to 109, 98 to 182, 183 to 252. The first and the last are the same file. A quarter of the processor's time went to other machines on the same computer then (`steal` in `vmstat`). So the 87.8 ms of 0.0.17 is one
reading of a number that jumps between 75 and 250. All nine sums were right each time. A comparison that holds is the row *Ways to calculate it*, where all ways run from the same moment: with 0.0.17 the best way took 75.9 ms and the first arrangement 143.0.
What is left to win in a tick is counted above: about 1.8 million instructions for a step, and the law asks for 1.5. More needs the law that is the same in the mirror, or a report of the real phone that shows another slow part.

**The two shaders of the land are the largest by far.** Compiled for the Adreno 810 by Mesa: `world/blocks.comp` 86,469 instructions, `world/bake.comp` 91,448, both with all 48 registers and at most 4 waves at once. The largest one of the
solver scene has 2,226, 24 and 8. Counted, not measured: how long the phone needs to make or run them, nobody knows yet.

**2026-12-24: the tick, part by part, and what of it was waste.** `tools/ws1/parts_test.goose` times each pass of ticks 37 to 60, all ways in turns; a small sampler that looked every
millisecond where the processor stands said why. Everything here is about graphics **in software** (Mesa's llvmpipe: the virtual phones, and computers without a graphics chip).

Two threads, half of the ticks take at most, both from one run, and the same world bit for bit (tick 60):

| Part of a tick | before | now |
| --- | --- | --- |
| Cells: all particles are added to the grid | 91.7, 97.0, 93.7 ms (the three old ways) | 27.0 ms |
| Particles | 17.1 ms | 14.9 ms |
| Nodes | 10.8 ms | 4.8 ms |
| Sort | 0.4 ms | 0.4 ms |
| **Together** | **120 ms** | **47 ms** |

Each cut for itself. Old and new stand in the same row only if they were measured in the same run or in turns; between the rows the computer was more or less busy:

| Cut | Part | before | after |
| --- | --- | --- | --- |
| each thread walks along a column of cells, reads each particle once and shares no sum with others: **alone it was slower** | cells | 114 ms | 159 ms |
| with it: `int(x)` is one instruction on a chip; this driver makes about 90, one thread after the other, six times for each particle and node. Now the same number comes from an addition and a comparison (`whole_up`) | cells | 192 ms (old way, busy computer) | 65 ms |
| the same for the 32 numbers of a particle (`to_whole`), and no sum of a node shared by threads | particles / nodes | 26.6 / 16.6 ms | 20.1 / 7.0 ms |
| the columns of cells go up and not sideways: matter lies in layers, so 57 to 61 of 100 threads have work and not 48 to 50 | cells, quickest tick | 22.8 ms | 20.8 ms |
| short loops written out | cells / particles / nodes | 26.4 / 16.1 / 4.3 ms | 24.8 / 14.1 / 3.9 ms |
| the images behind walls without conversions | particles, quickest tick | 11.9 and 14.0 ms | 10.4 and 11.3 ms |
| `float(int(x))` is one instruction for this driver although `int(x)` is 90: whole numbers in three instructions and not nine; what is added for it goes away once per cell (7 rounds in turns) | cells, quickest tick | 19.5 ms | 15.6 ms |
| the columns joined without reading empty places: rows 0 and 4 of a window share one round, 1 and 5 too; a mask says to which of them a number belongs (5 rounds, then 5 again) | cells, quickest tick | 15.7 ms; 14.1 ms | 14.4 ms; 13.9 ms |
| the fullest columns side by side, so that threads that walk together have about the same to do: 9,611 rounds in a step were, 9,051 are (counted at tick 40) | cells, quickest tick | 15.7 ms | 14.9 ms |
| both together | cells, quickest / half | 14.1 / 21.6 ms | 13.7 / 20.6 ms |
| these three cuts together, a busier computer (6 rounds) | cells; whole tick, quickest / half | 23.6 / 41.6 ms; 39.6 / 75.0 ms | 16.5 / 30.1 ms; 33.1 / 60.7 ms |
| tried, not taken: whole numbers by way of `uint` | cells | 42.2 ms | 225.3 ms |
| tried, not taken: memory in words of 8 bytes instead of 4 (9 rounds) | cells / particles / nodes, quickest | 21.1 / 11.0 / 3.2 ms | 21.1 / 10.9 / 2.9 ms |
| tried, not taken: two particles in one round, so that each sum is taken up half as often (7 rounds) | cells, quickest | 15.6 ms | 16.0 ms |
| tried, not taken: the same joining with jumps instead of masks (7 rounds) | cells, quickest | 15.6 ms | 15.8 ms |
| tried, not taken: planes of columns that are not there skipped by a jump (6 rounds) | cells, quickest | 18.2 ms | 18.3 ms |
| tried, not taken: the whole numbers of a particle in 8 instructions instead of 13 (6 rounds; my first version was also wrong above 8.4 million, the hash showed it) | particles, quickest | 12.0 ms | 11.8 ms |

**On the virtual Android 11** (arm64 APK, *Check this phone*, both files in one run, 0.0.18 first, one round each):

| | 0.0.18 | now |
| --- | --- | --- |
| One tick, middle of four seconds (quickest second) | 110.3 ms (106.3) | 48.0 ms (32.9) |
| From picture to picture, half of them | 244.1 ms | 141.2 ms |
| From the same moment, both ways inside the new file: best old way, new way | 145.7 ms | 56.4 ms |
| Sums of the world and of matter | nine right | nine right |

**Not under 16.7 ms, and why.** There is no single large waste left in it: in the cells about 60 of 100 samples are the products and sums of the law, 25 are writing and joining the sums. What would still help
here: no conversions at all in the law (WS4), more threads with work (about 40 of 100 wait), or a graphics chip.

**This says nothing about a real phone.** The new way is only offered where llvmpipe draws (`check_ways`). For the Adreno 810 Mesa's compiler counts 2,716 instructions and all 48 registers for it, 1,171 and 32 for the
old one, so a real phone keeps the older ways and is exactly as fast as before. Its last measured tick is 78.9 ms, with the early APK; everything since 0.0.12 was counted for it, never measured.

**Asked on this day: did the change of the first start make the tick slower** (0.0.18: 75 to 109 ms, the newer one 98 to 182)? No. All 36 shader sources of the solver were the same byte for byte in both files,
and the third run, 0.0.18 again, took 183 to 252. The computer had become busy. Since then only numbers from one and the same run are compared.

## 4. How it is checked

- `tools/ws1/lists_test.goose` and `same.py`: the whole state of all particles at ticks 1, 40, 90 and 180 is the same in two versions, bit for bit, whatever their order in memory.

- `tests/gfx/check_test.goose`: all ways and the first arrangement give the known sums. `tests/gfx/screen_test.goose`: the drawing on
  screens turned by 0, 90, 180 and 270 degrees. `tests/gfx/lost_test.goose`: the same picture, bit for bit, after a lost driver.
- `tests/gfx/tiles_test.goose`: each tile of the picture has room for all its balls, on fine and on the coarsest pictures, from the first
  step to the calm sea. (`lost_test` found that coarse pictures had too little room: which balls were missing was left to chance, and
  the scene could flicker on slow phones. Now the fullest tile uses 88 % of its room.)
- `tests/app/shell_test.py`: the setting for 30 pictures a second gives 33 ms from picture to picture. A display with 120 Hz was not there
  to try; it takes the same way.
- The page itself in a window of 1080 x 2400 pixels with 3 pixels per point, and on the virtual phone.
- `AGON_DETAILS=1`, or a phone on a cable (`adb logcat -s agon`): every five seconds a line *speed of the pages*.

## 5. For other workstreams

- **WS4, matter:** the first arrangement is what `docs/ARCHITECTURE.md` §4.4 describes (lists for each cell, one thread for each node),
  and on this phone it is about 20 times slower than the plan. Please start from `fast.comp`: blocks of cells, sums in the shared
  memory of the group, sorted lists, fixed places instead of chains. The time in `docs/PLAN.md` §5 (1.5 ms for 60,000 steps of a particle) is not
  shown to be reachable on this phone; the next report will tell.
- **WS6, picture:** no atomics on pictures in bulk. Lists for each tile, or march through the field.
- **All:** measure with `gfx::pass` on a real phone early. Software graphics, here and on the virtual phone, say whether something is
  right, and hardly how fast it will be: there the three ways and the first one lie close together.
