# Agon — Architecture

Companion to `PLAN.md`. This file defines the module boundaries, the data models, the GPU
pipelines, the Goose↔C boundary and the build system. Paths are relative to the repo root.
Section numbers are referenced from `PLAN.md`, `WORKSTREAMS.md`, `MODDING.md` and `MULTIPLAYER.md`.
What was simplified in the design review, and why the rest stayed, is in `PLAN.md` §2.4.

---

## 1. Overview

Agon is a single Goose program (`src/main/game.goose`) built from packages, one per folder under
`src/`, with a small native C layer underneath and shaders beside it. The same source runs on Android
phones and on PCs. Four decisions shape everything else:

1. **Every world runs in a session** (§12, `MULTIPLAYER.md`). Whatever changes the world is a command
   with a tick. Touch, mods, saves, replays and other players all use this one path.
2. **The simulation is exact** (§11): the same start and the same commands give the same bits on every
   device. Its heavy work runs only on the graphics chip (GPU); there is no second version for the CPU.
3. **There is one world and one kind of matter, at every size.** Ground, buildings, things you carry, water,
   cloth, fire and air are the same cells and the same recipes. They differ in whether they rest, move as
   one piece, or move freely (§4.1). A grain and a mountain are calculated by the same code on finer or
   coarser cells (§4.7).
4. **The base game is data** (§13, `MODDING.md`): content and tunable numbers live in
   `mods/agon.base/`, so mods can change them.

```
             native/platform/main.c   C main loop: engine phase, mod handlers, engine phase, … (§5.3)
                   │                                          │
                   ▼                                          ▼
          src/main/game.goose                      mod unit: world.goose / screen.goose of all mods,
     (declares packages, exports phases)            compiled on the device, own runtime (§13)
                   │                                          │ mx_* (exports of src/mods)
   ┌─────────┬─────┴────┬──────────┬──────────┐               │
   ▼         ▼          ▼          ▼          ▼               │
src/app  src/render  src/build  src/audio  src/mods  ◄────────┘     screens, tools, manager
   └─────────┴─────┬────┴──────────┴──────────┘
                   ▼
   src/net ──► src/session ◄── src/player                            commands, ticks, snapshots
                   │
      ┌────────────┼────────────┐
      ▼            ▼            ▼
  src/world ◄─ src/solid ◄─ src/matter ◄─ src/logic   src/ui         the simulated world, draw list
      └────────────┼────────────┘                  │
                   ▼                               ▼
   src/data (typed tables)   src/gfx (GPU API)   src/host (events, files, haptics)
                   └───────────────┬───────────────┘
                                   ▼
                    src/core (types, exact numbers, shared ids)

  extern fn ──► native/{vk,platform,audio,net}/*.c ──► libSDL3, Vulkan loader, OS
  shaders/** ──(glslc, exact pass; build time)──► SPIR-V ──(embedded)──► libagon
  mods' code and shaders ──(agonc, a program of its own on the device)──► C → machine code; SPIR-V
```

Rules that keep eight workstreams out of each other's way:

1. **One-way dependencies.** A package imports only packages below it in the diagram; inside the simulation
   the order is `world` ← `solid` ← `matter` ← `logic`. These four never import `session`, `render`,
   `build`, `ui`, `mods` or `app`. `core` imports only the Goose stdlib. `scripts/check_docs.py` checks
   every `import` against this table:

   | Package | May import |
   | --- | --- |
   | `host` | core |
   | `gfx`, `data` | core, host |
   | `world` | core, gfx, data |
   | `solid` | core, gfx, world |
   | `matter` | core, gfx, data, world, solid |
   | `logic` | core, data, world, solid, matter |
   | `ui` | core, host, gfx, data |
   | `session` | core, data, world, solid, matter, logic |
   | `player` | core, host, data, world, session, ui |
   | `net` | core, host, session, ui |
   | `build` | core, host, data, world, matter, logic, session, player, ui |
   | `render` | core, gfx, data, world, matter, logic |
   | `audio` | core, host, data, matter, logic |
   | `mods` | everything except player and app |
   | `app` | core, host, data, session, net, ui, render |
   | `sandbox` | core, host, gfx, data, world, solid, matter |

2. **Only `app`, `render`, `build`, `audio` and `ui` know the frame.** `session` knows ticks. Everything
   runs without a window: `core`, `data`, `logic`, `ui`, `net` and most of `world` without any GPU,
   `solid`, `matter` and `render` with a software Vulkan driver (§9.4).
3. **Only `host`, `gfx`, `audio`, `net`, `mods` and `core` (hash, compression) call native C**, each only
   its own `native/` folder. Other packages never declare `extern fn`. Third-party C sources lie once in
   `native/third/`.
4. **Shaders are data, layout-checked.** Goose-side flat structs and GLSL blocks are two views of the
   same bytes. Each shared layout has one owner. Behind its first line in GLSL stands the name of the Goose struct,
   `// layout: matter.Particle`, and with every test run `tools/layout_check.py` compares where each number lies.
5. **No allocation in the frame loop.** Goose has no heap, and Agon does not need one. Lists of one frame
   live inside the frame and vanish with it. Long-lived tables are grow-only lists (`T[>..]`). What
   comes and goes in many sizes (stroke points, stored bricks, parked matter, undo data) lies in the
   two pools of Goose's own library, `slot_pool` and `slice_pool`, which reuse freed places.
6. **Only the session changes the world.** `world`, `matter` and `logic` have functions that change state,
   and `session` is their only caller (`solid` is called by `matter` alone). Tools, UI, player, mods and
   network submit commands (§12). `scripts/test.py` checks the calls. `sandbox` is no part of the game but a program
   of its own (`src/main/sandbox.goose`), without a session: it calls `matter` itself, in the same order.
7. **Simulation code follows §11.** Nothing in it depends on the device, the clock or the screen.
8. **No hidden numbers.** Anything a player or modder could want to change is a field of a data kind
   (§13) with its value in `mods/agon.base/`.

Directory map (owner in brackets, full list in `WORKSTREAMS.md`):

| Path | Contents |
| --- | --- |
| `src/main/` [WS1] | `game.goose` root program with the exported phases, `game.build` sidecar; `sandbox.goose`, the matter sandbox: the program that the APK holds from 0.0.31 on |
| `src/sandbox/`, `shaders/sandbox/` | The matter sandbox: a tray with real matter, a finger, and its picture: a round blob for each particle, all of them with one common surface (`docs/plans/matter-sandbox.md`) |
| `src/core/` [WS1] | Shared contracts: units, places, ids, camera, exact sin, cos, exp and log |
| `src/host/` [WS1] | Window, input, time, storage, files, haptics, back, log (Goose side of SDL3) |
| `src/gfx/` [WS1] | GPU API in Goose: buffers, textures, pipelines, running shaders, the screen |
| `src/data/` [WS2] | Data layer: mod scan and order, JSON, units, formulas, merging, typed tables, hashes |
| `src/mods/` [WS2] | Mod library, packs, manager and editor screens, hot reload, engine side of the mod API |
| `src/world/` [WS3] | Terrain, edits, pieces, stored cells, exact distance, regions, picture pages |
| `src/solid/` [WS5] | Solids that move, bend and break: contacts, joints, blocks, bonds, cracks, what still holds |
| `src/matter/` [WS4] | Recipes, the matter step, awake matter at every size, heat, change of phase, going to rest |
| `src/logic/` [WS5] | Electricity and logic: parts, wires, solver, signals, lamps |
| `src/audio/` [WS1] | Which sounds play, from events and signals |
| `src/app/` [WS1] | Shell: settings, worlds list, start screen, onboarding, About, *Check this phone* |
| `src/render/` [WS6] | Spectral path tracer: passes, history, quality control |
| `src/ui/` [WS7] | Immediate-mode UI, pies, text, draw list |
| `src/build/` [WS7] | Gestures, mouse and keys, tools, strokes, selection, history ribbon, inspector |
| `src/session/` [WS8] | Commands, ticks, host and guest roles, undo, snapshots, saves, replay |
| `src/net/` [WS8] | Protocol, joining, streams, change of host, host and join screens |
| `src/player/` [WS8] | Player body and movement, poses, names of the others |
| `native/abi.h` [WS1] | The single C header describing every symbol Goose declares `extern fn` |
| `native/platform/` [WS1] | Main loop, SDL3 window, events, sensors, files, share, JNI, PC entry |
| `native/vk/` [WS1] | Vulkan 1.1 backend implementing `native/vk/vk.h` |
| `native/exact/` [WS1] | The exact pass: makes simulation shaders give the same bits everywhere (§11) |
| `native/third/` [WS1] | Pinned third-party C sources, unchanged: Monocypher, miniz, stb_image, stb_image_write, stb_vorbis |
| `native/mod/` [WS2] | `agonc` (Goose compiler, glslang, exact pass) and `libagonmod` (TinyCC, mod runtime, fault guard) |
| `native/audio/` [WS1] | Mixer thread: makes the samples from flat voice records |
| `native/net/` [WS8] | UDP sockets, encryption (Monocypher), beacon |
| `mods/agon.base/` [per kind] | The base game's content and numbers as a mod (§13) |
| `mods/sdk/`, `mods/examples/` [WS2] | Public mod API, schemas, templates, example mods |
| `shaders/common/` [WS1] | `bindings.glsl` (fixed numbers), `exact.glsl` (exact 1/x, 1/√x, hash, random) |
| `shaders/world/` [WS3] | Terrain and edits as distance, page baking, smoothing, `trace.glsl` (rays through pages) |
| `shaders/matter/` [WS4] | Law, cells, nodes, particles, levels, wake and rest, surface of awake matter |
| `shaders/solid/` [WS5] | Contacts, joints, blocks and bonds, cracks, the search for hold |
| `shaders/render/` [WS6] | Passes of the picture, spectral maths, optics, sky, mod hooks |
| `shaders/ui/` [WS7] | UI rectangles and glyphs |
| `platform/android/`, `platform/pc/` [WS1] | Manifest, Java glue, icons; PC icons, file types, launcher files |
| `tools/mod.py` [WS2], `tools/nettest.py`, `tools/replay.py`, `tools/relay/` [WS8] | Modder's helper; multi-player tests, replays; relay server (nothing before M3) |
| `tests/<package>/` | Headless tests and golden data per package |
| `docs/` | Plan, architecture, workstreams, UI spec, modding, multiplayer, status, per-feature plans |

---
## 2. Shared contracts (`src/core/`, owned by WS1)

### 2.1 Units and coordinates

- **1 world unit = 1 metre.** Temperature in kelvin, electric potential in volts, light in
  Specter's units (lux and cd/m², see §7).
- **One exact cell** `core::CELL` = 1/16 m = 6.25 cm, for everything that is simulated, selected, stored or
  sent. **Everything can also use this cell doubled or halved any number of times.** That is its **level**:
  level L has cells of `CELL` × 2^L, for edits, the matter grid, **bricks** (8³ cells; level 0: 0.5 m) and
  **regions** (256³ cells; level 0: 16 m). All numbers are written in cells of their level, so the same code
  handles dust and mountains. Shapes are not limited to cells: an edit is a formula with places as fine as 2
  µm, and the picture samples it down to 3.9 mm (§6.1).
- **Unbounded positions** are whole cell coordinates: `core::CellPos { x: i64, y: i64, z: i64 }`. That
  reaches ±5.8·10¹⁷ m, about 61 light-years. No decimal number ever addresses the world globally.
- **Matter is stored relative to its region**, never relative to a camera, so every device stores the
  same numbers for the same place.
- **Picture coordinates** are single decimals (`f32`) relative to an **anchor**, a cell near the camera. When
  the camera is more than 1 km from the anchor, the anchor jumps to it. The hash that makes terrain takes
  the global 64-bit cell in two halves, so a place always gets the same terrain, wherever the anchor is.
- Right-handed, +Y up, −Z forward.

### 2.2 Types and ids

```goose
// src/core/core.goose
namespace core;

let CELL: f32 = 0.0625;                                // metres: the exact cell of level 0; level L has CELL * 2^L
let BRICK_CELLS: i32 = 8;                              // 0.5 m
let REGION_CELLS: i32 = 256;                           // 16 m
let TICKS_PER_SECOND: i32 = 60;
let STEPS_PER_TICK: i32 = 6;                           // matter steps of 1/360 s
let LATE: i64 = 4;                                     // what the GPU finds out in tick T takes effect in tick T + 4

// exact side
struct CellPos { x: i64 = 0, y: i64 = 0, z: i64 = 0 }
struct FinePos { cell: CellPos = CellPos { .. }, sub: i16[3] = [0; 3] }   // cell plus 1/32768 parts: places in commands and edits
struct Turn { q: i16[4] = [0, 0, 0, 16384] }           // unit quaternion in 1/16384 parts
struct CellBox { lo: CellPos = CellPos { .. }, hi: CellPos = CellPos { .. } }
struct RegionKey { x: i64 = 0, y: i64 = 0, z: i64 = 0, level: i8 = 0 }
struct EditId { id: u32 = 0 }                          // given in command order, so equal everywhere; upper half: reserved by world code
struct PieceId { id: u32 = 0 }                         // 0: the ground; 1 to 16: the bodies of the players; above: like EditId
struct PartId { id: u32 = 0 }
struct PlayerId { slot: u8 = 0 }                       // 0 to 15; 254: everyone; 255: the world itself (world code, rules)
struct Hash { bytes: u8[32] = [0; 32] }                // BLAKE2b

// screen side
struct Rect { x: f32 = 0.0, y: f32 = 0.0, w: f32 = 0.0, h: f32 = 0.0 }    // logical points, origin top-left
fn inside(r: Rect, x: f32, y: f32) -> bool;
struct View {
    anchor: CellPos = CellPos { .. },                  // global cell at the picture's origin
    position: float3 = float3 { 0.0, 1.7, 0.0 },       // camera relative to the anchor, metres
    forward: float3 = float3 { 0.0, 0.0, -1.0 }, up: float3 = float3 { 0.0, 1.0, 0.0 },
    fov_y_rad: f32 = 1.05, near: f32 = 0.02,
    ortho: bool = false, ortho_height: f32 = 10.0,
}

struct Profile {                                       // the player: data kind `profile`, item `player`; read by app, player, net and ui
    name: u8[..24] = "", color: u32 = 0xffe58a2e,      // alpha, blue, green, red
    language: u8[..8] = "en",                          // a file of `text`
    ask: bool = true,                                  // before someone joins
    keep_open: bool = true,                            // others may continue in my world when I leave
}

fn metres(p: CellPos, anchor: CellPos) -> float3;      // exact to screen; the same with a FinePos
fn cell_of(p: float3, anchor: CellPos) -> FinePos;     // screen to exact, rounded; the only way in
fn rand(seed: u64, tick: i64, place: CellPos, purpose: u32) -> u32;
fn exact_sin(x: f64) -> f64;   fn exact_cos(x: f64) -> f64;   fn exact_exp(x: f64) -> f64;   fn exact_log(x: f64) -> f64;   // written in Goose, §11
fn exact_rcp(x: f32) -> f32;   fn exact_rsq(x: f32) -> f32;     // 1/x and 1/sqrt(x), the same bits as in exact.glsl
fn hash_of(bytes: const u8[:]) -> Hash;                // BLAKE2b: mods, packs, save chunks
fn version(out: u8[>..]&);                             // "0.0.3"
fn simulation_id() -> Hash;                            // devices with the same one calculate the same world (§9.2, §11)
fn squeeze(from: const u8[:], out: u8[>..]&);   fn unsqueeze(from: const u8[:], out: u8[>..]&, most_bytes: i64) -> bool;   // deflate
```

`core` holds the ids of all packages, so that contracts can name them without importing each other in
circles. A package adds its own ids by contract addendum; WS1 owns the file.

### 2.3 Exact side and screen side

- **Exact side** (edits, distance for physics, matter, pieces, heat, circuits): stored in whole numbers and
  calculated in strict decimals by the rules of §11. Time is the tick number: 1 tick = 1/60 s = six matter
  steps.

  | Quantity | One unit | Limit |
  | --- | --- | --- |
  | Place in a region | 1/1,048,576 cell (11 + 20 bits) | |
  | Motion per step | 2^-24 cell | 0.9 cells; faster matter moves to a coarser level (§4.7) |
  | How motion changes from place to place (gradient) | 2^-23 | 1.9 |
  | Remembered shape, volume | 2^-22 | 3.9 |
  | Sums on the grid | 2^-20 | |
  | Mass, relative to a cell's share of water | 2^-16 | 255 |
  | Distances, radii, blend, in cells | 2^-16 | 32,767 |
  | Temperature | 1/256 K | 65,535 K |

  Every value that goes into the solver's maths stays below 2^24 units. So it fits a single decimal exactly
  and comes back without loss.

- **Screen side** (picture, camera, UI, sound): `f32` relative to the anchor; `f64` when places are converted.
  Mod code uses normal `f32` and `f64`; its calls are rounded to exact numbers when they become commands.
- A frame's time step is clamped to 0 to 0.1 s and never enters the exact side.

---
## 3. World Core — terrain, edits, pieces (`src/world/`, WS3)

### 3.1 World model

The world is a **distance**: for every place it says how far the next solid surface is and what matter is
there. Nothing is ever turned into triangles. The distance is made from three layers:

1. **Terrain**: a formula that is valid at every coordinate and needs no stored data. It is noise on a
   lattice (hashed from the 64-bit cell) plus valleys, overhangs, strata and caves. Its shape is data: a
   terrain style is a list of layers from the `terrain/` data kind (§13), run by a small fixed interpreter,
   so mods can make new landscapes.
2. **Edits**: an ordered list of small records. Each is a shape with an operation, a blend radius
   (0: sharp) and a recipe. Edits are never burned in: changing one changes the world, removing it brings back
   what was underneath.
3. **Stored cells**: bricks of 8³ cells where the matter itself has changed something: sand that came to
   rest, a hole where wood burned away, the result of a *Smooth* stroke. A stored brick has a place in the
   edit list too, so later edits lie on top of it.

```goose
// src/world/world.goose
namespace world;

struct Edit {                  // whole numbers only: edits are part of the exact side (§2.3)
    op: EditOp = EditOp.Add,
    shape: EditShape = EditShape.Ball { r: 65536 },
    level: i8 = 0,             // all its sizes count in cells of this level: from a scratch to a mountain range
    on: core::PieceId = core::PieceId { .. },    // the piece it belongs to; place and turn are in that piece's own frame
    at: core::FinePos = core::FinePos { .. }, turn: core::Turn = core::Turn { .. },
    blend: i32 = 0,            // cells, 16+16 bits
    strength: i32 = 65536,     // 16+16: how much Smooth, Sharpen and Flatten change
    recipe: u32 = 0,
    by: core::PlayerId = core::PlayerId { .. },  // who made it: personal undo, "undo everything by ..."
}
enum EditOp { Add, Remove, Paint, Smooth, Sharpen, Flatten, Grab }
enum EditShape {               // all sizes in cells of its level, 16+16 bits; the four shapes of the mod API, and strokes
    Ball { r: i32 },
    Block { half: i32[3], r: i32 },              // r: rounding of the edges
    Tube { r: i32, half_len: i32 },              // round ends
    Ring { r: i32, t: i32 },
    Stroke { first: u32, count: u32 },           // a chain of balls: what a finger draws
}
struct StrokePoint { step: i16[3] = [0; 3], r: u16 = 0 }   // from the point before, 1/1024 cell; radius, 1/64 cell

struct Brick {                 // 8 x 8 x 8 stored cells
    on: core::PieceId = core::PieceId { .. }, at: core::CellPos = core::CellPos { .. },
    level: i8 = 0, same: bool = false,             // same: all cells are like the first; only the head is kept
    made_by: core::EditId = core::EditId { .. },   // 0: settled matter; else the Smooth or Sharpen stroke
    order: u32 = 0,            // place in the edit list: later edits lie on top
    recipes: u16[16] = [0; 16], kind: u8[512] = [0; 512],    // per cell: a place in recipes; 255: as the edits before it say
    shape: i16[512] = [0; 512],                  // distance to the surface, 1/4096 cell
    heat: u16[64] = [0; 64], fill: u8[64] = [0; 64],         // per 2 x 2 x 2 cells: 1/4 K; 0 to 255
}
```

**How the building tools become edits.** The same on every device:

| Tool | Operation | What happens to the distance `d` at a place `p` |
| --- | --- | --- |
| Sculpt, Remove | `Add`, `Remove` | smooth or sharp minimum or maximum with the shape |
| Paint | `Paint` | only the recipe changes |
| Flatten | `Flatten` | moves toward a plane: `d + w·(plane − d)`. The plane lies in `at` and `turn`; the weight `w` falls to 0 at the rim of the brush |
| Grab | `Grab` with a `Stroke` | earlier entries are asked at a shifted place. Each point of the stroke is one shift of at most half the radius, so a long drag folds nothing |
| Smooth, Sharpen | `Smooth`, `Sharpen` | average of the neighbours, or away from it. Asking neighbours again for every stroke on top of another would explode. So the result is worked out **once** on the GPU and kept as bricks. Their cells are about 1/8 of the brush radius, so every brush size costs the same |

