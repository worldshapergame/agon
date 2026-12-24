# Agon — a sandbox game on a new SDF engine, for phone and PC

Developer: Philipi / Brainiac.

Agon is a creative building game in the spirit of Trivox, on a completely new engine. The world is not
made of meshes. It is a signed distance field (SDF) of one unified matter, built, heated, bent, broken,
charged and lit by the player, and drawn by a spectral path tracer. It has no edge and no largest or
smallest thing. Everything in it can be changed by mods, and phones and PCs play in the same world.

**Where it stands:** from 0.0.31 on the APK is **the matter sandbox**: it opens straight into one tray in which water, sand, rubber,
wood, fire and twenty other kinds of matter can be poured, thrown, lit and cut by hand, with the real matter system of Agon and
nothing else around it. The rest of the game (worlds, land, spectral light, building) is in this repository but not in the APK;
it rests until Philipi has tried the matter. What works and what does not stands in [docs/STATUS.md](docs/STATUS.md),
how the sandbox is made in [docs/plans/matter-sandbox.md](docs/plans/matter-sandbox.md).

## Try it

- **Phone (Android 10 or newer, 64 bit):** install `Agon-v0.0.32.apk` from this folder and open it. Drag on the tray to pour the chosen
  material, drag beside it to turn the view, pinch to zoom.
- **PC:** `python3 scripts/build_pc.py all` makes the Windows and the Linux package of the whole game. It fetches every tool it needs by
  itself, into the folder for temporary files.
- **Build the APK:** `python3 scripts/build_android.py --no-bump`, with `--game` the whole game instead of the sandbox. **Tests:** `python3 scripts/test.py`.

## What Philipi asked for, and the decisions taken

| Topic | Decision |
| --- | --- |
| Game language | **Goose** (aardappel/goose, v2026.6). All game logic is Goose. A small C layer holds the main loop, Vulkan 1.1, SDL3, network sockets and Android glue. Shaders are GLSL compiled to SPIR-V. |
| World and infinite distance | **Not Trivox.** Its chunked distant terrain is rejected as laggy and not truly infinite. Agon has its own **page hierarchy on the GPU**: small blocks of distances around the player on every size level, calculated on the GPU from the list of edits, finer near, coarser far, without a last level. One system from 1 cm to the horizon; nothing is copied from the CPU. |
| Any size, any complexity | The same matter works from a 2 mm grain to a mountain and an ocean that keeps growing. **Detail follows the eye and the action, the cost follows what changed**, and nothing is calculated where nothing changed. Too much at once becomes coarser, never refused and never frozen. |
| Matter | One law and one list of numbers per material for solid, liquid, gas, soft, cloth, granular and plasma, with air as matter, plus heat and electricity. **Solids bend, crack, splinter, snap, shatter, crumble, tear and tire** by the same law. |
| Lighting | Spectral path tracer with 8 wavelengths, at most one shadow ray per pixel, remembered light, a filter and an upscaler, no frame generation. Formulas and constants are ported from Specter (MIT). |
| Equal on every device | Everything that is stored or summed is a whole number, and the decimals in between are forced to give the same bits on every GPU. So every device calculates the same world. |
| Mods | **The base game is itself a mod made of data files.** One folder per mod: JSON for numbers and content, Goose for behaviour, GLSL for looks, patches for the engine itself. Mods compile on the phone or PC, reload while playing, and are managed in the game: search by tags, load order, conflicts, settings, packs to share. |
| Multiplayer | **The host decides the order, every device calculates the same.** Only commands travel, so floods and fires cost almost no bandwidth. Joining in the middle of the game, host and join in three taps, mods and packs of the host arrive by themselves. |
| Platforms | Android phones, Windows and Linux PCs, playing together. 60 FPS on a typical modern Vulkan 1.1 phone. Touch-first building is the heart of the game; mouse and keyboard are equally complete. |
| Deliverable | One versioned APK in the root folder with all docs inside, PC builds of the same version next to it, screenshots in `images/`. |

## Read the plan

- [docs/READ_FIRST.md](docs/READ_FIRST.md) — short index and rules for any reader, human or AI.
- [docs/PLAN.md](docs/PLAN.md) — vision, toolchain, design review, budgets, requirements, milestones, open
  decisions.
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — modules, data models, world, matter at any size, solids
  that break, renderer, exact simulation, session, all package APIs, build.
- [docs/GPU_FORMATS.md](docs/GPU_FORMATS.md) — which image formats and Vulkan features phones have, with
  sources.
