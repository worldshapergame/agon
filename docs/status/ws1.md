# WS1 — Foundation, GPU Core, Shell & Ship ("Shipwright") — status

Updated: 2026-12-23 (the GPU layer runs)

- **State:** running
- **Plan:** `docs/plans/ws1-contracts-boot-and-gpu.md`
- **Works and is tested:**
  - `core`: everything in it
  - `gfx`: everything in it, without a window, on lavapipe, with Vulkan's own checker switched on
  - `host`: files, archives, pictures, log
  - the exact pass; the solver scene of `ws4-solver-prototype.md` gives its known hashes through it
  - `scripts/`: `contracts`, `fetch_toolchain`, `build_shaders`, `test`, `land`
- **Written, but never run yet:** window, touch, pen, mouse, keys, gamepad, gyroscope, clipboard, sharing; the picture in a
  real window
- **Neutral bodies only:** `app`, `audio`
- **Missing in `gfx`:** when a driver gives up (device lost, §5.1), Agon says so and ends. Making the device again and going
  on from the last exact state is still to do
- **Next:** the page Check this phone, a window, PC builds, APK (M0)
- **Requests to other workstreams:** none
- **Blockers:** none

## How to start as another chat

1. `git merge freebuff-base`
2. `python3 scripts/contracts.py start <package>` writes the block of your package from `ARCHITECTURE.md` into
   `src/<package>/<package>.goose`, with bodies that return neutral values. It never overwrites a file. From then on the
   file is yours. As long as a package has no file, the build makes the same text by itself in `build/tree/`, so the whole
   program always compiles.
3. `python3 scripts/contracts.py check` type-checks the whole program and compares every package with its block. A
   declaration that is missing or differs is an error; additions are fine.
4. Tests: a program `tests/<package>/<name>_test.goose` with `fn ::main()` and `assert`, or `<name>_test.py`.
   `python3 scripts/test.py <package>` runs those of one package; `python3 scripts/test.py --show <package>/<name>` also
   prints what one test says. The first run fetches the pinned tools (about 1.5 GB unpacked in `/tmp/agon-toolchain`).
5. `python3 scripts/land.py -m "what changed"` brings your work into `freebuff-base`. `--check` does everything except
   the last step.
6. Goose files name their imports with `import core;`. Only a root file (the game, a test) says where a package lies:
   `import core from "../../src/core";`. A package may have several files: `src/gfx/check.goose` begins with
   `namespace gfx;`, and `import gfx.check;` loads it.

## How to write a shader

- `shaders/<package>/<name>.comp`, `.vert`, `.frag`. The build finds it by itself. In Goose it is `gfx::compute("<package>/<name>.comp")`.
- `// build: PASS=0,1,2` in the file makes one variant for each value. Their names are `"matter/step.comp PASS=1"`.
- `// picture only` leaves out the exact pass. Without it every compute shader is made exact.
- Vertex and fragment shaders only read: `readonly buffer`. Compute shaders write.
- The last pass calls `on_screen(position)` from `shaders/common/screen.glsl`, and `upright(gl_FragCoord.xy)` when it needs the
  pixel: phones build their displays in sideways.
- A mistake in a call gives a line in the log that names the shader and the number, never a crash.
- A test gets a graphics chip with `gfx::init(true)`. `gfx::screenshot()`, `gfx::read` and `host::png_write` save what it draws.

## Additions to the contracts

- `core`: `metres` also takes a `FinePos`; `exact_rcp(x)` and `exact_rsq(x)` are 1/x and 1/√x with the same bits as
  `exact.glsl`; `version(out)`; `simulation_id()` (what must be equal for playing together, §11)
- `gfx`: `AT_WORLD`, `AT_MATTER`, `AT_PICTURE`, `AT_UI`, `AT_MOD` (first number of each range), `flat(value)` turns a struct into
  push bytes, `headless_width/height/turn`, `screenshot()`, `is_exact()`. Copies place the barrier they need themselves; between
  two shaders you call `barrier()`. What is recorded inside the screen pass runs before its first `draw`. `times` lists the
  screen pass as "screen"
- `gfx.check`: exact self-test, order test, format test, the solver scene, letters and boxes for the page Check this phone
- `host`: names of tools, mouse buttons, modifier keys and networks as constants; the names of keys stand in
  `src/host/host.goose`. The left mouse button is a pointer like a finger, with `tool` `MOUSE`

## Last verification

`scripts/test.py`, 7 tests, 12 seconds, all passed:

| Test | What it shows |
| --- | --- |
| `core/core` | places, random numbers, sin, cos, exp, log |
| `core/exact_pass` | the exact pass on the solver, and 20,000 damaged shaders that are all refused without a crash |
| `gfx/check` | 262,144 numbers equal on the graphics chip and the processor; order of work and copies; 9 formats flat and deep; solver hashes at ticks 1, 2 and 10 |
| `gfx/screen` | the same picture on displays turned by 0, 90, 180 and 270 degrees |
| `gfx/misuse` | about 100 wrong calls are refused with a clear line, and the work after them is right |
| `host/files` | saving, names that lead outside, damaged and hostile archives, pictures, compression, hash |
| `host/shapes` | every struct crosses between Goose and C unchanged, both ways |

The graphics chip here is lavapipe, a driver that calculates in software. No real chip has run any of this yet.

## Screenshots

None yet.
