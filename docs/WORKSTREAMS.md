# Agon — Workstreams (exactly 8)

Eight implementation chats each own one workstream. This file says what each one owns, what it offers and
needs, the order of its steps, and when it is done. Read `ARCHITECTURE.md` for the design behind every name
here. `§ARCH n` means `ARCHITECTURE.md` section n; `§MOD n` `MODDING.md`; `§MP n` `MULTIPLAYER.md`.

**What changed in this split (2026-12-23).** Requirement 13, matter at any size and solids that break, is
real work for two chats. **WS4** gets the sizes. **WS5** gets the solids, which belong together with joints
and motors that it needs for machines anyway. In return sound, start screen, settings and measuring moved
from WS5 to **WS1**, whose own work is mostly done after the first milestone. **WS3** stores a world without
a ceiling.

---

## 1. Rules for all eight workstreams

1. **Plan first.** Write `docs/plans/wsN-<feature>.md` before coding: what, files, interface changes, tests,
   screenshots, docs to update.
2. **Stay in your folders.** Need a change elsewhere? Write it into your `docs/status/wsN.md` as a request.
3. **Contracts are shared.** The Goose blocks of §ARCH 2 to 10, `native/abi.h`, `shaders/common/*` and
   `docs/plans/contract-mod-api-v1.md`. Only the owner edits them; §3.5 says how.
4. **Goose for game code**, native C only in your own `native/` folder, shaders in GLSL 450.
5. **Only commands change the world, and simulation is exact** (§ARCH 11, 12), from the first line on.
6. **Moddable from the first line** (§ARCH 13). Numbers, texts, colours and content are data. A feature is
   finished when mods can reach it.
7. **No limit a player can reach.** If something could get too much, it gets coarser, takes turns, or goes
   to the file. A fixed maximum is only allowed for buffers behind that (§ARCH 4.7, 3.4).
8. **Phone and PC.** Every feature works with fingers and with mouse and keyboard.
9. **No allocation in the frame loop, no placeholders.** What is not finished stands in your status file.
10. **Test and see.** `scripts/test.py` before every landing ("NOT TESTED" in its last line is not a
    pass), screenshots looked at, numbers from "Check this phone" when speed is claimed. What you did not
    run, you say.
11. **Docs in the same change as the code.**
12. **Landing.** `python3 scripts/land.py` is the only way into the common base `freebuff-base`. It merges
    the base into your branch, runs all tests, raises the version, builds the APK, commits and moves
    `freebuff-base` on GitHub forward (fast-forward only): every chat has a machine of its own, so the branch
    on GitHub is what all of them share. If another chat was faster, it starts again. Land small and often.
    What lands is exactly the commit that was tested, from any folder; if something else changes in that folder
    meanwhile, nothing lands. To go on working during a landing, land from a second folder (`git worktree add`).
13. **Shared machine.** Two cores and 4 GB for everybody. The toolchain lies once in `/tmp/agon-toolchain/`;
    heavy steps wait for its lock; tests run two at a time. Never stop programs of others.

## 2. Launch order

**Wave 1** (milestone M0): **WS1, WS8, WS2**. WS1 delivers the build and a common base in which every
package already exists with empty bodies, so the whole program compiles from the first day. WS8 delivers
commands and ticks, WS2 the data layer and the proof that mods compile on real devices.

**Wave 2**: **WS3, WS6, WS4, WS7, WS5** as soon as WS1's contract commit has landed.

| Order | Workstream | Chat | First plan file | First result |
| --- | --- | --- | --- | --- |
| 1 | WS1 Foundation, GPU Core, Shell & Ship | Shipwright | `ws1-contracts-boot-and-gpu.md` | contract commit, then `Agon-v0.0.3.apk` and a PC build that start |
| 2 | WS8 Session, Multiplayer & Saves | Link | `ws8-session-core-and-replay.md` | commands and ticks with exact replay |
| 3 | WS2 Modding & Mod Manager | Modsmith | `ws2-data-layer-and-on-device-compile.md` | one data mod and one code mod on phone and PC |
| 4 | WS3 World & Infinite Distance | Architect | `ws3-exact-edits-terrain-regions.md` | exact edits on all levels, tested; then pages |
| 5 | WS6 Spectral Path Tracer | Prism | `ws6-spectral-core-and-first-light.md` | Specter's constants with tests, first picture |
| 6 | WS4 Unified Matter at Every Size | Alchemist | `ws4-exact-solver-and-levels.md` | the known hashes on real GPUs, then two levels side by side |
| 7 | WS7 Building & UI | Hands | `ws7-gesture-engine-and-ui-core.md` | gestures with tests, UI toolkit |
| 8 | WS5 Solids, Electricity & Logic | Breaker | `ws5-blocks-bonds-and-circuits.md` | a beam that bends and snaps by the textbook; circuits with tests |

