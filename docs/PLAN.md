# Agon — Project Plan

Developer: Philipi (Brainiac). Date: 2026-12-23.
This document is the top-level plan. Detailed design is in `ARCHITECTURE.md`, ownership and
interfaces in `WORKSTREAMS.md`, the building system in `UI_SPEC.md`, mods and the mod manager in
`MODDING.md`, playing together in `MULTIPLAYER.md`, what phone graphics chips promise in `GPU_FORMATS.md`.

---

## 1. Vision

Philipi's PC game Trivox is a creative sandbox. Agon is the same kind of game for the phone and the
PC, on a new engine that is not voxel chunks and not meshes:

- **The world is a signed distance field (SDF) of one matter.** Add, remove, smooth, move or deform matter
  at any time. Edits stay editable forever and work at every size, from a scratch to a mountain range.
- **All matter is one thing.** Solid, liquid, gas, soft, cloth, granular, plasma and air are regions of one
  parameter space with one law. Heat, change of phase and deformation are part of it. Every parameter can be
  edited at any time.
- **No ceiling.** One grain, a whole mountain, an ocean that keeps growing: the same solver on finer or
  coarser cells. Solids bend, crack, splinter, shatter, crumble, tear and tire, because their numbers say
  so.
- **Electricity is matter too.** Wires, switches, gates and machines are editable matter in the same world.
- **The world has no edge.** No map, no view distance, no chunks. Detail follows the eye.
- **Light is simulated.** A spectral path tracer (8 wavelengths), ported from Specter, at 60 FPS on a phone,
  with gathering over time and upscaling, without generated frames.
- **Building is the heart.** Touch acts on the matter directly, one hand is enough for most things, and
  almost nothing is on the screen. The gyroscope is used only where it is truly better. On a PC the same
  tools work with mouse and keyboard.
- **Everything can be changed by its players.** A mod is one folder with simple files, made and tried in
  the running game, on the phone too. The base game is itself such a mod. A mod manager keeps them in order.
- **People build together.** A phone opens its world in three taps, phones and PCs join in the middle of the
  game, everyone has exactly the same world, and mods come along by themselves.
- **Language: Goose.** All game code is Goose. Only a small native C layer sits below it (Vulkan, SDL3,
  Android).

---

## 2. Decisions

### 2.1 Trivox infinite distance is rejected

Trivox builds distant terrain from coarse voxel tiles with a view-distance setting (2 to 256 km), mixed with
near chunk meshes. Philipi's verdict: **bad, laggy, and not truly infinite**. So:

- No Trivox distant-terrain code, chunk meshes or view-distance setting in Agon.
- Agon has its own hierarchy of pages on the GPU (`ARCHITECTURE.md` §6): each level reaches twice as far as
  the one before and costs the same. 64-bit cells, no last level, no edge.
- Trivox may still be read for *building ideas*. No Trivox engine code is copied.

### 2.2 The game is written in Goose

Philipi: "also write the game in goose". Goose is Wouter van Oortmerssen's (aardappel) systems
language: <https://github.com/aardappel/goose>, Apache-2.0, pinned to v2026.6 (commit `052dc6f`).
**Read the documentation inside the pinned release**, not the newer one on GitHub.

| Layer | Language | Why |
| --- | --- | --- |
| Game logic, world, driving the simulation, circuits, driving the renderer, UI, shell, session, network protocol | **Goose** | Philipi's decision. Memory-safe, no garbage collector, one C file for every platform. The same language for engine and mods. |
| Vulkan, main loop, SDL3, Android glue, sound mixer, sockets, exact pass | **C** | Goose has no bindings for these. Small, generic, no game rules. |
| All heavy calculation: matter, solids, pages, light | **GLSL** compute shaders | Runs on the graphics chip. That is why the language of the CPU side costs no frames. |
| Compiling mods inside the game | existing programs: Goose compiler, glslang, TinyCC | A child process and a library of their own (`ARCHITECTURE.md` §8.1). No game rules in them. |
| Mods | JSON, Goose, GLSL | Simple files where they are enough, the engine's own languages where not. |
| Build | Python 3, NDK clang, `aapt2`, `d8`, `zipalign`, `apksigner` | No Gradle; the way of the shipped Goose app `kaitk/draughts`. |