If an earlier edit is changed or undone, the *Smooth* bricks after it in the same place are worked out again
in list order. Everything else needs no repair, because it is a formula.

### 3.2 Pieces: everything that can move

A **piece** is a list of edits and stored cells of its own, with a place, a turn and a scale. The **ground**
is piece 0: the one that has terrain under its edits and never moves. There is no other kind of object.

```goose
// src/world/world.goose  (continued)
struct Piece {
    at: core::FinePos = core::FinePos { .. }, turn: core::Turn = core::Turn { .. }, scale: i32 = 65536,   // 16+16
    loose: bool = false,       // false: stays where it was put; true: falls, rolls, floats, can be carried
    by: core::PlayerId = core::PlayerId { .. },
}
```

| Use | How |
| --- | --- |
| Move, turn, scale or copy a selection | `detach`: the chosen cells become a piece. It shares the edits that touch them (and the terrain, at its old place) and gets a **mask** that hides the rest; the ground gets the mask the other way round. So a carved statue keeps its finest lines wherever it goes, and can be moved again without loss |
| Saved pieces, houses of a mod | `add_piece` with the content of an `.agonpiece` file |
| Doors, wheels, crates, stones | pieces with `loose`; the matter step moves them (§4.4). Joints and motors hold them (§4.6). Until `src/solid` exists, `world::fall` (`src/world/fall.goose`) lets them drop, tip, roll and rest on the processor, exactly; they do not push each other yet |
| Bodies of the players | pieces 1 to 16. Their place comes from the player (`Pose`), matter and loose pieces give way. The look is an `.agonpiece` of the data layer |

- **Pieces share, they do not copy.** Edits and bricks of a piece are its *content*. A moved part, a copy or
  a splinter points to the content it came from and adds only its mask. A wall in 500 parts is stored once,
  with 500 masks. What is changed on one of them later belongs to that one alone.
- **Size does not matter.** A piece is one place and one turn, whether it is a grain of sand or a mountain.
- **Building on things that move works by itself**: a stroke that starts on a piece belongs to that piece
  and is stored in its frame.
- **Pieces that rest cost nothing extra**: they are baked into the same picture pages as the ground (§6.2)
  and do not take part in the matter step.
- **What is cut off falls, what is too thin snaps.** After a `Remove`, or when matter has burned or broken
  away, the GPU looks whether the rest still holds (§4.8), at any size. A part that lost its hold becomes a
  loose piece. Undoing the cut takes it back. The rules `loose_falls` and `breaking` switch this off, for
  example for castles in the air.

### 3.3 The exact distance: one function, two halves

`world::distance` in Goose and `shaders/world/edits.glsl` calculate the same function with the same strict
decimals: terrain, then all entries that touch the place, in list order. A test compares both halves bit for
bit at 10,000 seeded places. This function, with the hash and random numbers it uses, is the only thing in
Agon that exists twice. It has to: matter needs it on the GPU, tools and walking need it on the CPU without
waiting.

- **Finding the entries.** The index is a set of grids, each with cells twice as large as the one before. An
  entry goes into the grid whose cells are at least as large as its box, so it lies in at most 8 cells. Long
  strokes are cut into chunks of 16 points, each with its own entry. The arrays are flat and are the same on
  CPU and GPU: a new edit adds at most 8 numbers, nothing is ever rebuilt or balanced. A grab makes the
  search box larger by the length of its shift.
- **Any number of entries in one place.** A statue made of 10,000 strokes would make every question slow. So
  when more than 64 entries lie on one index cell, the oldest are **folded**: their common distance is
  worked out once, as fine bricks, exactly like the result of a *Smooth* stroke, at the same tick for
  everybody. The entries stay in the list and stay editable; changing one folds that place again. So no
  place ever costs more than 64 entries and one brick, however long somebody works on it.
- **Rays and collision on the CPU** (`raycast`, walking) march with this distance, so no answer from the GPU
  is ever needed for a tap or a step.
- **Matter's walls** are the same distance: a matter brick calculates it for its cells in the tick in which it
  wakes or an edit touches it.
- **The picture** samples it into pages (§6). Pages may be a few frames late and may already show strokes that
  the host has not confirmed. Nothing exact ever reads a page.

### 3.4 Regions, saves, and a world without a ceiling

Unchanged terrain is never stored: a seed and a coordinate reproduce it forever. What is stored is the list
of edits (about 50 bytes each, 8 bytes per stroke point; `docs/plans/ws3-storage.md`), the pieces and the stored cells (1.8 KB per brick
before compression).

- **Stored as coarse as its surface allows.** Eight bricks that a brick of the next level describes just as
  well (the surface differs by less than 1/16 of a fine cell) become that one brick, again and again. A
  brick filled with one kind keeps only its head of about 100 bytes. The surface of still water is flat and
  the ground cuts it off exactly, so a calm lake of a kilometre is a handful of bricks. Storage grows with
  how complicated something is, not with how big it is.
- **Memory holds what is near, the file holds everything.** A **region** (256³ cells of its level) that is
  near a player or awake matter lies in memory. The others lie compressed in the world file on the device
  and are read ahead of time. If a tick needs one that is not there yet, this device waits for its own file,
  so the result is the same everywhere. The size of a world is limited by the storage of the device and by
  nothing else.
- **Compare and repair.** Every region has a content hash. Two devices find out with it which part of the
  world differs, and only that part is sent (`MULTIPLAYER.md` §8).

`world::write` and `world::read` produce and take the world's section of a snapshot, whole or for some
regions. The file itself belongs to the session (§12.4).

---
## 4. Unified matter (`src/matter/`, WS4; `src/solid/` in §4.8 and `src/logic/` in §4.6, WS5)

### 4.1 The one model

There is one kind of matter and one parameter table for it. There are no separate object classes or
simulators for liquid, cloth, gas, sand, solids or plasma. The same matter appears in three forms, and it
changes between them at any time:

| Form | Examples | Where it lies | Cost |
| --- | --- | --- | --- |
| **At rest** | ground, buildings, a calm lake, still air | cells of the world: terrain, edits, stored bricks (§3) | nothing |
| **Moving as one piece** | crate, door, wheel, boulder, a player's body | loose pieces (§3.2) | per point of contact; a mountain costs no more than a stone |
| **Awake** | flowing water, waving cloth, sliding sand, smoke, flame, melting iron | particles on the GPU | about 0.1 µs each per tick on the slowest target phone |

Why three and not one: at rest nothing has to be calculated, and stiff matter as particles costs far too
much. A door of 2 × 1 × 0.1 m would be about 8,000 particles, the whole budget of a phone, and still soft.
As one piece it is one place, one turn and a few contacts, and truly stiff. Where a load would bend or break
it, exactly that piece is calculated in blocks for as long as it takes (§4.8).

There is **no largest and no smallest**: each form exists on every level of cells (§4.7).

```goose
// src/matter/matter.goose
namespace matter;

struct Particle {         // awake matter: whole numbers only (§2.3), equal on every device; 8 particles fill a cell
    pos: i32[3],          // in its region, cells, 11+20 bits
    move: i32[3],         // motion per step of 1/360 s (this is the velocity)
    grad: i32[9],         // how that motion changes from place to place
    shape: i32[6],        // remembered stretch (symmetric, mean 1)
    volume: i32,          // current / rest volume
    heat: i32,            // temperature, 1/256 K
    charge: i32,
    mass: i32,            // 16+16, relative to water in one particle
    kind: u32,            // recipe (16 bits) | region: its place in the list of awake regions (16 bits)
    wear: u32,            // damage (16 bits) | age in ticks (16 bits)
}                         // 27 words = 108 bytes; about 40 bytes when compressed for saving and sending
```

A particle or a cell only stores its **recipe id**. Editing a recipe changes all matter of that kind at
once, at no storage cost. That gives requirement 1 ("any parameter can be edited at any time").

### 4.2 Material recipes — the parameter set

`MaterialRecipe` is one fixed flat struct (468 bytes) in a library of up to 4,096 recipes. It is the data
kind `matter` (§13): the presets are files in `mods/agon.base/matter/`, mods add and change recipes the same
way, and the Inspector, the save file, the mod schema and the network all use this one struct.

| Group | Parameters (SI units) | Drives |
| --- | --- | --- |
| Identity | `name`, `color`, `tags` | UI, search, mod selection |
| Mass and volume | `rest_density`, `molar_mass` | inertia, buoyancy |
| Mechanics | `shear_modulus` G, `bulk_modulus` K, `yield_stress` σy, `friction_angle` φ, `cohesion`, `damage_threshold`, `toughness` (J/m² to open a crack), `fatigue` (what every load leaves behind), `grain` (size of crumbs and shards), `bend_stiffness`, `stretch_limit`, `viscosity` η, `plastic_viscosity`, `fiber_dir`, `anisotropy` | the one law (§4.3), and how things break (§4.8) |
| Thermal | `heat_capacity` c, `conductivity` k, `emissivity` ε, `melt_start`, `melt_end`, `latent_heat_melt`, `boil_start`, `boil_end`, `latent_heat_vapor`, `ignition_temperature`, `burn_heat`, `thermal_expansion`, `ambient_emissivity` | heat, change of phase, fire |
| Change into other matter | `burns_to` (list with shares), `reacts` (with what, above which temperature, into what, heat) | fire, rust, mixing, alloys |
| Electrical | `conductivity_e` σe (S/m), `permittivity` εr, `breakdown_field`, `carrier_heat` | electricity (§4.6) |
| Optical (spectral) | `albedo: float3`, `reflectance: f32[8]` (or from albedo), `metalness`, `roughness`, `ior`, `absorption: f32[8]` (1/m), `scatter: f32[8]` (1/m), `anisotropy_g` | picture §7 |

```goose
// src/matter/matter.goose  (SI units; the names are the field names in mod files)
struct Share { recipe: u32 = 0, share: f32 = 0.0 }
struct Reaction { with: u32 = 0, above: f32 = 0.0, into: u32 = 0, heat: f32 = 0.0 }
struct MaterialRecipe {
    name: u8[..32] = "", color: u8[4] = [128, 128, 128, 255], tags: u8[..64] = "",
    rest_density: f32 = 1000.0, molar_mass: f32 = 0.018,
    shear_modulus: f32 = 0.0, bulk_modulus: f32 = 2.2e9, yield_stress: f32 = 0.0, friction_angle: f32 = 0.0,
    cohesion: f32 = 0.0, damage_threshold: f32 = 0.0, toughness: f32 = 0.0, fatigue: f32 = 0.0, grain: f32 = 0.0,
    bend_stiffness: f32 = 0.0, stretch_limit: f32 = 0.0,
    viscosity: f32 = 0.001, plastic_viscosity: f32 = 0.0, fiber_dir: f32[3] = [1.0, 0.0, 0.0], anisotropy: f32 = 0.0,
    heat_capacity: f32 = 4186.0, conductivity: f32 = 0.6, emissivity: f32 = 0.95, thermal_expansion: f32 = 0.0002,
    melt_start: f32 = 273.15, melt_end: f32 = 273.15, latent_heat_melt: f32 = 334000.0,
    boil_start: f32 = 373.15, boil_end: f32 = 373.15, latent_heat_vapor: f32 = 2.26e6,
    ignition_temperature: f32 = 0.0, burn_heat: f32 = 0.0, ambient_emissivity: f32 = 0.0,
    burns_to: Share[..4] = [], reacts: Reaction[..4] = [],
    conductivity_e: f32 = 0.0, permittivity: f32 = 1.0, breakdown_field: f32 = 3.0e6, carrier_heat: f32 = 0.0,
    albedo: f32[3] = [0.5; 3], reflectance: f32[8] = [0.0; 8], metalness: f32 = 0.0, roughness: f32 = 0.5, ior: f32 = 1.33,
    absorption: f32[8] = [0.0; 8], scatter: f32[8] = [0.0; 8], anisotropy_g: f32 = 0.0,
}
```

The defaults are water, so a new material without `like` is a clear liquid. When a recipe is loaded or
changed, `matter::resolve` turns the SI values into the few constants the solver uses, once for each level
of cells. This happens on the CPU with the same exact operations on every device (§11), so equal recipes
give equal constants. Because the values are SI values, steel is as stiff in a needle as in a bridge, and a
big thing sags more than a small one of the same shape, as in reality.

**Presets** (all just data, all editable): `air`, `water`, `ice`, `steam`, `granite`, `soil`,
`sand`, `wood`, `cloth`, `rope`, `rubber`, `iron`, `copper`, `wire`, `glass`, `oil`, `lava`,
`plasma`, `ember`, `smoke`, `ash`. Burning is recipe behaviour: heated past ignition, `wood` turns into
`smoke` and `ember` and gives off `burn_heat`. Nothing is special-cased in code.

### 4.3 One law, phases as regions of parameter space

The solver has one rule for all matter (`shaders/matter/law.glsl`). It works with positions instead of
forces: every particle says how its surroundings should move so that its shape and volume are right again, and
the grid averages these wishes. That is what stays stable at large steps.

```
for one particle in one step, the same code for everything:

1. The numbers: how much of a wrong shape and volume one step takes back, flow, yield, slip and rest volume
   come from recipe and temperature. (Shape falls to 0 between melt_start and melt_end; above boil_start
   the rest volume follows temperature and pressure; above ionisation it conducts and glows.)
2. Shape:   b' = (I + D) b (I + D)^T, divided by its mean stretch (trace / 3).
            Its inverse square root is the motion that would undo the shear. D moves toward that motion.
            0 for liquid, gas and plasma.
3. Volume:  D moves toward the rest volume: (rest / J - 1 - trace D) / 3.
            Grains and gas only push apart, they never pull together.
4. Flow:    the shear part of D shrinks: viscosity.
after the motion is known:
5. Yield:   the stored shape b is cut back to the yield limit. The limit is constant for metals and
            grows with pressure for sand and soil. What is cut back stays as lasting deformation.
6. Damage:  stretch beyond damage_threshold adds up; shape and yield shrink with it; at full damage
            the particles come apart.
```

The "phase" that events and the UI name is only a classification of that same state:

| Word | Its numbers | What deforms it |
| --- | --- | --- |
| solid, soft, cloth | shape > 0, yield present | elastic and lasting deformation; cloth is thin matter with links (§4.4) |
| granular | shape > 0, no cohesion, friction angle > 0 | depends on pressure and packing |
| liquid | shape = 0, volume strong, viscosity > 0 | flow |
| gas | light, rest volume follows temperature and pressure | expansion, buoyancy, mixing |
| plasma | gas, ionised by heat | expansion, conduction, light |

Any state can become any other: heating ice lowers its shape term to 0 (water), then raises its rest volume
(steam), then ionises it (plasma); cooling reverses it. Shear, electric heating and radiation do the same
through the shared fields. Moduli in pascal set how strongly one step corrects shape and volume.

**The law does not care who asks.** What goes in is always the same: a bit of matter, how it has been
stretched, its temperature and its recipe. What comes out is how it wants to move, what stays bent, and how
much it is damaged. An awake particle asks for its surroundings. A block of a solid asks for the bond to its
neighbour (§4.8). A link of cloth asks for its thread. So stiffness, flow, melting, fatigue and breaking
follow from one set of numbers. The recipe also decides who asks: where a particle could no longer hold the
shape in one step (wood, stone, steel, glass), matter is calculated as blocks; where it can (rubber, jelly,
mud, snow, hot iron), as particles. Heating moves iron from one to the other without a special case.

### 4.4 The matter step

`src/matter/` (Goose: recipes, what to run, results) and `shaders/matter/*.comp` (the work). All of it runs
on the GPU, once per tick, on every device alike:

```
wake       matter touched by commands, edits, heat, pressure, moving pieces or lost support becomes particles
heat       conduction as equal and opposite flows, sources, change of phase, burning (§4.5)
levels     who is calculated on which size of cells; merge and split (§4.7)
6 times:   cells      add every particle, and its mirror images at walls, to the 27 grid nodes around it
           nodes      add up, divide: the motion of every node
           particles  gather that motion, law (§4.3), walls, move, enter the lists of the next step
           links      cloth, rope, nets: up to eight neighbours keep their distance; only where there are links
           solids     fall, contacts, joints, motors, bonds, pushes from particles; only where something moves (§4.8)
rest       matter that has been slow for a while is parked, then stored as cells
```

**Why this method.** With a 1/16 m grid an ordinary solver with stresses is only stable for very soft
matter. Position-based particles on a grid (published by EA SEED as PB-MPM, in 2D) stay stable at large
steps and keep the one model. Agon uses it in 3D with one law for everything and **six short steps of 1/360
s with one round each** instead of two long ones with several rounds: the same cost, no loop inside a step,
calmer water. Nothing moves more than 0.9 cells per step, 20 m/s on level 0; faster matter is calculated on
coarser cells (§4.7).

**Particles and grid.** The grid is locked to the world, so its place does not depend on any player. Bricks
of the grid are found through a hash table and exist only where something is awake. Each particle enters a
list of its cell; then one thread per node adds up that list. So the thousands of additions need no slow
atomic operations: one exchange per particle is enough. All sums are whole numbers, so their order cannot
change the result.

**Walls are mirrors.** A particle within 1.5 cells of the solid also counts as its mirror image behind the
surface, with mirrored motion. So nothing is missing at a wall and the pressure there is right. The particle
itself may never come closer to a surface than its distance; what is taken away there gives friction (none
for liquids). Distance and direction come from the exact distance (§3.3); where two surfaces stand square to
each other, there is an image for the pair too.

**Pieces** (`solid`, §4.8). Contacts are points on the surface of one piece, looked up in the stored
distance of the other or of the ground. Every contact computes the push that would undo its depth and a
friction push; all pushes of a piece are averaged and applied at once, so order does not matter. Particles
near a piece mirror at its moving surface, and the piece receives, equal and opposite, every push its
surface gave to matter: that is buoyancy, drag and a crate swept away by water, without extra code. Joints,
motors, a carrying hand (§12.1 `Hold`) are further such pushes.

**Cloth and ropes** are thin matter with links: up to eight neighbours per particle keep their distance.
Links are made when matter with a `stretch_limit` wakes, name particles by a number that sorting does not
change, and break at that limit.

**Air is matter at rest.** Every empty cell is air with the temperature, pressure and wind of the world's
rules. It is a background, never a vacuum: it carries sound and sparks, cools, resists and lifts. Air that
differs (hot, pressed, smoky, moving) is awake gas with the same law; it feels the background as buoyancy,
drag and mixing, and when it is like the background again, it becomes background again.

**Going to rest.** Two stages. *Parked*: a group that has been slow for a fixed number of ticks stops being
calculated but keeps its particles exactly, in normal memory. *Stored*: where the parked matter fills whole
cells evenly (a lake, a heap), it becomes a stored brick of its level (§3.1), and flat or uniform bricks
join to coarser ones (§3.4). Thin cloth stays parked, so it keeps its folds. Waking is the same path
backwards. What wakes and rests is decided by exact state and tick, never by a device.

**How much may be awake.** Every device calculates all awake matter. The rule `limits.awake_matter` is the
work the weakest device in the session can do per tick (first goal: 10,000 particles of level 0 on the
slowest target phone, that is 60,000 particle steps; buffers for 65,536; a PC alone several times that). It
does not limit what can happen. It decides **how finely** it is calculated: if more is moving, cells get
coarser, first where nobody is near (§4.7).

**Results come back four ticks later.** The CPU needs some of what the GPU finds out: settled bricks, places
of pieces, sensors, events. Reading it takes a few frames, and not the same number everywhere. So the
results of tick T take effect in tick T + 4 (`core::LATE`, 67 ms) **on every device**. A device whose GPU is
late waits for its own GPU and for nobody else. The picture does not wait at all: it reads the GPU's newest
state directly.

**What is proven.** `docs/plans/ws4-solver-prototype.md` holds a running listing of the inner step with
reference hashes. The same text as shader and as C++ gives the same bits for 180 ticks with 25,536 particles
(water, floating hot rubber, sand, box and slope), on a software GPU, with three compiler settings and on
emulated arm64. Water ends 3 % compressed, nothing gets into a wall. Pieces, floating, stacking and cloth
links were tested in C++ against values from physics. On the slowest target phone 10,000 awake particles
need 0.5 to 0.8 ms per tick by Arm's own compiler, plus 0.2 to 0.3 ms for barriers.

