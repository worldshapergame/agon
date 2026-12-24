# Plan: the matter sandbox (from 0.0.31 on)

Philipi wants one thing for now: an APK that opens straight into the unified matter system, so that they can play with it by hand and
see whether they like it. Everything else of Agon rests. This page says what is built, why it is built like this, and how it is measured.

## What it is

One tray, 1.5 m wide and 1.125 m deep, with real matter in it: water in a basin and a ball of water that falls into it, a round column of sand
that runs apart, a rubber ball that jumps, a small fire of wood and embers. One finger works on it with the chosen material or tool.

- `src/main/sandbox.goose` is the root program: no worlds, no pages, no land, no light, no mods, no sound, no network. It has the same exports
  as `src/main/game.goose`, so `native/platform/main.c` drives both. `scripts/build_android.py` builds the sandbox; with `--game` the whole game.
- `src/sandbox/` is the package behind it: `scene` (tray, first scene, palette), `picture` (camera and drawing), `touch` (fingers and tools),
  `panel` (buttons), `record` (the first start), `sandbox` (order of a frame, pace).
- **The law is not touched.** The sandbox calls `matter::step` as the game does. Tools are the brushes and hands of `src/matter`. Materials are the ones
  of `mods/agon.base/matter`. `tests/sandbox/same_test.goose` compares the bits with those of the whole solver.
- **What is only paint:** four materials have a colour of their own in the sandbox (`picture_dress`), because their real one says nothing in a
  picture without light: water is bluer, rubber red instead of black, cold lava dark rock, smoke a lighter grey. Molten ice looks like water, frozen water
  like ice, and the steam of both is white. They behave as always.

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
| Shaders of the picture (39 s in an earlier test APK) | There is no renderer. One vertex and one fragment shader draw everything of the scene, one pair the buttons; four tiny ones say how full the tray is (*How it is drawn*). The finger has two tiny ones. |
| Shaders of the solver: 63, of which a scene like this uses 26 at once and 15 later | `Matter.lean`: the others are not made. The largest come first, on three threads. |
| Those 26 still take a phone some seconds, but only once: later they come from `cache/pipelines.bin` | During the very first start the screen shows a **recording of the same scene, calculated before by this same solver**. When the shaders are ready, the solver takes over from a state that was kept with the recording, in the middle of the motion. A thin bar shows how far the shaders are. A driver that needs longer than five seconds sees the last two of them again and again. At every later start nothing recorded is shown. The solver begins only after two pictures were handed over, so that nothing waits for it. |

The recording is `mods/agon.base/sandbox/beginning.bin`, made by `tools/sandbox/record.py`. It must be made anew when the solver, a material or the scene
changes; `tests/sandbox/record_test.py` checks that.

## How it is drawn (from 0.0.32 on)

0.0.31 drew one cube for each particle. Philipi saw it at once: "it seems things are clearly made out of cubes". Now matter has a surface, and no
particle can be counted in it. No light, no sun, no shadows, no copy to the processor, no list built there.

1. **How full is the tray?** `shaders/sandbox/field.comp` gives the share of every particle to the eight cells around it (28 x 44 x 24 cells of 6.25 cm, made anew for every
   picture) and smooths that into a small 3D picture: how full a place is, and which way it gets fuller. Gas is counted apart, and so are heat and cracks.
2. **One square for each particle**, which faces the eye (`grain.vert`). Nobody sees what lies under the outermost layer or on the far side, so it is left out there: of
   26,000 particles some thousand are drawn.
3. **The square becomes a round blob, and many blobs one surface** (`grain.frag`). A drop alone is a round ball. Among others a blob is larger than its
   cell and looks up in the 3D picture where the common surface runs at this pixel. All blobs find the same place there, so nobody sees where one ends and the next begins.
4. **Shade without light:** what looks up is a little lighter than what looks sideways or down, and what lies in a fold is a little darker.
5. **A puddle is flat.** Where hardly any liquid lies above the floor, each particle is a flat round patch on it, all in one shade, and they run together. As blobs, a cup of
   water poured on the open floor looked like some hundred spilled beads.