**Goose's limits, and the answer to each.** Goose has no heap at all, so this was checked against every part
of the design:

| Limit | Answer in Agon | Checked |
| --- | --- | --- |
| No heap, no garbage collector | What comes and goes in a running game lies in reusable pools of Goose's own library: `slot_pool` for equal sizes (bricks, parts, pieces), `slice_pool` for runs of any length (stroke points, parked matter, undo data). Lists of one frame vanish with the frame. Files, packets and snapshots live inside the function that reads them. Pages, particles, blocks and pictures are GPU buffers of fixed size. | contracts compile with these types |
| Every growable list reserves address space (2 GB by default) | `--stack-reserve 256M`, at most 512 lists, counted by the build. One list then holds 3.5 million edits, 33 million stroke points or 149,000 stored bricks **in memory**; more is no problem, because far regions stay in the file (`ARCHITECTURE.md` §3.4) | 40 lists: 84 GB by default, 10 GB with the switch; Android gives 512 GB |
| A list that something stored refers to can never be cleared; one growable field per plain struct | such lists lie in a `root struct`, and only that struct is referred to | compiler |
| No function pointers, no closures | commands, events and tools are `enum` with `match`; engine patches go through a table in C | contracts |
| C may call Goose only while that program is at rest | the main loop is C and calls engine and mods in turn (`ARCHITECTURE.md` §5.3) | run |
| Threads share nothing | one Goose thread is enough; three small C threads (sound mixer, file writer, pipeline compiler) never touch the game's state | design |
| `abort` in an unfinished function hides mistakes in its callers | unfinished functions return a default value | found in planning |

What was not checked: the Android build itself. There was no NDK here. It follows `kaitk/draughts` and is
WS1's first task.

### 2.3 Rust, C++ and C

Specter is Rust and cannot be linked into Goose. Its *algorithms and constants* are ported (MIT,
`THIRD_PARTY.md`). C++ appears only in finished tools (Goose compiler, glslang). C is used only for the
small native layer.

### 2.4 Design review: what went, what changed, what stayed and why

Every layer, copy, pass and coupling was questioned. The test for each: does it earn its place in *this*
game, on a phone, or is it there because bigger engines have it?

**Removed**

| Was planned | Why it is gone | What does its job now |
| --- | --- | --- |
| A fine clipmap around the camera **and** a page tree with its own selection pass, request list and upload through the CPU | two systems for one job; the way through the CPU cost two or three frames | one set of windows; a ray marks the page it misses, the GPU bakes it (`ARCHITECTURE.md` §6) |
| A search tree over the edits | had to be balanced and sent to the GPU again after every edit | grids: at most 8 entries per edit, flat, the same on CPU and GPU (`ARCHITECTURE.md` §3.3) |
| A second, slow matter solver for the CPU | every rule written twice, forever, and no phone could have used it in time | tests run the real shaders on a software GPU (`ARCHITECTURE.md` §9.4) |
| Islands of matter with ids, hashes, transfers and freezing; areas of interest; "watch mode"; picking a helper device | five mechanisms to save work that one number limits | everyone calculates everything; one budget says how finely (`ARCHITECTURE.md` §4.7, §12.3) |
| Parking the farthest matter when too much is awake, a limit of 64 moving pieces, a limit of 65,536 cells for falling parts, a largest brush, 128 nodes per circuit | limits a player could reach | levels: more happening means coarser cells, never a stop (`ARCHITECTURE.md` §4.7, §4.8) |
| A second, rounded form of matter for joining | everyone had to round at the same moment | one exact form, compressed |
| Four ways to say "a thing that moves": bodies, picked-up volumes, player capsules, stiff particles | one is enough | pieces (`ARCHITECTURE.md` §3.2) |
| Copies of edits in every moved or broken part | a wall in 500 parts would have been stored 500 times | parts share their content and differ in a mask (`ARCHITECTURE.md` §3.2) |
| Sensor readings and lasting effects as host commands | network traffic for what everyone can calculate | a fixed delay of four ticks; effects are parts (`ARCHITECTURE.md` §4.4, §4.6) |
| 4 to 6 bounces for every pixel, four filter passes, a separate upscaler, a separate UI pass, three quality presets | the rays alone would have taken about 40 ms on the slowest phone (calculated) | one bounce for four pixels and remembered light; one filter; one pass that gathers and enlarges; the last pass draws straight to the screen (`ARCHITECTURE.md` §7.1) |
| A shadow ray to the sun **and** one to a lamp | up to double the cost indoors | one shadow ray per pixel, aimed where more light is expected |
| Optional fast paths, several kinds of barriers, changing image layouts | every option has to be tested on every chip | one way for each thing (`ARCHITECTURE.md` §5.1) |
| QR codes, camera, camera permission, two libraries | a list of worlds nearby, a code and a link do it | `MULTIPLAYER.md` §14 |
| Java helper service, SPIR-V optimiser, shaderc, musl | more parts, no gain | `agonc`, one child process on phone and PC; NDK's `glslc`; own sin, cos, exp and log in Goose |
| Docs twice in the APK, a `dist/` folder, separate version and embedding scripts | duplicates | docs once in `assets/docs/`; PC builds in the root; steps of the build script |