**Still to prove, in this order:** the same hashes on real phone and PC GPUs, and the real speed (WS4); two
levels side by side with merging and splitting (WS4); blocks with bonds that bend and break (WS5); walls
taken from the stored distance with corners; links and pieces as shaders; gas and plasma.

### 4.5 Heat and radiation

- Temperature belongs to every particle, cell and piece. It moves with matter, conducts (harmonic mean
  across borders), changes phase with latent heat, and is edited by brushes. Awake matter conducts once per
  tick; warm matter at rest ten times per second, and each coarser level half as often, because heat needs
  longer through a larger cell. Flows are always equal and opposite, so no heat appears or disappears.
- **Radiation has two halves.** The picture: every surface gives off light by its temperature, and the path
  tracer carries it. The physics: hot and cold bricks and the sun exchange heat in exact numbers, ten times
  per second, on brick level, with a short march through the exact distance for shadow. Physics never takes
  light from the picture, because pictures differ between devices.
- Current heats conductors by `I²R` (§4.6).

### 4.6 Electricity and logic (`src/logic/`, WS5)

Requirement 3: editable electricity and logic like Worldshaper or LittleBigPlanet, inside the same matter.

- **Matter is the wire.** A wire is a stroke with a conductive recipe plus a line in the circuit. It can be
  cut, melted and heated like any matter: a sensor of kind `Whole` watches it.
- **Parts are data** (kind `parts`, §13): shape, pins, knobs, what it draws, senses and does, with formulas.
  The base set: battery, generator, resistor, switch, button, sensors, capacitor, inductor, lamp, heater,
  motor, hinge, piston, spring, pump, fan, logic gates, timer, latch, counter. Mods add parts the same way.
- **Lasting effects are parts too**: a heat source, a wind, a pull, a well or a drain is a part without a
  shape. So they are saved, selected, switched and wired like everything else, and there is no second
  mechanism.
- **Parts lie on pieces.** A lamp on a door moves with the door. Motors, hinges and pistons are joints
  between two pieces (`solid::Joint`), solved in the matter step beside the bonds of §4.8.
- **Solver** (CPU, Goose): once per tick, by nodal analysis. Gates, timers and sensors set voltages and read
  them, so the circuit falls into small groups at their pins. Each group is solved exactly with `+ − × ÷` in
  `f64` (§11); its factorisation is kept until a part or wire of the group changes. A group of more than 128
  nodes is not solved at once: it starts from the voltages of the tick before and improves them by a fixed
  number of rounds, so a huge net settles over a few ticks instead of hitting a limit. Capacitors and
  inductors use backward Euler. A gate answers one tick later, which gives the visible delay of
  LittleBigPlanet.
- **In and out.** Sensors and wires ask for `matter::Sense`; the GPU answers in the matter step, and the
  answer takes effect four ticks later on every device alike. What parts do to matter (heat, pushes, joints)
  goes into the matter step of the same tick. Nothing of this is sent over the network.
- **Editing.** Tap a part → Inspector with every knob; drag from pin to pin for a wire. Everything can run
  while building.

### 4.7 Any size: a grain, a mountain, an ocean that keeps growing

Requirement 13. Nothing a player can build, pour or break may hit a limit, and it still has to run at 60
FPS. The way is the same as for the picture (§6): **levels**. The work is fixed; what changes is how finely
it is spread.

**One solver, any cell size.** Level L uses cells of 1/16 m × 2^L. A particle is half a cell wide. All
numbers are kept in cells and steps of the level, so the shaders are the same; only the constants of
`matter::resolve` differ.

| Level | Cell | Particle | Steps per tick | Fastest motion | Used for |
| --- | --- | --- | --- | --- | --- |
| -4 | 3.9 mm | 2 mm | 6 | 1.3 m/s | single grains and drops at the fingertip |
| -2 | 1.6 cm | 8 mm | 6 | 5 m/s | pouring, trickling, close to the eye |
| 0 | 6.25 cm | 3 cm | 6 | 20 m/s | the normal case |
| 1, 2 | 12.5, 25 cm | 6, 12 cm | 3, 2 | 20, 27 m/s | a few steps away |
| 3 | 50 cm | 25 cm | 1 | 27 m/s | surf, a sliding slope |
| 6 | 4 m | 2 m | 1 | 216 m/s | a flood, a rockslide |
| 10 and more | 64 m and more | 32 m | 1 | no limit in practice | a falling mountainside, the swell of an ocean |

A coarse level is not only cheaper. Pressure passes on by one cell per step, so a wave a hundred metres long
only looks and moves right on cells of its own size.

**Who decides the level.** Every tick, for each awake brick, from exact state only, so everybody gets the
same:

1. *The action*: about 1/16 of the size of what was touched. A fingertip works on fine cells, a blast on
   coarse ones.
2. *The eye*: a cell need not be finer than 1/64 of the distance to the nearest player, and one level
   coarser behind all backs. Place and look of the players are commands (`Pose`), so this is exact state
   too.
3. *The speed*: at most 0.9 cells per step. Something faster is calculated on the next coarser level.
4. *The budget*: one number for the whole world raises all levels a little until the work fits
   `limits.awake_matter`. The count of work per level is known, so the number is found by adding, not by
   trying.

The coarsest of these wins. Nothing is ever refused, frozen or dropped. **When too much happens at once, it
gets coarser, not slower and not smaller.**

**Merge and split.** Where a cell is to be coarser, its particles join to at most eight: mass, motion, heat
and charge are added as whole numbers, so nothing is lost. A particle that is to be finer becomes eight
equal ones on fixed places; its stored gradient gives each its share of the turning. A lone grain simply
moves on a coarser grid and keeps its own small mass, and the picture draws it at its own size. Changing
back and forth is slowed by half a second.

**Borders between levels.** Neighbouring bricks differ by one level at most. A particle near such a border
also counts on the other side: a coarse one as eight small images, a fine one as its share of a large one.
That is the mechanism of the walls (images), used a second time.

**Nothing changed, nothing calculated.** Matter at rest costs nothing on any level. An action wakes only the
bricks it touches; these wake neighbours only if the pressure or motion there really changes.

**Oceans.** There are two kinds, and neither has a size limit:

- *Endless sea*: a line in the terrain style, `water_level` (§3.1). It costs nothing, and the rule
  `sea_level` lets it rise for everyone with one number.
- *Water somebody poured*: ordinary matter. A spring that runs for a year fills the valley. New water joins
  still water as a low, wide wave on a coarse level; what is too little to move a cell stays as pressure in
  its brick until it is enough. The still lake is a few coarse bricks (§3.4).

**The eye gets more than is calculated.** Ripples, foam, dust and the grains on a heap that are finer than
the level are added by formula from the motion and the recipe when the skin is made (§6.2). They are picture
only.

**What it looks like at the limit (calculated).** On the slowest phone, a storm over a whole lake all around
the player gives cells of about 1/6 of their distance in front: 25 cm at 1.5 m, 1 m at 6 m, 16 m at 100 m. A
PC with ten times the budget has about 1/19. Ordinary scenes, where one thing happens in one place, stay at
the fine limit of rule 2.

### 4.8 Solids that bend, crack and break (`src/solid/`, `shaders/solid/`, WS5)

Requirement 13, second half. A stiff solid is one piece as long as nothing asks more of it. That is exact
and costs nothing. When a load comes near what it can carry, it is **calculated in blocks**: the piece is
divided into the cells of one brick, 8 along its longest side, so a plank has 8 blocks and a cube 64 to 512.
Neighbouring blocks hold together by **bonds**. Every bond asks the law of §4.3: how far have I been
stretched, bent, twisted; what do I want, what stays, how much am I damaged. Blocks are small pieces and
bonds are joints, so contacts, buoyancy, motors and hands work on them without new code.

```
quiet      one piece. Its strength is one number, found when it was made: narrowest cross-section × recipe
loaded     pushes above a quarter of that number: 8 blocks along the longest side, bonds between neighbours
           and, while unbroken, also between blocks 2 and 4 apart: that keeps a long beam stiff in six short steps
bending    bonds within their limits push back (elastic); beyond the yield limit the bend stays, and is stored
cracking   a bond beyond its limit opens; its neighbours carry more in the next step, so a crack runs by itself
apart      blocks that no longer hang together are a new piece: same content, new mask, a rough edge
finer      a new piece that is still loaded is divided again into 8. So a break gets finer where it happens
crumbs     blocks smaller than the recipe's `grain` become awake grains (§4.1)
quiet      30 ticks far below the limits: one piece again, with its bend and its wear
```

**Every way of breaking comes from the same numbers.** There is no list of break types in the code:

| What you see | What makes it happen |
| --- | --- |
| snap | stiff, hardly yields: one crack through the weakest place |
| shatter | low `toughness`, much energy: as many cracks as the energy can open (energy divided by `toughness` × area) |
| crumble | little `cohesion`, large `grain`: bonds open everywhere, the rest is loose grains |
| splinter | `anisotropy` along `fiber_dir`: cracks run along the fibre, long pieces remain |
| stay bent | yields before it breaks: metal, wet clay |
| tear | thin matter with links (§4.4): the link at the tip carries most and goes first |
| tire | `fatigue`: every load above a share of the limit leaves some damage, until a small load is enough |
| soften | heat lowers stiffness and limits; above `melt_start` blocks become particles |

**The edge of a crack** is a formula, not a mesh: the border between blocks, shifted by noise in the size of
`grain`, stretched along the fibre. Both halves use the same noise, so they fit together like a broken
plate, and the edge has detail at every distance (§6). A crack through a mountain is 100 bytes, like a crack
through a cup.

**Does it still hold?** After a cut, a fire or a break, the GPU looks at a box around the place: 16³ cells,
fill from the cut, which cells hang on the rim of the box. Every tick the box and its cells get twice as
large, until the part has found hold or ends inside the box. So a tree trunk is answered in one tick and a
mountain of a kilometre in ten, at the same cost per tick. The same look adds up the weight that hangs on
the narrowest place. If that is more than the recipe carries, the place is loaded: a trunk that is cut thin
enough snaps. Connections thinner than a cell of that size are ignored; they could not carry such a weight.

**The ground breaks the same way.** If something hits rock or a wall harder than it can carry, a box around
the hit is calculated in blocks whose outer rim is held by the rest.

**Any number of pieces.** The work per tick is fixed here too and part of `limits.awake_matter` (a block
counts as four particles, a point of contact as one). A piece has 8 to 64 points of contact. With many or
distant pieces, each gets fewer, then takes one step per tick instead of six, then a turn every second or
fourth tick. Rubble smaller than a particle of the level around it becomes one. Things that players built
never dissolve.

**What it costs.** On the slowest phone, for example, 1,000 blocks in motion beside 6,000 awake particles
fill the budget (calculated, not measured). A house that stands costs nothing, however large.

**Built on this:** everything a player builds can carry, bend and fail without marking anything as
breakable. Mods change it by recipe values, or by the hook `hook_matter`, which is called for bonds too.


---
## 5. GPU layer and main loop (`src/gfx/`, `native/vk/`, `native/platform/`, WS1)

### 5.1 Native Vulkan 1.1 backend (`native/vk/`)

Generic, game-agnostic C (C11), the same files on Android, Windows and Linux: `vk_device.c` (instance,
choice of device, one queue, feature checks), `vk_memory.c` (a few big blocks, one staging ring),
`vk_resource.c` (buffers, textures), `vk_pipeline.c` (pipelines and their descriptor sets, pipeline cache
file, one compiler thread), `vk_frame.c` (swapchain, three frames under way, resize, timestamps, the command
recorder).

- **One way to do each thing.** Compute shaders for everything, and one render pass for the screen. One
  queue. One kind of barrier: everything before it is visible to everything after it. All images stay in one
  layout, so there are no layout changes to get wrong. No optional fast paths: what is not in Vulkan 1.1
  plus the short list below is not used.
- **Required**, checked at start, with a clear text if something is missing:

  | What | For | Without it |
  | --- | --- | --- |
  | Vulkan 1.1 | everything | the game cannot start |
  | Feature `shaderStorageImageExtendedFormats` | shaders write the compact image formats: `R16f` pages (§6.1), `Rg11b10f` and `Rg16f` picture images (§7.1) | the game cannot start |
  | Feature `robustBufferAccess` | a faulty mod shader cannot read or write outside | the game cannot start (every Vulkan driver must have it) |
  | `VK_KHR_shader_float_controls` with "round to even" for 32-bit decimals | equal results (§11) | this device plays alone |

  All drivers for Adreno, Mali, AMD, Intel and NVIDIA that were looked at report all four. Which phones
  promise what is in [GPU_FORMATS.md](GPU_FORMATS.md).
- **A shader may use at most 12 storage buffers, 4 storage images and 16 textures.** That is what Android's
  rules promise for chips launched since Android 15. The build counts it. Each pipeline gets a descriptor
  set with only the numbers its shader really uses, made from the SPIR-V.
- A lost device is made again, and the game goes on from the last exact state. `gfx` does its part alone, at the start of a
  frame: handles, sizes and fixed numbers stay valid, and what only the processor wrote (up to 16 MB in one buffer or
  texture) is still there. **What shaders calculated is empty.** `gfx::renewals()` then counts one more, and the root program
  calls `reload` of every package. So `reload` also makes again what a package's shaders calculated once, and tickets of
  `read_later` from before never come.
- **Android:** the surface comes from SDL3. The final pass draws already rotated for the display, so the
  phone does not need an extra copy. No rendering while the app is not in front.
- **PC:** the same, with window resize, full screen and a discrete GPU preferred. There is one set of shaders.
- **Headless:** without a window, for tests and tools (§9.4).

### 5.2 Goose GPU API (`src/gfx/gfx.goose`)

A thin command recorder. The recorder of the current frame is part of `gfx`, so nobody passes it around.

```goose
// src/gfx/gfx.goose
namespace gfx;

struct Handle { index: u32 = 0, generation: u32 = 0 }  // checked: debug builds report use after free
enum Format { Rgba8, Rgb10a2, Rgba16f, Rg11b10f, Rg16f, R16f, R32f, R32ui, Rgba32ui }
struct TextureInfo { width: u32 = 1, height: u32 = 1, depth: u32 = 1, format: Format = Format.Rgba16f }
struct DeviceInfo { name: u8[..64] = "", vendor: u32 = 0, driver: u32 = 0, discrete: bool = false, memory: u64 = 0,
    free: u64 = 0, largest_buffer: u64 = 0, largest_piece: u64 = 0, group: u32 = 0, shared: u32 = 0, side_2d: u32 = 0, side_3d: u32 = 0 }
struct PassTime { name: u8[..24] = "", ms: f32 = 0.0 }

fn init(headless: bool) -> bool;               // device, and swapchain for the host's window
fn device_info() -> DeviceInfo;   fn driver(out: u8[>..]&);        // name and version of the driver in words, for reports
fn is_exact() -> bool;                         // false: this chip does not promise equal rounding, so this device plays alone (§5.1)
fn surface_size() -> u32, u32;                 // native pixels
fn renewals() -> u32;                          // how often a driver gave up and the chip was opened again (§5.1)

fn buffer(bytes: u64) -> Handle;               // storage, indirect and vertex use alike
fn texture(info: TextureInfo) -> Handle;       // read with filtering and written by shaders alike
fn compute(shader: const u8[:], push_bytes: u32 = 0) -> Handle;            // "world/bake.comp", from the embedded shaders
fn graphics(vert: const u8[:], frag: const u8[:], push_bytes: u32 = 0) -> Handle;
fn graphics_deep(vert: const u8[:], frag: const u8[:], push_bytes: u32 = 0) -> Handle;      // the nearer of two things stays; only after deep_screen
fn graphics_soft(vert: const u8[:], frag: const u8[:], push_bytes: u32 = 0) -> Handle;      // smoke and soft edges: hidden behind what graphics_deep drew, blended over the rest, hides nothing itself
fn deep_screen(red: f32, green: f32, blue: f32);                           // before init: the screen has a depth buffer, and this colour behind everything. Only the matter sandbox asks for it
fn compute_from_spirv(spirv: const u8[:], push_bytes: u32 = 0) -> Handle;  // for mods; built in the background
fn is_ready(pipeline: Handle) -> bool, bool;                               // finished; worked
fn destroy(what: Handle);                      // after the last frame that uses it
fn put(number: u32, what: Handle);             // from now on shaders find it under this number of bindings.glsl

fn write_buffer(buf: Handle, offset: u64, data: const u8[:]);      // through the staging ring
fn write_texture(tex: Handle, data: const u8[:]);
fn read_later(buf: Handle, offset: u64, bytes: u64) -> u32;        // ticket for what the buffer holds at this point
fn read(ticket: u32, out: u8[>..]&, wait: bool) -> bool;           // false: not there yet; wait: only for a due tick, saving, tests

fn frame_begin();                              // waits for a free frame slot, starts recording
fn pass(name: const u8[:]);                    // names and times what follows
fn run(p: Handle, push: const u8[:], x: u32, y: u32 = 1, z: u32 = 1);      // groups
fn run_indirect(p: Handle, push: const u8[:], args: Handle, offset: u64);  // the GPU decides how many
fn barrier();                                  // what follows sees everything before it; about 10 microseconds on a phone
fn flush();                                    // hands over what is recorded so far: catching up, tests
fn screen_begin();                             // the one render pass: final picture, then UI
fn draw(p: Handle, push: const u8[:], vertices: u32, instances: u32 = 1, first: u32 = 0);
fn frame_end();                                // ends the render pass, submits, presents; resizes or recreates if needed
fn times(out: PassTime[>..]&);                 // GPU time per pass of a finished frame; the pass between screen_begin and frame_end is "screen"
fn screenshot() -> u32;                        // ticket for this frame's finished screen: RGBA, upright, surface_size()
fn flat<T>(value: T) -> u8[..128];             // a plain struct as `push` bytes
```

`shaders/common/bindings.glsl` gives every shared resource one fixed number: 0 to 15 pages and edits, 16 to
31 matter and solids, 32 to 47 picture, 48 to 55 UI, 56 to 63 free for the buffers of a mod's pass. The
owner of a resource calls `put` once, after creating it. No package ever asks another one for handles.
`push` data is at most 128 bytes. The first numbers of the ranges are `gfx::AT_WORLD`, `AT_MATTER`, `AT_PICTURE`, `AT_UI`
and `AT_MOD`, in Goose as in GLSL; 64 to 79 are the solver scene and the letters of *Check this phone* and of tests
(`src/gfx/check.goose`).

What shaders have to keep: vertex and fragment shaders only read (`readonly`), compute shaders write. The last pass calls
`on_screen()` and `upright()` of `shaders/common/screen.glsl`, because phones build their displays in sideways. `// build:
PASS=0,1,2` in a shader makes variants, named `"matter/step.comp PASS=1"`. Copies (`write_buffer`, `write_texture`,
`read_later`) set the barrier they need themselves; between two shaders you call `barrier()`. Work recorded after
`screen_begin` is finished before the first `draw`. A wrong call is refused with a line in the log, never with a crash.

### 5.3 Main loop

Goose allows C to call an exported Goose function only while that program is not running, and the code of
mods is a second Goose program that calls back into the engine (§13). So the engine cannot call mods from
the inside. The loop is therefore a small C function that calls the engine and the mods in turn. This is the
frame order for everybody:

```c
// native/platform/main.c (WS1). agon_*: exports of src/main/game.goose. mod_*: exports of the mod unit,
// or empty functions when no code mod is on. All are called through a small table, so that an engine
// patch (MODDING.md §24) can take over single phases.
goose_init(argc, argv);
if (agon_boot()) {                       // window, GPU, base data, last world
    mod_attach();                       // compile or fetch from cache, load State
    while (agon_frame_begin()) {         // free frame slot, events, open or close a world, network in, gestures
        mod_input();                    // on_input: a mod may use a gesture or key before the engine does
        agon_input();                    // camera, tools, player → commands
        while (agon_tick_open()) {       // results of tick − 4; host: lists the commands, guest: has the next list?
            if (agon_is_host()) mod_world_tick();   // on_action, on_message, on_event, on_part, on_tick
            agon_tick_run();             // commands → world, circuits, matter step (recorded for the GPU)
        }
        agon_screen_begin();             // engine pages and panels
        mod_screen_frame();             // on_camera, on_tool, on_frame, on_ui, on_note
        agon_frame_end();                // pages, picture, UI, present, network out, autosave
        mod_poll();                     // swap in a freshly built mod unit or patch, only between frames
    }
    mod_detach();                       // on_stop, State into the world file
}
agon_close(); goose_exit();
```

Input comes before the ticks of the same frame, so on the host a touch changes the world in the very frame
it arrives in. What each phase calls is written out in §10.7. The GPU works in the order of recording:
matter of the ticks, pages, picture, screen. The screen image is fetched as late as possible.

