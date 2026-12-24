# WS4 — Unified Matter at Every Size ("Alchemist") — status

## Handover (read this first)

Updated: 2026-12-24, 14:53 UTC. Branch: `freebuff/c1ef8826e8a8e14ed3423a11`. **Nothing landed in this turn**, as the owner said. The lane goes WS3 (landed as 0.0.30), WS6, then WS4.

### Ready to land (turn of 14:00)

- **0.0.30 is in this branch:** merge `0b7176e2` with the base `79fefe06`. No conflicts.
- **The whole suite runs on `b09a4a0e` (0.0.30, my repairs, the page) since 14:24, in one run, nothing beside it.** At 14:53: compiled (1444 s), 46 tests green, none red. The result comes here.
- **The merge found a mistake of mine, and it is mended.** With the new world shader `matter/ground` and `matter/thin_ground` failed: water lay 1.4 cm deep in the floor of a basin, and 8 of 168 bits went through a wall of 6.25 cm. The same in every run.
  - The cause: `land.comp` asks the world for places one cell outside of a brick too, so also for (-1, -1). With exactly these numbers WS3's code marks "no column asked yet". So one of the 121 columns of every brick was never calculated.
  - It was there since `land.comp` exists. The compiler of the PC happened to fill in the right value until now. A phone need not do that.
  - `land.comp` is not in the base and not in the plain build. So no app that Philipi has is touched by it.
  - Now `land.comp` sets another mark. Both tests give the same numbers as before the merge: every drop held down to 1.6 cm; 482 bits run out of the basin, by the formula 520.
- **`land.comp` also had to follow the new world shader:** `#define WORLD_GROUP 64`, and the edits come in ready portions (`world_more()`). WS3 has nothing to do for it.

**What goes in with this landing**

| | Files |
| --- | --- |
| The closed holes for the phone, and the time cuts | `shaders/matter`, `src/matter` |
| The self-test of single operations (`chip`, `chips`), and `crowd` | `src/matter/chip.goose`, `shaders/matter/chip.comp`, `tests/matter` |
| The page names the operation that differs. It is WS1's file; the owner said that the page lands with this. One commit of its own (`b09a4a0e`) | `src/main/check.goose` |
| What is poured finds the ground of the real world, sand and gravel sink in water, the heap under water, thin walls hold | `land.goose`, `land.comp`, `bricks.comp`, `step.comp`; tests `ground`, `grains`, `heap`, `thin_ground`, `near` |

**For whoever lands it**