**Changed**

| Before | Now | Gain |
| --- | --- | --- |
| Whole-number arithmetic in shaders | whole numbers for what is kept and added up, strict decimals in between | about 20 times faster, and proven equal: one shader and four C++ builds give the same bits |
| Two long matter steps with three rounds each | six short steps with one round | same cost, calmer water, nothing repeated inside a step |
| Cells of 1/32 m for edits, 1/16 m for matter | one exact cell, doubled or halved as needed | no conversions; the same code for dust and mountains |
| One size of particle | levels -4 to as large as needed, chosen by action, eye, speed and budget | no ceiling at a fixed cost |
| Stiff things as particles, or as one rigid piece that could only be cut | one piece; blocks with bonds while a load could bend or break it | truly stiff, free when quiet, and it breaks as its recipe says |
| Air as particles in every empty cell | air is the background at rest; changed air is awake gas | same behaviour, no memory |
| 16.7 ms filled to the brim | 10.5 ms at full clock | still 60 FPS when a warm phone drops to 65 % of its clock |
| 350 MB of memory traffic per frame allowed | 220 MB, with compact images | less heat, longer battery |
| Merging by agreement between chats | `scripts/land.py` | the common base always builds |

**Kept, because it is right**

| Kept | Why |
| --- | --- |
| Goose with a small C layer | The heavy work is in shaders, so Goose costs no frames. Its pools answer "no heap". Engine and mods share one language. |
| World as distance and a list of edits | The only form in which every stroke stays editable, the world has no end, and a save is small. |
| Position-based matter on a grid | The one published method we know that moves water, cloth, sand, rubber and gas with one law and stays stable at the step sizes a phone can afford. |
| Commands with ticks; every device calculates the same | About 8 KB/s instead of 1 Mbit/s for object states. The same path gives undo, saves, replays and tests, so nothing is extra. |
| Exact simulation | Without it, multiplayer needs all the machinery that was removed above. |
| The one function that exists twice (distance, in Goose and GLSL) | Matter needs it on the GPU, a tap needs it on the CPU without waiting. A test compares both bit for bit. |
| World code of mods only on the host | It may then use any maths without a risk that worlds drift apart. |
| The base game as a mod; data, code and patches | One mechanism for content, settings, mods and hot reload. |
| Light in 8 bands | A ray costs the same with 3 or 8 numbers; only shading costs more. In return Specter's proofs are our tests. |
| Own Vulkan layer and own UI | SDL's GPU layer offers no read-back in our order, no pass times and no headless tests in the form needed; the UI is one draw call. |
| Gyroscope only for level and plumb, aiming as an option | A held phone trembles; a finger is more exact. Only gravity is something touch cannot sense. |

---

## 3. Platform and toolchain