**Threads.** The engine is one Goose thread; that is enough, because the heavy work is on the GPU. Beside it
run small C threads that never touch the game's state: sound mixer, the one that opens the loudspeaker, file writer, pipeline compiler.

---
## 6. Pages: detail at every distance, without an end (`src/world/`, `shaders/world/`, WS3)

Requirement 4. Rays cannot evaluate terrain and hundreds of edits at every step. So the GPU keeps **pages**:
small cubes of ready distance values, fine near the camera and coarse far away. It is Nanite's idea (one
world in endless detail, the GPU picks what a pixel can show, everything else is absent) applied to
distances instead of triangles. **Trivox distant terrain is not used** (`PLAN.md` §2.1).

### 6.1 Levels, windows, blocks, pages

- **Level** L has cells of 1/256 m × 2^L. Level 0 is 3.9 mm, level 4 is the exact cell of 1/16 m, level 8 is
  1 m, level 20 is 4 km. There is no last level.
- **Page**: 8³ cells of one level, stored as 9³ samples (16-bit decimals) in one 3D texture, so neighbouring
  pages meet without a gap. Beside it: up to four recipes with 2 bits per cell, and heat. About 1.7 KB in
  total. Its word also has a **plate**: two parallel planes that hold all of its surface.
- **Block**: 8³ pages. For every page a word: where it lies, or that it is empty, or that nobody has needed
  it yet.
- **Window**: for every level a cube of 32³ blocks around the camera. For every block a word: its page list,
  or that it is empty and how many blocks a ray may skip in each direction. A window reaches as far as its
  cells are at least as small as a pixel: 4 m on every side for level 0, twice as far for each next level.

Finding the value at a place is three reads (window, block, page) and no search. The windows of 24 levels
need 3 MB and reach 33,000 km.

| On a phone | Value |
| --- | --- |
| Page pool | 32,768 pages, 54 MB (PC: 131,072) |
| Pages in use: near a wall / standing in a landscape / on a hill / at 2 km height | 6,000 / 15,000 / 25,000 / 30,000 |
| New pages per frame: walking / running / turning fast / flying at 50 m/s | 20–135 / 50–290 / 440–1,650 / 8,900 |
| Baking one page | 1,000 to 1,500 core cycles |
| Limit per frame | 1,000 pages, about 0.25 ms on the slowest target phone |

These numbers were measured on the CPU with real terrain during planning.

### 6.2 The rays ask, the GPU bakes

There is no list of visible objects, no frustum test and no culling. **A ray that needs a page that is not
there marks it** and goes on with the next coarser one. At the start of the next frame two small compute
passes work off the marks, without the CPU:

1. `shaders/world/blocks.comp`: blocks that are new in a window, or that an edit touched, are sorted into
   empty and not empty by one distance per page.
2. `shaders/world/bake.comp`: marked pages get a slot and are filled: terrain, then the entries of the index
   that touch the page (§3.3), divided by the steepness so that a ray can never step too far.

So exactly that is baked which something on the screen, a shadow or a reflection needs. When a page is
missing, the picture is a little coarser there for a frame or two. There is never a hole and never a wait.
Slots that no ray has used for the longest time are used again first.

- **Edits.** The box of an edit marks the blocks and pages it touches, on all levels where it is not smaller
  than half a cell. They are baked again first, so a stroke is visible in the next frame. Only these pages are
  made at once, whether a ray asked for them or not.
- **A net under all rays.** On every level the 4 × 4 × 4 pages around the eye are always there
  (`shaders/world/near.comp`). So an eye that turns fast sees something coarser for a frame, never a hole.
- **Your own strokes are shown at once**: a preview edit exists only for the picture until the real one
  arrives (§12.1). `session::show_own` makes and ends them, so a tool only submits its commands.
- **Pieces that rest** are baked with the ground. **Pieces that move** have pages in their own frame, which
  stay valid while they move; the window marks the blocks they are in, and a ray there also looks into the
  piece. Their place comes straight from the GPU's newest state, blended between two ticks if the display is
  faster than 60 Hz. A piece that bends gets its pages baked anew from the bent form, coarser as long as it
  moves. Where more than four moving pieces share a block, or one is only a few pixels large, they go into
  the skin below instead.
- **Awake matter**: `shaders/matter/skin.comp` turns particles into pages every frame, only where matter is
  awake, on cells of half their level or as fine as a pixel needs. What is finer than the calculated level,
  such as ripples, foam, dust and grains, it adds by formula (§4.7). Rays see water, cloth, rubble and smoke
  like everything else.

### 6.3 Rays (`shaders/world/trace.glsl`)

One function for all rays: from the eye, to the sun, to lamps, after a bounce, for sensors' line of sight in
the picture. It looks at a coarse page first. If it passes beside the plate, it leaves the whole page behind;
if it meets the plate, it goes there at once and looks finer. Only on the finest level that it needs it steps
by the stored distance, and stops when that is smaller than a pixel's width.

| Ray | Detail | Steps (mean) | Per inner pixel |
| --- | --- | --- | --- |
| Start: one for each 8 × 8 pixels, stops before anything can be hit | 2 levels coarser | 14 to 24 | 0.4 |
| Eye: one per pixel, begins where the start ray stopped | full | 8 to 14 | 8 to 14 |
| Shadow: at most one per pixel, to the sun or to one lamp (§7.1). Outdoors 45 to 75 % of the pixels need one | full near the surface, then coarser | 21 to 24 | 11 to 15 |
| Bounce: one for every fourth pixel that hit something | 3 levels coarser | 23 | 4 |

That makes 23 to 34 steps per inner pixel, counted on the CPU with real terrain and a village of 260 shapes.
One step is 0.93 arithmetic cycles by Arm's compiler; its reads cost 0.25 cycles where neighbours read the
same place and up to 3 for bounce rays, which go in all directions. Arithmetic and memory work side by side,
and over a picture both come out about equal. So all rays of a frame are **14 to 21 million core cycles** at
540 × 1200, 2.3 to 3.4 ms on the slowest target before cache misses. Bounce rays use pages three levels
coarser for one reason: all of them together fit into about 16 MB, so most reads stay in the chip.

The table was made before the code. Counted with the real shaders at 1200 × 540 (`docs/plans/ws3-pages.md` §6):
5 to 9 looks for the eye and 2 to 7 for the sun per pixel, but a look costs more than a step was meant to
(1.3 cycles). Eye and sun together come out at 2.1 to 3.3 ms; start, bounce and normals are not in that.

### 6.4 True infinite distance

- **No largest distance.** Each level reaches twice as far as the one before and costs the same small
  amount. A mountain 100 km away is there in cells of the size of a pixel, as real as the stone in front of
  you, and gets finer when you walk toward it. What ends the view is air: haze is calculated by the picture,
  not a hidden edge. There is no "render distance" setting.
- **Unlimited travel.** 64-bit cells and a moving anchor (§2.1) let players walk, fly or teleport as far as
  they like. Nothing has to be loaded; the place is a formula plus the edits made there.
- **Precision.** Block and page places are whole numbers; decimals only appear relative to the camera or
  inside a page. So nothing shakes at any distance from the origin.
- **Players far apart** each have their own windows and pages. Nothing of §6 goes over the network.
- **What Trivox does instead:** coarse chunk tiles out to a set distance, with heavy frame costs, by its own
  documents. Agon has neither the setting nor chunks.

---
## 7. Renderer — spectral path tracer (`src/render/`, WS6)

### 7.1 The passes of one frame

All passes are compute shaders in 8 × 8 groups, except the last. The picture is calculated at the **inner
size** (half the output on a phone: 540 × 1200) and shown at the **output size** (at most 1080 pixels on the
short side; more is not visible on a phone).

| # | Pass (shader) | What it does | Core cycles on the phone |
| --- | --- | --- | --- |
| 1 | `start.comp` | One ray per 8 × 8 pixels finds how far the eye rays may jump (§6.3) | in 2 |
| 2 | `primary.comp` | Eye ray: distance, normal, recipe, heat, motion. Sky where nothing is hit | rays 14 to 21 M |
| 3 | `light.comp` | Per pixel at most one shadow ray, to the sun or to one lamp, chosen by how much light each would bring; for one pixel in four a **bounce ray**, which ends by reading the light its target remembers | in 2, shading 2.6 M |
| 4 | `learn.comp` | About 4,000 remembered patches per frame look around again with real rays | 1 M |
| 5 | `filter.comp` | Averages the light (without surface colour) among neighbours on the same surface | 5.2 M |
| 6 | `gather.comp` | Joins this frame with the last ones, at the output size | 4.5 M |
| 7 | `final.vert/.frag` | Straight into the screen image: exposure, tone curve, dither. The UI is drawn on top in the same render pass (§8.3) | 2 M |

- **Many bounces for the price of one.** Every coarse page keeps **remembered light**: for 8 patches × 6
  directions the arriving light in 8 bands (768 bytes per page, 8,192 pages, 6 MB). A bounce ray stops at
  its first hit and reads what is remembered there. Because the patches themselves look around with rays
  that read other patches, light goes on from bounce to bounce, frame after frame. That is how Specter does
  it on a PC, and it is what makes a full path tracer possible on a phone.
- **The number of rays is fixed**, so their cost is too: never more than one shadow ray per pixel, however
  many lamps there are, and one bounce ray for four pixels. Smooth surfaces (water, metal, glass, polished
  stone) are served first, because a reflection cannot be guessed; rough ones share the rest and take turns.
- **Light in 8 bands.** Every ray calculates in Specter's 8 wavelengths. At its end the result becomes three
  colour values, so filters and history stay small. What is filtered is light divided by the surface's own
  colour; it is multiplied back afterwards, so patterns stay sharp and the spectral result stays right.
- **Surfaces** (`optics.glsl`): matt, GGX gloss, metals by wavelength, glass with absorption and refraction,
  thin films where a recipe asks for them. Normals come from the distance. Bubbles, scratches or grain can
  be added by recipe.
- **Air, smoke, steam, fog, flame** are matter with scattering, absorption and light of their own; an eye
  ray walks through them where the page says so. The sky is Hillaire's model, taken from Specter, with a
  small table made once per change of sun or air.
- **Hot matter** gives off light by its temperature and `emissivity`, lamps by their part. A small list of the
  strongest lamps around each block tells `light.comp` which one to try.
- **History.** The last frames are found again through the motion of the camera and of the matter. Where the
  old picture does not fit (something new became visible, light changed quickly), it is dropped. Every frame
  is a real picture of the present: no generated frames, no neural network.
- **One filter, one gathering pass.** Averaging over neighbours happens once; averaging over time and
  raising the size happen together, once. There is no separate display image either: the last pass writes
  the screen.
- **Compact images.** Moving memory costs a phone more heat than calculating. So an inner pixel has 32 bytes
  in all images together: distance `R32f`, normal and gloss packed in `R32ui`, surface colour `Rgba8`,
  motion `Rg16f`, light on matt and on glossy surfaces in `Rg11b10f`, each before and after the filter. The
  history has 4 bytes per output pixel (`Rg11b10f`), twice. A frame moves about 210 MB (picture 95, pages
  80, matter 15, display and rest 20), 12.6 GB per second at 60 FPS. This is calculated, and the limit is
  220 MB (`PLAN.md` §5).

### 7.2 What is taken from Specter (MIT)

This is the only list; `PLAN.md` refers to it. Paths of version 0.1.9 (commit `8d0ef2e`).

| Specter | What is taken | Agon |
| --- | --- | --- |
| `crates/specter-core/src/spectral.rs` | 8 wavelengths, D65, `TO_COLOR`, colour to spectrum | `src/render/spectral.goose`, `shaders/render/spectral.glsl` |
| `crates/specter-core/src/air.rs`, `stars.rs`, `shaders/sky.slang`, `sky_sun.slang` | Hillaire's sky, closed forms, night sky | `src/render/sky.goose`, `shaders/render/sky.glsl` |
| `crates/specter-core/src/{optics,glass,gloss,metals,solid}.rs`, `shaders/optics.slang`, `glass_resolve.slang` | absorption, dispersion, Fresnel, GGX, thin film | `shaders/render/optics.glsl` |
| `crates/specter-core/src/{levels,eye,display}.rs`, `shaders/finish.slang` | lux and cd/m² levels, adaptation of the eye, display mapping, dither | `src/render/display.goose`, `shaders/render/final.frag` |
| `crates/specter-render/src/cells.rs`, `shaders/{cells,bounce,learn,keep,later}.slang` | remembered light: patches, how a bounce reads them, how they learn and are forgotten (about 16,000 per frame there) | `shaders/render/{light,learn}.comp` |
| `shaders/temporal.slang` (72 lines) | the small filter that averages light on one surface and gathers it over time | `shaders/render/{filter,gather}.comp` |
| `shaders/random.slang` | random numbers without state | `shaders/render/light.comp` |
| `crates/specter-testbed/src/bin/proof.rs`, `OPTICS.md`, the offline pass `truth` | scenes with known results; the many-bounce reference | `tests/render/golden/` |

Two facts about Specter decide a lot here. Its live picture traces **one** bounce per pixel and then reads
the remembered light; many bounces exist only in its offline pass `truth`. And what makes its picture clean
is NVIDIA's Ray Reconstruction, which no phone has; the small filter above is only its fallback. So a clean
picture from few rays is Agon's own work and the riskiest part of the renderer (`PLAN.md` §11).

Not taken: `specter-vendor` (DLSS, frame generation, Anorix), `learned.rs` (a neural network for textures),
`specter-present`, `capture-d3d9`, `game-gmod`, everything that needs ray tracing hardware, the Slang build.
Every ported file starts with: "Ported from Specter (MIT, Copyright (c) 2026 Specter contributors) —
crates/specter-core/src/spectral.rs".

### 7.3 One renderer, few knobs

The same passes run everywhere. Only these numbers differ. They are values of the data kind `light`, so
players and mods can change them:

| | Phone | PC | Photo, standing still, tests |
| --- | --- | --- | --- |
| Inner size, share of the output | 0.5 | 0.67 to 1 | 1 |
| Pixels with a bounce ray | 1 in 4 | all | all, many per pixel |
| Bounces before remembered light is read | 1 | 2 to 3 | 5 and more |

- **Speed control.** `render::frame` reads the time of the GPU passes and changes only the inner size, in
  small steps, between 0.4 and the set value. When nothing moves, frames add up to a picture without noise.
- **"No visible quality loss against the PC"** means: the picture of a still scene goes to the same result
  on phone and PC, and `tests/render/golden` checks it against Specter's known values. What a phone lacks is
  the speed with which it gets there after a quick change.
- Decimals of 16 bits (`mediump`) wherever a value allows it; Arm's and Qualcomm's chips calculate two at
  once.
- Budget and headroom: `PLAN.md` §5.

### 7.4 Hooks for mods, and the wall to the simulation

- **Look data.** Sky, sun, haze, exposure, tone curve, filter strength and the knobs above are the data kind
  `light` (§13), read when they change.
- **Hook points.** The engine shaders call `hook_surface`, `hook_volume`, `hook_sky` and `hook_finish` at
  fixed places (`shaders/render/hooks.glsl`). Without mods they are empty and compiled away. With mods, the
  shader is built again on the device with the mods' functions in load order (`MODDING.md` §6, §23).
- **Extra passes.** `render` keeps its passes as a table: name, shader, `after`. A mod's pass is one more row.
- **One direction only.** The picture reads the simulation and never writes to it, also not through mods.
  Sun and sky for physics come from §4.5.

---
## 8. Platform, host API, input, audio

### 8.1 Native layer and boundary

- **Three platforms, one host API:** Android arm64, Windows x64, Linux x64. Everything below the
  `host` package may differ, nothing above it does.
- **SDL3** (shared library, built from a pinned source tag) provides window and Vulkan surface, touch, pen,
  mouse, keys, gamepad, gyroscope, haptics, storage path, clipboard, file dialogs, drag and drop. On Android
  its own `SDLActivity` with our small `AgonActivity` on top.
- **`src/host/host.goose`** wraps `extern fn` symbols declared in `native/abi.h`:

```goose
// src/host/host.goose
namespace host;

struct Pointer { id: i32 = 0, x: f32 = 0.0, y: f32 = 0.0, pressure: f32 = 1.0, tool: u8 = 0 }   // logical points; finger, pen, eraser, mouse
struct Gyro { rate: float3, gravity: float3, t_ms: f64 }
enum Event {
    PointerDown { p: Pointer },
    PointerMove { p: Pointer },
    PointerUp { p: Pointer, cancelled: bool },
    Mouse { x: f32, y: f32, buttons: u8, wheel: f32 },
    Key { name: u8[..16], down: bool, repeat: bool, held: u8 },   // held: Shift, Ctrl, Alt
    Pad { axis: f32[6], buttons: u32 },
    Gyro { g: Gyro },
    Back,
    Focus { focused: bool },
    Resize { width: f32, height: f32 },
    Refresh { hz: f32 },
    File { text: u32 },                        // opened with Agon, shared to it, picked, or dropped on the window
    Link { text: u32 },                        // agon://join/...
    Network { kind: u8 },                      // none, Wi-Fi, mobile, cable; changed while running
}

fn init() -> bool;
fn poll(out: Event[>..]&);                     // drains queued events
fn event_text(id: u32, out: u8[>..]&);         // path or link of a File or Link event, until the next poll
fn frame_time() -> f32;                        // clamped seconds
fn now_ms() -> f64;
fn clock() -> i64;   fn date(time: i64, out: u8[>..]&);         // the time of day, in the unit of storage_time; "2026-12-23 14:05", where the player is
fn screen() -> core::Rect;                     // logical points
fn pixel_size() -> i32, i32;
fn scale() -> f32;                             // pixels per logical point
fn full_screen(on: bool);                      // PC; a phone always fills its screen
fn safe_insets() -> float4;                    // left, top, right, bottom (points)
fn refresh_hz() -> f32;                        // pictures per second now: the display's own rate or a whole part of it
fn wish_hz(hz: f32);   fn display_hz() -> f32; // what the player wants (60 without a word); what the display can show
fn is_pc() -> bool;
fn haptic(strength: f32, ms: f32);
fn gyro(on: bool);
fn catch_mouse(on: bool);                      // PC: endless mouse movement for looking around
fn keyboard(on: bool, start: const u8[:] = "");   fn typed(out: u8[>..]&) -> bool;   // on-screen keyboard or real one
fn storage_read(name: const u8[:], out: u8[>..]&) -> bool;
fn storage_write(name: const u8[:], data: const u8[:]) -> bool;
fn storage_write_later(name: const u8[:], data: const u8[:]);     // copies, writes in the background
fn storage_list(dir: const u8[:], out: u8[>..]&) -> i32;          // names, one per line
fn storage_time(name: const u8[:]) -> i64;                        // last change, for hot reload
fn storage_path(name: const u8[:], out: u8[>..]&) -> bool;        // the whole path, for code that opens its files itself (session); makes the folder
fn storage_remove(name: const u8[:]) -> bool;                     // only inside Agon's own folder
fn storage_move(from: const u8[:], to: const u8[:]) -> bool;      // another name or folder, both inside Agon's own; never over a file that is there
fn share_file(name: const u8[:], mime: const u8[:]);              // Android share sheet; PC: shows the file in its folder
fn download(name: const u8[:], as_name: const u8[:], mime: const u8[:]) -> bool;   // a copy into the Downloads folder of this phone or PC
fn pick_file();                                                   // system file picker; answer: Event.File
fn zip_make(dir: const u8[:], file: const u8[:]) -> bool;         // a folder as .agonmod or .agonpack
fn zip_open(file: const u8[:], dir: const u8[:], most_bytes: i64, most_files: i32) -> bool;   // checked names: never outside dir
fn png_read(name: const u8[:], out: u8[>..]&) -> i32, i32;   fn png_write(name: const u8[:], rgba: const u8[:], width: i32, height: i32) -> bool;
fn clipboard_set(text: const u8[:]);   fn clipboard_get(out: u8[>..]&);
fn compile(job: const u8[:], dir: const u8[:]) -> i32;            // starts agonc, a program of its own: "code", "shader" or "patch"
fn compile_done(id: i32, messages: u8[>..]&) -> bool, bool;       // finished; worked
fn device_name(out: u8[>..]&);
fn log(level: i32, msg: const u8[:]);                             // 0: detail (PC: only with AGON_DETAILS=1), 1: information, 2: warning, 3: error
fn leave();                                                       // phone: to the home screen, the game stays where it is
fn close_app();
```

- **Life on Android.** `Focus { focused: false }` pauses the simulation and saves at once, because Android
  may end a paused app; nothing is drawn while the app is not in front. The back gesture arrives as
  `Event.Back`; from the quick menu it leads to the home screen (`host::leave`). The app closes with `finishAndRemoveTask()`. The screen stays on while playing.
