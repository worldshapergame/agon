# WS3 — World & Infinite Distance ("Architect") — status

## Handover (read this first)

Updated: 2026-12-24 14:58 UTC. **In the base as v0.0.30, commit `79fefe0`, landed at 14:11 on the owner's word: 151 tests, all passed, 1129 s.** The next landing again only on their word.
**The APK, checked from outside without a login:** [Agon-v0.0.30.apk](https://github.com/worldshapergame/agon/raw/79fefe06414fa22ec8ef1b37727afd4ff0ee40e2/Agon-v0.0.30.apk), 10,977,562 bytes, sha256 `c4e07e18f6df0341e56d356544d0938a389f43fa10f9229a26881eed0f7a9b8d`, 53 documents inside.

**The landed files on the virtual phone** (Android 11, 1280 x 2772, one processor core, the chip is a program; a new player each time, a random world each time; four starts each after warming up; no time limit set, so nothing could be "lost" here; the longest piece is what counts):

| Seconds after *Start* | v0.0.29 | v0.0.30 |
| --- | --- | --- |
| first real picture begins | 72.1, 60.6, 65.8, 67.8 | 42.9, 35.2, 64.5, 45.7 |
| of it: wait after the rough view | 41.8, 40.3, 41.8, 45.4 | 21.1, 17.0, 26.4, 28.9 |
| longest piece of work, by then or soon after | 1.07, **3.57**, 0.88, 1.25 (all `pages`) | 0.94 (`pages`), 0.76 (`primary`), 0.97 (`bounce`), 0.41 (`pages`) |

- **The promise "0.66 s or less" was too good.** It came from four fixed worlds with a test copy. In random worlds the landed file reached 0.97 s, and 1.02 s in two more starts (one of them sideways). The pieces named before picture 1 were 0.49 s or less; the longer ones came with the pictures after it.
  The log names a new longest piece only when it is a quarter and 50 ms longer than the last one named, so the true longest can be up to about 1.3 s for v0.0.30 (and 4.5 s for v0.0.29). Still under the 2 s of the Adreno's driver.
- **The very first starts on a new virtual phone do not count:** 13.5 s and 2.67 s were seen there. Its driver makes its own code when a shader is used for the first time. A real phone's driver does that differently; whether a first start there has such a piece is not known.
- The times are longer than in older tables, because the landed app is made for ARM and this phone has to translate it.
- **Held sideways** (one start): picture 1 after 56.5 s, longest piece 1.02 s, the land is complete up to both edges (`images/79fefe0-20261224-1439-v0.0.30-phone-android11-sideways.png`).
- **Updating** over v0.0.29 works: *Continue* opens the same world at the same place (looked at before and after).
- **A quick turn is still untested.** Tried three times; in the last try a picture before and one after showed that the view had not turned, because the phone had gone back to upright and the finger was outside of its screen. The two tries before had no picture from before, so they prove nothing.

A first try at 11:49 stopped at `mods/whole`, which fails by chance ("For WS2" below). The whole suite, run afterwards, found one fault of ours, `render/door`, now repaired: the bare ground of a world without a landscape was grey instead of dark, because a material name without a number gets 4094 on this branch, not 0. Now only real landscapes do that; in the game every material has its number.
`render/door` now: light 0.991, 95 of 100 squares under 12.1 % off (v0.0.29: 0.991 and 12.05; before the repair 1.043 and 24.0; allowed 0.98 to 1.02 and 13). **Lesson: the world tests alone are not enough before a landing, `render` draws our world too.**

**For WS2: `tests/mods/whole_test.py` fails by chance in about 1 of 13 runs.** Every run plays in a random world. Line 38 measures at a fixed place, 500 m high, and in some worlds a mountain is higher there. Then "before" is negative and the check in line 230 fails.
Measured with v0.0.29 and with this branch, the same lines from both: world 927596 (the one of the failed landing) gives -1.0736027 m, the exact number in the log. Of 5,000 random worlds 391 have rock at 500 m, 48 at 700 m, none at 1,000, 2,000 or 3,000 m.
The cure, line 38: `fn place() -> agon::Pos {{ return agon::pos(100.0, 2000.0, 100.0); }}`. Tried in a copy of v0.0.29: "distance to the surface 1537.9231 -2.0 1537.9231", all 21 checks passed.
A second, smaller thing: in a new folder, where the software driver has not stored any shaders yet, the same test stopped 2 of 2 times later on, "waited in vain" (lines 271 and 264), because one picture took up to 16.6 s while a shader was made. The third run passed. That was v0.0.29 without this branch.

**For the owner, still untested:** a quick turn in the first moment after the start (the first look is narrower now, so the land at the sides can be coarse for a moment), and all of this on a real phone. Sideways is tested now, on the virtual phone.
**For WS8, not urgent:** a new game always looks to -z. Of 1,000 random worlds 93 have rock nearer than 5 m straight ahead (12 nearer than 2 m), and the picture then shows nothing but rock; 67 of the 93 are free for more than 30 m to the back or to a side. `ground` in `src/session/session.goose` could also choose the way to look. Seen on the phone: the fourth picture in `images/79fefe0-20261224-1422-v0.0.30-phone-android11-five-random-worlds.png`.
**For WS6, still open:** the longest pieces are `primary` (up to 1.02 s) and `bounce` (0.97 s) now, on the slow virtual phone. Not urgent; how to cut it is in "For WS6: exact lines".

**What came with it:** the first look at the land counts its work on the chip and makes only what the picture needs (v0.0.29 could still lose the chip there: "The newest version of WS6 in four worlds"); the land comes back after a crash of the driver; pieces are saved; falling, carrying and copying of pieces, which wait for WS8.
**Tests before the landing:** the whole suite without landing, on `2440898` with v0.0.29 in it, 12:45 to 13:15: **151 tests, all passed**, 1754 s (669 s of them compiling; `render/door` and `mods/whole` too).
**The search app for the real phone** has left the branch; it can still be had at the link in "One APK that searches by itself".

**What kills the Adreno 810** is still not proven. The first real picture went to the chip as one piece of work; on the slow virtual phone that takes 2.0 to 8.3 s, by world, and the Adreno's driver ends a piece after 2 s. Only a run on the real phone decides.
**Next for WS3:** the usual work after the first look in pieces that hold in every world (`pages` reached 0.94 and 1.01 s there), and a quick turn in the first moment (`input swipe` from x > 45 % of the *current* width; check with a picture before). **For WS6:** `primary` in strips.
`LAND = true` alone in the base does not draw the land: dropped ("The phone", point 8).
Still open on WS6's branch (step 4 of the material list): water stays as hard as stone for a body, because nobody calls `world::liquid_recipes`. That stops no test.

- **Where:** chat `9ccea6b51ed630d667724fb5`, folder `/workspace/chats/9ccea6b51ed630d667724fb5`, branch
  `freebuff/9ccea6b51ed630d667724fb5` (goes on from `freebuff/a05539d6d8dbb2437e6d64ad`). `freebuff git push <branch>` brings it to GitHub.

**Done**

- **The exact world (steps 1 and 2, without Grab)** on both halves: landscape, all shapes, Add, Remove, Paint, Flatten, strokes, levels, any
  number of edits in one place. The index (100,000 edits: 4.3 µs for a new one, 6.3 µs for a question, 44 MB). Processor and chip give the
  same: `halves` and `halves_edits` 0 of 93,000 places differ. `distance`, `raycast`, `ray_from`, `sdf`, `connected`, `at_level` on the processor.
- **The far view (step 3, pages)** from 1.7 m to 20 km above the ground, looked at beside exact pictures: shapes and materials match.
- **Rays are cheap enough by count.** At the phone's size (1200 x 540), by Arm's compiler for the Mali-G715 with 7 cores, eye and sun together:
  1.7 m **2.8 ms**, 60 m **3.3 ms**, 300 m 3.1, 2 km 3.1, 20 km 2.1. docs/PLAN.md §5 allows 2.3 to 3.4 ms, 4.5 with cache misses. How: plates (a
  page says between which two planes its surface lies), coarse pages first, one ray to the sun for 8 x 8 pixels, dust that says where and how
  small the small edits are, nothing is looked for above the highest place. **Counts, not measurements: no phone has been tried.**
- **Building:** what is added or removed is right in the very next frame, from 40 cm to 900 m away. Before, small things in open air came 2 to 3
  frames late, and one small ball made thousands of pages that nobody needed (now 65 to 200).
- **No holes** while running, turning fast, flying at 320 m/s, rising to 200 km in 25 frames, or in the first frame after a jump of up to 1,000,000 km.
- **Clear matter (water, glass, ice):** rays go through it and find what is in it and behind it, from things of 2 cm to lakes of 2 km: 0 of 34,560
  rays wrong. It costs nothing where there is none. How to use it: `ws3-pages.md` §4; an example: `shaders/world/check/clear.comp`. Two flaws the
  new test found on the way are gone: a ray that nearly touched ice saw thin sheets of it, and a brick could belong to two pages when bricks ran short.
- **Sharp while moving:** at the phone's size and limits a picture on the way is nearly the one after standing still (0.04 to 1.4 of 255 apart; the
  most at 320 m/s; turning fast, up to 7 % of the pixels are two or more levels coarser for a moment). Cells stay about two pixels wide. Lists: 2,048 instead of 4,096 (8 MB less); if they ever run short, cells get wider as with bricks.