Philipi's phone is the only test device. The page **Check this phone** (§ARCH 9.4) turns one tap into a
report for all chats.

## 3. Shared contracts

| File | Owner | Used by |
| --- | --- | --- |
| entry files of all packages with the text of §ARCH 2 to 10 | WS1 creates them, then each owner | all |
| `src/core/`, `shaders/common/{bindings,exact}.glsl` | WS1 | all |
| `native/abi.h`, `src/host/`, `src/gfx/`, `native/vk/vk.h` | WS1 | all |
| `src/main/game.goose`, `native/platform/main.c` (frame order, §ARCH 5.3, 10.7) | WS1 | all |
| `src/data/data.goose` | WS2 | all owners of kinds |
| `docs/plans/contract-mod-api-v1.md` → `mods/sdk/agon.goose`, `native/mod/mod.h` | WS2 | mods, WS1 |
| `src/session/session.goose` | WS8 | WS2 to WS7 |
| `shaders/world/{edits,trace}.glsl` (exact distance; rays through pages) | WS3 | WS4, WS5, WS6 |
| `shaders/matter/{layout,law}.glsl` (particles, recipes; the one law) | WS4 | WS5, WS6 |
| `src/solid/solid.goose` | WS5 | WS4 (inside the matter step), WS8 (joints of hands) |
| `src/ui/ui.goose` | WS7 | WS1, WS2, WS8 |
| hook structs in `mods/sdk/shaders/agon.glsl` | WS2 with WS4, WS6 | mods |

**Data kinds** (folder in `mods/agon.base/`): `sounds`, `profile` WS1 · `terrain` WS3 · `matter` WS4 ·
`parts` WS5 · `light` WS6 · `tools`, `builds`, `ui`, `controls`, `text` WS7 · `rules`, `worlds` WS8. The
owner keeps the struct, its `describe` function and the base game's files.

### 3.5 How a contract changes

1. Write `docs/plans/contract-<name>.md` with the new signature and the reason.
2. The owner changes the file, its block in §ARCH 10 and the table there. `scripts/check_docs.py` compiles
   the blocks against `src/`, so they cannot drift apart. Additions are always fine.
3. Consumers adapt. Nobody changes a meaning silently.

---

## 4. WS1 — Foundation, GPU Core, Shell & Ship ("Shipwright")

**Mission.** The program builds for phone and PC, starts and stops cleanly, and every build carries the
docs. After that: everything around the world, from the start screen to sound, and honest numbers from real
devices.

**Owned paths.** `src/{core,host,gfx,main,app,audio}/**`, `native/abi.h`,
`native/{platform,vk,exact,third,gen,audio}/**`, `shaders/common/**`, `platform/{android,pc}/**`,
`mods/agon.base/{sounds,profile}/**`,
`scripts/{fetch_toolchain,build_shaders,build_android,build_pc,test,check_docs,land}.py`,
`tools/{pins.json,screenshot.py,layout_check.py,bench.py}`, `version.txt`, `THIRD_PARTY.md`,
`docs/STATUS.md`, `docs/READ_FIRST.md`, `docs/GPU_FORMATS.md`, `tests/{core,host,gfx,app,audio}/**`,
`docs/plans/ws1-*.md`, `docs/status/ws1.md`.

**Offers.** `core`, `host`, `gfx`, main loop, `bindings.glsl`, `exact.glsl`, the exact pass, `app`, `audio`,
all scripts, APK and PC builds.

**Needs at the start.** Android SDK, NDK r29, Java. Nobody else.

**Steps.**

