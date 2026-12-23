# WS1 — Foundation, GPU Core, Shell & Ship ("Shipwright") — status

## Handover (kept short; updated while the work goes on)

Last update: 2026-12-23 18:13 UTC. Shared base: `freebuff-base`.

- **Piece 1, done (0.0.10, 0.0.11):** *Check this phone* has the two rows for WS4's solver, *Same matter* (three scenes, 40 ticks each, the
  known numbers) and *Water, fire, solids* (milliseconds of a tick, by the clock of the chip). The thin noisy strip between water and sand
  is gone: it was a dark edge that the picture drew around everything in front of something else. Coarse pictures no longer lie half a pixel
  aside. New test `gfx/coarse`: a coarse picture shows the same as a fine one
- **Piece 2, done (0.0.12):** the solver scene costs a phone a third less work, with the same numbers (`docs/plans/ws1-speed.md` §3): nothing is
  calculated that nobody reads, and the particles are sorted once in a tick. The report of the page now also says what the chip itself can
  do, so that the next report from the phone explains its own numbers. WS8's session is joined: the shell opens and saves real worlds
- **Checked:** `gfx/check` (all sums, all ways), the whole page in a window at phone size, first start, shell and desktop with real world files
- **The path tracer of WS6 stays off** as long as there is no land (`LAND` in `src/main/game.goose`): it drew an empty sky behind every page,
  slowly. **WS3: set it to true with your land**
- **GitHub:** WS4, WS6 and WS8 are joined (18:05). Before you land, fetch again: `git fetch --no-tags
  https://github.com/worldshapergame/agon '+refs/heads/*:refs/ws1/gh/*'`, then merge `refs/ws1/gh/freebuff-base`. `freebuff git push
  freebuff-base` still says "This chat has no connected GitHub repository"
- **Now, piece 3:** new APK, looked at on the virtual phones (`tests/app/phone.py`, Android 11 with the real APK), pictures, PC packages
- **To go on:** `cd /workspace/chats/a5ef43ab8d5a74a400a2e6cd && git status --short && git log --oneline -3 && python3 scripts/test.py`

Updated: 2026-12-23 (milestone M0 reached: phone, Windows and Linux start; the shell is there)

- **State:** running
- **Plans:** `docs/plans/ws1-contracts-boot-and-gpu.md`, `docs/plans/ws1-check-this-phone.md`, `docs/plans/ws1-shell.md`,
  `docs/plans/ws1-sound.md` (step 1 of 4 done), `docs/plans/ws1-speed.md`
- **Works, and was run** (how: "Last verification" below):
  - `core`, `gfx`, `host` with everything in them, except what the next point lists
  - The boot into a window on Windows and Linux and into an activity on Android; the frame loop with its fixed step; the
    swap chain on turned displays, on new sizes, after leaving and returning
  - The shell (`src/app/`): start screen, quick menu, worlds, new world, renaming, trash, settings, About, all documents as
    readable text
  - The page *Check this phone*, with a verdict in words for every result
  - `Agon-v<version>.apk` (arm64) with all documents and licences inside; for PCs `Agon-v<version>-windows-x64.zip` and
    `Agon-v<version>-linux-x64.tar.gz` (`python3 scripts/build_pc.py all`, into `build/pc/`). A clean checkout in another folder gives the same APK, byte for byte, in about half a
    minute (the tools were there already); no name of a folder of the building computer is inside. When a source is broken the
    build ends with an error and the old APK stays as it was
  - `scripts/`: `contracts`, `check_docs`, `fetch_toolchain`, `build_shaders`, `build_android`, `build_pc`, `icons`, `test`,
    `land`; `tools/`: `screenshot`, `phone`, `layout_check`, `bench`
  - On PCs one Agon runs for each folder: a second start hands over its file or link and ends. The program writes the file
    types `.agon`, `.agonmod`, `.agonpack` and `agon://` links for this user (`native/platform/desktop.c`)
