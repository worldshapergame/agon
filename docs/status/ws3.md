# WS3 — World & Infinite Distance ("Architect") — status

## Handover (read this first)

Updated: 2026-12-24 03:13 UTC. Everything is committed; nothing runs in the background.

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
- **Together with the others:** the world is in the common base on GitHub. `freebuff-base` = Agon v0.0.20 (8389a6f), landed on 2026-12-24 at 02:54 with `scripts/land.py`: 87 of 87 tests passed in 430 s, the APK
  was built (not started on a phone). In it: doors, previews, own strokes before the host answers, the cure at soft edits, the fast first start and the patch of WS2. **Loose pieces and the cure for slits in doors are
  only on the branch (e66b0f5), not in the base:** their landing was stopped at 03:07 after 46 of 90 tests, none failed. The host took a third to a half of the computing time (`vmstat`, last column), tests ran 3.5 times
  as long as an hour before, and it would not have ended in time. Land them first: `python3 scripts/land.py -m "…"`. Close to the limit of 120 s on a busy computer: `world/pages_edits`, `world/live`, `world/rays`. So do nothing heavy beside a landing.
- **Loose pieces, steps 1 and 2** (`src/world/piece.goose`, plan and numbers: `ws3-pieces.md` §5): `add_piece`, `set_piece`, `remove_piece`, `piece` work, edits with `on` are solid and seen, a hole in a door is no
  hole in the wall. `world/pieces`, `world/moved`, `halves_edits` with three pieces: nothing wrong. **Not yet: the place of a piece is in no file** (after opening a world its edits are there, but not seen
  until somebody calls `add_piece` again), `.agonpiece`, `detach`, falling and rolling.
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
- **Far away:** white gravel is missing, borders of materials are jagged by 1 or 2 pixels, rims of ditches 200 m away have teeth of 1 to 3 pixels, thin
  overhangs are cut off. Cells are about as wide as a pixel there.
- Very wide soft shadows (a ball 10 m up) have faint steps where a page ends: how near a ray to the sun passes something is known only in pages it enters.
- 2 km: in the first frames after a jump about 1,300 to 1,900 pages find no brick, so they are one level coarser until the sharpness has adapted (10 frames).
- **Not run in this chat:** any real phone. On the virtual one only the start page and the first tap were tried; the world cannot be seen in the game yet, so doors were not.

**Found out: the "straight creases" were not in the ground.** They came from my test pictures: `view.comp` measured how much sky is open in cells, so
one saw where pages of another level begin. It counts in widths of a pixel now, and the steps are gone. Smooth steps (3t² - 2t³) between the
corners of the wide cells in `even_out` were tried and thrown away: the corners lie so close together that straight lines are better. With smooth steps the ground
became a fine staircase and the pictures got less like the exact ones (3.2 to 4.3 of 255). Do not try that again. Fine dashes along the borders
of pages came from slopes that asked a free page next door; all four places of a slope now lie in one page (also cheaper: 2.65 instead of 3.89 cycles).

**Next, in this order**

1. **Land what is on the branch** (see above). Then **loose pieces**: `docs/plans/ws3-pieces.md`, step 3: save them (the place of a piece in its region and in the number of the world), then `.agonpiece`.
2. What the others asked for: `ground_at(p)` for WS4 in place of `shaders/matter/walls.glsl`; WS6 can put `shaders/render/world.glsl` onto `trace.glsl` now
   (next *other* recipe inside clear matter: `met.next`, `met.clear`; what lies at a point: `trace_recipe`; what moves: not yet).
3. Grab, faint steps in wide shadows, `let_go` (regions that nobody is near leave the memory: `ws3-storage.md` §7), travel (6).

**Tools** (this computer has 4 cores now, 2 before the last restart: run three or four things at a time, not more)

- Build tests: `python3 tests/world/tools/build.py rays rays_edits pages pages_edits live building clear sharp sharp_fly regions saved liquid flush room doors preview strokes sure pieces moved thin view look`. Run one: `TEST=live AGON_ONLY=moves THREADS=1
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

## State

- **Steps 1 and 2 of `docs/WORKSTREAMS.md` §6 run, without `Grab`. Step 3 (pages) works.** Plans:
  `docs/plans/ws3-exact-edits-terrain-regions.md`, `docs/plans/ws3-pages.md`
- **Gives to others:** `world`, `edits.glsl`, `trace.glsl`, page buffers, region bytes and hashes, the kind `terrain`
- **Requests to other workstreams:** WS8: swimming can begin: `world::liquid` at the feet and at the eyes. WS4 or WS6, whoever loads the recipes: call `world::liquid_recipes`
  and `world::clear_recipes` with the numbers of the recipes that flow and that light goes through. WS1: `tools/screenshot.py` line 263: Xvfb sometimes needs longer than 10 s to close on a busy computer, then `app/shell` fails. WS7 and WS8: a stroke under the finger: `world::preview`, `preview_point`, `preview_end` in the frame
  in which the real edit has arrived
- **Blockers:** none
- **Tools of this workstream:** `tests/world/tools/`: `quick.sh` (one test), `look.sh` (one picture), `push.py` (GitHub)