1. **Contract commit, first.** `tools/pins.json`, `fetch_toolchain.py`; every entry file of §ARCH 2 to 10
   with bodies that return defaults (never `abort`, §ARCH 10); `goose check` passes; `scripts/land.py`. Land
   it, so that all can start.
2. `core`: units, places, levels, ids, exact sin, cos, exp, log, hash, compression. `native/exact/`: the
   exact pass, with the tests of `docs/plans/ws4-solver-prototype.md`.
3. Platform: SDL3 window, touch, pen, mouse, keys, gamepad, gyro, haptics, files, focus, log. C main loop.
   `AgonActivity`.
4. `native/vk/` and `gfx`: the required features of §ARCH 5.1 with a clear text if one is missing, one
   queue, one barrier, fixed numbers, read-back, times per pass, headless.
5. `build_android.py`, `build_pc.py` (§ARCH 9), `test.py`, `check_docs.py`, `screenshot.py`,
   `layout_check.py`.
6. **Check this phone**, first version: device, features, exact self-test, solver scene with hash and speed,
   *Share*.
7. **M0**: phone and PC start, compute pattern on the screen, docs inside.
8. Shell (M1): start screen, world list with pictures, settings from the data layer, About; onboarding with
   WS7 (M6).
9. Sound (M2 to M5): mixer thread, voices as data, tables from events to sounds, `.ogg` and `.wav` of mods.
10. Numbers (every milestone): `tools/bench.py` and the page: time per pass, memory traffic, heat over 10
    minutes.
11. Always: `docs/STATUS.md`, lost device, release signing, `THIRD_PARTY.md`.

**Done when.** A clean checkout gives an APK and PC builds that install and start with all docs inside; a
failure leaves the old APK untouched; the shell is complete on phone and PC; every milestone has numbers
from a real phone.

---

## 5. WS2 — Modding & Mod Manager ("Modsmith")

**Mission.** Anyone makes a mod in a minute, a mod can change anything, and players manage mods without
fear. Design: `MODDING.md` (binding).

**Owned paths.** `src/{data,mods}/**`, `native/mod/**`, `mods/{sdk,examples}/**`, `mods/agon.base/mod.json`,
`tools/mod.py`, `scripts/check_moddable.py`, `tests/{data,mods}/**`, `docs/MODDING.md`,
`docs/plans/contract-mod-api-v1.md`, `docs/plans/ws2-*.md`, `docs/status/ws2.md`.

**Offers.** `data`, `mods`, `mod.h`, the mod API, JSON schemas, `agonc`, `libagonmod`.

**Needs at the start.** WS1's contract commit; the phone and a Windows PC for step 1.

**Steps.**

1. **The device question first** (M0). Build `agonc` (Goose compiler, glslang, exact pass) and `libagonmod`
   (TinyCC, runtime, guard) with the NDK and with zig. On a real phone and on Windows: compile the geyser
   example, run it, stop an endless loop, runaway memory, a bad index and deep recursion. Measure size and
   time. Fallback if a phone refuses code in memory: TinyCC writes a library into the app's folder.
2. **Data layer** (M0): JSON with comments and line numbers in errors, units, formulas, `like`, `add`,
   `change`, `remove`, load order, conflicts, hashes, cache, reading and writing structs. Hot reload.
3. **Library and manager** (M1 to M2): on and off, order, conflicts as sentences, search with tags and
   filters, labels, mod page, many at once, bin. **Packs**: create, switch, export, import, update with
   preview.
4. **Code mods** (M2): source check, dispatcher, bridge, `State`, `Shared`, `Local`, cost per mod.
5. **Sets for multiplayer** with WS8 (M2 data, M3 code and shaders).
6. **Shader hooks and passes** (M3); matter hooks go through the exact pass.
7. **Engine patches** (M5): fingerprints, rebuild of changed functions only, swap between frames.
8. **Make tab** (M6): templates, editor, source viewer with **Copy function into my mod**. **Safe start**
   (basic M2).
9. API 1 with the first release, and the source package that TinyCC's licence asks for.

**Done when.** Every example in `MODDING.md` works on phone and PC as printed; the honey mod takes a new
user two minutes on the phone; no bad mod ends the game; a guest without the mods joins a modded world with
one tap.

---

## 6. WS3 — World & Infinite Distance ("Architect")