- **Written, but never run:** pen, gamepad, gyroscope, haptics, clipboard, picking a file
- **A real phone ran it:** Xiaomi 2510ERA8BG, Adreno 810, an early APK. The world was right, all six sums (so exact calculation holds on a
  real Adreno), and it was far too slow: 78.9 ms for a tick, 100.7 ms for a picture. What was done: `docs/plans/ws1-speed.md`. The new
  state has not been on a real phone yet
- **Never tried:** a real Windows PC, a real graphics chip of a PC
- **Sound:** the mixer (`native/audio/mixer.c`) makes the samples of 64 voices and passed its test without a loudspeaker. Nothing
  uses it yet: `audio::play` and `audio::frame` have neutral bodies, and Agon is silent
- **When a graphics driver gives up** (§5.1), `gfx` opens the chip again within a moment, and Agon goes on. Run only with a
  pretended loss (`AGON_LOSE=90`: with every 90th picture), never with a driver that really broke
- **Not in the shell yet:** pictures and the number of edits in the list of worlds, a choice of the language
- **Next:** a new report from the real phone (*Check this phone*, *Share*); then sound (`docs/plans/ws1-sound.md`, step 2)
- **Stand-in that works:** `scripts/standin/ui.goose` replaces the neutral text of `ui` as long as `src/ui` is empty. It vanishes by itself
  with your first file. The one for `session` is gone: WS8's session opens and saves the worlds now
- **Requests to other workstreams:**
  - **All:** after a lost graphics device the root program calls your `reload`. Make again there what your shaders calculated
    once (tables, noise, atlases). What you wrote with `write_buffer` or `write_texture` is still there
  - **WS7, `ui`:** what the pages rely on stands in `docs/plans/ws1-shell.md` §2: a second line in a button, one widget for
    each visible row of a list, `tr` that returns the key when it has no text, a card with a title has a cross and returns
    `false` once when it is tapped. The tests find buttons by their text: with `host::log(0, …)` write `buttons:` and one line
    `text <tab>x y` for each widget whenever they change. Still missing in the contract: a row with a picture, two lines and a
    second button; a choice of three; which button of a page is the main one
  - **WS7, `build`:** read Back and Esc yourself once there is something to go back from in the world. Until then the shell
    opens the quick menu
  - **WS8, `session`:** a function that goes on from the last snapshot and the orders since then. Until it exists, the root
    program opens the last saved state after a lost device (`again()` in `src/main/game.goose`). A new world needs its seed
    and landscape (`app::fresh`). The list of worlds needs name, number of edits and picture of a file without opening it
  - **WS2, `data`:** the settings write these fields with `data::choose`, also many times while a slider moves:
    `light/quality {size, rays, rate, show_speed}`, `ui/layout {left_handed, one_hand, invert_orbit, haptics, gyro}`,
    `sounds/volume {all, effects}`, `profile/player` (`core::Profile`)
  - **WS2 and WS8:** `HAS_MODS`, `HAS_NET` and `HAS_DATA` in `src/app/app.goose` show the rows for your pages. Tell WS1, or
    set them when you land the page
- **Found in the plan:** `session` writes world files, but the table of imports (`ARCHITECTURE.md` §1) does not let it use
  `host`. WS8 needs that line changed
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
- A struct that Goose fills or reads too gets its name behind the first line: `struct Mark {  // layout: gfx.CheckMark`, the
  same for a push block. Every test run then compares where each number lies, with the compiled shader
  (`python3 tools/layout_check.py --show`). In GLSL a number starts at a multiple of 4 bytes, a `vec2` at a
  multiple of 8, a `vec3` or `vec4` at a multiple of 16. Goose packs its structs: every field begins where the last one ends.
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
- `audio`: `Voice` (one sound as a flat record) and `order(kind, voice)`, which hands it to the mixer
- `gfx.check`: exact self-test, order test, format test, the solver scene, letters and boxes for the page Check this phone
- `host`: names of tools, mouse buttons, modifier keys and networks as constants; the names of keys stand in
  `src/host/host.goose`. The left mouse button is a pointer like a finger, with `tool` `MOUSE`