- **Permissions**: only silent ones, all for multiplayer: `INTERNET`, `ACCESS_NETWORK_STATE`,
  `CHANGE_WIFI_MULTICAST_STATE`, `WAKE_LOCK`. The game never asks for anything (`MULTIPLAYER.md` §15).
- **Files.** Android: `AgonFiles.java` (a `DocumentsProvider`) shows the player's mods, packs and worlds
  in the system Files app; intent filters open `.agon`, `.agonmod`, `.agonpack` and `agon://` links. PC:
  a normal `Agon` folder in the user's documents and registered file types. **One Agon runs for each folder**
  (`native/platform/desktop.c`): a second start hands over what it was opened with, brings the first one to the
  front and ends, so two programs never write the same worlds.
- **Mod compiler.** `host::compile` starts `agonc` as a child process, the same way on all platforms, so a
  crash or endless loop in it cannot hurt the game. Android lets an app run programs only from its native
  library folder; therefore it is packed as `libagonc.so`, and the libraries are unpacked on installation
  (§9.3).
- **Gyroscope**: on only while build mode uses it and the player has not switched it off; smoothing is
  done in Goose (`src/build/gyro.goose`), never in C.
- **Storage**: SDL's folder for the app. Names: `worlds/<name>.agon`, `worlds/trash/<day> <name>.agon`, `device.txt`,
  `check.txt` (the last report), `screenshots/`. `assets/…` is what came with the game, read only;
  settings, mods, packs and caches as in `MODDING.md` §25. Every write goes to a temporary name first and is
  then renamed.
- **Log**: `host::log` → logcat tag `agon`, and the error output on PC. Every package logs its start, the
  device, and every failure.

### 8.2 Audio (`src/audio/`, `native/audio/`, WS1)

SDL3 audio stream at 48 kHz stereo. Goose decides **what** sounds: once per frame `audio::frame` turns
events of matter and circuits into up to 64 flat voice records (oscillator, noise, filter, place, loudness).
The mixer thread in C makes the samples from them, so a late frame never crackles. No recorded sounds are
needed; mods may bring `.ogg` and `.wav` files. Voices and event tables are the data kind `sounds` (§13).
The loudspeaker opens with the first touch or sound, in a small thread of its own, so that no picture waits. It is closed after a
quiet minute, and at once when another app is in front: an open one uses power also when it plays silence.
Each device makes its own sound from its own events; nothing about sound goes over the network, except
sounds that world code starts for everyone.

### 8.3 UI rendering path

`ui` fills one flat draw list per frame (rounded rectangles, glyphs, lines). `ui::draw` draws it at native
resolution in the screen pass, right after the picture (§7.1 pass 7), so the UI costs one draw call and no
copy. Text layout is done in Goose (budget below 0.5 ms). Marks in the world (brush ring, handles, names of
players, lines drawn by mods) are part of this list: they are projected with the camera and stay sharp,
without noise from the picture.

---
## 9. Build system, APK, PC builds, docs embedding, versioning

### 9.1 Files

| File / artifact | Owner | Meaning |
| --- | --- | --- |
| `version.txt` | WS1 | `major.minor.build`; single source of truth. The first APK takes it as it is; a later build first adds 1 to `build` |
| `tools/pins.json` | WS1 | exact versions and SHA-256 of everything downloaded: Goose release and source, SDL3, Android NDK (its clang and `glslc`), Android build tools, glslang and TinyCC (for mods), zig (PC builds), Monocypher, miniz, stb files, the software Vulkan driver for tests |
| `scripts/fetch_toolchain.py` | WS1 | downloads and checks all of it into one shared folder, `/tmp/agon-toolchain/<hash of the pins>/`, used by all chats on the machine. A lock lets heavy steps run one at a time |
| `scripts/build_shaders.py` | WS1 | compiles every `shaders/**/*.{comp,vert,frag}` with `glslc`, sends simulation shaders through the exact pass (§11), counts resources (§5.1), writes `native/gen/shaders.c/.h` |
| `scripts/build_android.py` | WS1 | the APK pipeline below |
| `scripts/build_pc.py` | WS1 | Windows x64 and Linux x64 with zig from the same sources |
| `scripts/test.py` | WS1 | all tests, docs check; what failed the last time runs first; tests on the virtual phone at the end, one by one; a test that tested nothing never counts as passed (§9.4) |
| `scripts/check_docs.py` | WS1 | files, links, section numbers, version; one-way imports (§1); Goose blocks that name a file still compile against `src/` |
| `scripts/check_moddable.py` | WS2 | every field of every data kind has a value in `mods/agon.base/`, and every package reads its kinds |
| `scripts/land.py` | WS1 | the only way into the base branch: merge, test, version, build, commit, push (`WORKSTREAMS.md` §1) |
| `docs/plans/wsN-*.md`, `docs/status/wsN.md` | each WS | plan written before code; living state of that workstream |
| `docs/STATUS.md` | WS1 | overall state, newest APK |
| `images/` + `images/INDEX.md` | all | screenshots, newest first (§9.4) |
| `THIRD_PARTY.md` | WS1 | licences of everything shipped or used |

### 9.2 Build pipeline (`scripts/build_android.py`)

**From 0.0.31 on it builds the matter sandbox** (`src/main/sandbox.goose`, `docs/plans/matter-sandbox.md`); with `--game` the whole game, as below.
The steps are the same for both. The sandbox leaves out steps 6, sound, network and the code of mods, carries only the shaders below `sandbox/` and `matter/`
and the letters (`program.SANDBOX_SHADERS`), and of `mods/agon.base` only `matter/`, `rules/` and `sandbox/`. PC builds and tests are always of the whole game.

1. `fetch_toolchain.py`. Every later step is skipped when its inputs have not changed.
2. If the root already holds an APK of the version in `version.txt`, add 1 to `build` (never with
   `--no-bump`, for a test run; always with `--next`, for a landing: a copy fresh from GitHub may have no APK yet).
3. `goose --standalone --stack-reserve 256M --header build/gen/game.h -o build/gen/game.c src/main/game.goose`
   emits the whole program and its runtime as one C file without `main`, because the C main loop starts it
   (§5.3). Exactly this command was run with the pinned release. **Why 256M:** every growable list reserves
   its own piece of address space, 2 GB by default. Android gives a process 512 GB. In a test, 40 lists
   reserved 84 GB with the default and 10 GB with this switch. The build reads the count from
   `goose check --stacks` and fails above 512 lists.
4. `scripts/build_shaders.py`.
5. **Simulation id**: BLAKE2b over the sources that decide the simulation
   (`src/{core,world,solid,matter,logic,session}`, `native/exact`, `shaders/{common,world,solid,matter}`,
   the world kinds of `mods/agon.base`) and the Goose version, line ends normalised. So phone and PC builds
   of one version get the same id (`MULTIPLAYER.md` §15).
6. **Function table for patches** (`MODDING.md` §24): fingerprint and address of every engine function,
   written by WS2's tools into `native/gen/functions.c`.
7. Compile with NDK r29 clang (`aarch64-linux-android29`, `-O2`, `-ffp-contract=off`, `-fPIC`,
   `-fvisibility=hidden`, `-Wl,-z,max-page-size=16384`): `game.c`,
   `native/{platform,vk,audio,net,third,gen}/**/*.c` → `libagon.so`; link
   `-lSDL3 -lvulkan -landroid -llog -lm -ldl`. SDL3, `libagonmod.so` and `libagonc.so` are built once and
   again only when their sources or pins change.
8. `javac` for `platform/android/java/*.java` and SDL's Java sources → `d8` → `classes.dex`.
9. `aapt2 compile` and `link` with `AndroidManifest.xml` and `-A build/assets/`,
   `--min-sdk-version 29 --target-sdk-version 36`. `build/assets/` holds `docs/`, `base/`
   (`mods/agon.base`), `sdk/`, `examples/` and `engine/` (the Goose and GLSL source that patches and the
   source viewer in the game need).
10. Add `classes.dex`, the libraries, and in the root of the APK `AI_READ_FIRST.md`, which says what this is
    and where in `assets/docs/` to start.
11. `zipalign -P 16`; `apksigner sign` (debug key, or `AGON_KEYSTORE`, `AGON_KEYSTORE_PASS`,
    `AGON_KEY_ALIAS`); verify the signature, the page alignment, and that every file of `docs/` is inside.
12. On success: put `Agon-v<version>.apk` into the root and delete the older one there; update
    `docs/STATUS.md`. On failure: the old APK stays, `version.txt` goes back, the exit code is not zero.

The same sources give the same APK, byte for byte, in whatever folder they lie: the times of the files are fixed, and the
compilers leave out the folders of the computer that builds.

`scripts/build_pc.py` does steps 3 to 6 once and compiles the same C with zig, writes
`Agon-v<version>-windows-x64.zip` and `Agon-v<version>-linux-x64.tar.gz` into the root and keeps only the
newest pair. They have the version of the APK. In Git are the APK (it is what Philipi installs) and never
the PC builds, `build/` or `native/gen/`, because the scripts make them again. During planning zig built the
prototype solver as a Windows program and a Goose program as a Windows DLL; running them on Windows is still
to be done.

### 9.3 APK contents

This is the APK of the whole game (`--game`). That of the sandbox has no `libagonmod.so`, `libagonc.so`, `sdk/`, `examples/` and `engine/`.

```
AndroidManifest.xml, classes.dex, resources.arsc, res/...
lib/arm64-v8a/libagon.so          (Goose program + runtime + main loop + Vulkan + net + embedded SPIR-V)
lib/arm64-v8a/libSDL3.so
lib/arm64-v8a/libagonmod.so       (TinyCC, mod runtime, fault guard; loaded only when a mod has code)
lib/arm64-v8a/libagonc.so         (a program, not a library: Goose compiler, glslang, exact pass)
assets/base/, assets/sdk/, assets/examples/, assets/engine/
assets/docs/...                   (all of docs/, README.md, THIRD_PARTY.md, version.txt: once)
AI_READ_FIRST.md                  (root entry: read this first)
META-INF/...                      (signature)
```

Package id `com.brainiac.agon`, label "Agon", `minSdkVersion 29`, `targetSdkVersion 36`,
`android:extractNativeLibs="true"` (needed to run `agonc`, §8.1),
`android:enableOnBackInvokedCallback="true"`, the permissions of §8.1, launch activity
`com.brainiac.agon.AgonActivity`. The app handles portrait and landscape, so the manifest does not lock
rotation. Icons lie in `platform/android/res/`.

### 9.4 Testing

**In the cloud, without a phone.** All GPU code runs on **lavapipe**, a software Vulkan driver (Mesa),
without a window. So there is no second, slow solver to write and keep equal: tests use the real shaders.

| Test (`scripts/test.py`, each about a minute or less, two at a time) | Owner | Proves |
| --- | --- | --- |
| `tests/<package>/*_test.goose` | each | the package alone |
| `tests/core/exact_test.goose` | WS1 | 1/x, 1/√x, sin, cos, exp, log and the exact pass give their golden bits |
| `tests/matter/reference` | WS4 | the small scenes give their hashes on the GPU (at most 1,000 to 25,000 particles) |
| `tests/matter/sizes` | WS4 | the same dam break on levels -2 to 8, and across borders of levels: mass, motion and heat are kept exactly, the water arrives at the same time |
| `tests/solid/breaks` | WS5 | a beam bends as in the textbook, snaps at its load, tires after many small loads; glass shatters, wood splinters; hashes equal |
| `tests/world/halves` | WS3 | Goose and GLSL agree on the distance at 10,000 places |
| `tests/world/no_ceiling` | WS3 | a world with 1,000,000 edits and 10,000 strokes in one place; memory and time per question stay the same |
| `tools/replay.py --all` | WS8 | recorded sessions give their recorded hashes |
| `tools/nettest.py --short` | WS8 | one host, three guests, loss and delay: equal hashes |
| `tests/render/golden` | WS6 | still scenes reach Specter's known values |
| `tests/mods/corpus` | WS2 | every published example mod still compiles and runs |
| hostile input | WS8, WS2 | random and damaged packets, saves, mods and packs never crash or change the world |

**Passed, failed, not tested.** A test that cannot test anything where it runs prints a line that begins with
`not tested: ` and the reason. `scripts/test.py` counts it by itself, names it in the last line, and ends with
exit code 3, so `scripts/land.py` lands nothing. Only when every test really ran does the last line say
"all passed".

**Tests on the virtual phone** have the word `phone` in their name (`tests/mods/whole_phone_test.py`). They run
at the end, one after the other and beside nothing else, because there is one phone and one APK for it. When no
phone is on, `test.py` switches one on when all other tests are done, and off at the end. That costs 6 to 10
minutes; started beside the others it took so much of the processor that one of them failed.

Speed is estimated with Arm's offline compiler (cycles per pass, spilled registers). It is a guide, not a
proof.

**On the phone: "Check this phone".** Philipi's phone is the only test device, so the APK brings its own
test page (settings → About). One tap runs about 60 seconds: exact self-test, solver scenes with hash and
speed, rays and pages, the budget scene, compiling a mod, a frame-time curve. At the end stands a short
report with a *Share* button. The first APK already has it, with whatever tests exist (WS1). With a phone on
a cable, `scripts/test.py --device` does the same through `adb`.

**Screenshots** (`images/`, made by `tools/screenshot.py`) are named so that plain sorting by name puts the
newest first: `<minutes left until 2036-01-01, 7 digits>-<date>-<time>-<what it checks>.png`, for example
`4745520-20261223-1200-water-against-slope.png`. The tool also adds the line in `images/INDEX.md`.

---
## 10. Package API contracts (Goose, version 4)

These are the signatures the eight chats program against. The owner copies its block into the named file
in the contract sprint and fills in the bodies. All Goose blocks of this document that name a file
were type-checked **together, as one program with test bodies**, with the pinned Goose v2026.6, and the
one-way rule of §1 was checked at the same time. The whole mod API was written against them once as a test
(§10.9). Additions are fine; breaking changes need a contract addendum in `docs/plans/` and a note in every
consumer's status file.

How to read them:

- `root struct` types hold a package's private state. Goose allows them only as global or local
  variables, not inside each other, so `src/main/game.goose` (§10.7) owns one of each and passes
  references.
- `fn x(...);` stands for a function with a body. **An unfinished body returns a default value and never
  calls `abort`:** the compiler knows that `abort` does not come back and then skips the rest of every caller
  without checking it. That hid two real mistakes during planning.
- **Lists that several packages see lie in a `root struct`**, and what is passed on or stored is a reference
  to that struct (`mods::Lists`, `matter::Acts`). If a stored struct refers to the growable list itself, Goose
  never lets anyone clear that list again.
- `[session]` marks functions that change the world. Only `src/session` may call them (§1 rule 6). `solid`
  has none: only `matter` calls it, from inside the matter step.
- `reload` is called at start and whenever a data file of that package changed (§13).

### Contract changes

| Date | File / signature | Change | Consumers notified |
| --- | --- | --- | --- |
| 2026-12-23 | all contracts (version 1) | first set of contracts | all |
| 2026-12-23 | all contracts (version 2) | modding and multiplayer: `data`, `mods`, `session`, `net`, `player`; changes only through commands; C main loop with exported phases | no chat had started yet |
| 2026-12-23 | all contracts (version 3) | design review (`PLAN.md` §2.4): one cell size; pieces instead of bodies, islands and picked volumes; GPU results four ticks later instead of `Sensed` commands; effects are parts; `gfx` with fixed numbers, one barrier and one screen pass; no CPU copy of the solver, no helper service, no camera; quality is data | no chat had started yet |
| 2026-12-23 | `core`, `world`, `matter`, `session`; new `solid` (version 4) | matter at any size and solids that break (requirement 13): levels for edits, bricks, regions, picks and brushes; `solid` with blocks, bonds and cracks; `Joint` and `Moved` moved there; three new recipe values; far regions stay in the file | no chat had started yet |
| 2026-12-24 | `world` | added: `liquid` (which liquid is at a place), `liquid_recipes` (which recipes flow); `distance` goes through liquids; `read` replaces regions and changes nothing when the bytes are damaged; `add` of a stroke begins without points, as the session already expected | WS8 (swimming), WS4 and WS6 (who loads the recipes calls `liquid_recipes` and `clear_recipes`) in `docs/status/ws3.md` |
| 2026-12-24 | `world` | added: `preview_point` (the points of a stroke that is only shown yet); `preview` and `preview_end` work | who draws with the finger (WS7, WS8) in `docs/status/ws3.md` |
| 2026-12-24 | `world` | added: `warm` (the shaders of the land are made: until then the root program shows what it showed before, so no tap waits for them); `reload` leaves the land alone when `terrain/` did not change | WS1, whose `src/main/game.goose` asks it |
| 2026-12-24 | `session` | added: `show_own`: every own stroke and shape that still waits for its tick is in the picture at once. Whoever draws only calls `submit` | WS7 and WS8; `src/main/game.goose` calls it |
| 2026-12-24 | `world` | `preview` has one value more, `of`: it goes on where this real stroke ends. Numbers of previews from 2^31 on belong to `session` | WS7 |
| 2026-12-24 | `gfx`, `matter` | added: `deep_screen` and `graphics_deep` (a depth buffer for a program that asks for it), `Matter.lean` and `solver_made` (only the shaders that a small scene needs). Nothing changes for who does not call them | only `src/sandbox` uses them |
| 2026-12-24 | `gfx` | added: `graphics_soft` (blending behind a depth buffer) | only `src/sandbox` uses it |

### 10.1 `world` (WS3)

```goose
// src/world/world.goose  (continued from §3.2)
root struct World { ready: bool = false /* private: seed, style, edits, strokes, pieces, index, bricks, searches, pages */ }
struct RayHit {
    t: f32 = 0.0, p: float3 = float3 { 0.0, 0.0, 0.0 }, n: float3 = float3 { 0.0, 1.0, 0.0 }, recipe: u32 = 0,
    on: core::PieceId = core::PieceId { .. }, at: core::FinePos = core::FinePos { .. },   // the same place in the frame of that piece
    edit: core::EditId = core::EditId { .. },
}
struct PickedBrick { at: core::CellPos = core::CellPos { .. }, level: i8 = 0, cells: u64[8] = [0; 8] }   // 8 x 8 x 8 cells of that level, one bit each
struct Block { cell: u16 = 0, shift: i16[3] = [0; 3], turn: i16[3] = [0; 3], wear: u8 = 0 }   // a bent or worn cell of a piece (§4.8)
struct Change { on: core::PieceId = core::PieceId { .. }, box: core::CellBox = core::CellBox { .. }, level: i8 = 0 }
struct RegionState { key: core::RegionKey = core::RegionKey { .. }, hash: u64 = 0 }
struct Hand { id: core::PieceId = core::PieceId { .. }, grip: core::FinePos = core::FinePos { .. }, to: core::FinePos = core::FinePos { .. } }                // carries a loose piece: grip: where, in the frame of the piece; to: there this point shall be

fn create(w: World&, style: u32, seed: u64);
fn reload(w: World&, d: const data::Store&);                     // terrain/ styles

// exact side: equal on every device
fn begin_tick(w: World&, tick: i64) -> bool;                     // [session] results of tick - LATE (Smooth, folds), regions that are needed; false: still on the way
fn add(w: World&, id: core::EditId, e: const Edit&);             // [session] a stroke begins without points; one that was removed comes back to its old place in the order
fn set(w: World&, id: core::EditId, e: const Edit&);             // [session]
fn remove(w: World&, id: core::EditId);                          // [session]
fn stroke_point(w: World&, id: core::EditId, p: const StrokePoint&);   // [session] grows a stroke
fn settle(w: World&, b: const Brick&);                           // [session] matter came to rest here, or woke and left a gap
fn detach(w: World&, id: core::PieceId, cells: const PickedBrick[:], from: core::PieceId, keep: bool,
          rough: i32 = 0, seed: u32 = 0);                        // [session] these cells become a piece; keep: a copy; rough: a crack, its unevenness in cells
fn bend(w: World&, id: core::PieceId, level: i8, how: const Block&);     // [session] one block of a piece stays bent or worn
fn add_piece(w: World&, id: core::PieceId, p: const Piece&, content: const u8[:]) -> bool;   // [session] content: what piece_file wrote, or nothing; its edits get numbers from 3 x 2^30 on; false: damaged, nothing has changed
fn set_piece(w: World&, id: core::PieceId, p: const Piece&);     // [session]
fn remove_piece(w: World&, id: core::PieceId);                   // [session] its edits stay with its number and are there again when it comes back
fn fall(w: World&, out: core::PieceId[>..]&, hands: const Hand[:]);     // [session] once per tick while time goes on: loose pieces fall, hands carry; out: which lie somewhere else now
fn changed(w: const World&) -> const Change[:];                  // since begin_tick: matter wakes there

fn edit(w: const World&, id: core::EditId) -> Edit, bool;        fn piece(w: const World&, id: core::PieceId) -> Piece, bool;
fn distance(w: const World&, at: core::FinePos) -> i32;          // to the solid surface, pieces too, in cells, 16+16 bits; liquids are not solid
fn liquid(w: const World&, at: core::FinePos) -> u32;            // which liquid is at this place; 0: none
fn liquid_recipes(w: World&, which: const u32[:]);               // the recipes that flow: whoever loads the recipes tells it, the same on every device
fn connected(w: const World&, on: core::PieceId, from: core::FinePos, same_recipe: bool, reach: i32, out: PickedBrick[>..]&);   // for selecting
fn piece_file(w: const World&, id: core::PieceId, out: u8[>..]&);   // the content of an .agonpiece: all that was built on this piece
fn regions(w: const World&, out: RegionState[>..]&);             // of everything that was changed
fn write(w: const World&, only: const core::RegionKey[:], out: u8[>..]&);   // empty list: everything in memory
fn read(w: World&, from: const u8[:]) -> bool;                   // [session] replaces the regions in these bytes; false: damaged, nothing has changed
fn wanted(w: const World&, out: core::RegionKey[>..]&);          // regions that come near and lie in the file (§3.4)
fn let_go(w: World&, out: u8[>..]&) -> core::RegionKey, bool;    // [session] a region nobody is near, as bytes for the file
fn hash(w: const World&) -> u64;

// screen side: decimals, relative to the anchor
fn sdf(w: const World&, p: float3) -> f32;
fn raycast(w: const World&, o: float3, d: float3, reach: f32) -> RayHit, bool;
fn ray_from(w: const World&, from: core::FinePos, d: float3, reach: f32) -> RayHit, bool;   // p relative to from: far from the camera
fn preview(w: World&, stroke: u32, e: const Edit&, of: core::EditId = core::EditId { .. });   // only in the picture, until the real one arrives; again with the same number: other values, a stroke keeps its points; of: goes on where this real stroke ends
fn preview_point(w: World&, stroke: u32, p: const StrokePoint&);  // the stroke under the finger grows, as with `stroke_point`
fn preview_piece(w: World&, id: core::PieceId, to: const Piece&);   // a piece under the finger, drawn here
fn preview_end(w: World&, stroke: u32);
fn warm() -> bool;                                               // the shaders of the land are made, so prepare_frame waits for nothing; the first call begins them
fn prepare_frame(w: World&, view: const core::View&, hidden: core::PieceId);   // windows and pages (§6); hidden: the own body
fn statistics(w: const World&) -> Statistics;
struct Statistics { pages: i32 = 0, asked: i32 = 0, baked: i32 = 0 }
```