- **Together with the others:** the world is in the common base on GitHub. `freebuff-base` = Agon v0.0.22 (325ba99), landed on 2026-12-24 at 04:08: 91 of 91 tests passed in 817 s, the APK was built (not started on a phone). In it: loose pieces (put down, turned, moved, solid, seen) and
  the cure for slits in thin doors. **In the base since v0.0.30:** saving, falling, Flatten on pieces, land without a number (grey, not air), the same material on both halves from very far. **Do not land before the owner says so.** Then: `python3 scripts/land.py -m "World: pieces are saved and fall"`, started with
  `setsid nohup`, because a background command of the chat is ended after 30 minutes. This branch changes nothing outside the folders of WS3 any more.
- **The 27 tests that the stopped landing skipped: all run on 2026-12-24, 04:28 to 04:43, all right now.** 26 were right at once: `halves index liquid live look memory moved pages pages_edits pieces preview rays rays_edits regions room saved sharp sharp_balls sharp_fly sharp_high smooth strokes sure thin truth view`.
  **`halves_edits` was wrong:** 16 of 21,440 places had another material on the processor (0, air) than on the chip (4094), 32 km deep in the ground, the shape was the same. The cause is old and also in the base: from cells of 262 km on, a place in the noise that frays the borders of materials
  does not fit into 32 bits (`column` in `terrain.goose`, `w_column` in `terrain.glsl`), and every device makes something else of such a number. It is left out now from cells of 128 km on. Now 0 of 105,088 places differ. After the cure run again: `again falls flush halves halves_edits look moved pages pages_edits preview regions saved strokes truth view`.
- **The tests of the other packages did not run on this branch with the base v0.0.26 in it**; a landing runs them all.
- **How long a landing takes:** 430 s for the tests when it is quiet, 15 minutes and more when the host takes half of the computing time (`vmstat 2 3`, last column). Do nothing heavy beside it. Close to the limit of 120 s then: `net/mods`, `net/land`, `net/pieces`, `world/again`, `world/pages_edits` (115 s on a busy computer), `world/rays_edits` (125 s), `world/live`, `world/rays`. Since v0.0.23 tests may take 300 s.
- **Pieces: put down, saved, falling** (`src/world/piece.goose`, `region.goose`, `fall.goose`; plan and numbers: `ws3-pieces.md` §5 and §7). `add_piece`, `set_piece`, `remove_piece`, `piece` work, edits with `on` are solid and seen.
  - **Saved** (`world/again`: real session, real world, real file): build a door with a cat flap, a knob and a painted line, close, open again: it is there, ajar as it stood, same number of the world, same matter at 20,000 places,
    a body stops at the same place, and undo still brings it back. Files from before are still read; 557 bytes, each cut off there or damaged: never half read.
  - **Falling** (`world/falls`): a loose piece that nothing holds drops, tips over, rolls and rests. A door that leans by 10 degrees falls flat and rests on its knob, a ball rolls down a slope and stops after about 13 m, two crates
    stand on each other and fall when their shelf goes, a wheel falls against the door, a pinned door stays. Never deeper than 0.1 mm in anything. Three worlds, one of them written and read in the middle of the fall: 900 ticks, the same bits.
    0.13 ms per tick for five moving things here, 0.9 ms when the host is busy, nothing when they sleep; no phone tried. **It lives in `src/world/fall.goose` because `src/solid` (WS5) is empty. In the game nothing falls yet: `run_tick` has to call it, and that is a file of WS8 (request below).**
  - **Not yet:** pieces do not push each other or matter, nothing floats, all weigh the same, a thin post can poke through a large face between its marks (up to 50 cm apart on a door), the pages around a moving
    piece are made anew in every tick, `detach`.
  - **Carried** (`Hand` in `fall`, test `world/hands`): a crate follows a hand, hangs from it, leans against a wall when the hand is behind it, and falls when it is let go. A board lies level in two hands. Three worlds: the same bits. The rule `strength` counts nothing yet: all pieces weigh the same.
  - **Copied** (`copy.goose`, tests `world/copies`, `world/again`): a piece as bytes and back, for copying and for `.agonpiece` files. The door is 142 bytes; the copy has the same bits at 36,000 places; host and guest agree; undo doubles nothing.
- **`Flatten` on turned and resized pieces** reaches as far as it should (`works_in` in `shape.goose`, the same number on both halves): `world/moved` with ten Flatten brushes of all shapes in each of 12 things: 532 places near a surface, at most
  1.0 mm beside it; `halves_edits`: 0 of 52,544 places differ.
- **No slits in thin doors any more** (`trace.glsl`, test `world/thin`). Looking at the first picture of a turned door showed it: from near, 802 of 7,344 rays went through a door 8 cm thick, also in the versions before.
  When both faces of a wall lie in one page, there is air at both ends of the way through its plate, and how the page bends is only known up to 1.5 cells beside a surface. Now 0 of 88,128 rays, and no more looks for a ray.
- **The first start waits for nothing** (`world::warm`, `ws3-pages.md` §3). A device that has to translate the shaders first: buttons after 2.3 to 3.0 s (before 8.0), the first tap is answered after 0.2 to 0.7 s
  (before 19.7), measured in a window on this computer. On the virtual Android 11 phone
  (the real APK v0.0.20, three first starts with all its data deleted): buttons after 4.6 to 10.3 s, first tap answered after 3.29 s right after installing, then 0.14 and 0.20 s. Its speed says nothing about real phones.
  That was what stopped `app/shell` and `app/check` in three landings: the pages stood still for up to 5 s, and a tap in that time was lost.
- **A mod that leaves `terrain/` alone leaves the land alone** (patch of WS2, thank you): `world::reload` made the whole land new whenever any data changed.
- **Doors** (plan and how: `ws3-exact-edits-terrain-regions.md` §11): a cut exactly as thick as the wall leaves no skin: 0 of 400 rays stop (before 235), no pixel shows stone (before 2,841 of 3,200),
  the sun falls through. `distance` tells the full room up to 1 m (50 cm in a door of 1 m, before 0 to 12.5). The body of the player walks through 9 kinds of openings, 27 of 27 times.
  Tests: `world/flush`, `world/room`, `world/doors`.
- **What was built is saved** (`src/world/region.goose`, plan and layout of the bytes: `ws3-storage.md`). Edits lie in regions; a region is
  written, read and compared on its own; every region and the whole world have a number that is always up to date. Removed edits keep their
  place in the order, also through a file. 100,000 edits: 56 bytes each, written in 20 to 30 ms, read in 300 to 460 ms. `world/regions`: in one go, region by region,
  both worlds go on, 6,000 damaged files, one picture. `world/saved`: the real session with the real world and a real file, 4 rounds with up to 396 edits:
  no tick after opening differs. Two mistakes found on the way are gone: opening a second world kept the edits of the first, and a stroke
  that was removed and done again would have had its points twice.
- **Solid or liquid:** `distance` goes through liquids to what is solid, `liquid(w, at)` says which liquid is at a place, `liquid_recipes(w, which)` says which recipes
  flow. A pool calculated by hand (18 places) and 16,000 random places: none wrong. Without liquids nearby no answer changes. **Nobody calls
  `liquid_recipes` yet, so in the game water is still solid.**
- **What a finger draws is seen at once** (`src/world/preview.goose`, `src/session/shown.goose`, `ws3-pages.md` §8). `session::show_own` shows every own stroke and shape that still waits for its tick or for
  the host, and the root program calls it. **Whoever draws only calls `session::submit`.** `world/strokes`: a guest draws three strokes and a ball, the host answers after 170 ms: on average 14 of 57,600 pixels
  differ from drawing without a way (without previews 5,756), 216 at worst: a tip that comes one picture later. **Not seen in the game yet:** `LAND` in `src/main/game.goose` is false until `render` draws the
  world (WS6), and no tool draws yet: `src/build` is empty (WS7).
- **"Nothing is this near" is true now, also at soft edits.** `world/pages_edits` had failed in 1 of 4 runs. The cause was old: where two soft surfaces run nearly the same way, their fillet sticks out beyond
  both, and beside a Flatten brush the old ground was forgotten. Rays and pages could leap through. `world/sure` finds it in half a minute on the processor: 113 of 380,000 places were wrong, now 0.
