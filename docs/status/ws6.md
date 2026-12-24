# WS6 — Spectral Path Tracer ("Prism") — status

## Handover (read this first; refreshed 2026-12-24, 02:36 UTC)

| Number (all run on 2026-12-23 and 24) | Before this chat's work of the evening | Now |
| --- | --- | --- |
| Rays in WS3's landscape, by count, from 1.7 m / 60 m | 8.0 / 7.7 ms | 4.2 / 4.4 ms |
| All of the picture with them, by count (limit 8.2) | about 11.5 ms (reckoned, not run) | 7.5 … 8.1 ms |
| Colour difference to the truth, `noon` / `evening` / `optics` | 0.55 / 2.09 / 0.35 | 0.58 / 2.09 / 0.35 |
| Colour difference in the moving pool, squares of 16: half / 95 of 100 are under | 1.95 / 4.24 | 1.44 / 3.57 |
| Floor in the shade under water beside the truth: red / green / blue | 1.14 / 1.07 / 0.96 | 0.96 / 1.01 / 1.00 |
| Light in WS3's landscape beside an exact picture (new), 1.7 m / 60 m | 0.993 / 0.989 at 00:03 | 0.994 / 0.995 |
| the same, squares of 12 inner pixels: 95 of 100 are off by less than | 4.1 % / 6.4 % at 00:03 | 3.6 % / 3.9 % |
| the same, the darkest 3 of 100 places: light | 0.948 / 0.926 at 00:03 | 0.971 / 0.994 |
| **Sun only 8° high**, landscape: rays by count, 1.7 m / 60 m | not measured | 5.2 / 5.5 ms; with its light right 5.8 / 6.4 |
| the same, all of the picture (limit 8.2) | not measured | **8.5 … 9.2 ms; with its light right 9.1 … 10.0: over the limit** |
| the same, light beside the exact picture | 0.929 (60 m) | 0.980 / 1.013 with the repair in the door to WS3's world |
| Render tests | 8 of 8 | 10 of 10 (new: `render/land`, `render/door`) |

