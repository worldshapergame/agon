# Plan: the matter sandbox (from 0.0.31 on)

Philipi wants one thing for now: an APK that opens straight into the unified matter system, so that they can play with it by hand and
see whether they like it. Everything else of Agon rests. This page says what is built, why it is built like this, and how it is measured.

## What it is

One tray, 1.5 m wide and 1.125 m deep, with real matter in it: water in a basin and a block of water that falls into it, a column of sand
that runs apart, a rubber block that jumps, a small fire of wood and embers. One finger works on it with the chosen material or tool.

- `src/main/sandbox.goose` is the root program: no worlds, no pages, no land, no light, no mods, no sound, no network. It has the same exports
  as `src/main/game.goose`, so `native/platform/main.c` drives both. `scripts/build_android.py` builds the sandbox; with `--game` the whole game.
- `src/sandbox/` is the package behind it: `scene` (tray, first scene, palette), `picture` (camera and drawing), `touch` (fingers and tools),
  `panel` (buttons), `record` (the first start), `sandbox` (order of a frame, pace).
- **The law is not touched.** The sandbox calls `matter::step` as the game does. Tools are the brushes and hands of `src/matter`. Materials are the ones
  of `mods/agon.base/matter`. `tests/sandbox/same_test.goose` compares the bits with those of the whole solver.
- **What is only paint:** four materials have a colour of their own in the sandbox (`picture_dress`), because their real one says nothing in a
  picture without light: water is bluer, rubber red instead of black, cold lava dark rock, smoke a lighter grey. They behave as always.

## What the finger does

| Where | What happens |
| --- | --- |
| Drag on the tray, or on something in it | The chosen material is poured or placed there. Water, sand, oil, lava, snow and other loose matter run as a stream; solid ones come as lumps, and those of one stroke are one body; cloth, rope and wire come as one piece for each touch |
| Drag beside the tray | Turns the view |
| Two fingers | Zoom, and move the view |
| Pause / Play, Step | Time stops, or goes on by one tick (1/60 s). While it stands still, it runs slowly for as long as a finger paints: matter cannot come without time |
| Reset, Clear | The first scene and the first view again; an empty tray |
| Float / Fall | Without weight, and with it again |
| Erase | Takes matter away |
| Grab | Holds a solid thing and throws it when the finger lets go; water, sand and smoke are pushed |
| Heat, Cool | Warms or cools what lies there, by the law: wood lights, water boils or freezes, metals melt |
| The dot | Three sizes of brush |
| Fire (a material) | Hot smoke of 1,700 K that also warms what it touches, so it lights what can burn. There is no honey among the materials of Agon; oil and lava are the thick liquids |

## Why it opens at once

| Cost at the start | What is done about it |
| --- | --- |
| Shaders of the picture (39 s in an earlier test APK) | There is no renderer. One vertex and one fragment shader draw everything of the scene, one pair the buttons. The finger has two tiny ones. |
| Shaders of the solver: 63, of which a scene like this uses 26 at once and 15 later | `Matter.lean`: the others are not made. The largest come first, on three threads. |
| Those 26 still take a phone some seconds, but only once: later they come from `cache/pipelines.bin` | During the very first start the screen shows a **recording of the same scene, calculated before by this same solver**. When the shaders are ready, the solver takes over from a state that was kept with the recording, in the middle of the motion. A thin bar shows how far the shaders are. A driver that needs longer than five seconds sees the last two of them again and again. At every later start nothing recorded is shown. The solver begins only after two pictures were handed over, so that nothing waits for it. |

The recording is `mods/agon.base/sandbox/beginning.bin`, made by `tools/sandbox/record.py`. It must be made anew when the solver, a material or the scene
changes; `tests/sandbox/record_test.py` checks that.

## How it is drawn

`shaders/sandbox/grain.vert` reads the solver's own buffers and draws one cube for each particle: three sides of it, each with one flat shade, in the
colour of the material. Hot matter shines by its temperature. A second draw with the same shader presses the cubes flat onto the floor as shadows.
Nothing is copied to the processor and back. For this the screen has a depth buffer of 16 bits, `gfx::deep_screen`; the game itself does not make one.

## How it stays smooth