6. **A second draw blends over it** (`gfx::graphics_soft`: hidden by what is nearer, hides nothing itself): smoke, steam and fire as soft clouds, the soft outline of matter, and a thin
   veil over glowing matter and white water. A cloud fades before it would touch matter, and is left out where enough of it lies in front.

What glows does so by the mean heat of its surroundings, and a lump that broke shows dark cracks by the mean damage there: a value of its own for every
particle would bring the balls back. Hot matter shines by its temperature. The screen has a depth buffer of 16 bits, `gfx::deep_screen`; the game itself does not make one.

**What was tried and thrown away:** plain round points (a heap of balls: you can count them); blobs with a feathered edge blended without order (what is far shines
through what is near); a veil for cracks (balls again).

## How it stays smooth

- One tick at most in a picture. Nothing waits for the chip: if an older tick is not done, the picture is drawn without a new one.
- When pictures are late, time runs slower: fewer ticks in a second, never fewer than 12. The motion between two ticks is drawn on, so slow time
  still looks smooth. When all is well again, it speeds up again.
- **Before** time slows down, the picture becomes plainer: no soft outline and no shade in folds. That saves half of the shaded pixels of matter; outlines are harder then, and that is all one sees. When the phone keeps up again for a while, the full picture comes back.
- The palette stops at 26,000 particles, or at 8,000 when time already runs at a third. "Full. Erase some." says so.
- The first scene has 3,400 particles, and up to about 5,300 while the fire smokes. How much smoke there is follows from how much wood burns at once: a first
  version with three times the wood went up to 9,100.
- If the first scene alone is too much for a phone, the next one begins with less of it (`cache/sandbox.txt`).

## What is measured, and where

See the section "Measured" at the end, and `docs/STATUS.md`. The virtual phone has no graphics chip, so its speed says nothing about a real one.

## Measured (2026-12-24)

**No real phone has run this program.** What is known about the Adreno 810 of Philipi's phone comes from *Check this phone* of 0.0.28.

| What | Where | Number |
| --- | --- | --- |
| A tick of this solver with about 4,000 particles | the real Adreno 810, 0.0.28 (`docs/status/ws4.md`) | **5.6 ms**; calculated for the solver as it is now: 4.4 to 4.8 ms |
| The first scene | counted | about 3,400 particles at the start, 4,900 after 7 s, 5,300 after 10 s, all awake. So 5 to 7 ms for a tick on that phone, **calculated**, of the 16.7 ms that a picture has |
| Shaded pixels of a picture, 1280 wide | counted (0.0.32) | first scene: matter 8.5 million in both draws together (cubes in 0.0.31: 23.7), clouds 2.5 to 4.5; a full tray 10 million (cubes: 24). The plainer picture for a slow phone: matter 4.1 million |
| Drawing them on an Adreno 810 | **calculated** from these pixels, the instructions that Mesa's compiler makes for that chip (about 220 for a pixel of matter) and the speed that the phone itself measured | about 2 ms for a picture |
| Shaders | counted | 8 of the sandbox itself: the scene, the letters and boxes, two for the finger, four for how full the tray is. 41 of the solver, 26 of them before it can begin |
| Making the 26, for an Adreno 810, one after the other on this PC with Mesa's compiler | PC | about 3.7 s. The phone uses three threads and another compiler: **not known** for it. The recording covers this time |
| From the tap to the first picture | virtual phone, first start, app data cleared, 0.0.32 | 1.6 to 2.6 s, of which 0.3 to 0.7 s are the sandbox and the rest Android starting the program; 5.1 s when the virtual phone itself had been switched on just before |
| From the tap to the live solver | virtual phone, 0.0.32 | first start 3.7 to 5.3 s (7.9 s just after the phone was switched on); later starts 3.9 to 4.5 s |
| A tick and a picture in software | PC, four threads of a processor | 35 to 45 ms and 19 to 30 ms with 3,400 to 4,800 particles; the virtual phone shows 7 to 18 pictures in a second. **This says nothing about a phone with a graphics chip** |
| Size of the APK | | about 7 MB, more than half of it the recording |

**The first tick on a PC without its shader store takes 30 to 40 s.** That is the software driver, which translates shaders only when they first run. A driver for a real
chip does it when the shaders are made, behind the recording. It was seen once on the virtual phone and once on the PC, and never again after the store was filled.