**Mission.** One world of edits, pieces and stored cells that has no edge, no smallest and no largest thing,
and is visible at every distance. **No Trivox distant terrain.**

**Owned paths.** `src/world/**`, `shaders/world/**`, `mods/agon.base/terrain/**`, `tests/world/**`,
`docs/plans/ws3-*.md`, `docs/status/ws3.md`.

**Offers.** `world`, `edits.glsl`, `trace.glsl`, page buffers, region bytes and hashes, the kind `terrain`.

**Needs at the start.** The contract commit.

**Steps.**

1. **Exact distance** in Goose and GLSL (§ARCH 3.3): terrain interpreter, shapes, operations, strokes, **all
   with levels**; equal bit for bit at 10,000 places, also a scratch of 1 mm and a brush of 10 km.
2. The index of grids; `raycast`, `distance`, `connected`; tests against brute force.
3. **Pages** (M1): windows, blocks, `blocks.comp`, `bake.comp`, marks from rays, reuse of slots,
   `trace.glsl`. Previews.
4. **Pieces** (M1 to M2): detach with shared content and masks, rough edges of cracks, own pages,
   `.agonpiece`.
5. **Storage without a ceiling** (M2, §ARCH 3.4): *Smooth* bricks, folding at more than 64 entries, joining
   bricks to coarser ones, regions in the file, hashes and repair. Test: 1,000,000 edits, 10,000 strokes in
   one place, a calm lake of 1 km, memory and time stay flat.
6. **Unlimited travel** (M3): anchor jumps, teleports of 100 to 1,000,000 km, two players far apart.
7. Terrain styles as data, `water_level` and the rule `sea_level`; bent pieces and rubble in the pages with
   WS5, WS4 (M4).

**Done when.** No hole, no step and no view limit in any screenshot from 1 cm to 1,000 km; a stroke is
visible in the next frame; the two halves are bit-equal on every GPU; the storage test passes on the phone.

---

## 7. WS4 — Unified Matter at Every Size ("Alchemist")

**Mission.** One law, one step, every phase, every size, bit for bit equal on every device, at a fixed cost.

**Owned paths.** `src/matter/**`, `shaders/matter/**`, `mods/agon.base/matter/**`, `tests/matter/**`,
`docs/plans/ws4-*.md`, `docs/status/ws4.md`.

**Offers.** `matter`, `MaterialRecipe`, `law.glsl`, `layout.glsl`, the kind `matter`, `hook_matter`.

**Needs at the start.** The contract commit and WS1's headless `gfx`. Starts from
`docs/plans/ws4-solver-prototype.md`.

**Steps.**

1. **Known hashes on real GPUs** (M0 to M1) through "Check this phone", and the real time for 10,000
   particles.
2. **Prototype of levels** (M1, requirement 13): the same water on two levels side by side with images at
   the border, merging and splitting. Pass: mass, motion and heat exactly kept; the wave crosses the border
   at the right time; equal hashes; within the budget. If it fails, report it and change §ARCH 4.7 before
   going on.
3. Recipes with `resolve` per level, presets as files, `new_recipe`, `set_value` while running.
4. The step on all levels: choice of level from action, eye, speed and budget; walls from the exact
   distance; links for cloth and ropes; background air.
5. Wake and rest: parked, stored, joined; mass exactly kept.
6. Heat, change of phase, fire, radiation, plasma (M4).
7. The step calls WS5's `solid` at its place and shares `law.glsl` with it.
8. `skin.comp`: awake matter and rubble as pages, with ripples, foam, dust and grains by formula.
9. Brushes for WS7, events and probes, `hook_matter`, snapshots.

**Done when.** The M4 scenes run through one law; a grain, a flood of 1 km and a rising lake run at 60 FPS
on the phone; equal hashes on phone and PC for 10 minutes; all materials are data.

---

## 8. WS5 — Solids, Electricity & Logic ("Breaker")

**Mission.** Solids that move, carry, bend, crack, splinter and break in every way their recipe says, at any
size, and machines built from them: joints, motors, wires, gates. One law with WS4, no list of break types.

**Owned paths.** `src/{solid,logic}/**`, `shaders/solid/**`, `mods/agon.base/parts/**`,
`tests/{solid,logic}/**`, `docs/plans/ws5-*.md`, `docs/status/ws5.md`.

