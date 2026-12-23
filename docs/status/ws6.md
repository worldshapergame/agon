# WS6 — Spectral Path Tracer ("Prism") — status

## Handover (read this first; refreshed 2026-12-23, 17:53 UTC)

- **In work now: caustics under rippling water** (asked for: count them, repair them, a picture, numbers beside the truth, milliseconds)
  - They do land. `python3 scripts/test.py --show render/caustics` counts squares, paths, where each stops, and cells
  - Truth renderer: knows water with waves, what lies in water, and reads scene files:
    `truth picture tests/render/golden/pool.scene 480 270 75 out.pfm [seed [seconds of the waves [only]]]`, then `ws6-tools/pool.py out.pfm frame.pfm`
  - Found and repaired in both: light that leaves water spreads out, so what lies in it looks darker by the square of its index
  - Still open: the lines of light are too soft (contrast 0.23, truth 0.37) and the sunlit floor lacks 8 % of its light
- **Branch:** `freebuff/d4560a5ba9518a96c2095639`, here and on GitHub under the same name, with the same commit ids
- **Landed:** in the local `freebuff-base` with pictures and APK (`scripts/land.py`), and in GitHub's `freebuff-base` with WS4's solver (sources only:
  pictures and the APK are too big for the way that is open to this chat)
- **Done and tested**
  - Exact truth renderer (`tests/render/truth/`), three scenes with their truth pictures
  - Spectral core, metals, glass, water, gloss and the eye in Goose; sky and sun
  - Eye rays, sun with soft shadows, bounced light, remembered light, filter, gathering at output size
  - Caustics with parted colours; light under water; mirrors and glass stay sharp while walking
  - Display as Specter's: CAM16 as a colour cube, a light meter, an eye that adapts
  - The kind `light`: `mods/agon.base/light/{sky,eye,quality}.json`, `src/render/light.goose`, `render::reload`
  - `add_pass`, `use_pipeline`; `Stats` tells the chip's milliseconds of every frame; the picture follows the window's size by itself
  - Seen in the real program in a real window, in a copy in which the page Check this phone is closed (`ws6-tools/app-trial/`)
- **Results**
  - Beside the full truth, median colour difference (CIEDE2000; about 1 can just be seen): `noon` 0.51, `evening` 1.70, `optics` 0.44;
    light 1.000, 0.951, 0.990
  - Milliseconds on a Mali-G715 with 7 cores, counted by Arm's compiler, 1080 × 2400 on the screen, 540 × 1200 inside:
    **5.3 if neighbours read alike, 10.7 if each reads elsewhere**; the plan gives the picture 5.8 and 8.2. No phone was measured
- **Next, in this order**
  1. See the picture in the running app and on a phone, with the real milliseconds of every pass (`gfx::times`), as soon as the app shows it
  2. When WS2's data layer is in `freebuff-base`: the body of `read_light` in `src/render/light.goose` becomes
     `return data::item(d, "light", name, v);` (tried in a copy: works)
  3. When WS3's `trace.glsl` is there: `shaders/render/world.glsl` onto it. The trial of my light on WS3's exact land is in
     `ws6-tools/land-trial/`
  4. The high end of the milliseconds (10.7) under 8.2: rays, `light`, `bounce`
  5. Speed control: inner size by the measured milliseconds; `hooks.glsl`; `lamp`
  6. Faults, see below
- **To go on:**
  ```bash
  cd /workspace/chats/d4560a5ba9518a96c2095639 && git log --oneline | head -5 && git status --short
  python3 scripts/test.py render                                       # my 7 tests, half a minute
  python3 tests/render/picture.py noon 960 540 64 --exposure 0.00006   # draws build/pictures/noon-960x540.png
  python3 tests/render/budget.py --parts                               # milliseconds of every pass (needs Arm's malioc)
  python3 /workspace/homes/d4560a5ba9518a96c2095639/ws6-tools/send_to_github.py    # sends new commits to GitHub
  ```
  All decisions: `docs/plans/ws6-spectral-core-and-first-light.md`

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