| Item | Choice |
| --- | --- |
| Platforms | **Android** phones and **PC** (Windows 10 or newer x64, Linux x64) from the same sources, from milestone M0 on. They play together and share mods, packs and worlds. |
| Phones | 64-bit `arm64-v8a`. Slowest target: Mali-G715 with 7 cores (Pixel 8 class); also Snapdragon 8 Gen 2 and Dimensity 9200 class. |
| PC | Any PC with a Vulkan 1.1 driver; 60 FPS at 1080p on a card of about GTX 1660 class (to be measured). |
| Android API | `minSdk 29`, `targetSdk 36`. 16 KB page-aligned libraries. |
| Graphics | **Vulkan 1.1** plus the short list in `ARCHITECTURE.md` §5.1. No ray tracing hardware, no mesh shaders, no optional paths. |
| Window, input, sensors | SDL3, pinned |
| Compilers | Goose v2026.6; NDK r29 clang and its `glslc`; zig for the PC builds |
| Small C libraries | Monocypher, miniz, stb_image, stb_image_write, stb_vorbis (`THIRD_PARTY.md`) |
| Host tools | Python 3.10+, Java 17+, Android SDK build-tools 36, platform 36 |
| Tests | headless on the build machine with a software Vulkan driver, no phone needed |

What the player touches lies in the root: `README.md`, the one current `Agon-v<version>.apk`, the PC builds
of the same version, the `docs/`, the base game in `mods/agon.base/`, and `images/`.

---

## 4. Research findings

### 4.1 Specter (studied from source)

<https://github.com/worldshapergame/specter>, v0.1.9 (commit `8d0ef2e`), MIT. A real-time spectral path tracer for PC
games. What is taken, file by file, is in `ARCHITECTURE.md` §7.2, and only there. What the source says:

- Light is carried in 8 fixed wavelengths with real units, the sky is Hillaire's model, materials have
  measured metals, glass, gloss and thin films, and `proof.rs` holds scenes with known results.
- The live picture traces **one** bounce per pixel and then reads light that patches of the world remember.
  Many bounces exist only in its offline pass. That is the idea that makes a phone possible.
- Its clean picture comes from NVIDIA's Ray Reconstruction, which no phone has. Its own small filter
  (`shaders/temporal.slang`, 72 lines) is where Agon's filter starts.
- There is **no** Nanite-like system in the public source. Requirement 4 is therefore Agon's own design
  (`ARCHITECTURE.md` §6), built on Nanite's principle.
- Not usable: ray tracing hardware, DLSS and frame generation, Windows capture, the Slang build.

### 4.2 Mike Turitzin's dynamic SDF engine

Video "I'm making a game engine based on dynamic signed distance fields (SDFs)" (`il-TXbn5iMA`), an article
on 80.lv and posts of the author. The world is a list of edits; distances are cached in sparse bricks on the
GPU, fine near the camera, coarse far away; only what an edit touches is made again; terrain is an SDF too;
physics uses coarse meshes with Jolt. Agon takes: edits as the world, sparse bricks, baking on the GPU. Agon
differs: every level has the same small cost and there is no last one, rays ask for what they need, and
matter collides with the distance itself, without meshes and without Jolt.

### 4.3 Trivox

Read for reference only. Agon takes **zero** code. Its building UI served as inspiration for gestures.

---

## 5. Performance budgets on a phone

Target: **60 FPS**, 16.7 ms per frame. The planned GPU work must fit into **10.5 ms at full clock**, because
a phone that has been warm for minutes runs at about 65 % (assumed), and 10.5 ms then become 16.2 ms.

**How these numbers were made.** The inner solver, one ray step, filter, gathering and final pass were
written as test shaders and measured with Arm's offline compiler for Mali-G715. Steps and pages per frame
were counted on the CPU with real terrain. **No phone has been measured.** The slowest target phone has 7
cores at 890 MHz: 6.2 billion core cycles per second. Qualcomm's chips are not in Arm's tool; WS1 measures
one first.

### 5.1 Graphics chip, per frame

Inner picture 540 × 1200, output 1080 × 2400:

| Part | Core cycles | By the count | Budget with cache misses |
| --- | --- | --- | --- |
| Matter and solids: 60,000 particle steps, heat, contacts, blocks (`ARCHITECTURE.md` §4.4, §4.7, §4.8) | 3 to 5 M | 0.5 to 0.8 ms | 1.5 ms |
| Pages, and the skin of awake matter (`ARCHITECTURE.md` §6.2) | 1 to 1.5 M | 0.2 ms | 0.6 ms |
| Rays: 23 to 34 steps per inner pixel (`ARCHITECTURE.md` §6.3) | 14 to 21 M | 2.3 to 3.4 ms | 4.5 ms |
| Shading and remembered light (`ARCHITECTURE.md` §7.1; shading estimated) | 3.6 M | 0.6 ms | 0.9 ms |
| Filter, gathering with enlarging | 9.7 M | 1.6 ms | 2.4 ms |
| Final picture and UI | 2 M | 0.3 ms | 0.4 ms |
| Barriers and gaps | | | 0.2 ms |
| **Sum** | **33 to 43 M** | **5.4 to 6.9 ms** | **10.5 ms** |

- **Matter cannot break the budget**: more awake matter means coarser cells, not more work
  (`ARCHITECTURE.md` §4.7).
- **The number of rays is fixed**, so lamps, mirrors or many players cost nothing extra.
- **The one automatic knob** is the inner size (0.4 to 0.5 of the output on a phone). In the most expensive
  views (from a hill into the sun) it goes slightly below 0.5.
- Faster phones: a Dimensity 9200 class chip has 1.7 times the cycles and uses them for a larger inner
  picture.

### 5.2 Memory traffic, per frame

Moving memory heats a phone. Limit: **220 MB per frame** (13 GB per second). Calculated need: picture 95 MB
(32 bytes per inner pixel, 8 per output pixel), pages 80 MB, matter 15 MB, display and rest 20 MB. To be
measured at M1 and M3.

### 5.3 Processor, per frame (one fast core)

| Part | Budget |
| --- | --- |
| Input, tools, UI | 1.0 ms |
| Commands, world index, undo | 0.7 ms |
| Circuits | 0.5 ms |
| Session and network | 0.7 ms |
| Recording work for the GPU | 0.5 ms |
| Code of all mods | 1.0 ms per tick and 1.0 ms per frame |
| **Sum** | **5.4 ms**, beside the GPU's work, not before it |

### 5.4 Memory

| Pool | Budget |
| --- | --- |
| Pages, windows, block lists | 70 MB |
| Picture images, history, screen images | 75 MB |
| Matter (65,536 particles, grid), solids, edits, remembered light | 50 MB |
| Staging, pipelines, driver | 40 MB |
| World in memory (regions near players), undo, mods' data | 150 MB |
| Program, Goose lists really used, SDL | 120 MB |
| Mods | 64 MB |
| **Sum** | **about 570 MB**, limit 1 GB |

How big the world is does not appear here: far regions lie in the file.

### 5.5 Heat and battery

When nothing moves, the picture is finished after a second and only drawn again when something changes. 60
FPS is the upper limit unless the player chooses 90 or 120. After five minutes under load WS1's test page
must still show 60 FPS.

### 5.6 Network

| | Budget (calculated) |
| --- | --- |
| Guest, down: typical / worst | 8 / 16 KB/s |
| Guest, up | 3 KB/s |
| Host with 7 guests, up: typical / worst | 60 / 110 KB/s |
| Joining at 5 Mbit/s: small world / busy place | under 1 s / about 6 s, the rest of a huge world follows in the background |

---

## 6. How each requirement is achieved