### What was tried

| Test | What it shows |
| --- | --- |
| `tests/sandbox/same` | the sandbox's 41 shaders and all shaders of the solver give the same bits for this scene, after 30, 60 and 90 ticks |
| `tests/sandbox/paint` | each of the 25 materials is found in the strip, tapped and painted |
| `tests/sandbox/tools` | every button and every tool; a tap shorter than the chip's answer; painting in a pause and on a slow phone; the view |
| `tests/sandbox/moves` | water poured into one corner of the basin becomes level (0.2 cells between the highest and the lowest of nine parts); sand is a heap of about 39 degrees (its angle of friction is 34); the middle of the rubber ball falls from 10.9 cells to 1.9 and comes up again to 3.4; a rubber lump flies on when the finger lets go; glass that falls 1.3 m is cracked in 73 % of its bits, granite in 50 %, wood that falls 0.8 m in none |
| `tests/sandbox/heats` | Heat melts a lump of ice, all of it, and it runs apart; Cool freezes 668 of 744 bits of water; Heat boils water away as steam; a lit lump of wood burns to embers, smoke and ash (after 14 s 51 of 168 bits are wood, 45 ash) |
| `tests/sandbox/full` | 26,140 particles without a fault, then "Clear" |
| `tests/sandbox/lost` | the driver gives up (pretended): the scene begins again by itself |
| `tests/sandbox/begin`, `record` | the solver takes over from the recording without a jump, also when the driver needs longer than it lasts; the recording fits the solver |
| `tests/sandbox/pace` | made-up phones: with 7 ms for a tick full speed; with 24 ms 60 pictures and time at half its speed; after a stall it comes back |
| By hand on the virtual phone (Android 16) | first and later starts, painting, grabbing and throwing, turning, pause, reset, home button and back; 110 random taps and swipes in a minute: no crash, no error |
| The APK for phones itself (ARM code), on the virtual phone with Android 11, which translates it | starts, plays the beginning, and the solver takes over |

The whole test run for 0.0.32 (172 tests, the whole game included): 170 passed. `mods/whole` and `mods/whole_together` failed beside other tests and passed alone. `mods/whole_phone` and
`mods/whole_phone_together`, which play the whole game on the virtual phone, failed, and they fail in the same way with the unchanged code of 0.0.31 on this computer.

### Not tested, and weak

- On a real phone: speed, warmth after minutes of play, the time of the very first start, and how the controls feel. The virtual phone cannot pinch by command; zoom with two
  fingers was tried only in the test without a window.
- A lot of matter (above about 10,000 particles) will make time run slower on that phone; that is meant, and shown as `time x0.7`.
- Smoke that has cooled stays above the fire as a cloud and thins out over seconds, as the law has it.
- A solid lump that falls onto the rim of the basin can lose a few bits.
- **A large lump of rubber that lies still begins to tremble and tears** (found with 0.0.32, the same law as in 0.0.31): the largest brush after about 10 s, a ball 10 bits wide after 6 s. Lumps
  of the small and the middle brush, a ball of 8 bits and a block of 8 x 8 x 8 lie still for 800 ticks, and so do large lumps of cork and wood. That is the solver, which this work was not to touch.
  The ball of the first scene is 8 bits wide for this reason, and `tests/sandbox/scene` checks that it stays whole. For WS4.
- Glass and granite crack and come apart in pieces, but the pieces of a small lump often stay leaning on each other: then only the dark cracks tell. Thrown hard, a large lump of ice runs apart over the tray.
- Where two liquids or oil and smoke mix, the border between them is ragged.

### What Agon's matter can do and this program does not reach

- The brush `Turn` (makes one matter of another), `Charge` (electric charge) and `Pull` (draws matter to a place) have no button. Charge moves nothing yet: the solver carries it, but no
  current, spark or magnet follows from it.
- Joints other than the hand (hinges, ropes tied to things), waves of a sea, and cells of other sizes than 6.25 cm belong to worlds.
- Everything on Philipi's list of 0.0.32 is reachable with what is there: nothing had to be added.
- The program is upright only.
