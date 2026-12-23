# WS6 — Spectral Path Tracer ("Prism") — status

## Handover (read this first; refreshed 2026-12-23, 18:18 UTC)

- **Stopped in the middle of: caustics under rippling water** (asked for: count them, repair them, a picture, numbers beside the truth, milliseconds)
  - **Done**
    - Counted: caustics do land. Of 8,192 paths a frame about 5,200 land, 4,900 of them under water; 2,000 stop on ground before any
      water, 1,000 are mirrored into the sky, none gets lost. 14,000 to 16,000 of 131,072 cells are in use at 480 × 270, the table is
      never full. `python3 scripts/test.py --show render/caustics`
    - Repaired in the game and in the truth renderer: light that leaves water spreads out, so what lies in it looks darker by the square of
      its index. It was 1.7 times too bright
    - Repaired in `world.glsl` (`10407ff`): the eye's ray stayed a little above the waves, met them again and lost light and its way. The
      floor under waves, evenly lit, has 0.997 of what flat water shows; it was 0.887. Check: `tests/render/study/sides.py`
    - Beside the truth after both repairs (still water, 480 × 270, 64 frames): sunlit floor 1.018 of the true light, ground 1.002, white
      wall 1.001, wall under water 1.044, floor in shadow 1.151. Colour difference (CIEDE2000, blocks of 8 pixels): half of the picture
      under 0.37, half of the pool under 2.45, 95 of 100 parts of the pool under 6.2
    - That picture was looked at: the lines lie in the right places, but softer than in the truth
  - **Not done**
    - The lines are too soft: contrast 0.246, truth 0.372 (means of 2 × 2 pixels). `study/sharp.py` was stopped before it had a result
    - The floor in shadow has 1.60 times its red. The white wall that the waves mirror beside the red ball has blocky edges
    - No picture of **moving** water taken, compared or kept since the repairs
    - Not run since the repairs: all render tests (only `render/caustics` ran, before the second one), the full `truth check`, the count of
      milliseconds, the app
    - The plans and the truth renderer's README do not tell of the test `caustics`, the waves, scene files and the two repairs yet
- **Branch:** `freebuff/d4560a5ba9518a96c2095639`, here and on GitHub under the same name, with the same commit ids
- **Landed:** everything up to 17:17, in the local `freebuff-base` with pictures and APK, and in GitHub's (sources only: pictures and the APK
  are too big for the way that is open to this chat). **Not landed:** the caustics work above, from `cdebc75` on. GitHub's `freebuff-base` has
  been moved on by others since (`fbfda91` at 18:14): fetch, look and merge it first
- **Next, in this order**
  1. Sharper lines: run `study/sharp.py` (commands below), take what helps as far as the table of cells has room, count with `render/caustics`
  2. The picture that was asked for: the pool with moving water, 960 × 540. Zoom in, compare it with the truth at the same moment, keep it with
     `tools/screenshot.py --keep`
  3. Count the cells at the phone's size, 540 × 1200 inside: is the table large enough there?
  4. All render tests, the full `truth check`, the milliseconds of every pass
  5. Bring the plans and `tests/render/truth/README.md` up to date; merge `freebuff-base`; land
  6. See the picture in the running app and on a phone, with the real milliseconds of every pass (`gfx::times`), as soon as the app shows it
  7. When WS2's data layer is in `freebuff-base`: the body of `read_light` in `src/render/light.goose` becomes
     `return data::item(d, "light", name, v);` (tried in a copy: works)
  8. When WS3's `trace.glsl` is there: `shaders/render/world.glsl` onto it. What it says is left to a surface has to be the true distance,
     or the second repair is lost again
  9. The high end of the milliseconds (10.7) under 8.2: rays, `light`, `bounce`
  10. Speed control: inner size by the measured milliseconds; `hooks.glsl`; `lamp`. Then the faults below
- **To go on** (from the workspace of the chat, on this branch):
  ```bash
  git log --oneline | head -5 && git status --short
  python3 scripts/test.py --show render/caustics                                  # counts; also fetches the tools
  export PATH=$(dirname $(find /tmp/agon-toolchain -name goose -type f | head -1)):$PATH
  python3 -m venv /tmp/venv && /tmp/venv/bin/pip install numpy pillow             # for the comparisons
  # 1. sharper lines
  goose build -o /tmp/truth tests/render/truth/truth.goose
  /tmp/truth picture tests/render/golden/pool.scene 480 270 75 /tmp/only.pfm 0 0 only            # the truth, caustics alone: 80 s, every core
  python3 tests/render/picture.py pool 480 270 64 --exposure 0.00004 --out pool                  # builds the program, draws build/pictures/pool.pfm: 20 s
  nohup /tmp/venv/bin/python tests/render/study/sharp.py /tmp/only.pfm > /tmp/sharp.log &        # 2 to 3 minutes
  # 2. moving water: a 60th of a second each frame, so 96 frames end at 1.6 s
  python3 tests/render/picture.py pool 960 540 96 --exposure 0.00004 --out pool-moves moves      # 80 s
  /tmp/truth picture tests/render/golden/pool.scene 960 540 300 /tmp/moves.pfm 0 1.6             # 5 minutes, every core
  /tmp/venv/bin/python tests/render/study/pool.py /tmp/moves.pfm build/pictures/pool-moves.pfm /tmp/beside.png
  # 4. everything once more
  python3 scripts/test.py render && /tmp/truth check && python3 tests/render/budget.py --parts   # the last needs Arm's malioc
  ```
  To GitHub: `freebuff git push <branch>`. In this chat it says that no repository is connected; here
  `/workspace/homes/d4560a5ba9518a96c2095639/ws6-tools/send_to_github.py` sends the commits, and its README tells how to land.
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
- **Results from before the two repairs** (17:16)
  - Beside the full truth, median colour difference (CIEDE2000; about 1 can just be seen): `noon` 0.51, `evening` 1.70, `optics` 0.44;
    light 1.000, 0.951, 0.990
  - Milliseconds on a Mali-G715 with 7 cores, counted by Arm's compiler, 1080 × 2400 on the screen, 540 × 1200 inside:
    **5.3 if neighbours read alike, 10.7 if each reads elsewhere**; the plan gives the picture 5.8 and 8.2. No phone was measured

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
- Shadows of things that nearly touch are too light within a few pixels
- The evening sky lacks 4 to 9 % of its red and green
- No sunlight by way of glass or water beyond 256 m
- Faint bands on the rough copper ball in `optics`

**Requests to other workstreams**

- **WS1:** let the app show the picture when the page Check this phone is closed, and its passes' times (`gfx::times`) on the phone.
  Nobody calls `render::resize`; `frame` now looks at `gfx::surface_size()` itself, so nothing is left to do there
- **WS2:** a reader for one item by its name (`data::item`) in the contract: the items of `light` have different fields
- **WS3:** `trace.glsl` that finds the next *other* recipe inside clear matter, says what lies at a point, and tells what moves
- **WS4:** in `MaterialRecipe`: how strongly colours part, thin films, and whether a thing is clear; how a water surface moves
- **WS8:** where the sun stands: `render::frame` is not told

**Where the documents do not fit**

- `ARCHITECTURE.md` §7.1 has no pass for caustics; §7.2 names neither Specter's caustics files nor `appearance`
- `ARCHITECTURE.md` §10.8: `table<T>` cannot name items that have different fields
- `docs/STATUS.md` and `README.md` say that nothing is built yet
- `scripts/check_docs.py` and `tools/layout_check.py` are named but do not exist
