# WS1 plan: the page Check this phone, first version (milestone M0)

Owner: WS1. Written before the code, 2026-12-23. Design: `docs/ARCHITECTURE.md` §9.4, §11.9.

## 1. What it does

Philipi's phone is the only test device, so the game brings its own test page. One tap runs all tests in about a minute.
At the end stands a short report with a *Share* button. The first APK already has it, and until the start screen exists it
is what the player sees first: the solver scene with 25,536 particles, moving, and one large button.

| Step | What runs | Passed when |
| --- | --- | --- |
| Device | names, driver, memory, screen, refresh rate, exact or not | nothing required is missing |
| Exact numbers | `gfx::check_exact`: 262,144 numbers on the graphics chip and the processor | no bit differs |
| Order of work | `gfx::check_order`: 20 calculations, copies in between, an indirect run | every number is right |
| Image formats | `gfx::check_formats`: all 9, flat and deep | all are there and right |
| Files | a folder is written, packed, unpacked, read and removed | the same bytes come back |
| Same world | the scene of `ws4-solver-prototype.md`, 180 ticks, one per picture, visible | the hashes at ticks 1, 2, 10, 25, 60 and 180 are the known ones |
| Full speed | the scene goes on for 20 seconds, as fast as the chip can | a number: time per tick, at the start and at the end (heat) |
| Memory | a shader copies 32 MB again and again for 2 seconds | a number: gigabytes per second |
| Pictures | how long each picture took while the world test ran | numbers and a curve |

*Exact numbers* or *Same world* wrong means that this device cannot play with others: a stop sign for WS1 and WS4.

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
- The report is plain text, `check.txt` in Agon's folder: the same lines as on the screen. It holds the name of the device
  and of the graphics chip and nothing about the player. It leaves the phone only when the player shares it.

## 4. Verification

- `tests/app/check_test.py`: starts the Linux program in a real window (Xvfb, lavapipe, Vulkan's checker on), presses the
  button like a player, waits for the report, compares every result, and keeps the screenshots.
- The same page in the Windows program under Wine and in the APK in the Android emulator.
- Screenshots upright, wide and on a small window, looked at: nothing cut off, nothing on top of each other.
- What only the phone can show: speed, heat, real drivers.