- One tick at most in a picture. Nothing waits for the chip: if an older tick is not done, the picture is drawn without a new one.
- When pictures are late, time runs slower: fewer ticks in a second, never fewer than 12. The motion between two ticks is drawn on, so slow time
  still looks smooth. When all is well again, it speeds up again.
- The palette stops at 26,000 particles, or at 8,000 when time already runs at a third. "Full. Erase some." says so.
- The first scene has 3,400 particles, and up to about 5,000 while the fire smokes. How much smoke there is follows from how much wood burns at once: a first
  version with three times the wood went up to 9,100.
- If the first scene alone is too much for a phone, the next one begins with less of it (`cache/sandbox.txt`).

## What is measured, and where

See the section "Measured" at the end, and `docs/STATUS.md`. The virtual phone has no graphics chip, so its speed says nothing about a real one.

## Measured (2026-12-24)

**No real phone has run this program.** What is known about the Adreno 810 of Philipi's phone comes from *Check this phone* of 0.0.28.

| What | Where | Number |
| --- | --- | --- |
| A tick of this solver with about 4,000 particles | the real Adreno 810, 0.0.28 (`docs/status/ws4.md`) | **5.6 ms**; calculated for the solver as it is now: 4.4 to 4.8 ms |
| The first scene | counted | 3,391 particles at the start, 4,800 after 7 s, all awake. So 5 to 7 ms for a tick on that phone, **calculated**, of the 16.7 ms that a picture has |
| Shaders | counted | 4 of the sandbox itself, all tiny: the scene, the letters and boxes, two for the finger. 41 of the solver, 26 of them before it can begin |
| Making the 26, for an Adreno 810, one after the other on this PC with Mesa's compiler | PC | about 3.7 s. The phone uses three threads and another compiler: **not known** for it. The recording covers this time |
| From the tap to the first picture | virtual phone, first start, app data cleared | 1.8 to 2.1 s, of which 1.0 to 1.6 s are Android starting the program; 0.2 to 0.55 s are the sandbox |
| From the tap to the live solver | virtual phone | first start 4.2 s; later starts 2.7 s |
| A tick and a picture in software | PC, four threads of a processor | 35 to 45 ms and 19 to 30 ms with 3,400 to 4,800 particles; the virtual phone shows 10 to 20 pictures in a second. **This says nothing about a phone with a graphics chip** |
| Size of the APK | | 7.4 MB, 4.2 MB of it the recording |

**The first tick on a PC without its shader store takes 30 to 40 s.** That is the software driver, which translates shaders only when they first run. A driver for a real
chip does it when the shaders are made, behind the recording. It was seen once on the virtual phone and once on the PC, and never again after the store was filled.

### What was tried

| Test | What it shows |
| --- | --- |
| `tests/sandbox/same` | the sandbox's 41 shaders and all shaders of the solver give the same bits for this scene, after 30, 60 and 90 ticks |
| `tests/sandbox/paint` | each of the 25 materials is found in the strip, tapped and painted |
| `tests/sandbox/tools` | every button and every tool; a tap shorter than the chip's answer; painting in a pause and on a slow phone; the view |
| `tests/sandbox/full` | 26,140 particles without a fault, then "Clear" |
| `tests/sandbox/lost` | the driver gives up (pretended): the scene begins again by itself |
| `tests/sandbox/begin`, `record` | the solver takes over from the recording without a jump, also when the driver needs longer than it lasts; the recording fits the solver |
| `tests/sandbox/pace` | made-up phones: with 7 ms for a tick full speed; with 24 ms 60 pictures and time at half its speed; after a stall it comes back |
| By hand on the virtual phone (Android 16) | first and later starts, painting, grabbing and throwing, turning, pause, reset, home button and back; 110 random taps and swipes in a minute: no crash, no error |
| The APK for phones itself (ARM code), on the virtual phone with Android 11, which translates it | starts, plays the beginning, and the solver takes over |

### Not tested, and weak

- On a real phone: speed, warmth after minutes of play, the time of the very first start, and how the controls feel. The virtual phone cannot pinch by command; zoom with two
  fingers was tried only in the test without a window.
- A lot of matter (above about 10,000 particles) will make time run slower on that phone; that is meant, and shown as `time x0.7`.
- Smoke that has cooled stays above the fire as a cloud and thins out over seconds, as the law has it.
- A solid lump that falls onto the rim of the basin can lose a few bits.
- The program is upright only.
