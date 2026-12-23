# WS1 plan: the page Check this phone, first version (milestone M0)

Owner: WS1. Written before the code, 2026-12-23. Design: `docs/ARCHITECTURE.md` §9.4, §11 rule 9.

## 1. What it does

Philipi's phone is the only test device, so the game brings its own test page. One tap runs all tests in about a minute.
At the end stands a short report with a *Share* button. The first APK already has it, and until the start screen exists it
is what the player sees first: the solver scene with 25,536 particles, moving, and one large button.

| Step | What runs | Passed when |
| --- | --- | --- |
| Exact numbers | `gfx::check_exact`: 262,144 numbers on the graphics chip and the processor | no bit differs |
| Order of work | `gfx::check_order`: 20 calculations, copies in between, an indirect run | every number is right |
| Image formats | `gfx::check_formats`: all 9, flat and deep | all are there and right |
| Files | a folder is written, packed, unpacked, read and removed | the same bytes come back |
| Same world | the scene of `ws4-solver-prototype.md`, 180 ticks, one per picture, visible; in the first 60 the three ways to calculate it take turns (`ws1-speed.md`) | the hashes at ticks 1, 2, 10, 25, 60 and 180 are the known ones |
| Same matter | the three reference scenes of `src/matter/scenes.goose` (WS4) with the solver of the game, 40 ticks each, two in one picture, the results fetched up to four ticks later as in the game | all three hashes are those of `matter::check_known` |
| Full speed | each way and the first arrangement for a second, from the same moment; then the fastest for 20 seconds, as fast as the chip can; 4 when it is more than ten times too slow | at the end, when the chip is warm, a tick takes at most 3.8 ms |
| Water, fire, solids | WS4's scene with everything at once, about 4,000 particles; 8 ticks to get ready, then 64, eight in one picture; the chip's own time | a tick takes at most 1.5 ms (`ARCHITECTURE.md` §12) |
| Memory | a shader copies 32 MB again and again for 2 seconds | at least 13 GB per second |
| (only in the report) | for five seconds the chip does five kinds of plain work: exact products and sums, the same without exactness, sums in the shared memory of a group, reading 16 bytes here and there, one place after the other (`rate.glsl`) | says what is dear on this chip |
| Pictures | how long each picture took while the world test ran with the fastest way, also as bars | half of them at most 17.5 ms, 99 of 100 at most 26.7 ms |

Every test ends in one of three colours, and in words: green (ok), orange (right, but the game would stutter: "61.7 ms,
should be 3.8"), red (wrong). *Exact numbers* is orange too when they are right today but the driver does not promise
it (`gfx::is_exact()`, `ARCHITECTURE.md` §5.1): such a device plays alone. One sentence above the rows says what it all means.
The goals come from `docs/PLAN.md` §5:
matter has 1.5 ms for 60,000 steps of a particle, and a tick of this scene has 25,536 particles and six steps, 2.55 times
as many; the memory traffic is limited to 13 GB per second.

*Exact numbers* or *Same world* wrong means that this device cannot play with others: a stop sign for WS1 and WS4.
Names, driver, memory, screen and refresh rate of the device stand at the top of the page and of the report.

## 2. Where it lives

- `src/gfx/check.goose`: the tests of the chip, and simple letters and boxes. They also run in the cloud.
- `src/main/check.goose`: the page. It lies beside the root program because `app` may not use `gfx` (§1).
- `src/main/game.goose` shows the page instead of the world while it is open.

```goose
// src/main/check.goose
fn open()                                          // shows the page
fn is_open() -> bool
fn events(events: const host::Event[:]) -> bool    // taps and keys; true: the player leaves
fn frame(dt: f32)                                  // one step of the tests and the picture; between frame_begin and frame_end
fn close()
fn report(out: u8[>..]&)                           // the text that Share sends
```

When WS7's toolkit exists, the button moves to settings → About, and the page is drawn with `ui`.

## 3. Rules

- One short piece of work per picture, so that the page never freezes. Only the three short tests of the chip wait for it.
- Tapping again while it runs stops it. The back button leaves.
- On a display with less than 2 pixels per point the letters are larger and stand on whole pixels, and the scene has the
  full size of the window. On a phone the scene has half the size. Each of its pixels is the mean of four dots, so its
  edges are smooth.
- The report is plain text, `check.txt` in Agon's folder: the same lines as on the screen. It also goes into the log, for
  whoever watches a phone through a cable. It holds the name of the device and of the graphics chip and nothing about the
  player. It leaves the phone only when the player shares it.

## 4. Verification

- `tests/app/check_test.py`: starts the Linux program in a real window (Xvfb, lavapipe, Vulkan's checker on), presses the
  button like a player, waits for the report, compares every result, and keeps the screenshots.
- The same page in the Windows program under Wine and in the APK in the Android emulator.
- Screenshots upright, wide and on a small window, looked at: nothing cut off, nothing on top of each other.
- What only the phone can show: speed, heat, real drivers.
