# WS3 — World & Infinite Distance ("Architect") — status

## Handover (read this first)

Updated: 2026-12-23 18:17 UTC. Everything is committed; nothing runs in the background.

- **Where:** chat `a05539d6d8dbb2437e6d64ad`, folder `/workspace/chats/a05539d6d8dbb2437e6d64ad`, branch
  `freebuff/a05539d6d8dbb2437e6d64ad`. The same branch is on GitHub (`python3 tests/world/tools/push.py` brings it there; if it says
  "rate limit exceeded", wait some minutes and run it again).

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

**Not good yet**

- **Rays cost too much for the phone.** Counted at 320 x 180 (pixels three times as wide as on the phone, so the phone will need more):
  33 looks and 39 samples for a pixel's own ray from 1.7 m, 24 and 29 from 60 m; rows where rays graze over the ground 50 to 90. By Arm's
  compiler a look is 0.8 cycles of arithmetic; with guessed 0.3 for a sample and 1.2 for the rest of a step that is **about 6 to 8 ms for the
  eye's rays alone**. docs/PLAN.md §5 allows 2.2 to 3.3 ms for all rays of a picture. An estimate by hand, not a measurement on a phone.
- **Straight creases in the landscape**, seen by zooming in. `where` tables are interpolated in straight lines between the corners of
  2^grid cells (`even_out` in terrain.goose, `w_even_out` in terrain.glsl); exact pictures hide it (`for_pictures` turns it off).
- **Not run since `terrain.glsl` and `edits.glsl` changed:** `halves`, `halves_edits`, `smooth`, `ask`, `look`, `memory`, the whole suite, the APK.
- From 2 km, 8,154 requests found no free brick meanwhile: the picture was whole, but coarser than it should be at first.

**Next, in this order**

1. `for t in halves halves_edits smooth ask; do tests/world/tools/quick.sh world/$t; done`: must say 0 differ.
2. Count at the phone's size, one view at a time, in the background (two at once were cut off and gave nothing):
   `TEST=view THREADS=4 tests/world/tools/look.sh /tmp/a.png "hills 1 0 0 1.7 40 -4 60 1200 540 8" 110`, then `... 0 0 60 40 -6 60 1200 540 8`.
   Then make rays cheaper in `trace.glsl`: the test with two places that skips a whole page also on coarse levels (now only on the last
   one); less arithmetic in `t_look`; sun rays end above the highest ground (the test follows them for 20 km). `python3
   tests/world/tools/cost.py` prints the cycles; let it also multiply by the counts and add bake.comp and blocks.comp; report ms against 16.7.
3. The creases: smooth steps (3t² - 2t³) instead of straight lines, in terrain.goose and terrain.glsl alike; then 1. again and `truth`.
4. Tests with assertions `world/pages`, `world/rays`, `world/live`. Bring `docs/plans/ws3-pages.md` up to date (levels from coarse to fine, words, dust).
5. Clear matter in pages (plan §5), sharpness when bricks run short, previews.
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
- **Blockers:** none. `freebuff git push` answers "This chat has no connected GitHub repository" here
- **Tools of this workstream:** `tests/world/tools/`: `quick.sh` (one test), `look.sh` (one picture), `push.py` (GitHub)