| # | Requirement (from Philipi) | How Agon does it | Where | Owner, milestone |
| --- | --- | --- | --- | --- |
| 1 | **Unified matter**: one thing, one parameter set, any state to any state, air is matter | One recipe struct, one law, one matter step; at rest, moving as one piece, or awake | `ARCHITECTURE.md` §4 | WS4, M4 |
| 2 | **Heat** inside the same system | Temperature of every particle, cell and piece; conduction, radiation, melting, boiling, fire | `ARCHITECTURE.md` §4.5 | WS4, M4 |
| 3 | **Electricity and logic** | Wires are matter; parts are data; circuits are solved exactly on every device; they heat, push and light | `ARCHITECTURE.md` §4.6 | WS5, M5 |
| 4 | **True infinite distance**, not Trivox | Own page hierarchy on the GPU, endless levels, 64-bit cells | `ARCHITECTURE.md` §6 | WS3, M1 and M3 |
| 5 | **Path tracing on a phone**, reusing Specter, upscaling allowed, no generated frames | Spectral, one bounce for four pixels, remembered light, one filter, gathering with enlarging | `ARCHITECTURE.md` §7 | WS6, M3 |
| 6 | **60 FPS** on a phone with Vulkan 1.1 | Fixed work per frame everywhere, §5 | §5, `ARCHITECTURE.md` §7.3 | all; measured by WS1 |
| 7 | **Building** by touch with Blender's power and few UI elements; gyro only where better | Direct gestures, one pie, history ribbon, inspector; brush size follows the zoom | `UI_SPEC.md` | WS7, M1 to M6 |
| 8 | **Installable APK** in the root, versioned, all docs inside, docs updated with every change; screenshots newest first | `Agon-v<version>.apk`; `scripts/land.py` | §9; `ARCHITECTURE.md` §9 | WS1, M0 |
| 9 | **Exactly 8 workstreams** | One owner for every folder, contracts that compile | `WORKSTREAMS.md` | all |
| 10 | **Extraordinary engineering**: efficient, clean, no placeholders, real tests | §2.4; tests of the real shaders in every build | `ARCHITECTURE.md` §9.4 | all |
| 11 | **Mods that can change anything**, mod manager, tags, organising, modpacks | The base game is a mod; data, code, hooks and patches; compiled on the device | `MODDING.md` | WS2, M0 to M6 |
| 12 | **Multiplayer** between phone and PC | The host orders commands, every device calculates the same world | `MULTIPLAYER.md` | WS8, M0 to M6 |
| 13 | **Matter at any size and any complexity**, no limit a player can reach: a grain, a mountain, an ocean that keeps growing. **Solids are elastic and stiff, bend, crack, splinter and break**: snap, shatter, crumble, tear, tire. Same solver, rules and parameters as flow, heat and electricity; 60 FPS on a phone | Levels of cells for edits, matter, solids and saves; detail follows eye and action; one budget decides how finely; solids become blocks with bonds under load; far regions stay in the file | `ARCHITECTURE.md` §3.4, §4.7, §4.8 | WS4 sizes, WS5 solids, WS3 storage; prototypes M1, complete M4 |

---

## 7. What the player does (one paragraph)

The player lands in an endless landscape of soil, rock, water, air and light. One finger on matter sculpts
it, two fingers turn the view, a pie under the thumb picks tool and material. They build a furnace, fill it
with ore, heat it with a plasma torch and watch it melt. They zoom out until the brush is as big as a hill
and raise a mountain, dig a tunnel too close to the slope, and it comes down: large blocks first, then
stones, then dust. The river behind it rises and becomes a lake. They wire a switch and a lamp with a
fingertip. A friend nearby taps the world's name in the list and stands beside them a few seconds later,
helping to pour. The recipe for the glowing glass they found together becomes a mod with one tap, and next
week half their class has it in a modpack.

---

## 8. Milestones

Each milestone ends with updated docs, an APK in the root, screenshots in `images/` and a test run.