### 10.2 `matter` (WS4)

```goose
// src/matter/matter.goose  (continued from §4.2)
root struct Matter { awake: i32 = 0, lean: bool = false /* set before create: only the shaders of a small scene of its own; private: recipes, buffers, levels, parked particles, mirror */ }
enum BrushKind { Pour, Take, Turn, Heat, Charge, Push, Pull }
struct Brush {                                                   // one action on matter, whole numbers
    kind: BrushKind = BrushKind.Pour, at: core::FinePos = core::FinePos { .. },
    radius: i32 = 0, level: i8 = 0, amount: i32 = 0, recipe: u32 = 0,   // radius in cells of that level, 16+16 bits
    heat: i32 = 0, charge: i32 = 0, move: i32[3] = [0; 3],
}
root struct Acts { brushes: Brush[>..] = [], joints: solid::Joint[>..] = [] }   // of one tick: from tools, parts, hands and world code
enum Sensing { Heat, Light, Fill, Pressure, Near, Whole }        // Whole: is the wire along this line still in one piece
struct Sense {
    id: u32 = 0, on: core::PieceId = core::PieceId { .. }, at: core::FinePos = core::FinePos { .. },
    to: core::FinePos = core::FinePos { .. }, what: Sensing = Sensing.Heat, reach: i32 = 0,
}
struct Reading { id: u32 = 0, value: i32 = 0 }
enum Event {
    Phase { at: core::CellPos, recipe: u32, was: u8, now: u8 },
    Fire { at: core::CellPos, recipe: u32 },
    Hit { at: core::CellPos, recipe: u32, force: f32 },
    Broke { at: core::CellPos, recipe: u32, size: f32 },         // metres: from a snapped twig to a mountainside
}
root struct Late {                                               // what the GPU found out in one tick
    readings: Reading[>..] = [], bricks: world::Brick[>..] = [], events: Event[>..] = [],
    moved: solid::Moved[>..] = [], bent: solid::Bent[>..] = [], broken: solid::Broken[>..] = [],
}
struct Sample {
    recipe: u32 = 0, solid: bool = false, temperature: f32 = 0.0, potential: f32 = 0.0, fill: f32 = 0.0,
    pressure: f32 = 0.0, speed: float3 = float3 { 0.0, 0.0, 0.0 },
}

fn create(m: Matter&, most_awake: i32);                          // sizes the buffers for this device
fn reload(m: Matter&, d: const data::Store&);                    // matter/ recipes
fn recipe(m: const Matter&, id: u32) -> const MaterialRecipe&;
fn find(m: const Matter&, name: const u8[:]) -> u32, bool;
fn describe(r: const MaterialRecipe&, field: const u8[:]) -> data::Field;   // unit, range, help (§13)

fn new_recipe(m: Matter&, like: u32, name: const u8[:]) -> u32;  // [session]
fn set_value(m: Matter&, recipe: u32, field: u16, value: f64);   // [session] SI value; every device rounds it alike
fn late(m: Matter&, tick: i64, out: Late&) -> bool;              // [session] what the GPU found out in tick - LATE; false: still on the way
fn step(m: Matter&, w: const world::World&, tick: i64, acts: const Acts&, senses: const Sense[:], most_awake: i32);   // [session] six steps of 1/360 s, solids too
fn write(m: Matter&, out: u8[>..]&) -> bool;                     // awake and parked matter, solids in motion; false: still on the way from the GPU
fn read(m: Matter&, from: const u8[:]) -> bool;                  // [session]
fn hash(m: Matter&, tick: i64) -> u64, bool;                     // of an earlier tick; false: not there yet

fn probe(m: const Matter&, w: const world::World&, at: core::CellPos) -> Sample;   // for screen, sound and world code, a few ticks old
```

### 10.3 `logic` (WS5)

```goose
// src/logic/logic.goose
namespace logic;

root struct Circuit { live: i32 = 0 /* private: kinds, parts, wires, groups, node values */ }
struct Part {
    kind: u32 = 0, on: core::PieceId = core::PieceId { .. }, at: core::FinePos = core::FinePos { .. }, turn: core::Turn = core::Turn { .. },
    knobs: i32[8] = [0; 8], by: core::PlayerId = core::PlayerId { .. },
}
struct Pin { part: core::PartId = core::PartId { .. }, pin: u8 = 0 }
struct Signal { pin: Pin = Pin { .. }, volts: f32 = 0.0 }        // for sound, picture and world code
struct Lamp { on: core::PieceId = core::PieceId { .. }, at: core::FinePos = core::FinePos { .. }, color: u32 = 0xffffffff, lumens: f32 = 0.0 }

fn create(c: Circuit&);
fn reload(c: Circuit&, d: const data::Store&);                   // parts/ kinds
fn place(c: Circuit&, id: core::PartId, p: const Part&);         // [session]
fn remove(c: Circuit&, id: core::PartId);                        // [session]
fn set_knob(c: Circuit&, id: core::PartId, knob: u8, value: i32);   // [session]
fn press(c: Circuit&, id: core::PartId, by: core::PlayerId, down: bool);   // [session] a hand on a button, lever or door
fn connect(c: Circuit&, a: Pin, b: Pin, ohms: i32, on: bool);    // [session]
fn drive(c: Circuit&, p: Pin, millivolts: i32, on: bool);        // [session] world code holds a pin at a voltage
fn step(c: Circuit&, tick: i64, readings: const matter::Reading[:], acts: matter::Acts&, out: Signal[>..]&);   // [session]
fn senses(c: const Circuit&) -> const matter::Sense[:];          // what its sensors and wires want to know, for matter::step

fn lamps(c: const Circuit&) -> const Lamp[:];                    // what shines now, for the picture
fn part(c: const Circuit&, id: core::PartId) -> Part, bool;
fn parts(c: const Circuit&, kind: u32) -> const core::PartId[:];
fn volts(c: const Circuit&, p: Pin) -> f32;
// names and SI values, for tools, Inspector and mods
fn kind(c: const Circuit&, name: const u8[:]) -> u32, bool;      fn kind_name(c: const Circuit&, kind: u32) -> const u8[:];
fn pin(c: const Circuit&, kind: u32, name: const u8[:]) -> u8, bool;
fn knob(c: const Circuit&, kind: u32, name: const u8[:]) -> u8, bool;
fn knob_value(c: const Circuit&, kind: u32, knob: u8, number: i32) -> f32;
fn knob_number(c: const Circuit&, kind: u32, knob: u8, value: f32) -> i32;   // rounded, kept in its range
fn write(c: const Circuit&, out: u8[>..]&);
fn read(c: Circuit&, from: const u8[:]) -> bool;                 // [session]
fn hash(c: const Circuit&) -> u64;
```

### 10.4 `render` (WS6)

```goose
// src/render/render.goose
namespace render;

root struct Renderer { frame: i64 = 0 /* private: targets, pipelines, passes, history, inner size */ }
struct Stats { gpu_ms: f32 = 0.0, scale: f32 = 1.0, samples: f32 = 0.0 }

fn create(r: Renderer&, pixel_w: i32, pixel_h: i32) -> bool;
fn resize(r: Renderer&, pixel_w: i32, pixel_h: i32);
fn reload(r: Renderer&, d: const data::Store&);                  // light/: look and quality
fn lamp(r: Renderer&, at: float3, color: u32, lumens: f32);      // from a mod's screen code; this frame only
fn use_pipeline(r: Renderer&, pass: const u8[:], pipeline: gfx::Handle);   // a mod's version of a pass (§7.4)
fn add_pass(r: Renderer&, name: const u8[:], after: const u8[:], pipeline: gfx::Handle);
fn frame(r: Renderer&, w: const world::World&, m: const matter::Matter&, c: const logic::Circuit&, view: const core::View&,
         dt: f32) -> Stats;                                      // ends with the finished picture in the screen pass
```

### 10.5 `ui` and `build` (WS7)

```goose
// src/ui/ui.goose
namespace ui;

root struct Ui { scale: f32 = 1.0 /* private: pointer capture, focus, theme, draw list, font atlas, texts */ }
struct Slice { icon: u8[..24] = "", text: u8[..32] = "", color: u32 = 0, on: bool = true }

fn create(u: Ui&) -> bool;
fn reload(u: Ui&, d: const data::Store&);                        // ui/, text/
fn begin(u: Ui&, events: const host::Event[:], screen: core::Rect, insets: float4, scale: f32);
fn taken(u: const Ui&, pointer: i32) -> bool;                    // the UI has this finger, the world must not use it
fn card(u: Ui&, rect: core::Rect, title: const u8[:]) -> bool;   fn card_end(u: Ui&);
fn label(u: Ui&, text: const u8[:]);
fn button(u: Ui&, text: const u8[:]) -> bool;
fn toggle(u: Ui&, text: const u8[:], on: bool&) -> bool;
fn slider(u: Ui&, text: const u8[:], value: f32&, lo: f32, hi: f32) -> bool;
fn field(u: Ui&, text: const u8[:], value: u8[..120]&) -> bool;  // opens the keyboard
fn list(u: Ui&, id: const u8[:], rows: i32, row_height: f32) -> i32, i32;   // first and last visible row
fn pie(u: Ui&, center: float2, radius: f32, items: const Slice[:]) -> i32, bool;   // chosen slice; finished
fn image(u: Ui&, picture: gfx::Handle, rect: core::Rect);
fn camera(u: Ui&, view: const core::View&);                      // for the marks below, which lie in the world
fn line(u: Ui&, a: float3, b: float3, color: u32);   fn ring(u: Ui&, at: float3, normal: float3, radius: f32, color: u32);
fn text_at(u: Ui&, at: float3, text: const u8[:]);
fn tr(u: const Ui&, key: const u8[:]) -> const u8[:];            // text in the player's language
fn draw(u: Ui&);                                                 // into the screen pass, at native resolution
```

```goose
// src/build/build.goose
namespace build;

root struct Builder { mode: Mode = Mode.Build /* private: tool, recipe, strokes under way, gyro, selection, camera motion */ }
enum Mode { Build, Paint, Logic, Play }
enum Page { None, Quick, Settings, Mods, Together, Worlds, About }

struct Gesture {                                                 // what fingers, mouse or keys mean in this frame
    kind: GestureKind = GestureKind.Tap, fingers: u8 = 1, x: f32 = 0.0, y: f32 = 0.0, amount: f32 = 0.0,
    key: u8[..16] = "", used: bool = false,                      // used: a mod's on_input took it, the engine leaves it alone
}
enum GestureKind { Tap, Hold, Drag, Pinch, Twist, KeyDown, KeyUp, Wheel }

fn create(b: Builder&);
fn reload(b: Builder&, d: const data::Store&);                   // tools/, controls/, builds/
fn recognise(b: Builder&, events: const host::Event[:], u: const ui::Ui&, now_ms: f64);   // before mods and tools, without the UI's
fn gestures(b: Builder&) -> Gesture[:];
fn frame(b: Builder&, events: const host::Event[:], s: session::Session&, w: world::World&, m: const matter::Matter&,
         c: const logic::Circuit&, view: core::View&, u: ui::Ui&, dt: f32) -> Page;   // the page the player asked for
fn pointer(b: const Builder&) -> core::FinePos, bool;            // the place under the finger or mouse
fn strokes(b: const Builder&) -> const ToolStroke[:];            // this frame, for on_tool of mods
fn tool_name(b: const Builder&, tool: u32) -> const u8[:];
struct ToolStroke {
    tool: u32 = 0, step: u8 = 0, at: core::FinePos = core::FinePos { .. }, normal: float3 = float3 { 0.0, 1.0, 0.0 },
    radius: f32 = 0.0, pressure: f32 = 1.0,
}
```

Tools read the world and call `session::submit`. The world is writable here only for the previews.

### 10.6 `app` and `audio` (WS1)

```goose
// src/app/app.goose
namespace app;

root struct App { page: i32 = 0 /* private: open pages, settings, world list, trash, notes about this device */ }
enum Wish { Stay, OpenWorld, NewWorld, CloseWorld, Quit, Save, ResetView, Leave }      // Leave: a phone's home screen, the game stays
enum Page {
    None, Start, Quick, Worlds, World, NewWorld, Rename, Delete, Trash, Settings, Graphics, Controls, Audio, Others, About, Texts, Text,
    Check, Mods, Together,                                       // drawn by the root program, by mods and by net
}
struct Fresh { seed: u64 = 0, style: u8[..48] = "" }             // for a new world: its number, and the item of `terrain`

fn chip(a: App&, text: const u8[:]);                             // graphics chip and driver in words, before `open`
fn open(a: App&) -> Wish;                                        // start screen, with the last world behind it
fn opened(a: App&, worked: bool);                                // what became of OpenWorld or NewWorld
fn reload(a: App&, d: const data::Store&);                       // light/, ui/, sounds/, profile/: what the settings show
fn events(a: App&, events: const host::Event[:]) -> Wish;        // back, focus, links and files
fn frame(a: App&, u: ui::Ui&, d: data::Store&, picture: const render::Stats&, link: const net::Status&) -> Wish;
fn show(a: App&, page: Page);   fn shown(a: const App&) -> Page; // opens a page on top of the others; the one on top
fn room(a: const App&) -> core::Rect;                            // the part of the screen that no page hides
fn world_file(a: const App&, out: u8[>..]&);                     // the file to open for OpenWorld
fn fresh(a: const App&) -> Fresh;                                // for NewWorld
fn in_world(a: const App&) -> bool;                              // a world is open, also behind the start screen
fn clicked(a: App&) -> bool;                                     // a button was used in this picture: the root program lets it be heard
fn volume(a: const App&) -> f32, f32;                            // the sliders "Everything" and "Effects", 0 to 1
fn tell(a: App&, text: const u8[:]);                             // a short line at the top: messages, refused actions
fn untested(a: const App&) -> bool;   fn tested(a: App&, exact: bool);                 // first start or another driver: the short test of the exact numbers
fn wants_check(a: const App&) -> bool;   fn leave_check(a: App&, done: bool, exact: bool);   // the page Check this phone (src/main/check.goose)
fn close(a: App&, whole_screen: bool);                           // the program ends: device.txt
```

```goose
// src/audio/audio.goose
namespace audio;

root struct Mixer { volume: f32 = 1.0, effects: f32 = 1.0 /* the two sliders; private: sounds, voices, event tables, decoded files */ }

fn create(a: Mixer&) -> bool;
fn reload(a: Mixer&, d: const data::Store&);                     // sounds/
fn play(a: Mixer&, name: const u8[:], at: core::CellPos, volume: f32 = 1.0);     // in the world; an unknown name is silent
fn touch(a: Mixer&, name: const u8[:], volume: f32 = 1.0, pitch: f32 = 1.0, wait: f32 = 0.0);      // without a place: buttons, notes
fn hush(a: Mixer&);                                              // another world is opened
fn wake(a: const Mixer&);                                        // a finger is down: opens the loudspeaker before the first sound
fn about(out: u8[>..]&);                                         // the loudspeaker in words, for the report
fn frame(a: Mixer&, ear: const core::View&, matter_events: const matter::Event[:], signals: const logic::Signal[:],
         dt: f32);
```

### 10.7 `src/main/game.goose` (WS1): the root program and the frame order

The complete order of a frame, as the C main loop of §5.3 calls it. WS1 starts with empty packages and
fills the lines as they arrive.

