# WS3 — World & Infinite Distance ("Architect") — status

## Handover (read this first)

Updated: 2026-12-23 19:20 UTC. Everything is committed; nothing runs in the background.

- **Where:** chat `9ccea6b51ed630d667724fb5`, folder `/workspace/chats/9ccea6b51ed630d667724fb5`, branch
  `freebuff/9ccea6b51ed630d667724fb5` (goes on from `freebuff/a05539d6d8dbb2437e6d64ad`). `freebuff git push <branch>` brings it to GitHub.

**Done**

- **The exact world (steps 1 and 2, without Grab)** on both halves: landscape, all shapes, Add, Remove, Paint, Flatten, strokes, levels, any
  number of edits in one place. The index (100,000 edits: 5 µs for a new one, 12 µs for a question, 44 MB). `distance`, `raycast`,
  `ray_from`, `sdf`, `connected`, `at_level` on the processor.
- **Exact-distance truth test:** `world/truth` passed at every size and level (17:33 UTC, before the shader changes below). What was wrong:
  strokes (nearest ball straight across instead of leaning to the thicker end), tubes and round-edged blocks when huge (root minus
  radius lost its last digits). Balls and rings were right.
- **The far view (step 3, pages)** reaches the ground. Looked at, zoomed, beside exact pictures: 1.7 m, 60 m down, 60 m to the horizon,
  300 m, 2 km. It showed sky because nobody asked for the coarse levels first, bricks ran out (smooth ground baked as fine as a pixel),
  and rays that skim over ground ran out of steps. `world/view` compares ready pages with the exact world: 0 wrong.
- Rays climb to any level where no small edit is near (`P_DUST`): in the rays I logged, 30 steps to 1.2 km towards the sun instead of 96.
  A page shows the material that lies at the surface (`skin`). Stones much smaller than a cell are left out.

- **Rays are about three times cheaper.** Every baked page now has a *plate*: two parallel planes that hold all of its surface. A ray looks at a
  coarse page first; passes it if it goes beside the plate; else goes to the plate at once and looks finer there. Distances are only asked for on
  the finest level. Counted at the phone's size (1200 x 540, 1.7 m above the ground): 7.2 looks and 7.7 samples for a pixel's ray instead of 43.9
  and 38.6; 4.7 looks for the ray to the sun instead of 86.8. By Arm's compiler for the slowest phone with a Mali-G715: 1.59 ms + 0.89 ms =
  **2.5 ms** (docs/PLAN.md §5 allows 2.2 to 3.3 ms). Not measured on a phone; beams (about 0.1 ms) and normals are not in it.
- **Tests with assertions for rays:** `world/rays` (landscape, thin poles, balls, plates) and `world/rays_edits` (random edits of 1 cm to 1.9 km):
  every pixel's ray is compared with the exact ray. No ray goes through something, none ends too early, no holes.

**Not good yet**

- **Near small edits rays are still dear:** 42 looks for the ray to the sun beside things of 1 cm, 64 beside thin poles. `blocks.comp` marks a whole
  block when a small edit lies near it (`b_dust`). It should mark only the pages it lies in.
- **Straight creases in the landscape**, seen by zooming in. `where` tables are interpolated in straight lines between the corners of
  2^grid cells (`even_out` in terrain.goose, `w_even_out` in terrain.glsl); exact pictures hide it (`for_pictures` turns it off).
- **Not run in this chat yet:** the whole suite, the APK.

**Next, in this order**

1. Dust per page (see above), then `world/rays`, `world/rays_edits` again.
2. Count and look at 60 m, 300 m, 2 km and higher at the phone's size: `TEST=view THREADS=2 tests/world/tools/look.sh /tmp/a.png
   "hills 1 0 0 60 40 -6 60 1200 540 60" 580 > /tmp/a.txt; python3 tests/world/tools/cost.py /tmp/a.txt`.
3. The creases: smooth steps (3t² - 2t³) instead of straight lines, in terrain.goose and terrain.glsl alike; then `halves`, `halves_edits`, `truth`.
4. Tests with assertions `world/pages`, `world/live`. Bring `docs/plans/ws3-pages.md` up to date (plates, lists of two words, dust, sharpness).
5. Clear matter in pages (plan §5), previews. Fewer lists (they take 16 MB now, 8 would do).
6. Land with `scripts/land.py` (push first; afterwards go back to the commit before the APK). 7. Grab, storage (step 5), pieces (4), travel (6).

**Tools**

- Pictures: `python3 tests/world/tools/build.py look view`, then `tests/world/tools/look.sh out.png "hills 1 0 0 60 40 -6 60 320 180"` (exact) and
  `TEST=view tests/world/tools/look.sh out.png "hills 1 0 0 60 40 -6 60 320 180 14"` (pages); `compare.py`, `zoom.py`. `AGON_PART=2..5`: one part
  of the light (only in `view`; in `look` it does nothing yet); `AGON_RAY="x y"`: the steps of one ray.
- Arm's compiler lies in /tmp and is gone after a restore: `curl -L https://artifacts.tools.arm.com/arm-performance-studio/2026.7/Arm_Performance_Studio_2026.7_linux_x86-64.tgz`
  (862 MB, free), unpack only its folder `mali_offline_compiler` below `/tmp/agon-tools/arm/`.
- **Known limits** and the plan against them: `docs/plans/ws3-exact-edits-terrain-regions.md` §10.

## State

- **Steps 1 and 2 of `docs/WORKSTREAMS.md` §6 run, without `Grab`. Step 3 (pages) is being built.** Plans:
  `docs/plans/ws3-exact-edits-terrain-regions.md`, `docs/plans/ws3-pages.md`
- **Gives to others:** `world`, `edits.glsl`, `trace.glsl`, page buffers, region bytes and hashes, the kind `terrain`
- **Requests to other workstreams:** none yet
- **Blockers:** none
- **Tools of this workstream:** `tests/world/tools/`: `quick.sh` (one test), `look.sh` (one picture), `push.py` (GitHub)
