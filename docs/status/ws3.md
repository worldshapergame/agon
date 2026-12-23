# WS3 — World & Infinite Distance ("Architect") — status

## Handover (read this first)

Updated: 2026-12-23 18:15 UTC

- **Where:** chat `a05539d6d8dbb2437e6d64ad`, folder `/workspace/chats/a05539d6d8dbb2437e6d64ad`, branch
  `freebuff/a05539d6d8dbb2437e6d64ad`. The same branch is on GitHub (`python3 tests/world/tools/push.py` brings it there).
- **To resume, run:** `git status --short; for t in truth halves halves_edits index ask; do tests/world/tools/quick.sh world/$t; done` and
  go on with "Next".
- **Done (steps 1 and 2 without Grab):** the exact world on both halves: landscape, all shapes, Add, Remove, Paint, Flatten, strokes,
  levels, any number of edits in one place, 0 bits differ. The index (100,000 edits: 5 µs for a new one, 8 µs for a
  question, 44 MB). `distance`, `raycast`, `ray_from`, `sdf`, `connected`, `at_level` on the processor.
- **Exact-distance truth test:** `world/truth` passes at every size and level (17:33 UTC). What was wrong: strokes (nearest ball straight
  across instead of leaning to the thicker end), tubes and round-edged blocks when huge (root minus radius lost its last digits).
- **In work: step 3, pages** (plan `docs/plans/ws3-pages.md`). They run. `world/view` draws through pages and compares ready pages with
  the exact world (0 wrong). **The far view is fixed**: looked at from 1.7 m, 60 m (down and to the horizon), 300 m, 2 km beside exact pictures.
  It showed sky because nobody asked for the coarse levels first, bricks ran out (smooth ground baked as fine as a pixel), and rays that skim
  over ground ran out of steps. Rays now climb to any level where no small edit is near (`P_DUST`): a sun ray needs 30 steps to 1.2 km, not 96.
- **Found by zooming in, not fixed yet:** straight creases in the landscape. `where` tables are interpolated in straight lines between
  corners of 2^grid cells (`even_out` in terrain.goose and terrain.glsl); exact pictures hide it (`for_pictures` turns it off). Fix: smooth steps.
- **Next:** 1. Milliseconds with Arm's compiler (`tests/world/tools/cost.py`, to be written). 2. The creases, then `halves`, `halves_edits`,
  `truth`, `smooth` again. 3. Tests with assertions `world/pages`, `world/rays`, `world/live`. 4. Clear matter in pages (plan §5), sharpness
  when bricks run short, previews. 5. Land with `scripts/land.py` (push first; afterwards go back to the commit before the APK).
  6. Grab, storage (step 5), pieces (4), travel (6).
- **Pictures:** `python3 tests/world/tools/build.py look view`, then `tests/world/tools/look.sh out.png "hills 1 0 0 60 40 -6 60 320 180"` (exact) and
  `TEST=view tests/world/tools/look.sh out.png "hills 1 0 0 60 40 -6 60 320 180 14"` (pages); `compare.py`, `zoom.py`. `AGON_PART=2..5`: one part
  of the light; `AGON_RAY="x y"`: the steps of one ray.
- **Known limits** and the plan against them: `docs/plans/ws3-exact-edits-terrain-regions.md` §10.

## State

- **Steps 1 and 2 of `docs/WORKSTREAMS.md` §6 run, without `Grab`. Step 3 (pages) is being built.** Plans:
  `docs/plans/ws3-exact-edits-terrain-regions.md`, `docs/plans/ws3-pages.md`
- **Gives to others:** `world`, `edits.glsl`, `trace.glsl`, page buffers, region bytes and hashes, the kind `terrain`
- **Requests to other workstreams:** none yet
- **Blockers:** none. `freebuff git push` answers "This chat has no connected GitHub repository" here
- **Tools of this workstream:** `tests/world/tools/`: `quick.sh` (one test), `look.sh` (one picture), `push.py` (GitHub)