```goose
// src/main/game.goose
import vec;
import core from "../core";       import host from "../host";       import gfx from "../gfx";
import data from "../data";       import world from "../world";     import solid from "../solid";
import matter from "../matter";   import logic from "../logic";     import ui from "../ui";           import session from "../session";
import player from "../player";   import net from "../net";         import build from "../build";
import render from "../render";   import audio from "../audio";     import mods from "../mods";
import app from "../app";
import check;

var d = data::Store { .. };       var w = world::World { .. };      var m = matter::Matter { .. };
var c = logic::Circuit { .. };    var s = session::Session { .. };  var p = player::Player { .. };
var n = net::Net { .. };          var u = ui::Ui { .. };            var b = build::Builder { .. };
var r = render::Renderer { .. };  var a = audio::Mixer { .. };      var g = app::App { .. };
var view = core::View { .. };     var picture = render::Stats { .. };
var lists = mods::Lists { .. };   var wish = app::Wish.Stay;        var page = build::Page.None;      var dt: f32 = 0.0;
var all = mods::Reach { d: d, w: w, m: m, c: c, s: s, n: n, u: u, b: b, r: r, a: a, view: view, lists: lists };

// `world` has no land yet, so `render` would follow light through an empty sky, for every page, and that takes most of a picture's time.
// Until there is land the scene of the solver stands behind everything, and the renderer is not even made. WS3: true with your land.
let LAND = false;
export fn agon_boot() -> bool {
    if !host::init() || !gfx::init(false) { return false; }
    let wide, high = host::pixel_size();
    if !mods::boot(all) || !ui::create(u) || (LAND && !render::create(r, wide, high)) { return false; }
    audio::create(a); build::create(b); reload_all();
    var chip: u8[>..] = []; format(chip, gfx::device_info().name, "; "); gfx::driver(chip); app::chip(g, chip);
    wish = app::open(g);
    return true;
}
export fn agon_frame_begin() -> bool {
    gfx::frame_begin();                                       // waits for a free slot first, so that the input is fresh
    if gfx::renewals() != renewals { renewals = gfx::renewals(); again(); }
    lists.events.clear(); host::poll(lists.events); dt = host::frame_time();
    mods::steps(lists.events, app::shown(g) == app::Page.Mods);                // Back and Esc go through its own pages first
    let asked = app::events(g, lists.events);  if asked != app::Wish.Stay { wish = asked; }
    keys();
    if check::is_open() && check::events(lists.events) { let done, exact = check::outcome(); app::leave_check(g, done, exact); }
    if app::wants_check(g) != check::is_open() { if check::is_open() { check::close(); } else { check::open(); } }
    if wish == app::Wish.Quit { return false; }
    if app::untested(g) { app::tested(g, gfx::check_self()); }                  // first start, or another driver (§11 rule 9); takes seconds, so before a world begins
    if wish != app::Wish.Stay { follow(); wish = app::Wish.Stay; }
    if check::is_open() { return true; }                      // the page Check this phone stands in place of everything else
    net::poll(n, s, host::now_ms());
    ui::begin(u, lists.events, host::screen(), host::safe_insets(), host::scale());
    build::recognise(b, lists.events, u, host::now_ms());           // on_input of mods comes next and may take a gesture
    return true;
}
export fn agon_input() {
    if check::is_open() { return; }
    page = build::frame(b, lists.events, s, w, m, c, view, u, dt);
    p.playing = b.mode == build::Mode.Play; player::fingers(p, u);          // in Play the player walks, and the fingers find stick and buttons
    player::frame(p, s, w, view, lists.events, dt);
    session::clock(s, host::now_ms(), host::refresh_hz());
}
export fn agon_tick_open() -> bool { return !check::is_open() && session::open_tick(s, w, m); }
export fn agon_is_host() -> bool { return session::role(s) != session::Role.Guest; }
export fn agon_tick_run() { session::run_tick(s, w, m, c, lists.signals); }
export fn agon_screen_begin() {
    if check::is_open() { return; }
    app::show(g, match page {                                 // what a gesture or key asked for
        Quick => app::Page.Quick, Settings => app::Page.Settings, Mods => app::Page.Mods, Together => app::Page.Together,
        Worlds => app::Page.Worlds, About => app::Page.About, _ => app::Page.None,
    });
    let link = net::status(n);
    let asked = app::frame(g, u, d, picture, link);  if asked != app::Wish.Stay { wish = asked; }
    if app::shown(g) == app::Page.Mods { mods::frame(); if mods::closes() { app::back(g); } }                  // its cross
    mods::room(if app::shown(g) == app::Page.Together { core::Rect { .. } } else { app::room(g) });             // no panel of a mod covers a page
    if app::shown(g) == app::Page.Together { net::frame(n, s, u); }
    net::door(n, s, u);                                       // somebody wants to come in
    together();
    mods::sync();                                             // the host's set for guests, consent page
    for o in session::talk(s) {                               // messages and notes for mods: the bridge; pings: build
        match o.command {
            Say t => {
                if t.what == session::Talk.Tell { app::tell(g, t.text); }
                if t.what == session::Talk.Sound { audio::play(a, t.text, t.at.cell, t.value as f32); }
            },
            _ => {},
        }
    }
}
export fn agon_frame_end() {
    if check::is_open() { check::frame(dt); gfx::frame_end(); hear(true); return; }
    ui::camera(u, view); player::draw(p, s, view, u);
    // Nobody sees the land yet (LAND), or its shaders are still being made (world::warm): then nothing of it is calculated. It would be work in every picture, 69 MB, and taps lost while the first
    // picture waits. The page stands before the test scene until then.
    if LAND && world::warm() { session::show_own(s, w); world::prepare_frame(w, view, player::hidden(p, s)); picture = render::frame(r, w, m, c, view, dt); }
    else {
        if !w.ready { world::create(w, w.style, w.seed); }    // as prepare_frame does it: whoever asks for places in the world gets an answer
        w.anchor = view.anchor;
        check::behind(dt, app::room(g));
    }
    ui::draw(u); gfx::frame_end();
    hear(false); lists.signals.clear();
    net::flush(n, s, host::now_ms());
    keep();
    if mods::poll() { reload_all(); }                         // files saved, switches used, builds finished
}
export fn agon_close() { net::leave(n, s); if app::in_world(g) { session::save(s, w, m, c); } app::close(g, filled); host::close_app(); }

fn reload_all() {
    matter::reload(m, d); logic::reload(c, d); world::reload(w, d); session::reload(s, d); player::reload(p, d);
    ui::reload(u, d); build::reload(b, d); if LAND { render::reload(r, d); } audio::reload(a, d); app::reload(g, d);
}
fn hear(alone: bool) {                                        // alone: the page Check this phone, behind which the world stands still
    a.volume, a.effects = app::volume(g);
    for &e in lists.events { match e { PointerDown d => { audio::wake(a); }, _ => {} } }
    let tapped, ended = check::sounds();
    if app::clicked(g) || tapped { audio::touch(a, "tap"); }
    if ended { audio::touch(a, "chime"); audio::touch(a, "chime", 1.0, 1.26, 0.16); audio::touch(a, "chime", 1.0, 1.498, 0.32); }
    if alone { audio::frame(a, view, [], [], dt); } else { audio::frame(a, view, session::events(s), lists.signals, dt); }
}
fn together() {                                               // what the page Play together asks for
    session::settings(s, d);                                  // a name that was just typed
    if net::closed(n) { if net::to_world(n) { g.pages.clear(); } else { app::back(g); } }      // arrived, or gone to somebody: the world, without any page
    var line: u8[>..] = [];
    if net::news(n, line) { app::tell(g, line); }
    if net::home(n) && app::in_world(g) { open_world(false); }                 // the visit is over: the own world again, as it was saved before
}
fn follow() {                                                 // what the player asked for
    if wish == app::Wish.ResetView { view = core::View { anchor: view.anchor, .. }; return; }
    if app::in_world(g) { session::save(s, w, m, c); }        // also before another world is opened
    if wish == app::Wish.Leave { host::leave(); }
    if wish != app::Wish.OpenWorld && wish != app::Wish.NewWorld { return; }
    let choice = app::fresh(g); if wish == app::Wish.NewWorld && choice.seed != 0 { session::new_world(s, choice.seed, 0); }
    let begins = wish == app::Wish.NewWorld || never_saved();
    let worked = open_world(begins);
    app::opened(g, worked); born = worked && begins;
}
// Agon was ended before the first tick of a new world: its file is only a head of 16 bytes. Nothing is in it, so the world begins again.
fn never_saved() -> bool {
    var file: u8[>..] = []; var found = session::About { .. };
    if !file_of(file) || session::about(file, found) { return false; }
    var name: u8[>..] = []; app::world_file(g, name); var bytes: u8[>..] = [];
    return host::storage_read(name, bytes) && bytes.len <= 16 && host::storage_remove(name);
}
fn file_of(out: u8[>..]&) -> bool { var name: u8[>..] = []; app::world_file(g, name); return host::storage_path(name, out); }     // the session opens it itself
fn open_world(fresh: bool) -> bool { audio::hush(a); var file: u8[>..] = []; return file_of(file) && session::open(s, w, m, c, d, file, fresh); }
var born = false;                                             // a new world is saved after its first tick, so that it is there after a crash too
fn keep() {
    if born && session::tick(s) > 1 {
        session::save(s, w, m, c); var file: u8[>..] = []; var found = session::About { .. };
        born = file_of(file) && !session::about(file, found);
    }
    session::autosave(s, w, m, c, host::now_ms());
}
// The graphics driver gave up, and gfx opened the chip again (§5.1). Handles still work, but what shaders had calculated is
// gone: every package makes it again in `reload`, and the world goes on from its last saved state.
var renewals: u32 = 0;
fn again() {
    check::renewed();
    reload_all();
    if app::in_world(g) { open_world(false); }
    app::tell(g, "The graphics driver gave up\nAgon goes on from where the world was saved last.");
}
// F11: the whole screen, F12: a picture of it. On a phone the system does both.
var filled = false;               var shot: u32 = 0;                var shot_w: u32 = 0;               var shot_h: u32 = 0;
fn keys() {
    for &e in lists.events { match e {
        Key k => {
            if k.down && !k.repeat && k.name == "f11" { filled = !filled; host::full_screen(filled); }
            if k.down && !k.repeat && k.name == "f12" && shot == 0 { shot = gfx::screenshot(); shot_w, shot_h = gfx::surface_size(); }
        },
        _ => {},
    } }
    var pixels: u8[>..] = [];
    if shot == 0 || !gfx::read(shot, pixels, false) { return; }
    shot = 0;
    var name: u8[>..] = "screenshots/";  host::date(host::clock(), name);
    for i in 0..name.len { if name[i] == ':' { name[i] = '-'; } }                    // Windows allows no ":" in names
    format(name, " ");  format_uint(name, (host::clock() / 1000000000 % 60) as! u64, 10, 2, '0');  format(name, ".png");
    if host::png_write(name, pixels, shot_w as! i32, shot_h as! i32) { host::log(1, name); }
}
fn main() {}
```

### 10.8 `data` (WS2)

```goose
// src/data/data.goose
namespace data;

root struct Store { count: i32 = 0 /* private: sources in load order, parsed files, conflicts, versions */ }
struct Source { id: u8[..48] = "", version: u8[..16] = "", dir: u8[..160] = "" }      // one mod; the base game is the first
struct Row<T> { name: u8[..48], from: i32, value: T }                                    // from: index of the source, for "changed by"
enum Unit {
    None, Metre, MetrePerSecond, MetrePerSecond2, Kilogram, Density, Second, Kelvin, Pascal, PascalSecond, Volt, Ohm,
    Siemens, Watt, Joule, LitrePerSecond, Degree, Share, Text,
}
struct Field {                                                                           // what describe() returns
    unit: Unit = Unit.None, lo: f64 = -1.0e30, hi: f64 = 1.0e30, log_scale: bool = false,
    group: u8[..24] = "", help: u8[..120] = "",
}
struct Problem { source: i32 = 0, file: u8[..80] = "", line: i32 = 0, text: u8[..160] = "" }
struct Conflict {
    kind: u8[..16] = "", item: u8[..48] = "", field: u8[..32] = "",
    first: i32 = 0, second: i32 = 0, wins: i32 = 0,                                      // sources
}
struct Formula { code: u8[..96] = [], inputs: u8 = 0 }

fn open(d: Store&, sources: const Source[:], choices: const u8[:]) -> bool;   // reads all files, or the cache
fn table<T>(d: const Store&, kind: const u8[:], out: Row<T>[>..]&) -> bool;   // like, add, change, remove → one typed list
fn table<T>(d: const Store&, kind: const u8[:], only: const u8[:], out: Row<T>[>..]&) -> bool;      // the same for one item: a kind whose items are different structs
fn version(d: const Store&, kind: const u8[:]) -> u32;                        // grows when a file of this kind changed
fn choose(d: Store&, kind: const u8[:], item: const u8[:], field: const u8[:], value: const u8[:]);   // a setting of the player; "" resets
fn problems(d: const Store&) -> const Problem[:];
fn conflicts(d: const Store&) -> const Conflict[:];
fn world_hash(d: const Store&) -> u64;    fn screen_hash(d: const Store&) -> u64;
fn field_of<T>(name: const u8[:]) -> u16, bool;                               // number of a value in T; lists count each value
fn get<T>(v: const T&, field: u16) -> f64;    fn set<T>(v: T&, field: u16, to: f64);
fn number(text: const u8[:], unit: Unit) -> f64, bool;                        // "60 °C" → 333.15
fn formula(text: const u8[:], names: const u8[..32][:]) -> Formula, bool;     // "= rate * power / 12"
fn value(f: const Formula&, inputs: const f64[:]) -> f64;                     // exact, §11 rule 6
fn write<T>(v: const T&, out: u8[>..]&);                                      // any plain struct, by field name and type
fn read<T>(v: T&, from: const u8[:]) -> i64;                                  // bytes used; unknown fields skipped, missing ones default
```

### 10.9 `mods` (WS2)

```goose
// src/mods/mods.goose
namespace mods;

root struct Lists { events: host::Event[>..] = [], signals: logic::Signal[>..] = [] }   // of this frame; one, owned by the main program
struct Reach {                                                   // everything the bridge to the mods may touch
    d: data::Store&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, s: session::Session&, n: net::Net&,
    u: ui::Ui&, b: build::Builder&, r: render::Renderer&, a: audio::Mixer&, view: core::View&, lists: Lists&,
}
var reach: Reach? = null;                                        // state is global here: mx_ functions get no such parameter

fn boot(all: Reach&) -> bool;                                    // installed mods, active pack, data; safe start after a crash
fn poll() -> bool;                                               // true: data changed, packages reload
fn frame();                                                      // manager, packs and editor pages
fn steps(events: host::Event[>..]&, open: bool);                 // before `app::events`: Back and Esc go through these pages first (open: the page Mods is)
fn closes() -> bool;                                             // after `frame`: the cross of the first page was used, the page Mods closes
fn room(free: core::Rect);                                       // the part of the screen that no page hides: panels of mods stay inside it
fn sync();                                                       // serve, ask, fetch, switch (MULTIPLAYER.md §12)
fn manifest(out: u8[>..]&);                                      // ids, versions, hashes, order, shared settings, choices
```

`src/mods/bridge.goose` holds the engine side of the mod API: one `export fn mx_…` per function of
`docs/plans/contract-mod-api-v1.md`, plus the lists that the mod unit's dispatcher walks through (actions of
the open tick, events, messages, parts near players, gestures of this frame). Two tests during planning:
such exports can reach and change the engine's state through `Reach` while the engine is at rest (run), and
all 52 functions plus the input of every handler can be written with the contracts of this section
(type-checked, last with version 4). Which engine function stands behind which call is listed in the
contract file.

### 10.10 `session` (WS8)

```goose
// src/session/session.goose
namespace session;

root struct Session { role: Role = Role.Alone /* private: clock, orders, strokes, selections, hands, undo lists, players, parcels, snapshots */ }
enum Role { Alone, Host, Guest }
enum Right { Owner, Builder, Player, Watcher }
struct Person {
    who: core::PlayerId = core::PlayerId { .. }, name: u8[..24] = "", right: Right = Right.Builder, hosting: bool = false,
    at: core::FinePos = core::FinePos { .. }, look: i16[2] = [0; 2], stance: u8 = 0,
    body: u64 = 0,                                               // the look: first 8 bytes of the hash of an .agonpiece
    placed: i64 = 0,                                             // tick when world code last moved them; their device jumps there
}
struct Stroke {
    tool: u32 = 0, act: Act = Act.Add, recipe: u32 = 0, level: i8 = 0, radius: i32 = 0, blend: i32 = 0, amount: i32 = 0,
    along: i16[3] = [0; 3],                                      // direction in 1/16384: plane of Flatten, stream of Pour and Push
}
enum Act { Add, Remove, Smooth, Sharpen, Flatten, Grab, Paint, Pour, Take, Heat, Charge, Push }
enum Picking {
    Cells { on: core::PieceId, box: core::CellBox, level: i8 }, Connected { on: core::PieceId, at: core::FinePos, same_recipe: bool, reach: i32 },
    Shape { id: core::EditId }, Piece { id: core::PieceId }, Part { id: core::PartId },
}
enum Talk { Message, Note, Tell, Sound, Ping }                   // to world code; to a mod's screen; a text; a sound (its name); look here
enum Running { On, Off, OneStep }

enum Command {                                                   // whole numbers and exact values only
    StrokeStart { stroke: u32, brush: Stroke, on: core::PieceId, at: core::FinePos },   // on: the ground or a piece; places are in its frame
    StrokePoint { stroke: u32, step: i16[3], pressure: u8 },
    StrokeEnd { stroke: u32 },
    ChangeEntry { entry: u32, brush: Stroke },                   // other values for an own earlier stroke
    AddShape { id: core::EditId, edit: world::Edit },            // id 0: the next one; world code brings its own from reserve()
    SetShape { id: core::EditId, edit: world::Edit },
    RemoveShape { id: core::EditId },
    Matter { brush: matter::Brush },
    Pick { group: u32, what: Picking, on: bool },                // selections are built on every device
    MovePicked { group: u32, id: core::PieceId, to: world::Piece, keep: bool },   // the selection becomes a piece there; keep: a copy
    RemovePicked { group: u32 },
    PlacePiece { id: core::PieceId, file: u64, to: world::Piece },   // file: first 8 bytes of the hash of an .agonpiece
    SetPiece { id: core::PieceId, to: world::Piece },            // move, turn, scale, pin down or let loose
    RemovePiece { id: core::PieceId },
    Hold { piece: core::PieceId, grip: core::FinePos, to: core::FinePos, on: bool },   // carry a loose piece by this point
    PlacePart { id: core::PartId, part: logic::Part },           // id as with AddShape
    RemovePart { id: core::PartId },
    Wire { a: logic::Pin, b: logic::Pin, on: bool },
    Knob { part: core::PartId, knob: u8, value: i32 },
    Use { part: core::PartId, down: bool },                      // button, lever, door: allowed for more people than Knob
    NewMaterial { like: u32, name: u8[..32] },
    MaterialValue { recipe: u32, field: u16, value: f64 },
    Rule { rule: u16, value: f64 },
    Undo { whose: core::PlayerId, entry: u32 },
    Redo { whose: core::PlayerId, entry: u32 },
    Run { how: Running },                                        // matter and circuits stand still or go on; building works in both
    Pose { at: core::FinePos, look: i16[2], stance: u8 },        // also moves the player's body, piece 1 to 16
    Say { what: Talk, to: core::PlayerId, mod: u16 /* place in the set */, name: u8[..24], value: f64, at: core::FinePos,
          text: u8[..120] },
    // only from the host
    Drive { pin: logic::Pin, millivolts: i32, on: bool },        // world code holds a pin at a voltage
    MovePlayer { who: core::PlayerId, to: core::FinePos },
    Join { person: Person },
    Leave { who: core::PlayerId },
    NewHost { who: core::PlayerId },                             // from the next tick on this player's device orders
    SetRight { who: core::PlayerId, right: Right },
    UseMods { world_hash: u64 },
}
struct Order { tick: i64 = 0, from: core::PlayerId = core::PlayerId { .. }, seq: u32 = 0, refused: bool = false, command: Command }
struct Entry {                                                   // one step of a player's history: one command, or one whole stroke
    id: u32 = 0, tick: i64 = 0, undone: bool = false, at: core::FinePos = core::FinePos { .. },
    was: f64 = 0.0, first: Command,                              // first: says what it was; was: the value before, for materials, rules, knobs
}
enum Why { Right, Area, Mod, Gone, Limit }                       // not allowed; protected; a mod said no; already gone; too big or too much
struct Refusal { own: u32 = 0, why: Why = Why.Right }

fn open(s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, d: const data::Store&, file: const u8[:],
        fresh: bool) -> bool;
fn reload(s: Session&, d: const data::Store&);                   // rules/, worlds/
fn role(s: const Session&) -> Role;
fn tick(s: const Session&) -> i64;
fn me(s: const Session&) -> core::PlayerId;
fn people(s: const Session&) -> const Person[:];
fn rule(s: const Session&, name: const u8[:]) -> f64;            fn rule_number(s: const Session&, name: const u8[:]) -> u16, bool;
fn running(s: const Session&) -> bool;
fn stroke(s: const Session&, who: core::PlayerId, stroke: u32) -> Stroke, core::FinePos, bool;   // under way: brush and place in the world
fn talk(s: const Session&) -> const Order[:];                    // Say orders for this device since the last frame
fn events(s: const Session&) -> const matter::Event[:];          // what happened in matter, taken in since the last frame

// for everyone: tools, player, UI, mods
fn submit(s: Session&, command: Command) -> u32;                 // own number, used to end the preview
fn show_own(s: const Session&, w: world::World&);                // once in a picture: own strokes and shapes without an answer yet are shown at once
fn may(s: const Session&, command: const Command&) -> bool;      // would my role allow this? for greying out
fn finished(s: Session&, out: u32[>..]&, refused: Refusal[>..]&);   // own commands that took effect or were turned down
fn history(s: const Session&, who: core::PlayerId) -> const Entry[:];   // personal undo list, newest last
fn save_point(s: Session&, name: const u8[:]);                   // host only; the session also makes one every 5 minutes
fn save_points(s: const Session&, out: u8[>..]&) -> i32;         // names and times, one per line
fn go_back(s: Session&, name: const u8[:]) -> bool;              // host only, after this tick; guests get that state as if they joined
fn piece(s: const Session&, w: const world::World&, c: const logic::Circuit&, group: u32, out: u8[>..]&) -> bool;   // a selection as .agonpiece
fn learn(s: Session&, piece: const u8[:]) -> u64;                // makes a piece known, from a file, a mod or another player

// for the main loop
fn clock(s: Session&, now_ms: f64, screen_hz: f32);              // how many ticks are due; a guest's reserve and catching up
fn open_tick(s: Session&, w: world::World&, m: matter::Matter&) -> bool;
                                                                 // takes in the results of tick - LATE; false: nothing due, the host's list
                                                                 // has not arrived, or the own GPU is not ready
fn orders(s: Session&) -> Order[:];                              // of the open tick; the host's mods may change them or set refused
fn run_tick(s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, signals: logic::Signal[>..]&);
fn autosave(s: Session&, w: const world::World&, m: matter::Matter&, c: const logic::Circuit&, now_ms: f64);
fn save(s: Session&, w: const world::World&, m: matter::Matter&, c: const logic::Circuit&);

// for mods
fn submit_world(s: Session&, command: Command, mod: u16);        // host, world code: into the open tick, after the players' commands
fn reserve(s: Session&) -> u32;                                  // host, world code: an id that is valid at once and forever
fn random(s: Session&, purpose: u32) -> u32;                     // from seed, tick and purpose
fn keep(s: Session&, section: const u8[:], bytes: const u8[:]);  // extra part of every snapshot: a mod's State, the pack list
fn kept(s: const Session&, section: const u8[:], out: u8[>..]&) -> bool;
fn recording(s: const Session&, out: u8[>..]&);                  // a snapshot and the orders since then (§12.5)

// for net, which moves lists and bytes and does not look inside
fn set_role(s: Session&, role: Role);                            // opens the world to others, follows a host, or takes over from one
fn enter(s: Session&, name: const u8[:], right: Right) -> core::PlayerId, bool;   // host: a slot for a guest; gives Join
fn gone(s: Session&, who: core::PlayerId);                       // host: gives Leave
fn receive(s: Session&, o: const Order&) -> bool;                // host: a guest's command; false: out of range or not allowed
fn waiting(s: const Session&) -> const Order[:];                 // guest: own commands without an answer yet
fn list(s: const Session&, tick: i64) -> const Order[:], bool;   // host: the closed list of a tick; false: too old, or not closed yet
fn take_list(s: Session&, tick: i64, orders: const Order[:]);    // guest: the complete list of a tick, also an empty one
fn travel(s: Session&, delay_ms: f32, uneven_ms: f32);           // guest: what net measured, for the reserve
fn parcel(s: const Session&, to: core::PlayerId, index: i32, out: u8[>..]&) -> Parcel, bool;
                                                                 // snapshots, check values, repairs, saved pieces, State of mods
fn posted(s: Session&, id: u32);                                 // that parcel has arrived
fn take_parcel(s: Session&, from: core::PlayerId, bytes: const u8[:]) -> bool;   // used by the next tick; false: damaged
struct Parcel { id: u32 = 0, urgent: bool = false }
```