**Offers.** `solid` (§ARCH 10.13), `logic` (§ARCH 10.3), the kind `parts`.

**Needs at the start.** The contract commit and WS1's headless `gfx`. The first `law.glsl` comes from the
listing in `docs/plans/ws4-solver-prototype.md`; later WS4's file replaces it.

**Steps.**

1. **Prototype of blocks and bonds** (M1, requirement 13): a beam between two supports. Pass: it bends as
   the textbook says (within 5 %), snaps at its load, tires after many small loads, stays stiff with 8
   blocks in six short steps; equal hashes; 1,000 blocks within the budget. If it fails, report it and
   change §ARCH 4.8 before going on.
2. **Circuits on the CPU** at the same time, because they need no GPU: nodal analysis, capacitors,
   inductors, gates, groups of any size, tests against formulas and truth tables.
3. **Pieces in motion** (M2): contacts, friction, stacking, joints, motors, hands, players' bodies; pushes
   from and to particles (with WS4).
4. **Cracks** (M4): opening, running, what hangs together, `Broken` results, rough edges with WS3; finer
   where it breaks; crumbs into awake grains; snap, shatter, crumble, splinter, tear, bend and tire from
   recipes only.
5. **What still holds** (M4): the box that doubles every tick; weight on the narrowest place; the ground
   breaks too.
6. **Any number of pieces**: fewer contacts, fewer steps, taking turns; 10,000 loose bricks do not stop the
   game.
7. **Parts as data** (M5): shape, pins, knobs, `draws`, `senses`, `does`; motors and hinges on joints;
   heaters, lamps, pumps, lasting effects; wires that can be cut and melted. Logic mode with WS7.

**Done when.** The same code breaks a twig and a mountainside; every row of the table in §ARCH 4.8 is a test
and a screenshot; a motor-driven door built by touch works for all players; hashes are equal on phone and
PC.

---

## 9. WS6 — Spectral Path Tracer ("Prism")

**Mission.** Specter's light on a phone: 8 wavelengths, sky, optics, remembered light, a calm picture from
few rays, 60 FPS. **No generated frames.**

**Owned paths.** `src/render/**`, `shaders/render/**`, `mods/agon.base/light/**`, `tests/render/**`,
`docs/plans/ws6-*.md`, `docs/status/ws6.md`.

**Offers.** `render`, the kind `light`, hook points and passes for mods.

**Needs at the start.** The contract commit; a simple ground-and-sphere shader until WS3's `trace.glsl`
exists.

**Steps.**

1. Port constants and formulas of §ARCH 7.2 with tests against values computed by Specter.
2. **Filter and gathering early** (M1), on recorded noisy scenes: this is the riskiest part (`PLAN.md` §11).
3. First light (M1): eye rays, normals, sun shadow, final pass with the UI in one render pass.
4. Shadow ray to sun or lamp, bounce ray for one pixel in four, remembered light, learning (M3).
5. Sky, volumes, glass, water, metals, glow by temperature, plasma.
6. Moving pieces, awake matter, previews without a visible step.
7. Speed control with the one knob; compact images; memory traffic measured against `PLAN.md` §5.2.
8. Light as data, hooks and passes for mods (M3). Golden scenes against Specter's known values.

**Done when.** Known values reached; 60 FPS on the target phone inside `PLAN.md` §5; a calm picture while
walking; a data mod changes sky, sun and look while the game runs.

---

## 10. WS7 — Building & UI ("Hands")

**Mission.** The heart of the game: the power of a full editor with almost nothing on the screen, by touch
and by mouse. Design: `UI_SPEC.md` (binding).

**Owned paths.** `src/{ui,build}/**`, `shaders/ui/**`, `mods/agon.base/{tools,ui,controls,text,builds}/**`,
`tests/{ui,build}/**`, `docs/UI_SPEC.md`, `docs/plans/ws7-*.md`, `docs/status/ws7.md`.

**Offers.** `ui` for all pages, `build`, the kinds above.

**Needs at the start.** The contract commit. WS1, WS2 and WS8 build their pages with your widgets, so step 2
comes early.

**Steps.**