- [docs/WORKSTREAMS.md](docs/WORKSTREAMS.md) — exactly 8 workstreams: ownership, interfaces, steps, launch
  order.
- [docs/MODDING.md](docs/MODDING.md) — how to make mods, the mod format, the mod manager and packs, and how
  it works inside.
- [docs/MULTIPLAYER.md](docs/MULTIPLAYER.md) — playing together, the network protocol, saves, budgets.
- [docs/UI_SPEC.md](docs/UI_SPEC.md) — building with touch and gyroscope, mouse, keyboard and gamepad.
- [docs/STATUS.md](docs/STATUS.md) — current state, latest APK, latest screenshots.
- [docs/plans/](docs/plans/) — the frozen mod API text, the solver test of the planning stage, later one
  plan per feature.

## For another AI, given only the APK

Every APK built from this repo carries the full `docs/` folder and `AI_READ_FIRST.md`.
Unzip `Agon-v*.apk` (it is a normal zip), open `AI_READ_FIRST.md` in its root, then read every file it lists
(they are in `assets/docs/`).
The docs are updated on every turn, so the APK always describes the exact build it contains.

## Layout

| Path | What |
| --- | --- |
| `Agon-v*.apk` | The latest installable APK. Exactly one file, newest only. Built by `scripts/build_android.py`. |
| `Agon-v*-windows-x64.zip`, `Agon-v*-linux-x64.tar.gz` | PC builds of the same version, newest only. Built by `scripts/build_pc.py`, not committed. |
| `images/` | Screenshots taken while working. The names sort newest first and say what is checked. |
| `docs/` | All project documentation. Embedded in every build. |
| `src/` | Goose source, one package per folder. |
| `mods/agon.base/` | The content and numbers of the base game, as a mod. |
| `mods/sdk/`, `mods/examples/` | Public mod API, schemas, templates, example mods. |
| `shaders/` | GLSL 450 compute and graphics shaders, compiled to SPIR-V at build. |
| `native/` | Native C: main loop, Vulkan 1.1, SDL3 glue, sound, sockets, and the program and library that compile and run mods. |
| `platform/` | Android manifest, activity, icons; PC icons and file types. |
| `scripts/` | Build, packaging, toolchain, test and docs scripts. |
| `tools/` | Helpers for development and modders: benchmarks, replays, network tests, `mod.py`, the relay server. |
| `tests/` | Headless Goose tests, one folder per package. |

## Stage

| Stage | State |
| --- | --- |
| Planning | Complete, third version: the engine simplified, matter at any size, solids that break. |
| Implementation (8 chats, WS1–WS8) | WS1 has built the ground: program start, graphics, start screen, build and tests. WS2 to WS8 build on it. See `docs/WORKSTREAMS.md` §2 for the order and `docs/STATUS.md` for the state. |
| APK | `Agon-v0.0.32.apk` in this folder. Every later one is called `Agon-v<version>.apk`, with the version from `version.txt`. |

## Build

You need Python 3 and nothing else: `scripts/fetch_toolchain.py` brings the rest in pinned versions the first time it is
needed (Goose, zig, SDL3, the C libraries, Java, the Android build tools, platform 36, and NDK r29 with the shader compiler).
No Gradle is needed: the APK is packaged with `aapt2`, `d8`, `zipalign` and `apksigner`, the same way the proven
Goose-on-Android app `kaitk/draughts` does it. Exact commands and the version rule are in `docs/ARCHITECTURE.md` §9. So far
everything was built on Linux only; macOS and Windows as building computers were not tried.

## Working rules for every implementation turn

1. Read every file in `docs/` first. Write the feature plan `docs/plans/wsN-<feature>.md` before code.
2. Code in Goose for game logic; native C only in `native/` behind `extern fn`.
3. Change the world only through commands, keep the simulation exact, keep numbers and content in data
   files, and build in no limit a player can reach. That is what makes mods, multiplayer and any size work
   for every feature.
4. Verify by running: headless Goose tests (`scripts/test.py`), Android and PC build, install on a device
   or emulator, read the log. Capture screenshots into `images/` with the naming rule in
   `docs/PLAN.md` section 9 and inspect them.
5. Update docs every change: your `docs/status/wsN.md` and the affected plan and architecture sections. Then
   `python3 scripts/land.py`: it runs the tests, raises the version, builds `Agon-v<version>.apk` in the
   root, removes the old one and brings your work into the common base.
6. Specter is MIT-licensed, Goose is Apache-2.0, TinyCC is LGPL. Keep attribution and the release duties in
   `THIRD_PARTY.md`.