- **Branch:** `freebuff/d4565e630e4e1c82f33b4191`, on GitHub under the same name. `freebuff-base` (`7b5dc58`, v0.0.18, with WS3's world) is merged into it; all 8 render tests pass on that
- **Landed:** everything up to 17:17. **Not landed:** what came after `cdebc75`: sharp caustics, cheap rays, water
- **Done in this chat, and checked**
  - **The renderer reaches WS3's real world now, in the repository** (`shaders/render/world.glsl`). Two worlds are behind that door: `WORLD=1` is the
    game's, WS3's `trace.glsl`; `WORLD=0` is the few bodies of the test scenes. The game gets the real one without doing anything; a test says
    `shows_stand_in: true`. New test `render/land` (68 s): WS3's landscape beside an exact picture that the test makes itself
    (`shaders/render/exact.comp`): sun 38° high, from 1.7 m: light 0.994, 95 of 100 squares less than 5.1 % off; sun 8° high, from 60 m: 0.976 and 13.4 %.
    (Small pictures, 240 × 108 inside, few frames; the numbers in the table are from a phone's full size)
  - **The same bodies through both doors** (new test `render/door`, 55 s): gold, glass, a pool, matt balls, once in WS3's world and once in the test world. It
    found four faults, now repaired: gold was speckled black (a ray that went on from a mirror met the same mirror again); rays went on behind glass
    and mirrors as thin as at their start and asked WS3's world for much finer pages than needed; paths of sunlight began 200 m up, and WS3's world
    is as fine for a ray as the farthest place it may get to needs, so they saw blocks of half a metre: light under water was missing in blocks, the bright spot
    behind glass and the glow beside gold were missing (now they come down in four pieces, `find_down`); and `render::look_of` stopped the program at its first call.
    Now both pictures have the same light (1.000), half of all squares of 8 are under 0.55 % off, 95 of 100 under 9.2 % (before: 1.15 and 48)
  - **WS4's recipes become looks by themselves** (`take_recipes` in `render::frame`), also when somebody turns a knob. `render::clear_ones(m, out)` tells which
    of them light goes through; whoever loads the recipes has to give that list to `world::clear_recipes`
  - **Still wrong in WS3's world, seen in `render/door`:** a bright line, one or two pixels wide, at the foot of the white wall, and faint borders across the balls.
    Both come from the way out of the surface as `t_normal` gives it: where wall and floor meet it takes the mean of both, and that faces the sun more than either
  - **Rays cost 4.2 and 4.4 ms instead of 8.0 and 7.7** (two views, 1.7 m and 60 m above the ground). For the first time these are real rays: this
    renderer drew WS3's landscape through WS3's own `trace.glsl` (their branch, `74f10c6`) at a phone's full size, and every step was counted.
    What was wasteful, and what each repair saved: plan, §4
  - **All of the picture with those rays: 7.5 … 8.1 ms**, by Arm's compiler (plan: 5.8 … 8.2). Without rays 3.3 … 4.0. The repairs in water cost 0.1 to 0.2 of it.
    The old 3.4 ms for rays was only a guess; the truth was about 8, so before today's repairs the picture took about 11.5 (reckoned, not run)
  - **The picture stayed the same.** All 8 render tests pass. Colour difference to the truth (half of the picture is under it): `noon` 0.58,
    `evening` 2.09, `optics` 0.35; before these repairs 0.55, 2.09 and 0.35. Light: 1.000, 0.960, 0.987; before 1.000, 0.960, 0.988.
    **One thing had not stayed the same, and this file said it had:** in the landscape one of the savings took light away. See below
  - **Three faults in water are gone.** Looked at beside the truth in the whole pool with moving water
    (`images/4744845-20261223-2314-light-water-moving-beside-truth.png`: the truth above, ours below):
    - What waves mirror has clean edges: each pixel finds it for itself now (`light.comp PASS=2`)
    - No borders of cells and no dark notches from near by: of the wider cells a pixel reads three and blends them
    - The floor in the shade has its true colour. Red, green, blue beside the truth: 0.96, 1.01, 1.00; before 1.14, 1.07, 0.96. The wall in the
      shade under water: 1.05, 0.96, 0.99 at most; before up to 1.38, 1.13, 1.03. Two causes: Specter's numbers for water took too much blue,
      and light that came through water was treated as three colours and not as wavelengths
    - Colour difference in the pool, squares of 16 pixels: half are under 1.44 (before 1.95), 95 of 100 under 3.57 (before 4.24)
  - **The landscape has an exact picture now, and it found a fault.** Its old reference was this same renderer in a slow setting, so faults of
    both stayed hidden. Now a plain path tracer goes through WS3's landscape: every path by itself, 8 surfaces deep, no memory, no filter, no
    shared rays (`ws6-tools/land/exact.py`; it needs WS3's branch, so it is not in the repository). The sun's light was right (0.999 of it).
    Light from sky and ground was too little: on a steep slope by 24 %, at the edge of a hollow by 43 %. The cause was a saving of the same
    evening: bounce rays that begin three times as wide as they are off the surface. Now they begin once as wide: these places get 0.95 to 1.00
    of that light, and it costs 0.1 to 0.2 ms. Picture: `images/4744772-20261224-0027-light-landscape-repaired.png`
  - **With a low sun two more things came out** (`images/4744747-20261224-0052-light-landscape-evening-sun.png`)
    - A strip of sunlight on a hillside was nearly gone. A ray to the sun looks at the far world in blocks as large as the sun's disc is
      wide there; that makes a far ridge too high. Looked at twice as fine (`T_TRY` 6 = 0.5 in WS3's `trace.glsl`), the light is 1.013 of the
      exact, and 95 of 100 squares are less than 9.9 % off instead of 28.8 %. At noon it changes nothing one could see and costs 0.2 ms: then
      the view from 60 m comes to about 8.3 at most (reckoned: 8.1 and 0.2), just over the limit too.
      The repair is in the door, `shaders/render/world.glsl`
    - Rays to a low sun run much farther. So **8.2 ms are kept with a high sun only**
  - **The sun goes as the world's day does** (`render::sun_of_day`): the rule of WS4's `matter::sun_way` word for word, checked against 33 numbers their
    own code gave (0.0 off). It is a copy for now, because their function is not in the base. When it is: in `render::frame` ask `matter::sun_way(m, m.now)`,
    and `sun_of_day`, `DAY_LENGTH`, `DAY_START` go. Test pictures keep a fixed sun (`follows_day = false`).
    A sun that moves does no harm: beside one that stands where it ends, 95 of 100 squares are less than 0.4 to 1.2 % off by day, 2.9 % just before sunset
    (`picture.py … day <tick> <ticks a frame>`, `ws6-tools/day.py`)
  - Remembered light was broken in large landscapes: only the first 4,096 of 33,000 waiting patches ever got their look. Repaired
  - **Lines of light under water are sharp** (earlier today): 0.980 of them in the right places in still water, 0.912 in moving water (1 is perfect)
- **Not in these milliseconds:** waiting for memory outside the chip; a view full of water. That one costs 0.5 to 0.9 ms more, so it may go over 8.2
  (reckoned from single counts, not run). **No phone was measured**
- **From others** (looked at 01:48): WS3's `trace.glsl` is in. WS2's data layer (`src/data`) is not. `matter::sun_way` is only on WS4's own branch
  (`c1ef8826…`, `src/matter/light.goose`), and `Matter` in the base has no rules of the day yet, which it needs
- **Next, in this order**
  0. The low sun: 9.1 … 10.0 ms have to get under 8.2. Of that 2.4 ms are rays to the sun (`sun.comp PASS=2`, `light.comp PASS=1`, 60 m). First idea: beams of
     8 × 8 pixels tell only from where on nothing is in the way; let them also tell where *everything* is in the shade of a far ridge
  1. See the picture in the running app and on a phone, with the real milliseconds of every pass (`gfx::times`), as soon as the app shows it
  2. When WS2's data layer is there: the body of `read_light` in `src/render/light.goose` becomes `return data::item(d, "light", name, v);`
  3. Count the milliseconds of the rays with the new door (the last count, 4.2 / 4.4, is from before it: sunlight now comes down in four pieces)
  4. Speed control: inner size by the measured milliseconds; `hooks.glsl`; `lamp`
- **To go on** (from the workspace of the chat, on this branch):
  ```bash
  git log --oneline | head -5 && git status --short
  python3 scripts/test.py --show render                                            # 90 s on four cores; also fetches the tools
  export PATH=$(dirname $(find /tmp/agon-toolchain -name goose -type f | head -1)):$PATH
  python3 -m venv /tmp/venv && /tmp/venv/bin/pip install numpy pillow              # for the comparisons
  goose build -o /tmp/truth tests/render/truth/truth.goose && /tmp/truth check
  python3 tests/render/budget.py --parts --compiler <malioc>                       # 15 s; Arm Performance Studio, free of charge
  python3 tests/render/study/counts.py                                             # a phone's full size, two views: 80 s
  # lines of light beside the truth. Two truths, still (0) and moving (0.4 s), 100 s each on every core; then half a minute each
  for n in 1 2; do /tmp/truth picture tests/render/study/near.scene 480 270 100 /tmp/still$n.pfm $n 0 only
                   /tmp/truth picture tests/render/study/near.scene 480 270 100 /tmp/moves$n.pfm $n 0.4 only; done
  python3 tests/render/picture.py pool 64 64 1                                     # builds the program: again after every change in src/
  /tmp/venv/bin/python tests/render/study/phone.py /tmp/still1.pfm,/tmp/still2.pfm
  /tmp/venv/bin/python tests/render/study/phone.py /tmp/moves1.pfm,/tmp/moves2.pfm moves
  # the whole pool, moving
  python3 tests/render/picture.py pool 960 540 96 --exposure 0.00004 --out pool-moves moves       # 60 s
  /tmp/truth picture tests/render/golden/pool.scene 960 540 420 /tmp/pool-moves.pfm 1 1.6         # 7 minutes
  /tmp/venv/bin/python tests/render/study/pool.py /tmp/pool-moves.pfm build/pictures/pool-moves.pfm /tmp/beside.png
  # rays in WS3's landscape: a copy of their branch in /tmp/land; then this renderer into it, both views, what they cost (tools as above, in ws6-tools/)
  python3 ws6-tools/landsync.py && ws6-tools/land2.sh new 24                       # 75 s
  # WS3's landscape at a phone's full size beside the exact picture, with what is in the repository: three views, 2 minutes each; then where it is off
  ws6-tools/fullland.sh full && python3 ws6-tools/fromlight.py full-60 && python3 ws6-tools/exactdiff.py full-60x full-60o 60
  # the pool of render/door from above, in WS3's world, and how many paths of sunlight get where: 25 s
  ws6-tools/one.sh name
  freebuff git push freebuff/d4565e630e4e1c82f33b4191
  ```
  All decisions: `docs/plans/ws6-spectral-core-and-first-light.md`
- **Done before and tested** (all of it landed)
  - Exact truth renderer (`tests/render/truth/`), three scenes with their truth pictures
  - Spectral core, metals, glass, water, gloss and the eye in Goose; sky and sun
  - Eye rays, sun with soft shadows, bounced light, remembered light, filter, gathering at output size
  - Caustics with parted colours; light under water; mirrors and glass stay sharp while walking
  - Display as Specter's: CAM16 as a colour cube, a light meter, an eye that adapts
  - The kind `light`: `mods/agon.base/light/{sky,eye,quality}.json`, `src/render/light.goose`, `render::reload`
  - `add_pass`, `use_pipeline`; `Stats` tells the chip's milliseconds of every frame; the picture follows the window's size by itself
  - Seen in the real program in a real window, in a copy in which the page Check this phone is closed (`ws6-tools/app-trial/`)
- **Beside the full truth** (measured at 17:16, before today's work on caustics; `render/golden` gives the same for `noon` and `evening` since): median
  colour difference (CIEDE2000; about 1 can just be seen): `noon` 0.51, `evening` 1.70, `optics` 0.44; light 1.000, 0.951, 0.990

---

Updated: 2026-12-23

- **State:** running; first light, shadows and caustics stand, on a stand-in for the world
- **Plan:** `docs/plans/ws6-spectral-core-and-first-light.md`
- **Gives to others:** `render`, the finished picture and its times, the kind `light`, passes for mods
- **Screenshots:** in `images/`, names with `light-`: glass, gold and gem; evening sky; water with caustics; the real program; WS3's land
- **Never run yet:** on a phone. In the real program only as a trial on a PC: it opens on the page Check this phone and shows the
  picture only when that page is closed, and closing it ends the program

**What does not look right yet**

- Glass as the eye sees it: no parted colours, no light that goes back and forth inside. Prism and gem are too dark in places
- An eye under water is not handled
- What is seen through moving waves is only as fine as the inner size
- Light from waves that moves over a dry wall is too soft: the finished picture still joins 16 frames there
- From near by the edge of the sunlit floor under water is soft and uneven; the truth has a clean line there. Paths are 4 cm apart, and each fades out over that
- The sunlit floor under moving water is 3 % too dark, its red 5 %. 2 % of that is missing in the direct light, in the bright lines, and only when the water
  moves (still: 1 %). It is not the cells: seven of their settings changed nothing (`ws6-tools/lost.py`)
- Landscape: far rocks at the edge of what a pixel can show differ from the exact picture; the darkest corner of a hollow is too bright
- Shadows of things that nearly touch are too light within a few pixels
- The evening sky lacks 4 to 9 % of its red and green
- No sunlight by way of glass or water beyond 256 m
- Faint bands on the rough copper ball in `optics`

**Requests to other workstreams**

- **WS1:** let the app show the picture when the page Check this phone is closed, and its passes' times (`gfx::times`) on the phone.
  Nobody calls `render::resize`; `frame` now looks at `gfx::surface_size()` itself, so nothing is left to do there
- **WS2:** a reader for one item by its name (`data::item`) in the contract: the items of `light` have different fields
- **WS3:** in `trace_open`, `T_TRY(6)` 0.5 instead of 1.0, or another way to keep far ridges from growing: see the low sun above. And `trace.glsl` that finds the next *other* recipe inside clear matter, says what lies at a point, and tells what moves
- **WS4:** in `MaterialRecipe`: how strongly colours part, thin films, and whether a thing is clear; how a water surface moves
- **WS8:** where the sun stands: `render::frame` is not told

**Where the documents do not fit**

- `ARCHITECTURE.md` §7.1 has no pass for caustics; §7.2 names neither Specter's caustics files nor `appearance`
- `ARCHITECTURE.md` §10.8: `table<T>` cannot name items that have different fields
- `docs/STATUS.md` and `README.md` say that nothing is built yet