| M | Name | Content | Done when | APK |
| --- | --- | --- | --- | --- |
| **M0** | Contracts | WS1: contract commit, host, GPU layer, main loop, APK and PC build, exact self-test, first "Check this phone". WS8: commands and ticks for one player, replay, encrypted packets. WS2: data layer with hot reload; `agonc` on a phone and on Windows. | APK and PC build start and show a compute pattern; docs inside; tests run; one data mod and one code mod work; the self-test hash is equal on every GPU we could reach | `Agon-v0.0.3.apk` |
| **M1** | Solid world | WS3: exact edits on all levels, pages baked on the GPU, rays. WS6: first light. WS7: camera, UI toolkit, strokes with preview. WS8: saves, play on one Wi-Fi. WS1: start screen, world list. WS2: mods page. **WS4: the known scene on real GPUs, then two levels side by side. WS5: a beam of blocks that bends and snaps, as a prototype.** | an edited world at 60 FPS on phone and PC; replays exact; the two prototypes of requirement 13 give equal hashes and fit the budget, or this plan is changed | `Agon-v0.1.x` |
| **M2** | Build | WS7: all tools, brush from dust to mountain, selection, pieces, history, inspector, PC keys. WS3: folding, joining bricks, regions in the file. WS8: joining mid-game, roles, personal undo, player movement. WS5: loose pieces, contacts, joints. WS2: code mods, manager, packs. | a 3-minute building session on phone and PC, saved, killed, restored exactly; a friend joins in the middle; a statue of 10,000 strokes stays fast | `Agon-v0.2.x` |
| **M3** | Infinite world and light | WS3: unlimited travel, terrain styles. WS6: full spectral path tracer, remembered light, filter, gathering. WS2: shader mods. WS8: internet, far-apart players, reconnect. | Specter's known values reached; 60 FPS on the target phone; two players 1,000 km apart | `Agon-v0.3.x` |
| **M4** | Matter | WS4: all phases, heat, levels -4 to any size, rest and wake. WS5: bending, cracks, splinters, fatigue, what still holds, the ground breaks too. WS8: exact matter for all players. WS7: matter brushes. | ice, water, steam, plasma; cloth tears; glass shatters, wood splinters, a beam tires; **a mountainside falls into a lake, and one grain rolls down beside it, at 60 FPS on the phone, equal hashes on phone and PC** | `Agon-v0.4.x` |
| **M5** | Electricity and logic | WS5: circuits, parts, motors on joints. WS1: sound. WS8: world code for all, handing the host over. WS2: engine patches. | a gate, a lamp, a heater, a motor on a door, all built by touch, also as guest; a new part as a data mod | `Agon-v0.5.x` |
| **M6** | Polish and release | UI polish, onboarding, left hand, gamepad, mod editor, endurance, release build, mod API 1. | every requirement of §6 shown on phone and PC; 10 minutes at 60 FPS; 8 players for 30 minutes with a phone as host | `Agon-v1.0.x` |

---

## 9. Working conventions

### 9.1 Documentation

- Every feature starts with a short plan in `docs/plans/wsN-<feature>.md`. No code before it.
- `docs/status/wsN.md` holds the state of a workstream, `docs/STATUS.md` the state of the whole.
- The owner of a topic updates its document in the same change as the code. `scripts/check_docs.py` fails
  the build if a link, section number, version or contract block is wrong.
- Every APK holds all docs: `AI_READ_FIRST.md` in its root, everything else in `assets/docs/`.

### 9.2 Screenshots

PNG files in `images/`, made with `tools/screenshot.py`, which names them so that sorting by name puts the
newest first: `<minutes left until 2036-01-01 UTC, 7 digits>-<YYYYMMDD>-<HHMM>-<what-it-checks>.png`, for
example `4745520-20261223-1200-water-against-slope.png`. The tool adds the line on top of `images/INDEX.md`.
Look at every screenshot before claiming a result.

### 9.3 Versions and landing

- `version.txt` holds `major.minor.build`. It says `0.0.3`, the version of the first APK. Every later build
  first adds 1.
- The root holds exactly one APK, `Agon-v<version>.apk`, and the PC builds of the same version
  (`Agon-v<version>-windows-x64.zip`, `Agon-v<version>-linux-x64.tar.gz`). The APK is in Git, the PC builds
  are not.
- `scripts/land.py` is the only way into the common base `freebuff-base` (`WORKSTREAMS.md` §1).

---

## 10. Decisions and the defaults in use

None of these blocks the start. The default is what the plan uses now.