- **Matter saves become number 7.** Older ones do not load (6 is in the base).
- The known sums of the check stay as they are.
- `version.txt` still says 0.0.30 here. The landing gives the next number.
- WS8's save repair (`ab3fda7a`) is in the base already. The merge has it once. Nothing to apply.
- WS6 lands before. A dry merge of this branch with WS6's `1bb5604fe`: only `images/INDEX.md` conflicts, and that is WS6 against the base, not this branch. Keep the lines of both.
- Still to be applied by others, both fit 0.0.30: `ws4-for-ws3-loose.patch` (WS3: `others` and `edits_on`; they are not in 0.0.30) and `ws4-for-ws8-carry.patch` (WS8: the player's hand). `ws8-when-ws4-lands.patch` does not fit any more: `tests/session/toy/matter/matter.goose:36`. That is for WS8.

**For WS3, one line, not urgent:** `w_last_at = vec2(-1.0)` in `edits.glsl` (889 and 893) is a real place for whoever asks beside the frame. `vec2(-1.0e9)` could never be one. Your own shaders ask only from 0 to 8, as the head of the file says, so nothing is wrong there today.

### Tests (turn of 12:28)

- **Before the lists were cut (`51b9136f`): the whole suite, `145 tests, all passed, 2517 s`,** 12:29 to 13:11, nothing left out. In it all 42 matter tests, so also the 16 that had not run before. It took long because I compiled beside it.
- **`matter/state` completely alone,** on the final code: 58.6 s (its limit is 300). In the suite above, without a build beside it: 83 s.
- **The final code (`062663e0`: the lists, the self-test in plain words, the new test `crowd`): all 146 tests passed, but in two parts.** The run of the whole suite was cut off by a restart of the machine after 91 green tests and one red one. The other 55 ran right after it on the same code: `55 tests, all passed, 593 s`. So the line "146 tests, all passed" of one single run does not exist for this code.
- **The red one was `mods/whole`, by chance:** see the line for WS2 below. In the second part it passed.

**For WS2, one line: `mods/whole` fails by chance in about 1 of 13 runs.** Its mod builds a ball 500 m up, at (100, 500, 100), and takes that for air. But the test's world gets a random number from the clock, and hills can be higher: the ground reached that place in 152 of 2,000 random worlds, at most 657 m high. Seen on 24 December with world number 490237: 37.5096 m in the ground, counted again from that number to the same value. In `tests/mods/whole_test.py`, `place()`: `agon::pos(100.0, 2000.0, 100.0)` instead of `500.0`. Not changed by me.

### A real phone has run it: Adreno 810 (24 December)

**1. All three matter cases were wrong there. What rested on something that Vulkan leaves open is closed now. Whether the phone is right now, only a new run on it can say.**

| Scene, after 40 ticks | Computer | Phone |
| --- | --- | --- |
| water, rubber, sand | `431812c8839a51e5` | `c84048828962dbf4` |
| fire, steam, beam | `64aef7d148180cb8` | `cc1d8819f30a1c27` |
| water, three sizes of cells | `876f94700bc02f38` | `513f8ac6deb99732` |

- **Three holes found and closed** (`e233c39c`). Each of them, imitated here, changes all three sums:
  - Whole numbers above 2^24 do not fit into a decimal. Vulkan lets the chip take either neighbour. Now `real_of` (layout.glsl) makes them in two exact parts.
  - 64 threads read a word that one of them then emptied (`step.comp` PASS 2, only since 0.0.28). `barrier()` orders shared memory, not the big buffers. Now one thread reads it and tells the others.
  - A value was read back right after it was written. Now nothing is read back.
  - Mended with them: single values of a row are stored one by one, and no brick stands twice in the list.
- **The cause on the phone is not proven.** None of the imitated mistakes gives exactly the phone's three sums. The version of the game on that phone is not known either: its scene had 4,142 particles, here it is 3,974 (0.0.28) and 4,223 (0.0.27). That can be another version, or the mistake itself: how much burns and boils decides how many there are.
- **Ruled out by trying:** the processor's side, neighbouring passes in the other order, thread groups backwards, decimals too large for a whole number, unset values, answers that come up to four ticks late, buffers that are not empty.
- **The test: `matter/chips`.** It rewrites the finished shaders so that every large whole number takes the other neighbour than this computer does. Before: 3 of 3 wrong. Now: 3 of 3 as known, 416 places rewritten. It covers the first hole only; the other two were tried by hand with changed shaders.
- **The phone can name the operation itself: `matter::chip_told`** (`src/matter/chip.goose`, `shaders/matter/chip.comp`, test `matter/chip`). Eleven single operations of the solver, chip against processor. Each was tried with a mistake put in, and each was named. Three may differ, Vulkan leaves them open, and the solver no longer rests on them.
- The check was **not** made softer. The sums still have to be equal to the last bit.

**2. Time. The figures that were calculated before are wrong, about seven times too low.** This file said 0.69 to 0.80 ms for the small scene (Mali-G715). The Adreno 810 needs 5.6. So the 1.60 to 1.97 ms for 15,585 particles does not hold for such a phone either. The mistake: reads were counted as bytes. What costs is how many single reads go here and there.

The small scene (3,974 particles here, 6 steps), reads counted in the running solver, times the phone's own rates (16 bytes here and there 1.01 billion a second, one after the other 0.21, sums in shared memory 2.97, exact sums 436). In ms per tick, **all calculated except the 5.6**:

| Part of a tick | On the phone (0.0.28) | Turn of 11:30 | Now |
| --- | --- | --- | --- |
| Cells: the lists of their particles | 0.83 | 0.83 | **0.42 to 0.52** |
| Cells: reading the values of these particles | 0.66 | 0.66 | 0.66 |
| Cells: the other reads and writes | 0.5 | 0.5 | 0.5 |
| Nodes, with heat | 0.98 | 0.72 to 0.98 | 0.72 to 0.98 |
| Particles: reading the grid, writing themselves back | 1.74 | 1.64 | 1.64 |
| Entering, bricks | 0.18 | 0.18 | 0.18 |
| Arithmetic | 0.3 | 0.3 | 0.3 |
| **Together** | **5.2 (measured: 5.6)** | **4.8 to 5.1** | **4.4 to 4.8** |

(Last turn this file said 5.3 to 5.4 and 5.0 to 5.2 for the first two. The parts were right, the adding was not.)

- **The lists, cut in this turn** (`199d6c19`, same sums): each cell needs three threads, and each of them walked the whole list alone, one particle after the other. Now the 64 threads of a group walk 64 lists once and note in shared memory who stands in them. Then they share out the work (`note()` in `step.comp`).
  - Counted in the scene: 1,470 cells, 8,280 entries, 5.6 in a cell on average, 18 at most.
  - Walking: 0.83 before, 0.28 now. One value of each particle has to be read a second time, 0.15. The notes: 0 to 0.09, for the phone's rate is that of sums in shared memory; plain reads there were never measured.
  - 24 of a cell are noted. Who stands behind them is found the old way. The test for that: `matter/crowd`, new, 32 particles in every cell. It was tried with these forgotten on purpose, for motion and for heat: wrong both times.
  - Fixed places for each cell, as WS1's solver has them, were counted too: 0.40 to 0.42 ms, hardly better, and 32 MB more memory. Not taken.
- **Cut in the turn before:** liquids and gases move three of their seven values between the steps (0.10 ms); the 64 nodes of a block look up their cells once together (0 to 0.26 ms).
- **The goal is 1.5 ms. So it is still three times over.** The largest parts left: the 27 nodes that every particle reads (0.63), and that three threads each read all values of a cell's particles (0.66). For the second one it helps to know how fast plain reads in shared memory are; the page does not measure that yet.
- **The 54.4 ms for 25,536 particles are WS1's older solver** (`shaders/common/check`), not this one. Counted with the same rates: 15 to 20 ms, four fifths of it reads here and there. Sums in shared memory are only 2.3 ms of it, 4 in 100, so they are not the main cause. The rest is not looked for: the run came from an older build, and it is WS1's solver (owner, 24 December).

**The page names the operation in plain words.** It is on this branch now (`b09a4a0e`, only `src/main/check.goose`, WS1's file). The same lines stand in `docs/status/ws4-for-ws1-page.patch`. **Tried in the whole game** (base 0.0.29 with the patch below): `app/check` passed, *Same matter: ok*. With two mistakes put into the self-test on purpose the page said `WRONG: adding and rounding`, and the report named both. Picture: `artifacts/check-page-names-the-operation.png`.

- In the row *Same matter*: `WRONG: adding and rounding`, the first one that differs (27 letters at most, else the row makes them too small to read)
- In the report: `WRONG: adding two decimals and rounding (4096 of 4096 results)`, one line for each. What may differ is named as such. If nothing differs: `The 11 single operations of matter, this chip against a computer: all equal`
- Also in the report: the sums after 1 and after 10 ticks, and the number of particles. The right ones stand in the table "after 1 tick" further down
- Still wished for from WS1: a measurement of plain reads in shared memory. And `native/exact` could warn about whole numbers above 2^24 that become decimals

**For the plain build that Philipi tests next (the owner's decision, 24 December): my repairs for the phone go into it.** They do not wait for the landing. One command does it.

- **Apply it to commit `38443c3cf`.** That is the source of `Agon-v0.0.29-TEST-plain-38443c3.apk`, on WS6's branch `freebuff/d4565e630e4e1c82f33b4191`. Its two switches (`"plain": 1`, `"report": 40`) stay on.
- **The command,** in a folder that stands on that commit:

```
git fetch -q origin freebuff/c1ef8826e8a8e14ed3423a11 && git show FETCH_HEAD:docs/status/ws4-for-phone-build.patch | git apply --index
```

- In a chat of Freebuff the first half is `freebuff git fetch freebuff/c1ef8826e8a8e14ed3423a11`.
- If it says nothing, it has worked: 17 files, 499 lines in, 94 out. Tried in a fresh copy of the repository.
- It also fits, without a change: WS6's newest state (`1bb5604fe`; there both switches are off again), the base at 0.0.29 (`dc95afe6`) and the base at 0.0.30 (`79fefe06`).
- **In it:** the closed holes, the time cuts, the self-test, the page and their tests. Nothing else of this branch. The save number stays 6.
- **Without it** the plain build has the solver of 0.0.28: the three sums will be wrong again, and the page cannot name the operation.
- **Built with it:** the app itself (`scripts/build_android.py --try`, 10,956,996 bytes, only a trial). WS6 makes the real one. The tests on the PC are still running.

**Open, small:** in `matter/near` the number of changed bricks came out as 241 in some runs and 242 in others. The matter at the end is the same to the last bit. Cause not known. Left for later, as the owner said.

### Before that (turn of 10:30)

- **In the base since 09:29:** version 0.0.28, `c58c7d9`, `138 tests, all passed, 834 s`. `Agon-v0.0.28.apk`, 9,018,192 bytes, sha256 `1fa7fe6bb45d933c06580e9093b7791ff8e6b62748f54db2abff862c0191b552`.
- **The base is merged into this branch:** merge `ae65a34f`. The whole suite ran once on it (state `66b9056b`, that is the merge and this file), all packages, not cut short: **`140 tests, all passed, 2020 s`**. (Two more than the base: `matter/ground` and `matter/grains`. It took longer than the landing because my own runs shared the machine.)
- **After that run, mended:** a heap of sand under water, thin things as ground, and what a change of the world costs. The table and the parts below.
- **The whole suite on the final code of this branch (`8159db86`, only this file changed since): `143 tests, all passed, 1796 s`.** All packages, nothing cut short, 10:52 to 11:22. (Three more than before: `matter/heap`, `matter/thin_ground`, `matter/near`.)
- **WS8's repair for worlds saved by 0.0.27 is on this branch:** `a7375ee5`, picked from WS8's `07182ec`, word for word the same as `docs/status/ws8-saves-repair.patch`. The base (`c58c7d9`) did not have it at 10:30. Whoever lands this branch: if the base has it by then, the merge finds the same lines on both sides; do not apply it a second time.

| | Before (`66b9056b`) | Now | Test |
| --- | --- | --- | --- |
| Heap of sand (22 kg) under water, when it lies still | **49.7 degrees**, its lowest layer 1.7 cm above the ground, bits up to 34 cm away | **38.3 degrees**, lowest 0.7 cm, farthest 23.5 cm, asleep after 8 s. The same heap dry: 36.7 (it was that before too) | `heap` |
| The thinnest wall and floor that hold water | **none held every drop**, not even 12.5 cm: 120 of 168 bits were left in the box after 1.5 s; with 6 cm and less mostly 0 | **1.6 cm**: every drop at three places on the grid. Turned by 0.5 radians: 177 to 184 of 184 bits | `thin_ground` |
| Digging at the foot of a basin with 2640 bits of water and sand: bricks that ask the world for their ground again, per tick | **all: 103, 133 and 161** (most 172) | **15, 17 and 18** (most 30). By calculation on a phone 0.15 to 0.3 ms in that tick, before 1.0 to 2.7 | `near` |

**For all workstreams, since 0.0.28 (WS4 in the base)**

- **The shared rule for loose pieces (owner, 2026-12-24): WS3's code moves what only falls, rolls or rests; from the moment a hand has taken a piece, only the solver moves it.** `matter::movers(m, out)` says which pieces are the solver's.
- **Matter saves are number 6. Older ones do not load**, `read` refuses them. (Number 5 was the state before the loose block; that one never was in the base. The next landing makes it 7.)
- Material number 0 is empty, real ones begin at 1. There are 25: ask by name, `matter::find(m, "granite")`.
- So that a player sees a piece move (exact lines below, "What the others have to do"):
  - **WS7:** Play mode, and *Let loose*. `src/build` always says `Mode.Build`.
  - **WS8:** the player's hand, `git apply docs/status/ws4-for-ws8-carry.patch`; and `world::fall(w, fell, hands, mine)` in `run_tick`, once WS3 has taken `others` (0.0.30 has `world::fall` without it). `ws8-when-ws4-lands.patch` needs a new look: it does not fit 0.0.30 at `tests/session/toy/matter/matter.goose:36`.
  - **WS6 and WS1:** done. The game draws the world (`LAND = true` is in the base since 0.0.29).
  - **WS3:** two things, with the exact lines: the part "For WS3" right below. What kept `world/again` from compiling (two `Matter` in one test) is mended.

### For WS3: two things, exact lines

**0.0.30 does not have them yet. The patch still fits it, without a change** (looked at on 24 December, 14:24; not built again): **`git apply docs/status/ws4-for-ws3-loose.patch`**. It was made for your branch `freebuff/9ccea6b51ed630d667724fb5` at `b5460f44`. By hand it is this:

**1. The rule for loose pieces (owner, 2026-12-24): WS3's code moves what only falls, rolls or rests. The solver takes over the moment a hand has taken the piece, and from then on only the solver moves it.**
Today `world::fall` does not know which pieces the solver has. If both move a piece, it gets two places in every tick. So `world::fall` gets one more argument, `others`: pieces that it leaves alone.

| File and line | Change |
| --- | --- |
| `src/world/world.goose` 163 | `fall` gets `others` as its last argument and hands it on |
| `src/world/fall.goose` 272 | the head of `fall_all` gets `others` too; before it the small function `someone_elses` |
| `src/world/fall.goose` 274 | the line that collects `which` leaves these pieces out |
| `docs/ARCHITECTURE.md` 1445 | the same head in the contract, else `contracts` stops the build |
| `tests/world`: `falls`, `hands`, `again` | `[]` as the last argument of `world::fall` |

```goose
// world.goose 163
fn fall(w: World&, out: core::PieceId[>..]&, hands: const Hand[:], others: const core::PieceId[:]) { fall_all(w, out, hands, others); }      // others: pieces that somebody else moves
// fall.goose 272
fn someone_elses(others: const core::PieceId[:], id: u32) -> bool { for &o in others { if o.id == id { return true; } }  return false; }
fn fall_all(w: World&, out: core::PieceId[>..]&, hands: const Hand[:], others: const core::PieceId[:]) {
// fall.goose 274
    for i in 0..w.pieces.len { let l .= w.pieces[i];  if l.there && l.p.loose && l.id > 16 && !someone_elses(others, l.id) && (l.calm < CALM || held(hands, l.id)) { which.push(i); } }
```

Your request to WS8 for `run_tick` then reads:

```goose
var mine: core::PieceId[>..] = [];
matter::movers(m, mine);                 // the pieces that a hand has taken once: the solver's
world::fall(w, fell, hands, mine);
```

**2. The function that lists the edits of a piece.** New in `src/world/world.goose`. Today `src/matter/loose.goose` has to read `w.kept` itself, at two places; WS4 takes these out when the function is there.

```goose
fn edits_on(w: const World&, on: core::PieceId, out: Edit[>..]&) {      // the edits of a piece in its own frame, in their order; piece 0: the ground
    var which: i64[>..] = [];
    for i in 0..w.kept.len { let k .= w.kept[i];  if k.here && !k.shown && k.edit.on.id == on.id { which.push(i); } }
    sort(which) { a, b => w.kept[a].order < w.kept[b].order };
    for i in which { out.push(w.kept[i].edit); }
}
```

**Tried in a copy of your branch, not in your files.** The new test `world/others` in the patch: two loose blocks 2 m high, the first one in `others`. After 120 ticks the first is still at its place, the second lies on the ground, and `edits_on` gives its two edits in their order. Your tests `falls` and `hands` pass with it too; `again` and the rest of the suite did not run with it.

### For WS1: one line for the crash at the end of a test

**In `native/vk/vk_device.c`, before the last `return true;` of `gfx_init` (with `<stdlib.h>`): `static bool asked; if (headless && !asked) { asked = true; atexit(gfx_close); }`** — a test that ends without `gfx_close` can crash (signal 11) after all its results are right, because the thread `shaders` still builds one; not tried, the file is WS1's.

**What is poured finds the ground now** (not in 0.0.28; `shaders/matter/land.comp` and `src/matter/land.goose`, new; test `matter/ground`, new). For every new brick of the grid (8 x 8 x 8 cells) the graphics chip asks WS3's exact world, `shaders/world/edits.glsl`, how far the ground is at the corners of the cells.
The walls of each cell come from that. So the land, hills, stones, and all that was built or dug on them hold matter, without a list of shapes. When somebody changes the world, the bricks near the change look for their walls again, and what rests near it wakes. Scenes that bring a ground of their own do not get the world as well.

Real run, landscape `hills.json`, everything through `matter::step` as in the game:

| What | Result after 2 s |
| --- | --- |
| Sand, 33 l, poured on a slope that rises 0.7 m per metre, from 0.4 m above it | 1092 of 1092 bits there, none in the ground; the lowest 0.6 cm above it |
| Water, 33 l, on the same slope | 1092 of 1092, none in the ground, all within 10 cm of it; it still runs, 1.5 m/s |
| Water, 66 l, into a basin of granite, 1 x 1 m inside, built on the land | 2176 of 2176 bits stay in it; its floor is at -6.25 cm, the lowest drop at -5.6 |
| One second after a wall of the basin was taken away | 482 bits have run out; the formula for a dam that breaks (Ritter: 8/27 x root(g) x depth^1.5) says 520 |
| One second after a hole, 60 cm wide and 50 deep, was dug under the sand | 1091 of 1092 bits lie in it, the lowest at -48.4 cm |

Found on the way and mended: on stones and rough ground the distance of the world is only nearly one (it grows by 0.7 or 0.9 per cell, not by 1). The search for walls took that for a place between two walls and found none, and water ran up to 20 cm deep into the hill. Such a cell now gets the plane that fits its eight corners best.

**Thin things** (new; `bricks.comp`, PASS 2, `look_for_faces`; `land.comp` now asks one corner farther on every side, 1331 places per brick instead of 729). Between the corners of the cells the distance was read off in a straight line, so a board between two corners was not there, and in the corner of a box one of the three walls could be missing.
Now, where something thinner than two cells is near, every corner tells which flat face it sees: the distances are exact, so three neighbours that see the same face give a direction of length 1, and nothing else does. A face and its back are kept as one wall with a thickness, and who is beyond its middle is pushed out at the back. Each cell keeps its three nearest walls.
Bits left inside after 1.5 s, open boxes, 30 cm wide inside, 20 m up in the air, at three places on the grid, and turned:

| Walls and floor | Before | Now | Turned: before | Turned: now |
| --- | --- | --- | --- | --- |
| 12.5 cm | 120 of 168, 113 of 182, 123 of 185 | all | 30 of 184 | 183 of 184 |
| 9 cm | 120 of 168, 36 of 171, 0 of 162 | all | 43 of 189 | 184 of 184 |
| 6.25 cm | 0, 8 of 169, 0 | all | 133 of 185 | 184 of 184 |
| 4.5 cm | 0, 0, 0 | all | 141 of 184 | 182 of 184 |
| 3 cm | 28 of 114, 0, 0 | all | 0 | 177 of 184 |
| 1.6 cm | 28 of 114, 0, 0 | all | 0 | 180 of 184 |

Left of it: in a box that stands slanted to the grid, a cell close to an inner corner can still miss one of three walls, and a few drops in a hundred get out. The limit in the test for these is 95 %. Something round and thin (the wall of a pipe) was not tried. Thinner than 1.6 cm does not exist for matter: the world makes it half a cell thick (`edits.glsl`).

Not in it: pieces of the world (doors, blocks that lie around) are no ground for poured matter until a hand has taken them. The light sensors and `probe` do not know the land.

**Sand and gravel sink in water now** (not in 0.0.28; `step.comp`, PASS 5; test `matter/grains`, new). Poured grains get the piece number 1, `matter::GRAINS`. Where water is between them, grains and water have a motion of their own, and each holds the other back: a single grain of 1 mm sinks with 12.6 cm/s (Ferguson and Church 2004).
Other pieces begin with number 2. Real run, a cube of 12.5 cm on 31 cm of water; the figures are the height of its middle in cm:

| | at the start | 0.7 s | 1.3 s | 2.7 s and later |
| --- | --- | --- | --- | --- |
| Sand | 37.5 | 17.0 | 11.2 | 9.9 |
| Gravel | 37.5 | 16.1 | 11.1 | 10.3 |
| Sand as it was before | 37.5 | 30.5 | 30.1 | 29.9 |

A dry heap is the same as before, all 768 of 768 grains.
**The heap under water was too steep, for two reasons, both mended** (`step.comp`, PASS 5 and `SLIDES`; test `matter/heap`, new). First, grains and water were counted together where both are, so the sand believed it was pressed twice as hard as it is; now only grains press on grains (Terzaghi's effective stress), and the lowest layer lies on the ground. Second, sand slides in water with a few cm/s,
slower than what counts as moving (9.4 cm/s), so after a second the heap fell asleep in the middle of sliding. Now a grain in water counts as moving from 1.6 cm/s on. That number is chosen, not taken from nature: with 1.3 cm/s the heap ends at 30.5 degrees, with 1.6 and 1.9 at 38, with 2.8 it stops at 63; dry it lies at 36.7, and in nature sand has 30 to 35, the same dry and wet. The heap is only a few cells high, that makes it a little steeper.
Snow does not get the number: with it, snow sank by 10 cm in 1.3 s, because nothing lifts grains in this motion of their own. Without it, it floats as before (lab run in water of 1 °C).

**Tests on this newer code:** all 39 of `tests/matter` in one run, 10:05 to 10:14: `39 tests, 0 failed, 512 s` (lavapipe). The nine known numbers of `reference` did not change. SwiftShader did not run. After it only one line changed (`7b5c6e1f`, no other results): `reference`, `thin_ground`, `heap`, `sand`, `brush`, `carry`, `ground`, `float` and `grains` ran again with it, green. `state` was stopped after 400 s then, on a machine overloaded by my own compilers. **Run again alone at 10:51, on the newest code: green in 43 s**, all seven saved scenes go on equal to the last bit, 40 of 40 damaged files refused.

**A change of the world asks only the bricks near it** (`ground_follow` in `land.goose`, `asks_again` in `layout.glsl`; test `matter/near`, new). Before, one hole anywhere made every brick ask the world for its ground again. Now matter remembers where each edit of the world lies.
When one is new, gone, moved or grown, only bricks within 5.5 cells of the place where it was and where it is ask again. A stroke that grows under a finger counts only where it grew. An edit with a fillet, or one that makes flat, looks farther than others at older matter: when that changes near it, its own box is asked too. Another land, or a world just opened: all bricks once, as before.
Real runs (lavapipe): the basin of the table below after 5 s of pouring and settling, then a hole of 10 cm at its foot in every tick, 32 ticks each way, three times in turn:

| Digging | Bricks there | Asked per tick, before | Asked per tick, now | Here per tick, before | Here, now | Here without digging |
| --- | --- | --- | --- | --- | --- | --- |
| first | 100 to 117 | 103 | 15 (most 26) | 92 ms | 44 ms | 24 ms |
| second | 129 to 142 | 133 | 17 (most 25) | 112 ms | 50 ms | 21 ms |
| third | 150 to 166 | 161 (most 172) | 18 (most 30) | 138 ms | 53 ms | 27 ms |

- **Is a brick ever missed?** 63 changes at random between 24 puddles and the basin: balls, blocks, tubes, rings, strokes, soft and flat ones, some on pieces, some taken away, some that grow. After each, all bricks were asked with force and compared: 22,128 bricks, 241 had changed, **none was missed**, 3,473 were asked. And the same digging beside the same basin, once with all bricks asked and once with the near ones, ends in the same state, to the last bit.
- **Would the test notice a mistake?** Two were put in on purpose. Not asking where an edit used to be: 13 bricks missed, the test fails. Leaving out the rule for fillets: the 63 changes did not notice it. So an aimed case was added after the whole suite (a soft ball whose older neighbour is taken away, four times, 42 bricks change): with the mistake 2 are missed, with the right code none. Only the test changed after the suite; it ran alone, green.
- On the processor the comparison costs 0.014 ms per change with 1,000 edits in the world, 0.18 ms with 10,000, 1.8 ms with 50,000 (this computer). Very large worlds will want a list of what changed, from WS3.
- **On the phone, calculated:** one brick costs 0.55 ms here, that is 0.01 to 0.017 ms there. So that tick: **before 1.0 to 2.7 ms for the asking alone, now 0.15 to 0.3 ms**, in the worst tick 0.3 to 0.5. With the basin itself (0.75 to 0.9 ms) that is **0.9 to 1.2 ms, at worst 1.4: under the budget of 1.5 ms.** Before it was 1.75 to 3.6.
- **Where it still goes over:** the room left is enough for about 35 to 75 bricks in one tick. A single change that reaches more matter than that at once, such as a hole some metres wide through a pool, still takes longer than the budget, in that one tick.

**What pouring and sinking cost on a phone: calculated, not measured.** The virtual phone cannot say it: it draws in software on this computer (`tools/phone.py` says so itself), and in the app nothing can be poured yet. So this is the calculation of `tests/matter/cost_test.goose` for a Mali-G715 with 7 cores at 890 MHz, with the work counted in a real run.
State: `00ca06f7`, landscape `hills.json`, a basin of granite 60 x 60 cm inside on the land, 2168 bits of water (66 l) poured in at once, then 472 bits of sand (14 l) on top. All of it was awake all the time, nothing slept. The budget for matter is 1.5 ms of the 16.7 ms that a picture may take at 60 per second.

| | Particles, all awake | Bricks of the grid | Phone, per tick | Worst tick |
| --- | --- | --- | --- | --- |
| The water falls in and splashes, 1 s | 2168 | 16, at most 28 | 0.51 to 0.57 ms | 0.55 to 0.62 ms |
| It sloshes, 2 s more | 2168 | 38, at most 52 | 0.55 to 0.61 ms | 0.56 to 0.63 ms |
| Sand sinks in it, 2 s | 2640 | 67, at most 85 | 0.63 to 0.71 ms | 0.66 to 0.74 ms |

Not in the table, only estimated from how much longer it takes here (llvmpipe) than the ticks above:
- The own motion of the sand in water: about a quarter more per particle, so **0.75 to 0.9 ms** for the last row.
- Asking the ground (`land.comp` and the search for faces): 0.01 to 0.015 ms per new brick. The tick in which the water appears has 28 new ones: **0.3 to 0.4 ms once**. Afterwards about one brick in a tick.
- The walls with a back cost the main pass 5 of 44 cycles (Arm's compiler, before: 39), only for bits in cells where something is thin; everybody else leaves early (`7b5c6e1f`). If all 15,585 particles of the big scene stood beside thin boards, that would be 0.08 ms on top of the 1.60 to 1.97 ms.
- When somebody changes the world, only the bricks near the change ask again: 0.15 to 0.3 ms in that tick (see right above). Before, all did: 1 to 2.7 ms.

So by calculation a phone like that can pour this basin at 60 pictures per second, with room left. Whether it does so, only a real phone can tell.

**One loose block goes through the whole game code now: taken, held, carried, let go, it falls and lies** (`src/matter/loose.goose`, new; test `matter/carry`, new, with the real session, the real world and the real solver). The path:

1. The command `Hold` of the session was there already, and `run_tick` already makes a hand (`acts.joints`) of it. Nothing listened.
2. When a hand takes a loose piece of the world for the first time, its form (blocks, balls, tubes, added and cut away) is filled with bits of its material. Each bit has its real weight.
3. In every tick the chip adds up where the bits of the piece are and how they turn (`hand.comp`). Four ticks later the processor makes a place and a turn of it.
4. That goes out as `Late.moved`, and the session puts it into the world, as it always could. So the picture, the rays and the bodies of the players find the block where the solver has it.

Real run, granite, 25 cm: 512 bits, **41.4 kg** (right: 41.4). Lifted at 1.5 m/s it is 14.2 cm behind the hand (5 ticks); after a second at rest 0.0 mm from it. Let go, it falls with **9.81 m/s²** and lies with its middle at 12.90 cm (right: 12.5), 0.23 mm aside, turned by 0.05 degrees. Carried 2 m and let go over a table 1 m high: it lies on it at 1.131 m (right: 1.125), turned by 0.17 degrees. A ray from above meets it after 1.744 m (right: 1.75). Saved in the middle of a fall and opened again: the same place and the same bits in 120 of 120 ticks. (The base's world does not write its pieces into the file yet, WS3 has that on its branch; so the opened world does not know the piece.)

**Not in it yet:** the player's finger, Play mode and the picture of the land belong to others, see below: **in the app on the phone nothing is different yet.** A loose piece that nobody has taken stays where it is. Strokes, rings, flattened and smoothed forms count as nothing. A piece that is deleted or pinned
while it is matter stays in the solver, unseen. A piece that breaks stays one piece for the world. Water does not notice a piece before somebody has taken it. A hand that lets go is seen five ticks (0.08 s) later.

**What the others have to do, so that a player sees it** (nothing of this is done yet; the files are not mine):

- **WS8, `src/player`: the hand of the player.** Ready as a patch: `docs/status/ws4-for-ws8-carry.patch` (new file `src/player/carry.goose`, 8 lines in `controls.goose` and `player.goose`, test `matter/take`). A finger that stays on its place for 0.35 s, or the left mouse button, takes the loose
  piece in the middle of the screen, up to 3 m away; it follows the look and is let go with the finger, as UI_SPEC §9 says. **Not proven:** the one run of `matter/take` was stopped after 300 s, on a machine overloaded by my own compilers. By then the mouse held the block, 2.09 m away; letting go and the finger were not reached. Run that test first.
- **WS7, `src/build`: Play mode, and *Let loose*.** `src/build` is a stand-in that always says `Mode.Build`, so nobody can walk or take anything in the game yet, and nobody can put down a loose block there.
- **WS6 and WS1: `LAND = true`** in `src/main/game.goose`. In the base the game draws the test scene of the solver and not the world. The piece itself needs no picture of its own: the world draws it where the solver says it is.
- **WS3, `src/world`: two things.** See "For WS3" above.
- **WS1, three things in files of yours.**
  1. Changed by the landing: `src/main/check.goose` waits for `g.step[1..16]` instead of `g.step[1..]` (place 16 was empty: `gfx::is_ready: needs a pipeline`; the list itself has no empty place any more on my branch), and `tests/app/report.py` expects the three new results of the solver, the same as in `tests/matter/reference_test.goose`.
  2. The crash at the end of a test: the line stands above, "For WS1". What is known: seen with `world/saved` in 2 of about 65 runs on the state of the landing, both on a loaded machine, and in 0 of 25 runs on 0.0.27; not once in the 140 tests of 2026-12-24, 09:31. The gap is old, but the solver has more shaders than before, so it is open for longer. The game is not hit, `main.c`
     closes the chip. Eleven tests are: `world/saved`, `world/strokes`, `player/play`, `net/heir`, `net/sheets`, and `clock`, `save`, `file`, `recording`, `commands`, `crash` of `session`.
  3. The first pour in the game waits for `land.comp`: 3 s here in software with an empty cache. That is mine to mend, not yours; I only say it because it may show up in your timings.

**Still wrong, in the order in which I would take it.** One list, old and new:

1. (Mended: a change of the world asked the ground for all bricks.) Left of it: one very large change at once, see above. Left of the ground too: a few drops out of slanted thin boxes, pieces as ground, light sensors and `probe`.
2. (Mended: the heap under water.) Left of it: its limit is a chosen number, see above.
3. Glass that breaks stays standing: the pieces lie 1 to 3 cm apart and do not fly. Between 0.36 and 0.6 m a crack does not run through the block, and the first crack comes at 0.36 m, not at 0.50 m.
4. A block that lands on the top of a wall 6 cm wide sinks through it, down to the ground, without a crack.
5. Rubber (1100 kg/m³) goes under and hangs in the water. 1200 kg/m³ hangs 8 cm above the ground, 1350 is slow, 1500 is down after 2.7 s, 2500 after 0.6 s.
6. Oil that lies in an even layer under water does not rise.
7. Loose pieces of the game (this turn's work): what is missing is listed right above.
8. A hand lifts any weight. What breaks in the hand stays in the hand as one piece.
9. Blocks that float lie 1 to 2 cm too deep. In a pool only 6 cm wider than the block it sinks very slowly.
10. Water on the beach: 37 l stay lying at the edge, and after the storm the bay is 0.84 cm too high. A ditch of 25 m³ fills in 4.0 s, right would be less than 2.
11. Light comes back only once, not twice; near the edge of a wall that part can be a quarter too small. At most six lamps count for a sensor.
12. `matter::write` gives only the whole matter. WS8 needs single regions, to repair a guest's world without sending all of it.
13. The second graphics driver (SwiftShader) has not run on the code of this turn and the one before.

**The turn before (05:58 to 06:58).** All 34 matter tests were green. The machine was overloaded by my own other runs, and this branch stops a test after 120 s: `rest`, `sea` and `sizes` were stopped by that limit in the full run and ran again without it, green after 106, 87 and 73 s; the other 31 are green in the full run. The nine known numbers did not change (lavapipe). **SwiftShader did not run on this turn's code:** I stopped it after nine minutes of
processor time to let the tests finish; the last time both were equal was the turn before. Phone, **calculated**, 15,585 particles: 1.60 to 1.97 ms, 9,664 fit; the turn before 1.59 to 1.95 and 9,794.

**Five things that Philipi found wrong when he played.** All numbers are from real runs with blocks of 25 cm, unless it says "calculated".

| What he said | What was so in the solver | Now | Test |
| --- | --- | --- | --- |
| 1. Pieces do not push each other | they did, but no test showed it | a block that comes with 2 m/s pushes the other one: wood moves wood 18.4 cm, granite moves granite 3.5 cm; none goes through | `push` |
| 2. Pieces do not float | **wrong.** Wood stuck 7 cm too high, ice and rubber sank with 2 cm/s. Water and block had one motion where they touch, so the water could not get out of the way | **mended.** Under water of 25 cm: cork 7.9 (right 6.0), wood 16.0 (15.0), ice 23.8 (22.9). Granite and iron are on the ground after 0.5 s. Oil poured on water stays on top, and oil that begins beside water goes up. **Rubber is not right yet**, see below | `float` |
| 3. All weigh the same | they did not: every bit has the weight of its material. No test showed it | wood 9.38 kg, cork 3.75, ice 14.33, rubber 17.19, soil 23.4, sand 25.0, glass 39.1, granite 41.4, iron 123.0, copper 140.0. Granite with 2 m/s throws wood 34.5 cm and goes on 13.2; wood moves granite 0.17 cm | `push` |
| 4. The held piece falls out of the hand | nothing in the solver could hold one | wood, granite and iron stay within 0.12 mm of the hand for 3 s; carried 0.5 m in 1 s they are at most 0.1, 1.6 and 12.1 mm behind; let go, they fall 44.06 to 44.14 cm in 0.3 s (right: 44.15). A held granite block pushes wood ahead of it | `hold` |
| 5. Glass that falls flat stays whole | so it was, up to 1 m | **it cracks from about 0.36 m and falls into pieces from 0.625 m on, always from 1 m.** From 0.75 m: 179 to 221 of 512 bits cracked, 2 to 4 pieces. From 0.25 m it stays whole. Table and reasons below | `strength` |

**What the game still has to connect** stands at the top now ("What the others have to do"). The turn before ended with: 1 to 5 work in the solver and its tests, not in the game. Since then a hand of the session takes a loose piece of the world into the solver.
- Nobody can ask yet which piece is at a place and where its middle is: `probe` does not say it. The hand of the game needs it. Open, WS4.

**How water and a block meet now** (`shaders/matter/step.comp`, PASS 5). Beside a solid in one piece a liquid has a motion of its own, as another block has. It cannot go into the block, it is not held back along it, and a single drop that lies a little too near does not lift the block any more.
Two more things were changed for sinking: water beside a block that still moves is not made thicker any more (slow water is, on purpose, so that ponds come to rest; ice came from 20.6 to 23.7 cm deep with that), and water between a block and the ground can leave along the ground. Granite lay 8 cm above
the ground before; after that, and in a basin with more room beside it, it reaches the ground. Which of the two did more was not measured. Scenes without pieces calculate what they did: all nine known numbers are the same.
**Not right yet in floating:** (a) all three blocks that float lie 1 to 2 cm too deep, a third of a cell. (b) **Rubber (1100 kg/m³), only a tenth heavier than water, goes under and then hangs there** instead of going to the ground: the water does not close over a block that lies less than one bit under the
surface, and one cell of water above the ground carries what weighs only a little too much. Tried in a lab run with a block of 25 cm in 31 cm of water: 2500 kg/m³ lies on the ground after 0.6 s, 1500 after 2.7 s, 1350 is still on its way then, 1200 hangs 8 cm above the ground. (c) Loose grains did not sink either; they do now, see "Sand and gravel sink in water now". (d) Oil that lies exactly even below water stays there; in nature the smallest wave turns the two over.
(e) A pool that is only one cell (6 cm) wider than the block: the water cannot get past it, and the block sinks very slowly. Tried and thrown away: letting water pass freely at the edges of a block (then ice sinks), and taking only how full a node is as the limit (then water runs into the wood).

**Thick glass** (`law.glsl`, function `blow`; no bumps in the floor). A block that stops at once is pressed with density x speed of sound x speed, however thick it is, and a scratch in it is pulled apart by as much as presses on it (Kirsch). So glass of 44 MPa cracks from
44 MPa / (2500 kg/m³ x 5600 m/s) = 3.1 m/s, a fall of half a metre. `matter::resolve` calculates that speed from the numbers of the recipe; of the materials of the game only glass is brittle enough to get one. Every bit compares its motion with that of the step before, so a heavy load at rest does not
crack it (1 m of iron on it: 0). The cracks run along the blow, and there are more of them the harder it was (7th power of the stress, Weibull, ASTM E1300). Real runs, glass block of 25 cm, flat, 512 bits:

| Fall | 0.25 to 0.34 m | 0.375 | 0.5 | 0.625 | 0.75 | 1.0 | 1.5 | 2.0 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| bits cracked | 0 | 17 to 19 | 50 to 57 | 139 to 159 | 179 to 221 | 296 to 322 | 421 | 439 to 450 |
| pieces of 8 bits or more | 1 | 1 | 1 | 2 | 2 to 4; one drop of seven stayed in 1 | 4 to 6 | 6 | rubble |

Still not right: the first crack comes at 0.36 m and not at 0.50, because the lowest layers feel a little too much; between 0.36 and 0.6 m a crack does not run through the whole block; and the pieces stay beside each other, 1 to 3 cm apart, they do not jump.
Limits that are **tighter** now in `strength`, none is looser: glass flat from 0.75 m 128 to 384 cracked (before 0 to 512), from 2 m 256 to 512 (before 128 to 512); new: 0.5 m 16 to 128, 1 m 192 to 448 and at least 3 pieces.

**Found, not mended (old):** a block that lands on the top of a wall 6 cm wide sinks through it, down to the ground, without a crack: wood from 1 m lies with its middle at 13 cm, the 25 cm high wall inside it. So the rows "on an edge" of `strength` test a blow on a narrow top, but not that the block stays up there.

**Five steps in a tick instead of six: tried again, no.** This time with the right length of a step. Five of seven tests fail: rubber slides 0.20 m (textbook 0.24), a beam sags 10.7 cm instead of 8.6, iron on granite is not at rest after 4.5 s, glass on an edge from 0.75 m cracks too little,
and a pane of glass from 2 m stays whole. The calculated phone would need 1.39 to 1.69 ms (six steps, same code: 1.59 to 1.95; with this turn's changes 1.60 to 1.97, 9,664 bits fit). And five is odd: larger cells that take part in every second step would not fit in. So it stays at six. The owner took the figure of 1.60 to 1.97 ms as it is on 2026-12-24.

**New material: `cork`** (240 kg/m³; Gibson and Ashby, Cellular Solids): 25 materials now, number 0 stays empty.

**The turn before (2026-12-24, 05:03 to 06:00), first what WS6 asked for**

| What | How to use it | Real run |
| --- | --- | --- |
| **`grass`, `gravel`, `snow`**, each a material with its own number: 24 materials now | `matter::find(m, "grass")` gives the number. Ask by name; the numbers follow the files and may move when a mod adds something | gravel stands steeper than sand (spread 19.4 cm against 19.8, cones of 38 and 34 degrees). Turf holds together and burns from 280 °C on; it leaves soil. Snow keeps its shape, and melts into water |
| **Number 0 is no material any more** | 0 is air for the world (WS3 asked for this; granite had it before). Real materials begin at 1 | `materials` |
| **Water, ice and glass are `clear`, with real figures** | `ior` (1.335, 1.311, 1.5255), `roughness`, `absorption` at the eight wavelengths of WS6. `matter::lets_light(recipe)` answers with the same rule as WS6's `is_clear` | `clear` |
| **How see-through, for any object** | `matter::see_through(recipe, share, saturation)`: share 1 is crystal, 0.5 milky, 0 closed; saturation 1 is its full color, 0 colorless. For one object alone: `matter::recipe_new(m, recipe, name)` makes a number of its own, and a brush (`BrushKind.Turn`) gives it to the object. It keeps its shape and its cracks | red granite as crystal lets all of the red through 25 cm and 2 % of the blue. A lamp behind a granite block: 0.0 lux; the same block made see-through: 8.84 lux; no block at all: 8.84 |
| **`matter::sun_way(m, tick)`** | WS6 can call it and drop its own copy. Same rule | 33 numbers of WS6's own test, difference 0.0 |

**Found and mended on the way**

| Fault | Now |
| --- | --- |
| **Every solid board one bit thick (3 cm) flew apart in the air by itself**, iron at 15 m/s, within nine ticks. Old, not from the last turn; no test had anything so thin. One step holds less push across a layer without neighbours: an error grew by 1.55 with every step | whole after a second in the air, to the last digit; they lie at 1.57 to 1.62 cm (right 1.56). New test `thin`. In a layer that thin a solid pushes with 0.6 of its stiffness (`thinned` in `particle.glsl`), so a board of 3 cm bends more easily than it should |
| **Snow and ice could stay at 0 °C for ever.** Temperature is kept in steps of 1/256 K, and while something melts small heat was rounded away | it is rounded fairly, by chance from place and time, the same on every device. Snow that gets 170 K worth of heat ends as water of 279.4 K (by hand 279.2) |
| A heat brush did not pay for melting | it does |
| A brush that only changes the look made a block sink by 0.3 cm | 0.0 |

**Glass that falls flat: the floor with bumps does not help. My old result stays, and the bumps are not in the code.** Real runs, glass block of 25 cm, 512 bits:

| Floor | flat, 0.2 to 0.8 m | flat, 1 m | on an edge, 0.25 m (at most 51) | side effect |
| --- | --- | --- | --- | --- |
| flat, as before | 0 | 0 | 16 | |
| every fifth place stops it a step earlier | 0 | 0 | 16 | none |
| one place in 16, four times earlier | 0 | 0 | 16 | none |
| every fifth place, bumps of about 2 cm | 0 or 1 | 7 | 16 | blocks float 2.3 cm up; ice from 0.25 m cracks |
| one place in 16, bumps of about 1 cm | 0 | 3 | 24 | blocks float 1 cm up; ice from 0.25 m cracks |

Why: at 3.8 m/s a block moves 1.06 cm in one step. Real bumps, below a millimetre, are gone within a tenth of a step; bumps that are high enough to count lift everything. And a cube of 25 cm cannot bend over them.
**A pane does break now:** glass of 50 x 50 x 3 cm that falls flat holds from 0.75 m and breaks from 1 m (256 of 256 bits), granite from 1 m, ice from 0.75 m; a wood board holds from 3 m. That is where a flat fall breaks glass in a house.
Whether a solid cube of 39 kg that lands perfectly flat on perfectly flat stone must break from 0.75 m is open: by hand the blow is 26 to 52 MPa of pressure and about a quarter of that as pull to the sides, below the 45 MPa that glass bears.

**Landing.** Done and tested on 0.0.27, see the top. The tries on 0.0.24 and 0.0.26 before it are out of date.

**The exact numbers of the turn before** (03:00 to 05:02). All from real runs, unless it says "calculated".

| What | before | now | right would be |
| --- | --- | --- | --- |
| a block of 25 cm at rest: lowest bit above the ground | 1.57 to 1.61 cm | the same | 1.56: half the distance of two bits |
| a block on a block: distance between the two layers of bits | 9.1 cm, a slit of 6 cm | **3.08 to 3.16 cm**, five pairs; a tower of four wood blocks 3.03 to 3.10 | 3.1 |
| iron falls 6 cm on granite: both still after | 3.4 s | **2.2 s**; all other pairs 0.4 to 1.1 s | less than 2 s |
| rubber falls from 1 m and jumps back to | 22 cm | **56 cm**; the next jumps 31 and 17 cm | 50 to 60 (rebound resilience of rubber, ISO 4662) |
| stone from 5 m: half width of the rubble | 16 cm | **19.7 cm** | 20 to 23 |
| waves run up the beach to | x = 34.4 m | x = 34.4 m, 1.4 m farther along the sand than nature. **The owner decided on 2026-12-24: nature wins over the old 29.8 m, waves may reach 34 m, the swell stays 1.2 m high** | **33 m** (Hunt's formula: swell 1.2 m high, 20 m long, slope 1 in 5) |
| water left lying on the dry beach | 37 l, two or three drops right at the water's edge | the same | 0 |
| water left after the storm | 20,006 of 19,958 particles, +0.84 cm | the same | 19,958, 0 cm |
| the bay after the storm | all 19,698 asleep 15 s after the wind stops, 9 s after the last wave; 0.13 to 0.20 ms | the same | all |
| a ditch of 25 m³ | full after 4.0 s, 1,603 particles, bay +3 mm | the same | less than 2 s; 1,600; 0 |
| cracked bits of 512: glass from 2 m, flat and on an edge; wood from 3 m; wood from 15 m | 219, 208; 0; 422 | 204, 187; 0; 424 | glass breaks, wood breaks only from a great height |
| glass that falls perfectly flat from a table, 75 cm | 0 of 512 | **0 of 512: not solved.** On an edge 96 | it breaks |
| one light sensor, 32 sensors, ms per tick here | 0.20; 2.1 | the same code, not measured again | |
| about 15,550 particles at once, limit 1.5 ms (**calculated** for a phone, never measured) | 1.56 to 1.91 ms, worst tick 1.72 to 2.15; 10,082 fit | **1.60 to 1.96 ms, worst tick 1.77 to 2.21: a little dearer, not cheaper. 9,803 fit.** The new rules for solids cost 0.04 ms. Once solids have numbers of their own, six more waits come on top, 0.06 ms | 1.5 |
| `cost`, worst tick of the scene with 3,812 particles, limit 1.5 ms (calculated) | 0.914 ms | 0.929 ms | |
| full run of all matter tests | 28 of 28 green in one run, 540 s | **28 of 28 green in one run, 459 s** (`state` 104 s, `wake` 82 s; a single test is stopped after 120 s). After that run only the way changed in which the law knows rubber: `contracts`, `falls`, `hop`, `materials` and `reference` ran again with that, all green. The nine known numbers are the same on both graphics drivers | |

"Before" is the turn before this one (commit `439c929`), measured with the same tests. A stack of blocks now falls asleep as a whole: 5,120 of 5,120 bits, before 4,096.

**The two cuts for the phone, each tried by itself** (calculated, 15,550 particles; nothing of this is in the code):

| Cut | Gains | Particles that fit | What it breaks (real runs) |
| --- | --- | --- | --- |
| mirror copies only up to 1.5 cells from a wall, not 2 | 0.03 to 0.06 ms | 10,264 | the bay stands 5.6 cm too high after the storm; limit 2.5 |
| only up to 1 cell | 0.13 ms | 10,976 | waves only reach 31.1 m, 70 particles of the sea are missing, water leaks over a low edge (254 drops instead of 77) |
| five steps per tick, not six | 0.19 to 0.24 ms | 11,868 | water stays right. A step can only hold matter about a third softer then: iron trembles longer on granite, glass from 75 cm on an edge cracks less than it must, rubber slides 13 % too short, a beam sags 10.7 cm where a textbook says 8.6 |

So neither is worth its price as it is. **Five steps is the one that gains.** It needs solids that stay as stiff as now with a longer step. Steps per tick are one number now (`STEPS` in `layout.glsl` and `recipes.goose`), so it is quick to try again.

**Limits of tests that changed in this turn, and why.** All limits of nature are stricter now.

| Test | Old limit | New limit | Why, and the real figure |
| --- | --- | --- | --- |
| `stack`, distance of the layers | below 9.3 cm | 3.125 cm, 0.1 more or less | solved: that is the real figure |
| `stack`, iron on granite still | within 260 ticks | within 140 (now 130) | real: within 2 s, 120 ticks |
| `falls`, rubber from 1 m | jumps higher than 20 cm | 50 to 60 cm, with the rubber of the game | real: 50 to 60 |
| `falls`, crushed stone spreads | at least 0.15 m | at least 0.18 m (now 0.197) | real: 0.20 to 0.23 |
| `materials`, the number `flow` | 0 to 1 | the same for liquids; -2.6 to 4 for solids | no limit of nature: the number got a second meaning, how a solid springs |
| `sea`, run-up | 31.5 to 34.7 m | the same | the test now names the real figure, 33 m, where it comes from, and the owner's decision |

- **Done:** the whole solver, the sea (piece a), rest (piece b), 25 base materials, 34 tests (table below). The nine known numbers are new
  and equal on lavapipe and SwiftShader (run again after the last change of a result). Heat 60 times faster is `heat_speed` in WS8's `mods/agon.base/rules/world.json`; there is only one
  `world` item now. `matter::reload` reads it, and the materials, as soon as WS2's data layer is in the base; until then the same values stand in `matter::Rules`
- **Rest: matter that does not move costs nothing** (`shaders/matter/rest.glsl`, `rest.comp`; how it works: `docs/plans/ws4-sea-and-rest.md` §2).
  Real ms on this machine, not a phone's. Measured again in the last full run, after the image cut and with the new sand:

  | Scene | Before: ms per tick | After: ms per tick | Particles skipped |
  | --- | --- | --- | --- |
  | still life: water, sand, stone, rubber; cells of 6 cm | 41 | 0.15 | 11,456 of 11,456, from 1.4 s on |
  | the calm bay, cells of 50 cm | 18 | 0.15 | all, from 2.2 s on |
  | the bay in a storm | 19 to 23 | the same | none: all of it really moves |
  | the bay 15 s after the storm | 20 to 24 | **0.14 to 0.20** | **19,698 of 19,698** (until 2026-12-24 only 13 of 19,624) |

- **The sea in real runs** (bay of 40 m, cells of 50 cm, about 20,000 particles):
  - **the friction of the beach is real now** (2026-12-24, third turn): `bed_of` in `src/matter/recipes.goose`. The ground of the bay is sand of 1 mm. Manning's and Strickler's rule says how much of its speed water
    loses, from the size of the grains and the depth of the water; it works in every direction. The old rule (0.08, only uphill) is gone. The rule is written down from memory, without a book at hand
  - three corrections for faults of the grid stay, and are not nature: `CLINGS` and `STILLS` (slow water calms down), `CLOSES` (a slow drop closes the gap to the ground)
  - waves now run up to x = 34.4 m. **The "slosh" after the storm was no slosh:** it is the last wave of the storm. It enters at tick 470 and needs six seconds across the bay. With a storm that never ends it reaches
    the same place. The old test stopped looking before it arrived
  - after nine seconds of storm the surface stands at +0.84 cm, 20,006 particles for 19,958, and everything sleeps. 37 l stay on dry land, right at the water's edge. Thin water no longer piles up a false height: `follow` in
    `step.comp` PASS 3. **How** all of it works: `docs/plans/ws4-sea-and-rest.md` section 3
  - a ditch of 5 x 2 x 2.5 m dug into the cliff is full after 4.0 s and holds 1,603 particles (right: 1,600); the bay ends 0.3 cm above the sea's line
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
    strongest; light has no color; a lamp gives no heat; nearer than its `reach` a sensor sees nothing; a direction is 22 degrees wide.
  - **Light sensors take turns** (2026-12-24, third turn). One is calculated per tick (two from 33 sensors on, never more than four), each every 16 ticks (0.27 s), 32 sensors every 32 ticks. One sensor costs 0.20 ms per tick in the mean
    instead of 4.1, eight cost 1.10 instead of 15.6, 32 cost 2.1 instead of 57 (8,192 sleeping particles, six lamps, this machine, one thread). The tick that calculates one costs 2 to 4.5 ms. If everything rests and sun and
    lamps stay the same, sensors cost about 0.1 ms. Phone, calculated, not measured, within a factor of 2: about 0.5 ms for one calculation at 15,550 particles. **A new light sensor has no reading until its first turn.** Changes in
    matter or ground are noticed at a sensor's next turn. Every sensor now sees light that comes back from surfaces, before only the first 128
  - **For WS6:** `matter::sun_way(m, tick)` says where the sun stands (from `day_length` and `day_start` in `world.json`; highest at 60 degrees). The picture should ask there, or shadow and sensor disagree.
    New tag `clear` for glass, water and ice in our material files: light goes through
- **Solids no longer hop higher with each landing, and none of them cracks from 6 cm** (2026-12-24, second turn; new test `hop`, written before the mend; it failed on the old solver). A block of 25 cm falls
  6.25 cm. Its middle over the ground at the top of each hop, in cm (it starts at 18.75; lying flat would be 12.5):

  | | hops of iron | higher than the one before | lies still from | cracked of 512: iron, copper / rubber / ember / glass / wood / granite / ice |
  | --- | --- | --- | --- | --- |
  | before | 17.2, 17.2, 17.8, 18.6, 20.0, 21.9, 24.0, 25.9, 27.0 | 7 of 9 | never | 0 / 41 / 48 / 36 / 106 / 103 / 194 |
  | second turn | 16.3, 15.4, 15.0, 14.8, 14.6, 14.6, 14.5 … | none | tick 86, 1.4 s (limit: 120 ticks) | 0 for all eight |
  | **now** | every hop lower than the last, middle at rest 12.2 to 12.5 | **none** | **tick 29 to 32, 0.5 s** | **0 for all eight** |

  - **The cause:** the mirror images of a solid behind the ground pushed and pulled in turn while the block rang, and gave a little more than they took. It was not the metal: even a soft, purely elastic block gained height
  - **The mend** (`step.comp` PASS 2, `particle.glsl`): solids in one piece have no images any more. The nodes of the grid that lie in the ground stop them: such a node never moves deeper. That can only take motion away.
    The ground counts as full there, or buried wood would get air from below (`fire` found that)
  - **Cracks:** a little growth of up to 5 % no longer weakens a solid (`law_keep`): when a corner lands, the grid lets the layer above it seem 4 % larger, though it is pressed. Granite cracks from 0.0003 on (before
    0.0002), ice from 0.0004 (0.0003). From higher up they still break: stone from 1 m 150 of 512 (before 318), from 5 m 432 (488). Iron, copper: 0 from 6 cm, 1 m, 5 m
  - **Blocks lie on the ground, not above it** (third turn; test `hop`). Before, a node of the grid in the ground stopped a block as soon as it touched the block's first cell, up to 3 cm too early. Now each such node knows how near the nearest
    bit of the block is (`nearness` in `particle.glsl`), and lets the block sink just so far that its surface touches. The surface lies half the distance of two bits, 1.56 cm, in front of the outermost ones (`REST`). So the gap comes from
    the spacing of the bits, and nothing is added by hand. Lowest bit: 1.57 to 1.61 cm, on ground at four heights in its cell
  - **Friction on the ground is each material's own, and now it is the textbook's** (test `slide`): it acts in those nodes, at most as strong as what the ground really carries there. Pushed at 2 m/s:

    | | iron | glass | wood | rubber | ice | granite |
    | --- | --- | --- | --- | --- | --- | --- |
    | slides, cm | 35.2 | 35.2 | 43.8 | 23.3 | 234 | 13.6: it tips over |
    | textbook | 35.3 | 35.3 | 43.7 | 24.3 | 233 | 20.4 |

  - **Strength from real numbers** (third turn; new test `strength`). A solid breaks where it has flaws: the stress at a flaw is up to three times the stress around it, less the tougher the material is (`peak` in `recipes.goose`; Kirsch,
    Hillerborg). Glass has the strength of real window glass (45 MPa at 70 GPa), wood the one along its fibre and 0.82 less across. Cracked bits of 512:

    | falls from | 0.25 m | 0.75 m | 1 m | 2 m | 3 m | 5 m | 15 m |
    | --- | --- | --- | --- | --- | --- | --- | --- |
    | glass, flat / on the edge of a stone | 0 / 16 | 0 / 96 | | 219 / 208 | | | |
    | wood, flat / on an edge | | | 0 / 0 | | 0 / 0 | | 422 / 366 |
    | granite, flat / on an edge | – / 0 | | 100 / 108 | | | 412 / – | |
    | ice, flat | 0 | | 128 | | | | |
    | iron, on an edge | | | | | | 0 | |

  - **A block on a block** (`step.comp`, PASS 5). Two blocks shared the motion of the grid's nodes between them, so the upper one stopped a cell too early. Now every solid that is poured in one go is a piece with a number of its own.
    Where two pieces reach one node, each gets a motion of its own there; they push each other only when their outermost bits touch, and rub on each other with the smaller friction of the two. While no solid has a number, all this is left out
  - **Stiff solids come to rest, rubber springs back** (`law.glsl`, `springs`). A step can only hold iron or stone that is thousands of times softer than real, so a block swung on another like on a mattress. In nature that is over within
    a hundredth of a second. So what is softer here than in nature loses part of its push while it springs back. Rubber really is that soft and gives back more than half; bits and grid lost that, so it pushes harder while it springs back. What
    stretches to more than twice its length without a crack counts as rubber. Rubber tears at five times its length now, as in nature (it was 1.2)
  - **Rubble slumps.** Broken bits were never counted as broken: their damage is kept as 0.99999 at most, and the law asked for 1. So crushed stone held together like a block
  - **Still wrong:** (1) Glass that falls **perfectly flat** from a table stays whole; on an edge it breaks. Tried: no help from pressure where it touches the ground (Hertz). The flat fall still cracked nothing, but a knock on an edge from
    25 cm cracked 89 to 208 of 512 bits where at most 51 are right: not taken. In nature no floor is flat and no block lands flat: the next try is a floor with small bumps. (2) Iron on granite needs 2.2 s, 0.2 too long. (3) Rubber jumps right from 1 m, but too low from
    6 cm: 2.2 cm instead of 3.4. On another block, not on the ground, its jump was not measured. (4) Granite tips over when pushed, instead of sliding. (5) A block that falls 3 cm with 3 of its 8 rows over an edge slides off: blocks are softer than real ones.
    (6) The broken pieces of one block keep one number, so among themselves they still lie a little too far apart. Two pieces that melt together do not weld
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
- **All 31 tests run in one go** (`python3 scripts/test.py --show matter`), no special cases. `cost` is in it too: its small scene was cut
  on purpose from 4,000 to 3,812 particles; its worst tick is 0.914 ms, limit 1.5. This number is counted work, not a stopwatch: a busy machine cannot change it
- **`water` measured wrongly:** it took the mean of the highest drop of every column, so a few drops that lay on the rim, 40 cm higher, lifted "the surface". Now the
  column in the middle counts, and the right height follows from the water that is really left in the basin (31.6 cm; it stands at 33.7). The limit is 2.5 cm now, it was 2:
  drops lie 3.1 cm apart, so a surface cannot be measured finer than that
- **Every matter test closes the graphics chip at its end** (`gfx_close`). `rules` once failed in a full run although all its numbers were right: it was so short that a shader was still being
  compiled in the background when the program ended

**What will show once water is drawn.** The two big flaws of the last turn, squashed drops at the ground and a bay that never rests, are gone. What is left:

| Flaw | Will it show? |
| --- | --- |
| **Waves run far up the beach:** to x = 34.4 m, 1.4 m farther than Hunt's formula says for this swell | **Yes, and it looks right:** waves of 1.2 m on a smooth, flat beach do that. Decided by the owner: they may reach 34 m |
| **Two or three drops stay at the water's edge,** 37 l (before 243 l, up to 1.1 m above it) | **Hardly** |
| **A narrow channel behind a step fills too slowly.** The ditch takes 4 s where nature needs less than 2 | **A little:** it looks lazy, not wrong. Near the player cells are finer, and there it is better |
| **Water spills over a low edge too slowly:** 77 drops in 4 s, 202 with the older solver; it stands at 35.8 cm behind an edge of 31 (35.1 before) | **A little:** a full basin stands a finger above its rim |
| The bay sinks up to 29 cm for some seconds while a large ditch fills | **Yes, for some seconds,** as a dip near the ditch. In nature there is one too, but smaller |
| **A block on a block** lies on it now. Under a block that lies across two others 2.7 to 2.95 cm instead of 3.1 | **No** |
| A glass cube that lands perfectly flat from a table stays whole. A pane breaks from 1 m | **A little** |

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

**Next:** the numbered list at the top of this page.

**Commands**

```
git fetch https://github.com/worldshapergame/agon freebuff/c1ef8826e8a8e14ed3423a11 && git merge FETCH_HEAD
python3 scripts/test.py --show matter/rest matter/sea matter/water                      # 40 to 60 s each
python3 scripts/test.py --show matter                                                   # all of matter: 34 tests, 7 to 12 minutes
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
| `wake` | an eye that moves along two sizes of cells; a wave into a sleeping bay | cells change their size and sleep again, 0 units of mass lost; the wave needs 89 ticks to the cliff, 94 if nothing may rest, 0.59 and 0.62 m high | 44 |
| `materials` | the 25 materials; number 0 is empty; reload; one block of each | see piece 4 | |
| `cloth` | cloth on two corners, ropes with 4 and 527 kg, iron thrown at a cloth; cloth and rope come to rest, iron wakes them, a twin world that may not rest | hangs, holds, tears; everything rests from 4 s on; no hash differs | 12.8, at rest 0.38 |
| `probe` | what `probe` says about falling sand, deep water, a warm stone, ground, matter at rest; again in another order and from a saved world | −4.406 m/s (right −4.4145), 8,132 Pa at 90 cm, 398.2 K; 25,704 cells the same | |
| `light` | sensors in the open, below a plate, in a pit, in a cave with a glowing stone; morning, noon, night; lamps in the open and in closed rooms, walls in the sun; saved and read; another order; 1, 8 and 32 sensors by the clock | noon 115,395 lux, night 0; glow 236 and 246 lux by hand 230 to 370; the same to the last bit; each sensor gets its turn | one sensor 0.20, 32 sensors 2.1 |
| `metal` | blocks of iron, copper, rubber, stone from 6 cm, 1 m, 5 m | iron, copper, rubber 0 of 512 cracked; stone cracks from 1 m on | |
| `hop` | blocks of eight solids fall 6 cm, iron also on ground at three other heights | no hop higher than the last; lowest bit at 1.57 to 1.61 cm (right 1.56); all still from tick 21 to 36; 0 cracked | |
| `stack` | a block falls on a block, four pairs; one pair that starts in contact | 3.08 to 3.16 cm between the layers (right 3.125); still after 0.4 to 1.1 s, iron on granite 2.2 s; 0 cracked | |
| `slide` | six solids pushed along the ground at 2 m/s | iron 35.2 cm (textbook 35.3), ice 2.34 m (2.33); granite tips | |
| `strength` | glass, wood, granite, ice, iron from 0.25 to 15 m, flat and on an edge; into how many pieces glass falls | table above | |
| `push` (new) | seven pairs of blocks side by side, the first comes with 2 m/s; what a block of ten solids weighs | table at the top | |
| `float` (new) | cork, wood, ice, rubber, granite, iron let go on water; oil on water and beside it | table at the top | |
| `hold` (new) | wood, granite, iron in a hand for 3 s, carried, let go; a held block pushes another; saved while held | table at the top | |
| `thin` (new) | boards one bit thick of seven materials, a second in the air; glass, wood, granite, ice, iron flat from 5 cm to 3 m | nothing happens in the air; glass and granite whole from 0.25 m, in pieces from 2 m; wood whole from 3 m | |
| `land` (new) | snow in a basin gets heat from a brush; turf on a glowing stone; heaps of gravel and sand | all 512 bits of snow are water, mass exact, 279.4 K (by hand 279.2), 8.0 cm deep (right 7.5); 59 bits of turf are soil after 15 s; gravel steeper than sand | |
| `clear` (new) | the sun of WS6; see-through granite, iron, wood, rubber, snow; a lamp behind a block before and after | see the first table | |
| `drop` | a few drops of water on a slope of 1 in 5, at a wall, between two | they run down, none ever climbs, none gets stuck | |
| `brush` | all seven brushes | see piece 4 | |
| `state` | saved and read in six scenes, one of them a cloth | every tick equal; 40 of 40 damaged files refused | |
| `feel` | sensors and events | see piece 4 | |
| `rules` | one number for all of heat: a glowing stone cools for 8 ticks at `heat_speed` 6, 60, 120 | 0.40, 3.93, 7.79 K. The file `world.json` was not read: the data layer is a stand-in | |
| `sea` | bay with beach and cliff: calm, storm of 1.2 m waves, calm | waves run up to x = 34.4 m (Hunt: about 33); 20,006 of 19,958 particles after it, all asleep; 37 l on dry land; account exact | 24 |
| `hole` | a ditch dug into the cliff | full after 4.0 s, 1,603 particles (right: 1,600); the sea gave them | 26 |
| `fire` | 10 s: wood beside glowing stone; without heat; buried in sand; without fuel | 64 bits of char and still spreading; none; at most 70 of 512 hot enough to burn, 22 at the end and falling, no char; none | 30 |
| `wet` | burning boards, water after 2.5 s, dry twin; water on hot stone | 8 new char under water, 104 without; the wood cools by 248 K in 5 s, dry it gets 366 K hotter; water never above 373.5 K, leaves as steam | 44 |
| `solids` | 9 beams | elastic sags 8.06 cm (textbook 8.62) and goes back; yielding stays bent 3.7 cm; brittle breaks at the root; along the fibre holds, across breaks; tires after 0.9 s; half molten bends almost twice as far | 42 |
| `sand` | a cube and a tower of sand in the open, 11 s | heaps 330 and 228 mm wide (perfect cones: 269 and 222); everything rests from 7.8 s on | 14 |
| `falls` | stone 6 cm and 5 m, rubber 1 m, sand | whole from 6 cm; shatters from 5 m, the rubble 0.197 m wide (right 0.20 to 0.23); rubber jumps back to 56 cm (real 50 to 60); heap | 39 |
| `sizes` | the same wave with cells from 4 mm to 1 m; two sizes side by side | same time in units of its fall (1.14 to 1.32); no unit of mass lost | |
| `budget` | 48,384 particles poured in, limit 4,000 | settles at 4,695 larger ones, 59 % of the allowed work, 0 units of mass lost | 28 |
| `cost` | everything at once, 15,578 particles / 3,812 particles | see below | 52 to 71 / 16 to 33; eight ticks sent together 14 to 26 |

**The same numbers everywhere.** All nine hashes, the newest of 2026-12-24 too (run again after the last change), are equal on two graphics drivers that share no code for this: lavapipe (LLVM)
and SwiftShader (Subzero), both on x86-64. The numbers before the sea were also equal when lavapipe had to do without wide registers and without fused
multiply-add (`LP_NATIVE_VECTOR_WIDTH=128`, processor features down to SSE2): four numbers at a time, as on a phone's processor.
Not proven yet: an ARM processor, a real phone chip.

| Scene | after 1 tick | 10 ticks | 40 ticks |
| --- | --- | --- | --- |
| 0 water, rubber, sand | `67a6be429aff05b7` | `75bef76b81c2075a` | `431812c8839a51e5` |
| 1 fire, steam, beam | `1f89354e01d3f52d` | `4569a4a86ba4469f` | `64aef7d148180cb8` |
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
| water alone | 8,192 | 1.04 to 1.22 | 1.06 to 1.24 |
| fire alone | 2,034 | 0.47 to 0.53 | 0.54 to 0.64 |
| solids alone | 4,304 | 0.61 to 0.71 | 0.62 to 0.73 |
| all at once | 15,585 | 1.60 to 1.97 | 1.77 to 2.23 |
| all at once, smaller | 3,818 | 0.69 to 0.80 | 0.77 to 0.932 |

So this many surely fit into 1.5 ms: 9,664 of all kinds at once, 10,507 of water, 11,978 of solids, 7,089 with fire (the turn before: 9,794 of all kinds). Constants for each step of a particle, from Arm's compiler:
28.4 to 49.1 cycles, with 216 bytes in slow memory; the first step of a tick, with heat, 37.7 to 64.5 (284 bytes). That is 1 % more than the turn before: every bit now looks whether it lies beside a piece and whether it is brittle. A bit of glass needs up to 2.8 cycles more
(4.4 in the first step), because it looks for blows; there is no glass in the scene. The nodes where two solids, or a solid and water, touch are not in it: the scene has no solids with numbers. How much they cost on a phone is not calculated.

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
  nothing by that. Light sensors read `Sensing.Light`, in 1/256 lux; each gets a new value every 16 to 32 ticks, and a new sensor has none until its first turn
- **WS6:** `grass`, `gravel`, `snow`, `clear`, `see_through` and `sun_way` are ready, see the first table of this page. After WS4 has landed, `render::sun_of_day` can become `matter::sun_way(m, m.now)`
- **WS3:** number 0 is empty, as you asked. `grass`, `gravel` and `snow` have the names of your covers
- **WS1:** `src/main/check.goose` needs `docs/status/ws4-check.patch` when WS4 lands: `stuff.gravity` is one of the rules now. The patch still fits version 0.0.24
- **WS6:** solids made of particles lie on the ground and on each other without a gap, if the surface is drawn 1.56 cm (a quarter of a cell) in front of the outermost bits. The note about a slit of 6 cm between two blocks is void
- **Whoever joins world and matter:** `rules/world.json` says `"sea_level": "0 m"` and means the water level of the terrain. `matter::Rules` takes it as a height in the world. Somebody has to convert it
- **WS2:** `reload` asks the data layer for `matter` and for `rules/world`
- **WS7, WS8:** what every number of a `Brush` means stands at the top of `src/matter/brushes.goose`. Motion is in 1/16384 m/s, `recipe` 0 in `Take` means everything. `write` ends within one frame when it is asked
  again and again. `hash` answers "0, there" for a tick without matter
- **WS8:** `mods/agon.base/matter/*.json` uses `like`, units in text, and `"burns_to": [["ember", 0.25], ["smoke", 0.75]]` (recipe, share)

## What the documents say differently

- ARCHITECTURE §4.7: borders between sizes by mirror images do not keep the pressure; shares of both grids do (plan §2)
- ARCHITECTURE §4.7, table: level 2 needs 3 steps per tick, not 2
- `ws4-solver-prototype.md`: cutting decimals off loses 2 % of all motion per second; rounding does not