### 10.11 `net` (WS8)

```goose
// src/net/net.goose
namespace net;

root struct Net { open: bool = false /* private: socket, peers, streams, beacon, codes */ }
enum State { Off, Hosting, Looking, Joining, AskMods, Loading, In, Lost }
struct Status {
    state: State = State.Off, players: i32 = 1, ping_ms: f32 = 0.0, loss: f32 = 0.0,
    down: f32 = 0.0, up: f32 = 0.0, problem: u8[..120] = "",
}

fn host_open(n: Net&, s: session::Session&, nearby: bool) -> bool;
fn join(n: Net&, where: const u8[:]) -> bool;                    // code, address, link or a found world
fn leave(n: Net&, s: session::Session&);                         // a host hands over first (MULTIPLAYER.md §9)
fn poll(n: Net&, s: session::Session&, now_ms: f64);             // packets in
fn flush(n: Net&, s: session::Session&, now_ms: f64);            // ticks, inputs, hashes and streams out
fn frame(n: Net&, s: session::Session&, u: ui::Ui&);             // Play together and Join sheets
fn status(n: const Net&) -> Status;
fn remove(n: Net&, who: core::PlayerId, for_good: bool);         // owner only

// blobs by hash, used for mods: net moves them and does not know what they are
fn set_manifest(n: Net&, bytes: const u8[:]);                    // host: what everyone must have
fn manifest(n: const Net&, out: u8[>..]&) -> bool;               // guest: what the host uses
fn wanted(n: Net&, out: core::Hash[>..]&);                       // host: guests ask for these
fn offer(n: Net&, hash: core::Hash, bytes: const u8[:]);
fn fetch(n: Net&, hash: core::Hash);                             // guest
fn arrived(n: Net&, hash: core::Hash, out: u8[>..]&) -> bool;
fn ready(n: Net&, world_hash: u64);                              // guest: same set, go on
fn refuse(n: Net&);                                              // guest: does not want these mods
```

### 10.12 `player` (WS8)

```goose
// src/player/player.goose
namespace player;

root struct Player { flying: bool = false /* private: own body, movement settings, smoothed poses of the others */ }

fn reload(p: Player&, d: const data::Store&);                    // rules/ player and avatar
fn frame(p: Player&, s: session::Session&, w: const world::World&, view: core::View&, events: const host::Event[:],
         dt: f32);                                               // moves at once, submits Pose
fn hidden(p: const Player&, s: const session::Session&) -> core::PieceId;   // the own body, when looking out of its eyes
fn draw(p: const Player&, s: const session::Session&, view: const core::View&, u: ui::Ui&);   // names and brush rings of the others
```

### 10.13 `solid` (WS5)

```goose
// src/solid/solid.goose
namespace solid;

enum JointKind { Weld, Hinge, Slide, Ball, Rope, Hand }
struct Joint {                                                   // holds two pieces together; piece 0 is the ground
    a: core::PieceId = core::PieceId { .. }, b: core::PieceId = core::PieceId { .. }, kind: JointKind = JointKind.Weld,
    at: core::FinePos = core::FinePos { .. }, to: core::FinePos = core::FinePos { .. },   // the same point in the frames of a and b
    axis: i16[3] = [0; 3], lo: i32 = 0, hi: i32 = 0, speed: i32 = 0, force: i32 = 0,
}
struct Moved { id: core::PieceId = core::PieceId { .. }, at: core::FinePos = core::FinePos { .. }, turn: core::Turn = core::Turn { .. } }
struct Bent { id: core::PieceId = core::PieceId { .. }, level: i8 = 0, how: world::Block = world::Block { .. } }
struct Broken {                                                  // these cells of a piece hang together and with nothing else: a piece of their own
    from: core::PieceId = core::PieceId { .. }, cells: world::PickedBrick = world::PickedBrick { .. },
    at: core::FinePos = core::FinePos { .. }, turn: core::Turn = core::Turn { .. }, rough: i32 = 0, seed: u32 = 0,
}

// only for matter::step; the state lies on the GPU and in this package
fn create(most_blocks: i32) -> bool;
fn begin(w: const world::World&, tick: i64, joints: const Joint[:], most_work: i32);   // who moves, who is calculated in blocks, looks for hold
fn step(number: i32);                                            // one of the six: bonds, joints, contacts, motion
fn end();                                                        // cracks, what hangs together, rest
fn late(tick: i64, moved: Moved[>..]&, bent: Bent[>..]&, broken: Broken[>..]&) -> bool;   // of tick - LATE; false: still on the way
fn write(out: u8[>..]&) -> bool;                                 // false: still on the way from the GPU
fn read(from: const u8[:]) -> bool;
fn hash(tick: i64) -> u64, bool;
```

`session` turns every `Broken` into a piece with the next free id (`world::detach`, `world::set_piece`), in
the order of the list, so ids are equal everywhere.

---

## 11. Exact simulation (rules for WS3, WS4, WS5, WS8 and matter hooks of mods)

Multiplayer, replays, pack sync and tests all rest on one property: the same start and the same
commands give the same world, bit for bit, on every phone and PC. It is easy to keep if everyone follows these
rules, and very hard to repair later.

1. **Stored and summed as whole numbers, calculated in strict decimals.** Everything that is kept from one
   step to the next, and everything that several threads add up, is a whole number in the units of §2.3. In
   between, code calculates with normal 32-bit decimals, but only with `+`, `−` and `×`, each one rounded by
   itself. Vulkan fixes the result of these three exactly if the shader asks for "round to even" and forbids
   merging a multiply with an add. This is as fast as normal shader maths. Pure whole-number maths would be
   about 20 times slower.
2. **The exact pass** (`native/exact/`, WS1) makes sure of it. It goes over the SPIR-V of every simulation
   shader, adds those two marks to each operation, and refuses what Vulkan leaves open: `÷`, `sqrt`, `sin`,
   `dot`, `mix`, matrix products, filtered texture reads. `shaders/common/exact.glsl` has replacements:
   `exact_rcp` (1/x), `exact_rsq` (1/√x), `exact_dot`. The build uses it, and so does `agonc` for the matter
   hooks of mods.
3. **Order must not matter.** Many threads may only add up whole numbers or take a minimum or maximum. No
   result may depend on a pool slot, a list order, a thread number, or on which regions happen to be in
   memory.
4. **Places are world places.** The grid is fixed to the world; positions are stored relative to their
   region, never to a camera or player.
5. **CPU side:** `f32` and `f64` with `+ − × ÷` and square root, compiled with `-ffp-contract=off`. All
   processors give the same result for these. `sin`, `cos`, `exp`, `log` only from `core::exact_…`, which is
   written in Goose from the operations above. Conversions to whole numbers are brought into range first. An
   invalid number (NaN) is never stored.
6. **No outside influence.** Clock, frame rate, screen, camera, memory size, device type, quality settings
   and picture pages never enter a simulation function. What must depend on the device (how finely awake
   matter is calculated) is a rule set by command. How fine matter is near somebody follows from the
   players' `Pose` commands (§4.7), never from a device's own camera.
7. **Randomness** is `core::rand(seed, tick, place, purpose)`, never a running generator.
8. **Results from the GPU take effect at a fixed later tick** (`core::LATE`): the same on every device,
   however long reading them took. Nothing exact ever asks "is it there yet?" in any other way.
9. **Self-test.** At first start and after a driver change the game runs the small reference scene on the
   GPU and compares the hash. If it differs, this device plays alone (its own world is consistent) and
   cannot join others; the player is told once, and the report can be shared.
10. **Identity.** All players of a session have the same simulation id (§9.2) and the same world hash of
    their mods (§13).

Tiny values are no risk: chips may treat decimals below 10⁻³⁸ as zero, but everything is rounded to steps of
about 10⁻⁷ before it is kept, so this never shows.

What planning showed: the inner solver as a shader on a software GPU, with three gcc settings and with clang
on emulated arm64 gives one and the same hash. The same shader without the exact pass, or C++ with merged
multiply-add, differs after one or two ticks. So both the rule and the pass are needed, and the test notices
when they are missing. Real GPUs are the first task of WS4 together with WS1's self-test.

---
## 12. Session (`src/session/`, WS8)

The session is the only owner of change. Single player, multiplayer, replays, saves and tests all run
through it. Its network side is in `MULTIPLAYER.md`; this section is what other packages need.

### 12.1 Commands

- Tools, player, UI and mods call `session::submit(command)`. Values are already rounded to exact
  numbers by the caller (`core::cell_of`), so preview and result agree.
- On the host, a submitted command goes into the open tick, passes rights, rules and the `on_action`
  handlers of mods, and gets its place in the order. On a guest it is sent to the host and comes back
  inside a tick list. `session::finished` tells the caller when to end its preview.
- **What is not a command:** camera, selection highlights, open pages, sound, graphics settings. Also
  nothing that matter or circuits do by themselves: every device calculates that.
- A new kind of change needs a new command. It is added to `session::Command` by WS8 on request, with
  its size, its undo and its effect described in the same change.

Everything a player can do in `UI_SPEC.md` has its command:

| In the game | Command | Changes |
| --- | --- | --- |
| Sculpt, Remove, Smooth, Sharpen, Flatten, Grab, Paint | `StrokeStart`, `StrokePoint`, `StrokeEnd` with the `Act` | `world` (§3.1), on the ground or on a piece |
| Heat, freeze, charge, plasma torch, air and smoke, pour, take | the same with `Heat`, `Charge`, `Pour`, `Take`, `Push` | `matter` |
| Select, grow, lasso | `Pick` (the lasso is turned into cell boxes by the player's own device) | selections in the session |
| Move, turn, scale, duplicate a selection; delete it | `MovePicked`; `RemovePicked` | `world`: a new piece (§3.2); parts on it go along |
| Move, turn, scale, pin or let loose a piece; delete it | `SetPiece`; `RemovePiece` | `world`, `matter` |
| Place a saved piece | `PlacePiece` | `world`, `logic` |
| Carry something in Play | `Hold` | a pull on that piece in the matter step |
| Break, bend, cut through | no command of its own: `StrokeStart` with `Remove`, `Hold`, or a hit by something | `solid` finds out what gives way; the parts appear at the same tick everywhere |
| Place part, wire, cut wire | `PlacePart`, `RemovePart`, `Wire`, with a stroke for the wire's matter | `logic`, `world` |
| Button, lever, door | `Use` | `logic` |
| Inspector: material, *Save as new*, part, shape, earlier stroke, rule | `MaterialValue`, `NewMaterial`, `Knob`, `SetShape`, `ChangeEntry`, `Rule` | the owner of the value |
| Undo, redo, jumping in the history ribbon | `Undo`, `Redo`, one per entry | what the entry changed |
| Pause, resume, one step | `Run` | the session leaves out steps 4 and 5 of the tick (§12.2) |
| Walk, fly, look | `Pose` | the player's place and body |
| Ping, messages of mods | `Say` | nothing in the world |

One action of a player is one command and one step of the history (a stroke counts as one).

### 12.2 One tick

```
1  results      what the GPU found out in tick - 4: settled matter, places of pieces, broken and loosened parts, readings, events
2  people       joins, leaves, rights
3  commands     of the players (slot, sequence), then of world code
4  circuits     logic::step with the readings → acts on matter
5  matter       hands and joints added, six steps of 1/360 s, recorded for the GPU
6  bookkeeping  undo data, every 30th tick a check value
```

Step 1 belongs to `session::open_tick`, so world code already sees the results. Commands call the
`[session]` functions of `world`, `matter` and `logic`. Two things follow for those packages: such a
function must succeed or do nothing in the same way everywhere, and it may only read exact state. Changes
that touch very many things (a selection of thousands of shapes) are spread over several ticks by the
session, the same way for everyone, never by the package itself. The size of a change does not matter: a
brush of a kilometre is one entry on a coarse level.

**Ticks and frames.** If the display runs at 60 Hz, one frame is exactly one tick: the clock of the ticks
follows the display, so nothing stutters. At 90 or 120 Hz pieces and players are drawn between two ticks. A
guest that falls behind runs up to 8 ticks per frame, handed to the GPU in groups of four.

### 12.3 Who computes what

- **Every device computes everything**: all awake matter, all moving pieces, all circuits. So nobody has to
  wait for somebody else's result, nothing about matter is sent while playing, and any device can take over
  as host. The price is one budget for all, `limits.awake_matter`: it says how finely moving matter is
  calculated, not how much there may be (§4.7).
- **World code of mods runs only on the host**, and what it does becomes commands. It may use any maths and
  keep any state without a risk of the players' worlds drifting apart. Another device takes it over with the
  `State` the host sends along (`MULTIPLAYER.md` §9).

### 12.4 Snapshots and the world file (`.agon`)

A snapshot is the complete exact state at the end of a tick. It is used for saving, joining, rewinding,
engine restarts by patches and tests. There is one form, and it is exact.

| Section | Written by | Content |
| --- | --- | --- |
| `head` | session | format version, simulation id, tick, seed, name, preview picture |
| `pack` | mods, through `session::keep` | mods with versions, hashes, order, shared settings, choices |
| `rules` | session | rules, rights, players and their places, undo lists, open strokes |
| `recipes` | matter | every material used, with its final values |
| `world` | world | edits, strokes, pieces, stored cells; one chunk per region, so that far regions can stay in the file (§3.4) |
| `matter` | matter | awake and parked particles, motion, blocks and wear of pieces, results that are still on their way (up to 4 ticks) |
| `logic` | logic | parts, wires, node values |
| `mod:<id>` | mods, through `session::keep` | `State` of each mod's world code |

- Structs are written by field name and type with `data::write`, so that fields can be added later. Large
  lists (edits, particles, bricks) have their own packed form with a version number.
- The file is a list of chunks of at most 1 MB, each compressed and with its own hash. A damaged chunk
  loses only its region. Files are written to a temporary name, flushed and then renamed; the
  previous autosave is kept.
- Reading the matter back from the GPU takes a few frames. The session asks for it at tick T
  (`matter::write` returns false until it has arrived) and writes the file in the background; the game
  goes on.
- Older format versions are converted on load. `tests/session/files/` keeps one world of every
  published version.

### 12.5 Replays

A replay is a snapshot plus the orders of the following ticks. `tools/replay.py` runs it without a window,
on the software GPU or on a device, and compares hashes. In debug builds every session records its last 10
minutes; a bug report contains that file.

---
## 13. Data and modding layer (`src/data/`, `src/mods/`, WS2)

`MODDING.md` is the binding design. This section is what every other package has to do.

### 13.1 Numbers and texts are data

- A package declares its **kinds** as plain Goose structs with default values, for example
  `matter::MaterialRecipe` for the folder `matter/`. It writes a function
  `describe(row, field) -> data::Field` next to it (unit, range, group, one line of help).
- In `reload(…, d)` it calls `data::table(d, "matter", rows)` and gets the merged rows of the base game and
  all mods in load order. That is the only way a package gets such values. No second list of defaults in
  code.
- From the struct and `describe` come, without extra work: reading JSON with units and formulas, the
  Inspector card, the settings of the mod editor, the JSON schema, the reference page, saving, the
  network form and the hash.
- The base game's own values are files in `mods/agon.base/<kind>/`, owned by the package that owns the kind.
  `agon.base` cannot be switched off, but everything in it can be changed or removed by mods.

| Kind | Owner | Read by | Part of |
| --- | --- | --- | --- |
| `matter` | WS4 | matter, logic, render, ui | world hash |
| `parts` | WS5 | logic, build, render | world hash |
| `tools`, `builds` | WS7 | build, session (limits) | world hash |
| `rules`, `worlds` | WS8 | session, player | world hash |
| `terrain` | WS3 | world | world hash |
| `light` | WS6 | render | screen hash |
| `sounds` | WS1 | audio | screen hash |
| `ui`, `controls`, `text` | WS7 | ui, build, app | screen hash |
| `profile` | WS1 | app, player, net, ui | screen hash |

**The player's settings are their own small mod.** The folder `me/` (`MODDING.md` §25) has the same data
folders as any mod, holds only *screen* kinds, and is always loaded last. So quality, volume, left-handed
layout, key bindings, colours, name and language are fields of `light`, `sounds`, `ui`, `controls` and
`profile`, every package reads them the way it reads everything else, and mods can offer other defaults
while the player's choice always wins. The Settings page (WS1) is built from the same structs and `describe`
functions and writes with `data::choose`. Notes about the device (result of the self-test, window size, last
world) are not settings; they lie in `device.txt`.

### 13.2 Reload

`reload` can be called at any time between two frames, also while playing. The package swaps its tables
and keeps its state: a material that changed stays the same matter with new values, a tool in the hand
stays in the hand. If an item is gone, its last values stay in use until nothing refers to it.
A change of a *world* kind takes effect through the command `UseMods`, so that all players switch at the
same tick.

### 13.3 Code, shaders, patches

- **Code** of mods runs as a second Goose program between engine phases (§5.3) and talks to the engine only
  through `src/mods/bridge.goose`. Changes to the world become session commands with their source noted,
  so that costs and conflicts can be shown per mod.
- **Compiling** happens in `agonc`, a program of its own (§8.1): it holds the Goose compiler, glslang and
  the exact pass (§11), turns a mod's Goose into C and its shaders into SPIR-V, and writes the result into
  the cache. `libagonmod`, inside the game, turns that C into machine code with TinyCC and runs it behind
  the fault guard. The main loop sees only this header:

  ```c
  // native/mod/mod.h (WS2)
  void mod_attach(void);        // loads libagonmod if a mod needs it, compiles or takes the cache, loads State
  void mod_input(void);         // on_input
  void mod_world_tick(void);    // host only: on_action, on_message, on_event, on_part, on_tick
  void mod_screen_frame(void);  // on_camera, on_tool, on_frame, on_ui, on_note
  void mod_poll(void);          // swaps in a finished build, takes out a faulty mod
  void mod_detach(void);        // on_stop, hands State to the session
  ```
- **Shader hooks** are calls in the engine's shaders at fixed places. WS4 (`hook_matter`), WS6
  (`hook_surface`, `hook_volume`, `hook_sky`, `hook_finish`) and WS7 (`hook_ui`) put them in and keep the
  structs they pass stable. `hook_matter` changes the simulation, so it goes through the exact pass and is
  written with normal decimals. `gfx::compute_from_spirv` makes the new pipeline; the package gets it
  through a function like `render::use_pipeline`.
- **Patches** need nothing from other packages except two habits: keep functions small enough to
  be replaced on their own, and do not hide decisions in C.
- **New engine features come with their mod side.** A feature is finished when its values are in
  `agon.base`, its actions exist in the mod API or a request to WS2 is written, and `check_moddable.py`
  passes.