## Last verification

2026-12-23. `scripts/test.py`, 16 tests, about a minute, all passed, Vulkan's own checker watching:

| Test | What it shows |
| --- | --- |
| `core/core` | places, random numbers, sin, cos, exp, log |
| `core/exact_pass` | the exact pass on the solver, and 20,000 damaged shaders that are all refused without a crash |
| `gfx/check` | 262,144 numbers equal on the graphics chip and the processor; order of work and copies; 9 formats flat and deep; solver hashes at ticks 1, 2 and 10 |
| `gfx/screen` | the same picture on displays turned by 0, 90, 180 and 270 degrees |
| `gfx/tiles` | every tile of the picture of the scene has room for all its balls, on fine and on the coarsest pictures, from the first step to the calm sea |
| `gfx/lost` | twelve lost devices in a row, about 20 ms each: contents, picture and hashes afterwards equal, memory does not grow |
| `gfx/misuse` | about 100 wrong calls are refused with a clear line, and the work after them is right |
| `gfx/layout` | the comparison of structs finds gaps, exchanged fields, other kinds of numbers and other distances, and is silent when both are equal |
| `host/files` | saving, names that lead outside, damaged and hostile archives, pictures, compression, hash |
| `host/shapes` | every struct crosses between Goose and C unchanged, both ways |
| `app/check` | the whole program in a window: the page tapped like a player does, its report compared, the window resized, hidden, photographed, closed; no complaint until the last line |
| `app/app` | names, dates, trash, `device.txt`, also damaged ones; which page is open after which step |
| `app/shell` | the shell in a window, used like a player: first start, a world with a typed name, renaming, trash and back, settings, 30 pictures in a second, documents, a dropped world file, a second start that continues the last world |
| `app/lost` | the graphics driver gives up behind the start screen: the player is told, and the world behind the pages is there again |
| `audio/mixer` | over the samples: pitch, time, sides, waiting, never outside -1 to 1, exactly silent at the end, damaged records, orders from another thread |
| `app/desktop` | a second start on the same folder hands over a file, a link or nothing and ends within a second; the file types for this user are written |

`scripts/test.py --device`, about two minutes. It turns the phone, changes the size of the screen, goes through the pages, reads
a document out of the APK, runs the check, shares, leaves, returns, opens a link, goes back to the home screen, starts again
with the last world, swipes the game away. The pages stand upright each time, and Android notes each end as a normal one.
Passed on **Android 11 with the real APK** (that system runs programs for phones on a PC chip) and on **Android 16** with the
same program built for a PC chip.

The graphics driver inside both does not promise equal rounding. Agon says so ("This device plays alone"), although all its
numbers were right.

By hand: the Windows program in Wine (window with title and icon, the check, full screen, F12, closing; with the shell: a new
world with a typed name, deleting, documents; a second start, a double click on a world file, an `agon://` link, "Show the
file") and the unpacked Linux package. Wine does not see file types that belong to one user, so for the double click they
were copied to where it looks. Real Windows shows both together, says its documentation; nobody has tried it yet. All of
these give the six known hashes of the solver scene: phone, Windows and Linux programs, three compilers, two versions of the
software driver.

## Trying things

- `python3 tools/phone.py on android-11` starts a virtual phone with the newest build in about a minute, `do "tap 180 740"`
  plays, `shot file.png` photographs, `off` ends it. A real phone on the cable comes first.
- `python3 tools/screenshot.py --wine …` does the same with the Windows program, without `--wine` with the Linux program.
- `python3 scripts/build_pc.py all` makes both packages. They are not in Git.

## Screenshots

`images/INDEX.md`: Android 11 and 16, Windows, Linux.
