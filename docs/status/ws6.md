# WS6 — Spectral Path Tracer ("Prism") — status

## Handover (read this first; refreshed 2026-12-23, 21:12 UTC)

- **Branch:** `freebuff/d4565e630e4e1c82f33b4191`, on GitHub under the same name. It goes on from `029417e` of `freebuff/d4560a5ba9518a96c2095639`
- **Landed:** everything up to 17:17. **Not landed:** the caustics work, from `cdebc75` on. GitHub's `freebuff-base` has been moved on by
  others (`fb2735f` at 20:52): merge it first
- **Done in this chat, and checked**
  - **Lines of light under water are sharp.** Beside two clean truths, at the size of a phone's pixels (means of 2 x 2), 1 is perfect:

    | | lines in the right places | pattern alike | light |
    | --- | --- | --- | --- |
    | still water, before | 0.812 | 0.941 | – |
    | still water, now | **0.980** | **0.984** | 0.992 |
    | moving water, before | 0.237 | 0.406 | – |
    | moving water, now | **0.912** | **0.950** | 0.971 |

    The contrast that was aimed at before (0.372) was partly grain of the truth. Without grain the truth has 0.55 (still) and 0.53 (moving)
  - **Moving water looked at beside its truth** (960 x 540, 96 frames, 1.6 s): lines in the same places; sunlit floor 1.004 of the true light, white
    wall 1.004, wall under water 1.056, floor in shadow 1.081. Colour difference: half of the picture under 0.39, half of the pool under 2.5
  - **At a phone's full size, from the side and with water all over the picture** (`study/counts.py`): 15 in 100 of the table of cells is used, no
    holes, no dots. Small pictures do not show this: a path gave light to 72 cells there and not to 22, and the table was nearly full
  - How: paths on one regular grid; each path's light shared out exactly; cells that also keep how their light rises; the light makes the cells, only
    where somebody looks (plan, §3 Caustics)
  - Truth renderer: all workers and all seeds drew the same light, only shifted. Repaired. The full `truth check` passes (98 s, two cores)
  - All 8 render tests pass. `render/caustics` now also tries 8 heights of a floor: at 7 heights of 100 the lines had vanished for a while,
    and no test had seen it
  - **Milliseconds by Arm's compiler: 5.4 … 7.5** (plan: 5.8 and 8.2). At the start of this chat 5.3 … 10.7. Really saved at the high end: 2.0 ms
    (looks in 64 bytes instead of 128, vectors turned, cells found at the first place). 1.1 ms less is only better counting: pixels
    that are written lie side by side. Loops over cells are now counted as often as they run; before they counted once. In the plan's 8.2 rays have
    4.5 ms, here 3.4: with 4.5 it is 8.6. No phone was measured
- **Not done**
  - Never seen in the running app or on a phone
  - WS2's data layer and WS3's `trace.glsl` are not in `freebuff-base` yet (looked at 20:52: only `.gitkeep`)
- **Next, in this order**
  1. See the picture in the running app and on a phone, with the real milliseconds of every pass (`gfx::times`), as soon as the app shows it
  2. Merge `freebuff-base`, land
  3. When WS2's data layer is there: the body of `read_light` in `src/render/light.goose` becomes `return data::item(d, "light", name, v);`
  4. When WS3's `trace.glsl` is there: `shaders/render/world.glsl` onto it. What it says is left to a surface has to be the true distance,
     or what lies under waves gets 11 % too dark again
  5. Speed control: inner size by the measured milliseconds (`gfx::times`); `hooks.glsl`; `lamp`. Then the faults below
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
  python3 tests/render/picture.py pool 960 540 96 --exposure 0.00004 --out pool-moves moves       # 90 s
  /tmp/truth picture tests/render/golden/pool.scene 960 540 420 /tmp/pool-moves.pfm 1 1.6         # 7 minutes
  /tmp/venv/bin/python tests/render/study/pool.py /tmp/pool-moves.pfm build/pictures/pool-moves.pfm /tmp/beside.png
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
- What moving waves mirror has ragged edges: the white wall beside the red ball
- Light from waves that moves over a dry wall is too soft: the finished picture still joins 16 frames there
- From near by the borders of the widest cells of caustics can just be made out
- The floor in shadow under water has 1.14 times its red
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