1. Gestures as a pure state machine with a test for every row of `UI_SPEC.md` §4; camera.
2. **UI toolkit** (M0 to M1): cards, lists, search, chips, sliders, drag to reorder, keyboard, marks in the
   world, texts by key.
3. Pie, pad, status pill; strokes as commands with a preview at once (M1).
4. All sculpt tools (M2). **The brush keeps its size on the screen**, so zooming decides how big it is in
   the world: from dust to mountains, without a limit. Loupe, snapping, haptics.
5. Undo, redo and history ribbon; selection at every size; handles; pieces, pinned or loose; Inspector from
   `describe`.
6. Matter brushes (M4) and logic mode (M5).
7. Mouse and keys (M1 basic, M2 complete), gamepad (M6), left hand, one hand, pen, gyro for level and plumb.
8. Tools, theme, pies, keys and texts as data. Onboarding and polish (M6).

**Done when.** Every gesture and key of `UI_SPEC.md` works, with replays and screenshots; a full building
session works with one thumb and with a mouse; two players build on one thing without undoing each other.

---

## 11. WS8 — Session, Multiplayer & Saves ("Link")

**Mission.** One path for every change, the same world on every device, a world opened from a phone in three
taps, saves that never lose anything. Design: `MULTIPLAYER.md` (binding).

**Owned paths.** `src/{session,net,player}/**`, `native/net/**`, `mods/agon.base/{rules,worlds}/**`,
`tools/{nettest.py,replay.py}`, `tools/relay/**`, `tests/{session,net,player}/**`, `docs/MULTIPLAYER.md`,
`docs/plans/ws8-*.md`, `docs/status/ws8.md`.

**Offers.** `session`, `net`, `player`, world files, replays.

**Needs at the start.** The contract commit. Steps 1 to 3 run without a window.

**Steps.**

1. **Commands and ticks** (M0) for one player: order, rights, ids, undo; `tools/replay.py` compares hashes.
2. **Packets** (M0): sockets, encryption, repeats, streams; `tools/nettest.py` with delay and loss.
3. **Saves** (M1): sections and chunks, one per region so that far regions stay in the file; atomic replace,
   autosave, damaged files.
4. **Player** (M1 to M2): walk, fly, swim, climb; poses; bodies as pieces 1 to 16.
5. **One Wi-Fi** (M1), then the sheets Play together and Join, joining while the game runs, roles, personal
   undo (M2).
6. **Internet** (M3): codes, home routers; the relay program only after Philipi has decided where it runs.
7. **Exact matter for all** (M4): results four ticks later, check values, repair of one region, joining into
   a flood.
8. **World code for all, handing over the host, going back in time** (M5). Endurance with 8 players (M6).

**Done when.** The table of §MP 18 is fulfilled; a phone and a PC build in one world, one joins in the
middle of a flood, all hashes are equal after 30 minutes; no save is ever lost by a crash or a full disk.

---

## 12. Who gives what to whom

| From → to | What |
| --- | --- |
| WS1 → all | `core`, `host`, `gfx`, scripts, frame order |
| WS1 → WS2, WS4, WS5 | the exact pass for simulation shaders |
| WS2 → all | `data`; the mod side of every feature |
| WS8 → WS2 to WS7 | `session::submit`, `finished`, `history`, events |
| WS3 → WS4, WS5, WS6 | exact distance, pages, `trace.glsl` |
| WS3 ↔ WS5 | `Broken` results become pieces with rough edges |
| WS4 ↔ WS5 | one matter step, one `law.glsl`, pushes between particles and solids |
| WS4 → WS6 | recipes, skin of awake matter, temperature |
| WS5 → WS7 | parts, pins and knobs for logic mode |
| WS6 → WS1 | the finished picture and its times |
| WS7 → WS1, WS2, WS8 | widgets for their pages |
| all → WS2 | data kinds with `describe` |

## 13. Avoiding conflicts

- A folder has exactly one owner. Shared shader code is included from its owner's folder, never copied.
- Tests: `tests/<package>/*_test.goose`; `scripts/test.py` finds them.
- Only `scripts/land.py` and the build scripts touch `version.txt` and the APK in the root.
- `images/`: add files with `tools/screenshot.py`, never rename or delete.
- Shared documents (`PLAN.md`, `ARCHITECTURE.md`, `WORKSTREAMS.md`): change only the part you own.