- **Tests with assertions** for pages: `world/rays`, `world/rays_edits` (every pixel's ray against the exact one), `world/pages` and `world/pages_edits`
  (does every ready page tell the truth, 12 views), `world/live` (moving), `world/building`, `world/clear` (water and glass),
  `world/sharp`, `sharp_balls`, `sharp_fly`, `sharp_high` (sharpness while moving), `world/empty` (no world is open), `world/regions`, `world/saved`.

**Not good yet**

- The room in openings costs about 0.1 ms for a question on this computer, up to 0.4 ms in a tangle of 40 round cuts; there it can say up to 5 cm too little. A frame of the walking body: 1 to 3 ms on average
  in a door on a busy computer, 17 ms at worst. How long it takes on a phone is not known.
- Outlines: with the new rule for rays 0.5 % of the pixels of a test scene changed, all at edges, less than a pixel wide. Which of both is nearer to the exact picture was not measured.
- **Far away:** white gravel is missing, borders of materials are jagged by 1 to 3 pixels (cured as soon as WS6 takes `TRACE_LUCK`, see "The real game window"), rims of ditches 200 m away have teeth of 1 to 3 pixels, thin
  overhangs are cut off. Cells are about as wide as a pixel there.
- Very wide soft shadows (a ball 10 m up) have faint steps where a page ends: how near a ray to the sun passes something is known only in pages it enters.
- 2 km: in the first frames after a jump about 1,300 to 1,900 pages find no brick, so they are one level coarser until the sharpness has adapted (10 frames).
- **Not run in this chat:** any real phone. On the virtual one the land was seen (see "The phone"), but nobody walked through a door or built anything there.

**Found out: the "straight creases" were not in the ground.** They came from my test pictures: `view.comp` measured how much sky is open in cells, so
one saw where pages of another level begin. It counts in widths of a pixel now, and the steps are gone. Smooth steps (3t² - 2t³) between the
corners of the wide cells in `even_out` were tried and thrown away: the corners lie so close together that straight lines are better. With smooth steps the ground
became a fine staircase and the pictures got less like the exact ones (3.2 to 4.3 of 255). Do not try that again. Fine dashes along the borders
of pages came from slopes that asked a free page next door; all four places of a slope now lie in one page (also cheaper: 2.65 instead of 3.89 cycles).

**Tried and thrown away on 2026-12-24:** letting the noise that frays the borders of materials fade out with the distance. It looks calmer, but against an exact picture of twice the size it is no better (off by 9.5 instead of 9.1, and 5.4 as before, of 255), and it makes brown bands that are not there.

**Next, in this order**

1. **Land what is on the branch** (see above). Then **pieces** (`docs/plans/ws3-pieces.md`): pieces that push each other, `detach`.
2. What the others asked for: `ground_at(p)` for WS4 in place of `shaders/matter/walls.glsl`; WS6 can put `shaders/render/world.glsl` onto `trace.glsl` now
   (next *other* recipe inside clear matter: `met.next`, `met.clear`; what lies at a point: `trace_recipe`; what moves: not yet).
3. Grab, faint steps in wide shadows, `let_go` (regions that nobody is near leave the memory: `ws3-storage.md` §7), travel (6).

**Tools** (this computer has 4 cores now, 2 before the last restart: run three or four things at a time, not more)

- Build tests: `python3 tests/world/tools/build.py rays rays_edits pages pages_edits live building clear sharp sharp_fly regions saved liquid flush room doors preview strokes sure pieces moved thin again falls view look`. Run one: `TEST=live AGON_ONLY=moves THREADS=1
  tests/world/tools/look.sh /tmp/x.png x 280`. Parts (`AGON_ONLY`): live: moves, rise, jumps; pages: land, all; rays: ditch, land, poles; clear: tank, random, short; sharp: turn, fly, high, balls, run, space (it takes any of them); regions: saving, values, damaged, speed, picture. (`saved` takes a minute to build: the whole game is in it.)
  `KEEP=folder` before `look.sh` keeps every picture a test makes.
  `halves`, `halves_edits`, `smooth`, `ask`, `truth`, `index`, `memory`: `tests/world/tools/quick.sh world/halves`. **Read what they print: the exit code of
  both scripts is 0 even when a test fails.**
- Pictures: `tests/world/tools/look.sh out.png "hills 1 0 0 60 40 -6 60 1200 540"` (exact) and
  `TEST=view tests/world/tools/look.sh out.png "hills 1 0 0 60 40 -6 60 1200 540 8" 580 > out.txt` (pages, 8 frames); `compare.py exact.png pages.png`,
  `zoom.py out.png a.png b.png x y w h times`, `cost.py out.txt` (milliseconds by Arm's compiler). `AGON_PART=2..5`: one part of the light;
  `AGON_RAY="x y"`: the steps of one ray; `AGON_DEAR=1` with rays: the dearest one to the sun; `AGON_STEPS=1` with building: the ray that has to meet the ball.
- Arm's compiler lies in /tmp and is gone after a restore: `curl -L https://artifacts.tools.arm.com/arm-performance-studio/2026.7/Arm_Performance_Studio_2026.7_linux_x86-64.tgz`
  (862 MB, free), unpack only its folder `mali_offline_compiler` below `/tmp/agon-tools/arm/`.
- **Known limits** and the plan against them: `docs/plans/ws3-exact-edits-terrain-regions.md` §10.

## The driver of the real phone gives up: the search for the cause

**What is known from the real phone** (Xiaomi, Adreno 810, 1280 x 2772; told by its owner on 2026-12-24, no log): the test APK of point 7 below runs, all its shaders are made, the rough view comes, and when the real picture begins the message comes that the graphics driver gave up.

**The first suspect is WS3's own code.** `look_around` in `src/world/pages.goose` makes the land before the first real picture: 12 rounds with four times the usual work, up to 48,000 pages and 12,288 blocks.
Until today that, and all the light of the first picture, went to the chip as **one** piece of work. The driver of an Adreno ends a piece of work that takes longer than 2,000 ms
([`adreno_drawobj_timeout`](https://android.googlesource.com/kernel/msm/+/86d2b7f362c580a967155a78a448b17cc4519221/drivers/gpu/msm/adreno_dispatch.c) in its source; that is an older kernel, whether this phone still has the same number is not known),
and then the game gets exactly this error. Another project lost an Adreno 610 in the same way, with one piece of work of 3.1 s ([their report](https://github.com/scarletnx/xspe/pull/281)). **This is a good reason, not a proof.** Only the phone can give that.

**Buffers sized from the screen are not suspicious.** Counted from `resize` in `src/render/render.goose` for 1280 x 2772: the picture is 1080 x 2339, the light is followed for 540 x 1170.
The two pictures of the history take 20.2 MB, everything in the size of the light 15.2 MB, `turned` 17.7 MB (the largest single one), the quarter-size history 4.4 MB: 57.5 MB in all. Counted, not measured on the phone.

### One APK that searches by itself

Nobody here has a real phone, and ten APKs by hand would take the phone's owner a day. So one APK tries one version after the other. When the driver gives up it opens the chip again, writes a line and goes on with the next. If Android ends the whole app, it goes on from there when it is opened again. **Each line of its table is what one build would have been.**

| Try | What is different |
| --- | --- |
| 0 | as it is: the same parts as the APK that crashed, each in its newest state |
| 1 | the first look at the land in 12 pieces of work instead of 1 |
| 2 | the first look in 48 small pieces |
| 3 | like 2, and every pass of the light is a piece of work of its own |
| 4 | like 3, without the pass in which the driver gave up; again and again, up to ten passes |
| 5, 6 | light followed for a half, then for a quarter of the usual width and height |
| 7 | a small picture (540 wide) without any history |
| 8 | only the land, no light at all |
| 9 | as it is, once more: does it really give up every time? |
| 10 | the first one that stayed, for 20 s |

"Stayed" means 10 s and at least three pictures. Each line says how many seconds it took to the rough view and to the real picture, when the driver gave up, **in which pass, and how many milliseconds the chip had worked on that piece**. About 2,000 ms means the time limit. A few milliseconds mean a real fault in that pass. If the driver can explain itself (`VK_EXT_device_fault`), its words are in the line too.

### For the owner of the phone: a few taps, then wait

The file: [`Agon-v0.0.27-SEARCH-not-the-base-ws3.apk`](https://github.com/worldshapergame/agon/raw/eb9beeb495d17214ed1917a3201f93a117da72fd/artifacts/Agon-v0.0.27-SEARCH-not-the-base-ws3.apk) (out of the branch since v0.0.29 landed, still to be had at this link), 9,875,324 bytes,
sha256 `459509068d9f6088048e46b2f0e2e9bcfad35b862c8f0ab388dac26baa14b0ba`. It is only for this search, never for the base. In it: v0.0.27, WS6 `bf2d5fb`, WS4 `cc8ef49`, WS3 `7e21b8f`, and [`ws3-search.patch`](ws3-search.patch) (in the patch is one more small change, only for pretended crashes on a PC).

1. Delete the old Agon from the phone (its worlds go with it). Then open the link, allow the browser to install apps, tap *Install*.
2. Open Agon, tap *Start*. Then **do not touch it**. A dark box says "Search … of 10". The picture may freeze, flicker, go black and come back: that is the search.
3. If the app closes, open it again and tap *Continue* or *Start*. It goes on where it stopped.
4. At the end a card says "Done: please send this". Tap *Send the result* and choose a messenger or mail, or take a screenshot of the card.

It takes about a minute and a half when nothing gives up. With many crashes perhaps a quarter of an hour: not known, because nobody has seen it on a real phone.

### What was run, and where

| Where | What was pretended | What came out |
| --- | --- | --- |
| Virtual Android 11 (software driver), an earlier APK of the search | nothing | all tries stayed; done after 80 s. Try 0: rough view after 8.0 s, real picture after 10.9 s, then 26.9 s for three pictures |
| Window on the PC, first version | every piece of work longer than 2,000 ms ends in a crash | try 0 gave up after 36.5 s of one piece, try 1 after 12.0 s, **try 2 stayed** (92 pictures in 10 s); the last pieces ran beside other work, so the seconds are too long |
| Window on the PC, second version | the pass `bounce` crashes | tries 0 to 3, 5 to 7 and 9 gave up, **try 8 (no light) stayed**. Try 4 was left out by a flaw that only the rehearsal had (it named the last pass, not the broken one), repaired for the next line. Eight crashes in about two minutes, the search never lost its place |
| Virtual Android 11, **the APK in `artifacts/`**, while tests ran beside it | nothing | all tries stayed, done after 179 s; a short tap on *Send the result* opens the sharing window |
| Window on the PC, last version, from try 3 on | the pass `bounce` crashes | **the search finds it:** try 3 gave up in "bounce", try 4 "without bounce" stayed for 10 s, try 9 gave up in "bounce" again, try 10 stayed for 20 s |
| Window on the PC, second version | the app is killed in the middle of try 1 | *Continue*, and the search writes "THE APP ITSELF ENDED" and goes on with try 2 |
| **The real phone** | | **not run yet. Which version stays there first is open.** |

In the first pictures of try 0 the pass `learn 1` takes seconds on the virtual phone. It does the same amount in every picture (4,096 places) and is not among the slowest later, so that is most likely this software driver translating the shader when it is first used. It says nothing about the Adreno.

![The table at the end, on the virtual phone](../../images/4744285-20261224-0834-search-apk-android11-table.png)

### Two repairs in WS3's own code (`src/world/pages.goose`, on this branch)

- **After a crash of the driver the land never came back.** Agon opened the chip again, but the memory of the pages was empty and counted as made: sky and flat ground, also after 40 s, in a window with a pretended loss. The new test `world/lost` shows it: before the repair 48 of 48 rays saw a hole, after it 0, when the same world goes on and when it is opened again. `LAND` is still off in the base, so nobody had seen it.
- **The first look goes to the chip in 192 small pieces**, as WS6 built it (`look_around`, `keep_pace`, `allow` in `pages.goose`). In the game they are spread over frames (`at_leisure`); where nobody asks for that, as in tests, all are made in one frame.
  This morning this branch had 48 pieces in one frame; WS6's way is better, because the game goes on meanwhile. **38 of 38 world tests passed** with it (`b5460f4`, 559 s; `world/live` with its jumps 54.9 s).

### The newest version of WS6 in four worlds, and the first look made anew (2026-12-24, from 10:52)

**In one sentence:** WS6's newest version (`6b2cfc9`) can still lose the chip while it makes the land; the first look of this branch cannot, and the first real picture comes sooner than with any of the versions in small pieces before.

**How it was measured.** The virtual Android 11 with one processor core (it does the work of the game and of the chip), 1280 x 2772, all data of the app deleted before every start, limit 2.0 s (`AGON_WEAK=2000`). Nothing else ran beside it.
**"First start" needs a word of care:** this driver translates a shader when it is *used* for the first time, inside the piece of work. On a phone switched on for the first time the first piece took 14 s, and the very first starts lost the chip in one pass after the other (`pages`, `primary`, `bounce`, `mirror`), whatever the version. The drivers of phones usually translate earlier, when the shader is made; for the Adreno 810 that is not known. So one round without a limit ran before all numbers here.

| World | version | rough view | shaders ready | first real picture on the screen | **wait** between the two that this code decides | longest piece, and where | limit 2.0 s | tick while the pieces run | tick after |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 4711 | WS6 `6b2cfc9` (now v0.0.29) | 15.1 s | 25.2 s | 31.3 s | 5.2 s | 0.41 s, `pages` | not run | 12 (lowest 7) | 9 (lowest 4) |
| 4711 | **new** (with 200 ms in a frame) | 14.6 s | 21.7 s | **25.7 s** | **3.1 s** | **0.34 s**, `pages` | stayed | 10 (lowest 7) | 9 (lowest 4) |
| 5 | WS6 `6b2cfc9` (now v0.0.29) | 14.6 s | 23.5 s | 35.2 s | 10.4 s | 2.02 s, `pages` | **gave up after 35.6 s** in `pages` | 6 (lowest 2) | 8 (lowest 2) |
| 5 | **new** | 14.5 s | 21.9 s | **29.2 s** | **5.9 s** | **0.66 s**, `primary` | stayed | 8 (lowest 8) | 9 (lowest 3) |
| 6 | WS6 `6b2cfc9` (now v0.0.29) | 18.3 s | 27.3 s | 36.7 s | 8.0 s and 7.0 s | 1.39 s, `pages` | stayed | 7 (lowest 2) | 9 (lowest 3) |
| 6 | **new** | 16.6 s | 24.2 s | **29.1 s** | **3.6 s** | **0.40 s**, `primary` | stayed | 6 (lowest 5) | 9 (lowest 3) |
| 7 | WS6 `6b2cfc9` (now v0.0.29) | 16.5 s | 28.3 s | 42.8 s | 13.0 s and 11.0 s | 0.97 s, `pages` | stayed | 9 (lowest 1) | 10 (lowest 2) |
| 7 | **new** | 13.6 s | 20.5 s | **28.6 s** | **6.7 s** | **0.61 s**, `primary` | stayed | 8 (lowest 7) | 10 (lowest 2) |

- **WS6's version (it has landed as v0.0.29) loses the chip in world 5, in both starts** (35.5 and 35.6 s after *Start*; beside the first one a build ran on this computer, beside the second one nothing). Without a limit the piece that does it takes 2.02 s.
- **Its pieces over 1 s are all `pages`,** the first look at the land: world 5 2.02 s, world 6 1.39 and 1.28 s, world 7 1.04 and 0.97 s (two runs each). World 6 was lost once, too, but then a build ran beside it on this computer; in a quiet round it stayed. The log of that version names a new longest piece only when it is 25 % longer, so these numbers can be a little too small.
- **They can be shorter.** Nothing about the work needs such a piece; only the grouping was wrong (below). With the new first look no piece is over 1 s in any of the four worlds: 0.66 s at most, and that one is a pass of the light (`primary`).
- The picture of WS6's version came after 35.1 s (world 6) and 37.0 s (world 7) in the second round.

World 5, the same limit: left v0.0.29 after the driver gave up, right this branch:

![Left: v0.0.29 lost the chip. Right: the new first look stayed](../../images/4744101-20261224-1138-android11-slow-driver-world-5-before-and-after.png)

**What was wrong** (`keep_pace`, new in WS6 since `ab4d694`): short pieces go to the chip together, and how many was guessed from the time of the last ones. At the end of a round nothing is left to make, those pieces take 0 ms, and the number went 1, 4, 16, 64. Then 48 pieces went as **one**, and in the middle of them the next round began with full work.

**What is new** (only in WS3's folders: `src/world/pages.goose`, `shaders/world/plan.comp`, `ask.comp`, `pages.glsl`):

1. **The chip counts the work of a hand-over itself** and stops at a limit (`L_GIVEN`, `L_ROOM`). The processor only says how large the limit is; it gets that from the time for one page. A wrong guess can no longer make a large piece.
2. **No empty pieces:** as soon as nothing is left to make, the rays ask again at once. Before, every round had 16 pieces, full or not.
3. **The look is as wide as the picture** (and a quarter more, for somebody who turns). Before, it was 2.2 times as wide as high. On a phone held upright most of the land was made for places outside the screen. On a screen held sideways nothing changes.
4. **The usual work of a frame** goes to the chip in several pieces during the first look, and later too while it takes more than 100 ms. World 6: the longest piece fell from 0.80 to 0.40 s. On a quick chip nothing changes.

**The settings.** "In that time" is from the moment the shaders are ready until the first real picture begins; that is the part this code decides:

| Setting | a hand-over aims at | a frame may use | world | from "shaders ready" to the first real picture | picture on the screen | longest piece of the land in that time | longest piece at all | tick meanwhile |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| counted, no empty pieces, only as wide as the picture | 250 ms | 200 ms | 7 | 7.8 s | 32.0 s | 0.22 s | 0.60 s | 10 (lowest 7) |
| counted, no empty pieces, only as wide as the picture | 250 ms | 200 ms | 5 | 7.6 s | 34.3 s | 0.25 s | 0.59 s | 9 (lowest 7) |
| smaller hand-overs | 60 ms | 200 ms | 7 | 7.6 s | 31.7 s | 0.16 s | 0.69 s | 12 (lowest 7) |
| **what I ship** | 250 ms | 500 ms | 7 | 7.2 s | 33.5 s | 0.27 s | 0.65 s | 8 (lowest 4) |
| **what I ship** | 250 ms | 500 ms | 7 | 6.7 s | 28.6 s | 0.27 s | 0.61 s | 8 (lowest 7) |
| **what I ship** | 250 ms | 500 ms | 5 | 6.0 s | 31.2 s | 0.25 s | 0.61 s | 8 (lowest 7) |
| **what I ship** | 250 ms | 500 ms | 5 | 5.9 s | 29.2 s | 0.24 s | 0.66 s | 8 (lowest 8) |
| large hand-overs | 800 ms | 800 ms | 7 | 5.4 s | 28.9 s | 0.53 s | 0.61 s | 6 (lowest 4) |
| more work in a frame | 250 ms | 1000 ms | 7 | 6.2 s | 32.6 s | 0.30 s | 0.69 s | 5 (lowest 4) |
| the land begins before the shaders of the light are ready | 250 ms | 500 ms | 7 | 8.2 s | 43.9 s | 0.27 s | 0.69 s | 7 (lowest 2) |
| counted, no empty pieces, but the look as wide as before (2.2 times the height) | 250 ms | 200 ms | 7 | 13.4 s | 35.5 s | 0.27 s | 0.70 s | 10 (lowest 7) |
| counted, no empty pieces, but the look as wide as before (2.2 times the height) | 250 ms | 200 ms | 5 | 13.9 s | 42.8 s | 0.25 s | 0.66 s | 9 (lowest 4) |
| the same, more work in a frame | 250 ms | 1000 ms | 7 | 10.4 s | 32.4 s | 0.27 s | 0.67 s | 6 (lowest 4) |

Rows with the same setting are different runs; the second one of *what I ship* has also the cut for ordinary pictures (point 4), and that is the version on this branch.
**Read the wait, not the last seconds:** when the shaders are ready changes from run to run (20 to 28 s after *Start*, no work of this code), and "picture on the screen" with it. A difference of one second between two settings is chance.

**What I ship: 250 ms for a hand-over, 500 ms in a frame, only as wide as the picture.** The wait is 6 to 7 s where it was 13 to 14, and the land pieces stay below 0.4 s. Hand-overs of 800 ms save about one second more, but one of them already took 0.53 s, and a chip three times slower would come near 2 s. That second is not worth it.
**What helped most** is not the size of the pieces: it is to make less. Only as wide as the picture: 13.4 s of waiting became 7.8 (world 7), 13.9 became 7.6 (world 5). On a screen held sideways that part gives nothing.
To begin before the shaders of the light are ready made it slower (8.2 s of waiting, picture after 43.9 s): on one core both want the same time.

**The way back down,** picture on the screen: world 7: in one piece 35.2 s (loses the chip), `e6cb773` 54.1 s, v0.0.29 42.8 and 37.0 s, **now 28.6 s**. World 5: 31.4 s (loses the chip), 42.0 s, 35.2 s (loses the chip), **now 29.2 s**.
**What is the longest now:** `primary`, one single pass of the light (`src/render/render.goose`): 0.4 to 0.7 s. To make it shorter it has to be drawn in strips (lines for WS6 below).
**The tick** while the pieces run is 6 to 8 a second, about as with v0.0.29 (6 to 12), and less than with one piece (19 to 22, but that one loses the chip). One core does the work of the game and of the chip here; a real phone has a chip of its own. Not cured.

**Checked:** all 39 of 39 world tests passed on this very state (11:37 to 11:48, 640 s), among them the new `world/leisure`, which makes the first look as the game does: small hand-overs, never more work in one than allowed, it ends, and the land looks as if all had been made at once. The tests of the other packages did not run; a landing runs them all. The app with these numbers was a test copy with switches; the APK of this branch itself was not built yet.
**Not checked:** no real phone. The screen held sideways was not measured. Whoever turns quickly in the first moment sees coarser land at the edges until it is made, as with every quick turn; that was not looked at in the game.

### The same crash on the virtual phone, and what keeps it away (2026-12-24, from 10:03)

**How it was measured.** One test app: v0.0.28 (`c58c7d9`), WS6 `e6cb773`, this branch, and a switch that says which version of the first picture a start is. Every try is a fresh start with all data of the app deleted and the same world (seed 4711), so each counts like a build of its own.
The virtual Android 11 has the size of the Xiaomi's screen (1280 x 2772) and **one processor core**, which also does the work of the graphics chip: that is the slow driver. "The driver gives up" is pretended (`AGON_WEAK` of WS6): a piece of work of more than **1.7 s** loses the chip.
Why 1.7 and not 2: the old way takes 2.0 s in one piece here, exactly at the limit, and would fall to one side or the other by chance. 1.7 s here is the same as 2 s on a chip that is 18 % slower.

| Try | What is different | rough view | first real picture on the screen | driver gave up, or stayed | longest piece of work | longest standstill |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | as it was when the phone crashed: the land and the light of the first picture in one piece | 17.3 s | never (without a limit: 27.2 s) | **gave up 1.8 s after the real picture began** (30.5 s) | 2060 ms | 2.8 s |
| 2 | land in 48 pieces, all in one frame (my version of this morning); light in one piece | 14.0 s | 27.6 s | stayed | 1430 ms | 3.0 s |
| 3 | land in 192 pieces, spread over frames; light in one piece | 15.6 s | 33.6 s | stayed | 1251 ms | 1.4 s |
| 4 | land in one piece; every pass of the light by itself | 15.0 s | 27.3 s | stayed | 1223 ms | 1.7 s |
| 0 | **land in 192 pieces, spread over frames; every pass of the light by itself** (WS6 `e6cb773`) | 14.3 s | 28.9 s | stayed | 367 ms | 1.1 s |
| 11 | history not used | 17.7 s | never (without a limit: 28.1 s) | **gave up 2.1 s after the real picture began** (36.1 s) | 2115 ms | 2.5 s |
| 12 | light followed for half the width and height (270 x 585) | 28.5 s | never (without a limit: 38.9 s) | **gave up 1.8 s after the real picture began** (44.0 s) | 1945 ms | 2.9 s |
| 13 | a quarter of it (136 x 293) | 15.0 s | never (without a limit: 25.8 s) | **gave up 1.8 s after the real picture began** (25.7 s) | 1631 ms | 2.3 s |
| 14 | no bounces: passes `bounce`, `mirror`, `learn`, `caustics` off | 19.3 s | never (without a limit: 40.2 s) | **gave up 1.8 s after the real picture began** (37.3 s) | 2747 ms | 3.2 s |
| 15 | a quarter of the looks and paths (`learns`, `searches`, `paths`) | 15.8 s | never (without a limit: 27.6 s) | **gave up 1.9 s after the real picture began** (26.5 s) | 1961 ms | 2.7 s |
| 16 | screen-sized pictures at half the side (540 x 1169 instead of 1080 x 2339), light 270 x 585 | 16.4 s | never (without a limit: 27.0 s) | **gave up 2.0 s after the real picture began** (31.7 s) | 1724 ms | 2.5 s |
| 17 | no light, only the land | 21.4 s | 33.2 s | stayed | 1343 ms | 0.6 s |
| 18 | no first look: the land comes bit by bit as in usual frames | 14.2 s | 23.7 s | **gave up 7.1 s after the real picture began** (29.2 s) | 1608 ms | 2.0 s |

Seconds count from the tap on *Start*. Longest piece and standstill come from a second round without a limit.

**What this says**

- **The suspect of this morning holds on the virtual phone.** The land and the light of the first real picture went to the chip as one piece. With the limit, that piece loses the chip, 1.8 s after the picture began, behind the coarse land: the same moment as on the Xiaomi.
- **Either half in small pieces keeps the chip in world 4711 (tries 2, 3, 4), both together are the real cure (try 0).** The land alone takes 1.2 to 1.3 s there, the light alone 1.25 to 1.43 s. Only together they pass the limit. With both cut, the longest piece is 0.4 s, and 0.75 to 0.85 s in the heavier worlds.
- **Making things smaller does not solve it** (tries 11 to 16). All six gave up. Measured without a limit, they take off 0.1 to 0.4 s at most (1.63 to 1.96 s instead of 2.06 s; no history: nothing), because the land stays in one piece in all of them.
  Tries 13 (1.63 s) and 16 (1.72 s) lie so close to the limit of 1.7 s that chance decides: another start may stay. Try 14 (no bounces) was even longer, 2.75 s; why, I did not look for.
- **Without the first look (try 18)** the chip was lost too, only later: a usual picture with land and light together takes up to 1.61 s there. That is also close to the limit.
- **How long the old piece takes depends much on the world,** and world 4711 is the mildest of four. In the other three it is 2 to 4 times above the 2 s of the Adreno's driver, on this slow phone. World 5 was run twice, the second time with all shaders translated before: it is real work.

**The same in four worlds** (one core, no limit; every number is one run, two numbers are two runs):

| World | as it was, one piece: longest piece | picture on the screen after | land in small pieces, light in one: longest piece | **all in small pieces (try 0)**: longest piece | picture on the screen after |
| --- | --- | --- | --- | --- | --- |
| 4711 | 2.0 s and 2.1 s | 26.0 s and 27.2 s | 1.3 s | 0.4 s | 28.9 s |
| 5 | 8.0 s and 7.6 s | 31.6 s and 31.4 s | 1.6 s | 0.8 s | 42.0 s |
| 6 | 4.4 s | 36.7 s | 1.3 s | 0.8 s | 36.1 s |
| 7 | 8.3 s | 35.2 s | 1.5 s | 0.8 s | 54.1 s |

**The cleanest pair: the real number of the Adreno's driver, 2.0 s, in world 6.** As it was: the driver gave up 2.1 s after the real picture began (33.8 s). All in small pieces: stayed, picture on the screen after 36.0 s, longest piece 0.87 s.
Left as it was, right in small pieces (the dark round hole is in the coarse land too: it belongs to the land):

![One piece: given up. Small pieces: stayed](../../images/4744160-20261224-1039-android11-slow-driver-one-piece-and-small-pieces.png)

**What the small pieces cost.** On this very slow phone the first real picture comes later: 2 to 3 s in world 4711, 10 s in world 5, **19 s in world 7**; in world 6 it comes at the same time. The coarse land comes at the same time in all. Meanwhile the coarse land and the counting line are seen.
**The tick** (30 a second is the aim; one core does the work of the game and of the chip here): before the coarse land 23 to 25 a second in both. While the land comes in small pieces 13 to 16, with one piece 19 to 22. After the first real picture 4 to 10 with small pieces, 3 to 5 with one.
The longest standstill falls from 2.7 s to 1.0 to 1.2 s (4711), from 8.7 to 1.9 s (5), from 5.4 to 1.8 s (6), from 9.2 to 2.7 s (7).
With four cores the small pieces cost less: at the very first use the picture came even sooner (8.0 s instead of 12.8 s, two different worlds); with everything translated it came 3 s later (9.6 instead of 6.5 s, world 4711).
**Judgement:** it is the right trade for a phone that otherwise loses the picture. WS6 has shortened the waiting since (`ab4d694`: `LOOK_MS` 200 instead of 120, short pieces together); not measured on this slow phone yet.

**What a virtual phone can tell:** which pieces are long compared to each other; that cutting them makes them short; that Agon goes on when the driver gives up, and what the player sees.
**What it cannot tell:** how many milliseconds the Adreno 810 takes; whether its driver really counts them; a fault in its driver or its shader translator; its memory; heat. So this is a strong reason to try small pieces on the real phone, not a proof.

One app did all tries, with a switch and a fresh start for each, instead of one APK per try: building 14 APKs would have taken longer than the tries.
All pictures of the tries were looked at: the ones that stayed show the land with light and shadows (17: only the coarse land, as it should be), the ones that gave up show the coarse land and the line "The light is loading", and Agon goes on.

### For WS6: exact lines (`e6cb773`)

**No change of `src/render/` is asked for.** What `e6cb773` already does is what keeps the virtual phone alive. Please keep these three things when it lands; the numbers say what each is worth (world 4711, one processor core, longest piece of work in the first real picture):

| Where (`e6cb773`) | What it does | Without it | With it |
| --- | --- | --- | --- |
| `src/world/pages.goose` `look_around`, `at_leisure = true` in `src/main/game.goose` | the first look at the land in small hand-overs, spread over frames. **New in this branch, measured on v0.0.29:** the chip counts their work itself | land alone 1.2 to 1.3 s in one piece (tries 4 and 17) | part of the 0.37 s below |
| `src/render/render.goose` 329 `hand_over(r, find_pass(r, name))` in `run_pass`, and 420; `first_pictures: 90` in `mods/agon.base/light/weak.json` 21 | every pass of the light by itself for the first 90 pictures | light alone 1.25 to 1.43 s in one piece (tries 2 and 3) | part of the 0.37 s below |
| both together (try 0) | | 2.0 s: **the driver gives up at 1.7 s** (try 1) | **0.37 s** (0.43 s in the round without a limit) |

- **Neither half may go.** With only one of them the picture stays at a limit of 1.7 s, but one piece of 1.2 to 1.4 s is left. A chip half as fast loses that too.
- **What is the longest piece now** (v0.0.29 + this branch, limit 2.0 s, five to six pictures in each of the four worlds): **one single pass, `primary`** (`src/render/render.goose`, `run_pass(r, "primary", iw8, ih8)`): 0.61 to 0.66 s in worlds 5 and 7, 0.40 s in world 6. The land's own pieces stay below 0.4 s (WS3 has cut them: nothing to do for WS6).
  It is below 1 s, so it is not urgent. A chip three times slower than this one would lose it. A way (**not built, not tried**): start it four times with a quarter of `ih8`, the first row in a push number, and `+ ivec2(0, row)` at `pixel` in `shaders/render/primary.comp` 20.
- **The first use of a shader:** the virtual phone's driver translates it inside the piece of work. On a freshly started phone `pages`, `primary`, `bounce` and `mirror` went over 2 s one after the other for that reason alone. If the Adreno's driver does the same, no cutting helps. A way (**not built, not tried**): run every shader of the light once with one group, each by itself, while the loading line is seen.
- **Do not lower the light, the history, the bounces or the screen-sized images because of this crash.** Alone, none of them kept the chip (tries 11 to 16). They are good for the frame rate only.
- **One line in `src/world/pages.goose` is new and stays when both branches meet:** `if pages.renewed != gfx::renewals() { … limits(pages.limits); }` in `make_pages`. Without it the land never comes back after a loss. The first look in that file is new too, see above.
- **The card:** `e6cb773` already has its own ("Send the log?"). Of `ws3-for-ws1-lost.patch` two things are worth taking: `kept_once` (saves the world just before the first real picture, so nothing is lost), and `to_start` (*Back to the start page* says "Continue", not "A new world"). The patch as a whole fits `bf2d5fb` only.
- **Still open for both of us:** the pretended driver shows what happens *if* the Adreno counts the length. It does not prove that it does. Only a run on the real phone does.

### For WS1 and WS6: the crash tells the player what happened (`ws3-for-ws1-lost.patch`)

**Not in this branch**, because `native/vk`, `src/gfx` and `src/main` belong to others. The patch goes on top of WS6's `bf2d5fb` (`git apply docs/status/ws3-for-ws1-lost.patch`); on the base v0.0.27 alone `src/main/game.goose` does not fit.

![The card: The picture stopped, Your world is safe](../../images/4744285-20261224-0834-driver-gave-up-the-card.png)

- **The card.** "The picture stopped. Your world is safe." and in which step it was. Buttons: *Try again*, *Back to the start page*, *Send a report*. Nothing heavy is drawn until the player decides, so the crash does not come back by itself again and again until the game ends.
- **The world is safe.** It is saved right before the first real picture, the moment in which a driver may give up, and opened again from there. *Back to the start page* then offers *Continue* with its name.
- **The report** (`graphics-report.txt`): version, chip, driver, screen, size of the light, the last pass, for how many milliseconds the chip had worked on that piece, and the driver's own words if it has some. No names, nothing about the world.
- **How it knows the pass:** the chip itself writes a number at the start of every pass (`mark` in `vk_frame.c`). After a crash that number is still there.
- **Run on Android** (2026-12-24, 09:55; virtual Android 11 set to 1280 x 2772 like the Xiaomi, the patch on WS6 `bf2d5fb`, the driver was made to give up in the pass `bounce` of the first real picture):

  | Step | What came |
  | --- | --- |
  | *Start* | the rough view, the loading line |
  | first real picture | the driver gives up; after 0.4 s Agon has opened it again; the card, picture below |
  | *Send a report* | Android's sharing window with `graphics-report.txt` |
  | *Try again* | the real picture is tried again, the driver gives up again after 9 s, the card comes again |
  | *Back to the start page* | the start page with *Continue, World 1*. Agon never ended |

  **What is pretended:** only the moment of the crash. The driver was healthy. With a real crash the card looks the same, but whether the Adreno's driver lets Agon open it again is not known.
- **Run on the PC:** the same in a window. **Not run:** `tests/app/lost_test.py` with the patch.
- **What WS6 has built since** (`e6cb773`): after a crash the light goes one step down by itself and the game goes on, and a card *Send the log?* comes. That is better than a card that asks, as long as a simpler picture is left. The patch does not fit on that version any more. What is still worth taking from it: the world is saved right before the first real picture (`kept_once`), and *Continue* on the start page (`to_start`). **WS6 decides.**

![On Android: The picture stopped](../../images/4744203-20261224-0956-android11-driver-gave-up-the-card.png)

### For WS8 and whoever owns `src/ui`: found on the way

- A short tap can get lost when one picture takes a second or longer. Seen on the virtual phone with the button *Send the result*: two short taps did nothing, one of 2.5 s opened the sharing window; with quick pictures a short tap was enough. Most likely finger down and up came between two pictures.
- `src/app/pages.goose` line 61, `enter`: `a.first` stays true after the first *Start*. Back on the start page the button says "Start, A new world", but it leads back into the old one. The patch above sets it only after a crash.

## The phone: why there was no picture, and what is done

Asked by the owner on 2026-12-24. Real runs of the real APK (arm64) on the virtual phone (Android 11, 1080 x 2400), pictures opened. **No real phone was run by WS3.**

**1. The base does not even try.** `src/main/game.goose`, line 22 in v0.0.26: `let LAND = false;`. So `agon_boot` never makes the renderer (`render::create`), and `agon_frame_end` always goes to `check::behind`, line 93: the test blocks
of the solver. The base v0.0.25 ran three times for 60 s: test blocks each time, never land. It does not wait for anything, and it does not draw into a surface that nobody shows. **The cure is WS6's branch** (`LAND = true`, `render::dress`,
`render::warm`). It has to land. That file belongs to WS1 and WS6, so WS3 changed nothing in it.

**2. With WS6's renderer it is slow, not stuck.** `agon_frame_end` waits for `world::warm() && render::warm(r)`: all 32 shaders must be made. Then the first picture comes. Time from the tap on *Start* to the first finished real picture
(the line "land: picture 2 begins" in the log: then picture 1 is done):

| File | try 1 | try 2 | try 3 |
| --- | --- | --- | --- |
| Test build 1 (this branch `7b29ed5` with everybody's newest), nothing stored | 84.1 s | 91.5 s | 101.8 s |
| the same file, the driver has the shaders stored | 19.1 s | 16.9 s | 16.2 s |
| Test build 2 (quicker shaders, step 1 and 2; three threads), nothing stored | 81.0 s | 85.3 s | 57.8 s |
| **Test build 3 (this branch `0d47afc` with everybody's newest), nothing stored** | **87.5 s** | **67.5 s** | **98.1 s** |
| Test build 3: a rough view of the land, drawn by the processor (WS6's `early.goose`) | 32.0 s | 22.3 s | 36.3 s |

Pictures of test build 3, opened: at first a blue sky with the line "The light is loading. 32 of 32 parts are ready after 22 s", then the land in large squares, then the real picture: green hills, stones, snow on the mountains.
The game never crashed or closed in these 12 tries.

**These times say little about a real phone.** This virtual phone has no graphics chip. Its driver takes all shaders in 6 to 15 s, and makes the real work when a shader is first used: the screen stands still for 45 to 84 s between
"picture 1 begins" and "picture 2 begins". A real driver does that work before the first picture, in the background. **So the quicker shaders of point 4 do not show here:** test build 3 is about as slow as test build 1.

**3. On a real phone the shaders of WS3 were the longest wait.** The owner's Xiaomi (Adreno 810) showed nothing for four minutes (found by WS6). All shaders are made one after the other, on one thread with the lowest priority
(`native/vk/vk_pipeline.c`, `work`). Of the 41.7 s that Arm's compiler needs for all of them, 31.9 s were `world/blocks.comp` and `world/bake.comp`.

**4. Repaired on this branch, only in `shaders/world`:** a compiler copies a function into every place that calls it. The noise of the ground was copied in dozens of times. Now each noise is in there once. The same world comes out:
`halves` and `halves_edits`: 0 of 112,064 places differ.

| Arm's compiler, Mali-G715, seconds of one core of this computer | before | now |
| --- | --- | --- |
| `world/blocks.comp`, in a quiet moment (06:56) | 19.4 | 8.2 |
| `world/bake.comp`, in a quiet moment | 16.2 | 6.0 |
| both together, quiet: **2.5 times quicker** | 35.6 | 14.2 |
| both together, while the computer was busy | 51.1 | 23.1 |
| all 31 shaders of the land and its light, one after the other, busy | 79.6 | 56.1 |
| the same with three threads (counted from the times above, not run on a phone), busy | 27.5 | 19.8 |

**For WS6:** half of what is left are the shaders of the light: `caustics PASS=1` 4.5, `learn PASS=1` 4.5, `light` 3.4 and 2.9, `primary` 2.3 (busy). The rule in `ws3-pages.md` §3, "Few places that call a costly function", may help there, too.

By the count of the same compiler they also need half the cycles when they run: 311 → 163 for `bake`, 308 → 159 for `blocks`. Not measured on a phone. **Adreno has another compiler. How much quicker the Xiaomi starts nobody knows before it is tried.**

**5. For WS1: two patches, one after the other** (`native/vk/vk_pipeline.c` is WS1's file, so they are not applied here)

1. `docs/status/ws6-for-ws1.patch` (on WS6's branch): the store of finished shaders is written at once. Today only `pipelines_close` writes it, at an orderly end, and Android never ends an app in an orderly way. Checked on the
   virtual phone: after the app was stopped there is no `cache` folder; with the patch there is one. So on a real phone most likely **every** start makes all shaders anew, not only the first (not seen on a real phone by WS3).
2. `docs/status/ws3-for-ws1-threads.patch` (**no longer needed:** WS6 has put both patches into its own branch, `fccb7d0`; it went on top of the first): up to three threads make shaders instead of one. All runs of test builds 2 and 3 had both. Not shown: what they gain on a real phone. The virtual
   driver stores nothing itself (its file has 20 bytes), so the gain on the second start could not be measured.

**6. For WS6: one wait that is not needed** (your file, not changed here). `src/render/early.goose`, line 141, `early_seen`: the real picture may only begin when the rough one was on the screen three times (used in `early()`, `src/main/game.goose` line 114
of your branch). In the three tries all 32 shaders were ready 14.1, 11.5 and 9.7 s after the tap, but the rough picture only after 32.0, 22.3 and 36.3 s (about 888 rays, at most 8 ms of them in a picture): the real picture was held back by 11 to 27 s, while the text says "32 of 32 parts are ready".
A real phone calculates these rays much faster than this virtual one, so it may be a short wait there; nobody has measured it. Proposal: when all shaders are ready, wait 2 s for it at the most.
Also: the text "You can already look around." sticks out of the bottom of its dark box at 1080 x 2400 (seen in every picture of the wait).

**7. Tried on the real phone: the driver gave up.** The test APK (v0.0.26, this branch at `0d47afc`, WS4 `e8a2c75`, WS6 `4b4d7ca`, WS8 `19b947e` and both patches; sha256 `2460658745b3…`) showed the rough view, then the message that the graphics driver gave up.
It is taken out of `artifacts/`, so that nobody installs it by mistake; it stays in commit `7b3c9c5`. The search APK of the section above takes its place.

Before landing, `git rm` the search APK in `artifacts/`, or it lies in the base, too. To measure again on the virtual phone:

```
python3 -c "import sys; sys.path[:0] = ['tools', 'scripts']; import phone; phone.switch_on('android-11')"
python3 tests/world/tools/phone_land.py FILE.apk FOLDER --tries 3 --wait 400 --empty      # --empty: the driver forgets its shaders before each try
```

**Not `tools/phone.py on`:** that also builds the app of this folder and installs it, minutes later. On 2026-12-24 it replaced the app under test in the middle of a try.
The script taps *Start*, takes pictures all the time and prints the lines of the log. Known gap: with `--keep` it looks for *Start*, but the button is called *Continue* then.

**8. The one-line switch: `LAND = true` alone does not draw the land. Dropped.** The base v0.0.26 (`6981ac3`) with line 22 of `src/main/game.goose` changed and nothing else, built as an APK, three tries on the virtual Android 11, nothing stored:

| | try 1 | try 2 | try 3 |
| --- | --- | --- | --- |
| Screen black, seconds after the tap on *Start* | until 59 | until 66 | until 62 |
| First picture seen | 61 s | 67 s | 63 s |
| What it shows | sky, no land | sky, no land | sky, no land |
| Rough view of the land | never | never | never |
| Real picture of the land | never (watched for 86 s) | never (84 s) | never (86 s) |

**Why, in one line:** the renderer in the base never asks the world. Its door, `shaders/render/world.glsl`, still holds WS6's stand-in (a few test bodies, none of them in the game), so every ray ends in the sky or in the grey below the horizon.
WS6's branch puts `shaders/world/trace.glsl` behind that door, gives the materials their looks (`render::dress`) and has the rough view (`early.goose`). None of the three is in the base. So there is no small step before WS6's landing.
v0.0.27 changed nothing in `src/render`, `shaders/render` or `src/main`, so it is the same there (by the list of changed files, not run). Pictures, all opened:
[try 1, black](../../images/4744338-20261224-0741-android11-base-0026-land-true-try-1-black.png), [try 1](../../images/4744338-20261224-0741-android11-base-0026-land-true-try-1-no-land.png), [try 2](../../images/4744338-20261224-0741-android11-base-0026-land-true-try-2-no-land.png),
[try 3](../../images/4744338-20261224-0741-android11-base-0026-land-true-try-3-no-land.png); for comparison [test build 3 with hills](../../images/4744338-20261224-0741-android11-test-build-0d47afc-shows-hills.png).
(A first run at 07:12 showed the same after 65, 74 and 57 s, and once a white picture for a moment. An APK was being built beside it, and that one replaced the app 69 s into its third try. So these are the numbers of the second run, with nothing beside it.)

## The numbers of the materials, step by step (for WS1, WS4, WS6)

The land calls its materials by name (`terrain/hills.json`: granite, soil, grass, snow, gravel, water). Light, matter and edits use numbers.
**One rule: 0 means air.** A material with number 0 is a hole: rays go through it.
Tried on 2026-12-24 at 05:24 in a copy, not only thought out: the base v0.0.23 with the newest branches of WS1 (`f78f2eb`), WS3, WS4 (`c5efeae`), WS6 (`9d67edd`) and WS8 (`11f5873`), and with every step of this list in it. The real game shows the hills. Two places in the code need a hand when they are put together: steps 3 and 5.

| Range | Who gives it | What for |
|---|---|---|
| 0 | nobody | air |
| 1 to 3839 | WS4, `matter::find(m, name)` | materials that have a file in `matter/` |
| 3840 to 4093 | WS6, `render::OWN_LOOKS + place in the list` | names of the land that have no file in `matter/` |
| 4094 | WS3, `world::UNNAMED` | nobody has said a number: shown grey |
| 4095 | WS6, `render::MOST_LOOKS` | sky |

**Done already, change nothing:** WS6 `src/render/land.goose`, `dress`: asks `world::materials(w, names)`, then `matter::find(m, name)`, then calls `world::material(w, name, number)` and `world::clear_recipes(w, clear)`.

**1. (WS4 has done this on its branch, `165802e`.) `src/matter/materials.goose`, `materials_take`: keep number 0 empty.** Before, granite got 0, because it is the first row of `ground.json`. Of 2,000 places looked at from above, 264 are granite, and 3 m below the surface 1,998: all of
that would be air. Put this line right after `var changed = false;`:

```
    if m.recipes.len == 0 { m.recipes.push(MaterialRecipe { .. });  m.names.push(""); }             // number 0 stays empty: to the world 0 is air
```

Then granite is 1, soil 2, water 6 (seen in the run). In `tests/matter/materials_test.goose` the numbers grow by one, too: line 93 `honey == 22 && m.recipes.len == 23`, line 123 `m.recipes.len == 22 && m.names.len == 22`, line 170 `var mass: i64[22] = [0; 22];`. `matter/materials` passed with these lines on WS4's `4686e43` (the 21 real materials, 24.9 s).

**2. WS4, `mods/agon.base/matter/ground.json`: `grass`, `snow` and `gravel` are missing.** The land shows them, with the looks of WS6, but nobody can dig them out as matter. Three rows with exactly these names are enough; the values are up to WS4.

**3. WS4, two places that do not compile together with the others.**
   - `src/main/check.goose` line 515 (WS1's file): `stuff.gravity = 9.81;`, but gravity lies in the rules now. Write `stuff.rules = matter::Rules { .. };`.
   - `src/matter/saves.goose` lines 35 and 36, `save_more_take`: the test `world/again` has two worlds of matter, and then Goose refuses `m.ties = copy(n.ties);` ("n may refer to m.ties"). It would stop the landing. Write `{ let own = copy(n.ties);  m.ties = copy(own); }`, the same for all ten lists there. Tried: it compiles and `world/again` passes.

**4. WS6, `src/render/land.goose`, `dress`: two small things.**

```
    let number = if is_known && known != 0 { known } else { OWN_LOOKS + i as! u32 };       // instead of `if is_known { known } else …`: never 0
```

and tell the world what flows, or water stays as hard as stone for a body. After `clear_ones(m, clear);`:

```
    var flows: u32[>..] = [];                              // nobody can stand on these
    for i in 0..m.recipes.len { if is_tagged(m.recipes[i].tags, "liquid") { flows.push(i as! u32); } }
```

and after `world::clear_recipes(w, clear);`:

```
    world::liquid_recipes(w, flows);
```

**5. WS1, `src/main/game.goose`:** WS1 and WS6 both changed the lines around `check::behind` in `agon_frame_end`. Take the lines of WS6 (`let ready = …`), and in the `else` the three lines of WS1 (`if !w.ready { world::create(…); }`, `w.anchor = view.anchor;`, `check::behind(…);`). `let LAND = true;` and
the call of `render::dress` in `reload_all`, after `world::reload(w, d)`, are in WS6's branch already.

**6. Order of landing:** WS2's data layer is in the base since v0.0.23, so `hills.json` is read now. Next WS6 (the picture; two lines from step 4 with it) and WS3 (this branch) in any order. Then WS4, **with steps 1 and 3 in it**, or the hills get holes.

## The real game window

The real game (PC build) with WS6's newest renderer (`3861a28`) and this branch, 640 x 360, software graphics, started, "Start" tapped, pictures after 5, 15, 30, 60 and 90 s, all opened: **the hills are there**: green land, stones, snow on far mountains, blue sky.
With everybody's newest state (see above) the same: hills, stones, blue sky.
Before that the window is **black**. When the graphics driver has the shaders stored: 5 s after the tap. When it has nothing stored, on this busy computer without a graphics chip: picture 1 after 10 s, picture 2 after 26 to 60 s, and the whole game stands still in between, because this software driver translates only when a shader is
first used. In a quiet moment that was 11.0 s for the pages (WS3) and 11.2 s for the light (WS6). For the phone see "The phone" above. (WS6 shows a line of text and a rough view meanwhile, on its branch.)
The same with WS4's branch in it as well (with the steps 1, 3 and 4 from above): the hills are there too, granite is 1.

**One thing for WS6, two lines, no cost: soft borders far away.** On mountains 1 to 3 km away the borders between grass, soil and rock are made of small squares, 1 to 3 pixels wide: every cell has one material. Your picture takes the mean of many frames, so let every pixel
take one of the cells around it by luck, the near ones more often: the mean is the exact blend. In `shaders/render/world.glsl`, right before `#include "../world/trace.glsl"` (which has to be the one of this branch: `TRACE_LUCK` is new):

```
#include "random.glsl"
#define TRACE_LUCK random3(uvec3(gl_GlobalInvocationID.xy, frame.count.x))
```

Tried in the real game, same world, same place, both pictures opened: the squares are gone, the colours blend.

## Request to WS8: let pieces fall, and carry them

`world::fall(w, out, hands)` moves all loose pieces by one tick, and carries what somebody holds (`Hold`), the same bits on every device (`world/falls`, `world/hands`, `world/again`). Nobody calls it yet. In `src/session/session.goose`, `run_tick`, inside `if runs {`, right after `matter::step(…)`:

```
        var hands: world::Hand[>..] = [];
        for &p in s.crowd { let seat .= s.seats[p.who.slot];  if seat.holds { hands.push(world::Hand { id: seat.piece, grip: seat.grip, to: seat.to }); } }
        var fell: core::PieceId[>..] = [];
        world::fall(w, fell, hands);                                            // loose pieces fall, hands carry
        for x in fell { let p, there = world::piece(w, x);  if there { lies_at(s, x.id, p.at, false); } }
```

Tried word for word in WS8's `11f5873`: `world/again` says "run_tick lets pieces fall: yes", 0 of 675 ticks differ. And in the stand-in `tests/session/toy/world/world.goose`: `struct Hand { id: core::PieceId = core::PieceId { .. }, grip: core::FinePos = core::FinePos { .. }, to: core::FinePos = core::FinePos { .. } }` and `fn fall(w: World&, out: core::PieceId[>..]&, hands: const Hand[:]) {}`.
`world/again` finds out by itself who calls it, so it stays right before and after. When WS5's `solid` moves pieces, both go away again.

Two more, for `.agonpiece`, which the world reads and writes now:

1. `src/session/act.goose`, `join_world` (line 385) gives the world the whole file, with "AGONPIEC" in front and squeezed. The world only reads what `piece_file` wrote, so it says no, and the body is not there. Unpack it first, as `place_piece` does. Today nobody has a look (`body` is 0), so nothing is broken yet.
2. `piece_wrap` should write the names of the materials beside the content, or a door of oak becomes one of glass in a game with other mods. The numbers stand in front of the content, 4 bytes each: byte 0 is the version, then how many there are (one byte below 128), then the numbers.

## State

- **Steps 1 and 2 of `docs/WORKSTREAMS.md` §6 run, without `Grab`. Step 3 (pages) works.** Plans:
  `docs/plans/ws3-exact-edits-terrain-regions.md`, `docs/plans/ws3-pages.md`
- **Gives to others:** `world`, `edits.glsl`, `trace.glsl`, page buffers, region bytes and hashes, the kind `terrain`
- **For WS1, WS4 and WS6: the numbers of the materials.** See "The numbers of the materials, step by step" below.
- **For WS8: let pieces fall.** See "Request to WS8" below.
- **For WS4 and WS6, solids made of particles look as if they float:** nothing on the side of WS3 draws particles, and nobody else does yet: `shaders/matter/skin.comp` (ARCHITECTURE §6.2) is in no branch. When it is written, let the
  surface lie half a cell of the matter's level farther out: subtract `0.5 * cell` from the distance, for solids only, not for water. By the numbers of WS4 that closes both gaps: 3 cm over the ground (half a cell is 3 cm), and 5.4 to
  5.8 cm between two solids (each comes 3 cm nearer). The price: a block of 25 cm looks 31 cm wide; with cells of 3 cm near the player, half of that.
- **Requests to other workstreams:** WS8: swimming can begin: `world::liquid` at the feet and at the eyes. WS4 or WS6, whoever loads the recipes: call `world::liquid_recipes`
  and `world::clear_recipes` with the numbers of the recipes that flow and that light goes through. WS1: `tools/screenshot.py` line 263: Xvfb sometimes needs longer than 10 s to close on a busy computer, then `app/shell` fails. WS7 and WS8: a stroke under the finger: `world::preview`, `preview_point`, `preview_end` in the frame
  in which the real edit has arrived
- **Blockers:** none
- **Tools of this workstream:** `tests/world/tools/`: `quick.sh` (one test), `look.sh` (one picture), `push.py` (GitHub)