| # | Question | Default in use |
| --- | --- | --- |
| 1 | Name | **Agon** (decided). Package `com.brainiac.agon`, files `Agon-v<version>` |
| 2 | Slowest phone and PC that must hold 60 FPS | phones of 2023 and newer (Mali-G715 / Snapdragon 8 Gen 2 class); PC of GTX 1660 class |
| 3 | Where the meeting and relay server runs | nowhere; not needed before M3, asked again then. Nearby, hotspot and address work without it |
| 4 | How many players | designed and tested for 8, the protocol has room for 16 |
| 5 | Where the game is published | APK only. No work goes into stores |
| 6 | Signing key for releases | debug key |
| 7 | An online place for mods | none; mods travel as files and through multiplayer |
| 8 | Creative only for version 1.0 | yes |

---

## 11. Risks

| Risk | What we do |
| --- | --- |
| **Requirement 13 is new and untested.** Levels side by side, and stiff beams made of blocks in six short steps, exist only as a design. | WS4 and WS5 each build a small prototype first (M1), against textbook values and equal hashes. If a prototype fails, the design changes before anything is built on it. |
| **A clean picture from few rays** is Agon's own work; Specter relies on hardware we do not have. | WS6 builds filter and gathering early on recorded scenes. The knobs of `ARCHITECTURE.md` §7.3 trade detail for calm. |
| GPUs that do not calculate exactly alike | strict decimals and the exact pass, proven on a software GPU and four C++ builds; self-test at first start on every device; repair while playing |
| Cycle counts are Arm's static numbers; caches and heat are guesses | "Check this phone" in the first APK; every milestone is measured on Philipi's phone; one knob keeps 60 FPS |
| Goose is young | pinned version, contracts compiled in every build, a small C layer below |
| Compiling mods on a phone or on Windows behaves differently than here | WS2's first task on real devices; data mods and packs do not depend on it |
| Exactness gets lost by an innocent change | rules in `ARCHITECTURE.md` §11, build check, replays and network tests in every build |
| Eight chats in one repository | one owner per folder, compiled contracts, `scripts/land.py`; WS1 lands first |
| Size of the whole | the base layers come first, every milestone is a playable APK. If time gets short, comfort waits (gamepad, recording steps as a mod), never a requirement |
| Licences | `THIRD_PARTY.md`; TinyCC (LGPL) stays in its own library with its source offered |

---

## 12. Sources

- Specter v0.1.9: <https://github.com/worldshapergame/specter> · Goose: <https://github.com/aardappel/goose> ·
  Goose app on Android: <https://github.com/kaitk/draughts>
- Matter: position-based MPM, EA SEED 2024 <https://www.ea.com/seed/news/siggraph2024-pbmpm>, code
  <https://github.com/electronicarts/pbmpm>
- Exact results: <https://box2d.org/posts/2024/08/determinism/>; Vulkan's precision rules
  <https://docs.vulkan.org/spec/latest/appendices/spirvenv.html>
- Graphics chips: Arm's G715 counter guide <https://documentation-service.arm.com/static/6627b8db2f51dc4fe7263c2a>, Arm's
  shader core guide <https://support.arm.com/documentation/102203/0100/Valhall-shader-core>, notes on Mali
  <https://github.com/azhirnov/cpu-gpu-arch/blob/main/gpu/ARM-Mali-Valhall.md>, formats and limits in `GPU_FORMATS.md`
- SDF engine: Mike Turitzin, video `il-TXbn5iMA`; 80.lv "Custom Dynamic SDF-Based Game Engine" (2026-01-08)
- Multiplayer: <https://blog.voxagon.se/2026/03/13/teardown-multiplayer.html>;
  <https://wiki.factorio.com/Desynchronization>
- Mods: <https://wiki.factorio.com/Tutorial:Modding_tutorial/Gangsir>, <https://alt-f4.blog/ALTF4-26/>
- Android: code in memory <https://android.googlesource.com/platform/system/sepolicy>; programs in the library folder
  <https://github.com/agnostic-apollo/Android-Docs/blob/master/site/pages/en/projects/docs/apps/processes/app-data-file-execute-restrictions.md>;
  local network <https://developer.android.com/privacy-and-security/local-network-permission>
- Tests run for this plan: `docs/plans/ws4-solver-prototype.md`, `MODDING.md` §26, `MULTIPLAYER.md` §19.
