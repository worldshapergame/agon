# WS2 — Modding & Mod Manager ("Modsmith") — status and handover

Updated: 2026-12-23, 18:16 UTC. Saved in the middle of the piece "bridge".

## Start here

**Done and checked:** the data layer, compiling mods on the device, the library, packs and load order, search, and mods that arrive and
change while the game runs. Commands and numbers are in the table below.

**In the middle of:** the bridge between running mods and the game (`src/mods/turns.goose`, `bridge.goose`, `memory.goose`,
`tests/mods/bridge_test.py`). It is written and type-checks, but it is **not confirmed**. In its last complete run 4 of 7 checks passed (all 52
functions, actions of players, events, `State`). The fifth found a real mistake: a mod heard `on_stop` twice when it was turned off
while newer code was still compiling. That is fixed, but nothing was run since then. The checks for wrong names and for the six
examples have never shown a result.

**Next, in this order:**

1. `python3 tests/mods/bridge_test.py` until all 7 checks pass. The first run compiles the game: about 40 s, then about 8 s.
2. Then the older tests again, because `native/mod/mod.c` and `src/data/data.goose` changed with the bridge:
   `python3 scripts/test.py data mods`, `python3 tests/mods/unit_test.py`, the same with `windows` and with `android`, and alone
   `python3 scripts/test.py app`.
3. Move the bridge into the table below with its numbers, commit, push.
4. Measure what the bridge costs per tick and frame with 20 mods. `bridge_test.py --time` only compiles with `-O2`; it measures nothing yet.
5. `pages.goose` (manager, packs, settings), then `together.goose` (`sync`, `manifest`, `Shared` for guests), then
   `scripts/check_moddable.py` with JSON schemas and templates, then the whole game with real mods.

**To go on in another chat:** check out `freebuff/2bb7d87818c7409148ab1168`. Set `ZIG_GLOBAL_CACHE_DIR` to a folder of your own first, or
compiling fails with a permission error. `freebuff git push` needs a GitHub repository connected to the chat. This chat has none, so it
pushed through the connected GitHub account, which takes at most about 49,000 characters per file.

- **State:** running. Branch `freebuff/2bb7d87818c7409148ab1168`
- **Plans:** `docs/plans/ws2-data-layer-and-on-device-compile.md`, `docs/plans/ws2-manager-packs-and-bridge.md`

## Done, and checked by a run

| Piece | Command that checks it | Last result |
| --- | --- | --- |
| Data layer `src/data/`: JSON with comments, units, formulas, merging, conflicts, saving | `python3 scripts/test.py data` | 3 tests passed, 21 s. 200 materials with 20 mods: read 6.8 ms, table 6.6 ms |
| Mods compile on the device: `native/mod/`, `mods/sdk/agon.goose` | `python3 tests/mods/unit_test.py` | 8 of 8, 3.7 s. 20 mods: `agonc` 188 ms, TinyCC and start 19 ms, one frame 0.045 ms |
| The same as Windows code (Wine) | `python3 tests/mods/unit_test.py windows` | 10 of 10. Recursion without end stopped after 5 to 15 ms, about 157,000 calls deep; stack 16 MB, 64 KB kept free |
| The same as arm64 Android code (emulated processor) | `QEMU=<path>/qemu-aarch64-static python3 tests/mods/unit_test.py android` | 10 of 10, about a minute |
| What is on the device, `src/mods/library.goose`: installed mods with automatic tags, copies, sharing, importing, bin, versions | `python3 scripts/test.py mods/library` | passed, 32 s (almost all of it compiling). 229 mods: reading them 6.0 ms, hashes of all their files 10.8 ms |
| Packs and load order, `src/mods/packs.goose`, `order.goose`: turning on with needs, circles, clashes, moving, sorting, settings and conflict choices that reach the data, two versions of one mod, update with undo, a pack as one file, labels | `python3 scripts/test.py mods/packs` | passed. A pack taken to a second device gives the same order and the same world hash. 200 mods (fast compile without optimising): load order 5 ms, the whole start 31 to 45 ms |
| Finding mods, `src/mods/search.goose`: every filter with its opposite, sorting, chips | `python3 scripts/test.py mods/search` | passed. A search among 519 mods: 2.3 ms |
| Mods arrive, change and break while the game runs, `src/mods/code.goose`, `live.goose`: compiling in the background with a cache, a saved file takes effect, a mistake is told and the last good version keeps running, a mod with a fault is left out, a start without mods after a crash | `python3 scripts/test.py mods/live` | passed, 27.8 s. A data mod is on after 1.1 ms, a saved data file after 301 ms; new code after 256 ms, a saved code file after 552 ms, a mistake told after 566 ms; the next start takes the C text from the cache: 2.2 ms |
| The whole game still starts, now with the real `mods::boot` and `mods::poll` | `python3 scripts/test.py app` (alone: see below) | passed, 23 s; without my change 28 s |
| Contracts | `python3 scripts/contracts.py check` | passed: 8 packages, 10 stand-ins |

`python3 scripts/test.py data mods` runs the contracts and all of these tests together: under a minute.

`scripts/test.py app` failed once ("the window stays empty after it was hidden") while two other heavy tests ran on the same four
processors, and passed alone, with and without my change. It waits a fixed 1.5 s for the window. Run it alone.

Sizes: `libagonc.so` 4,089,512 bytes, `libagonmod.so` (arm64) 512,368, `agonc.exe` 4,146,688, `agonmod.dll` 610,304.

The first run builds the Goose compiler and TinyCC and takes one to two minutes.

## Half done

- The bridge, see above. In the test it runs with doubles for the packages that do not exist yet (`tests/mods/doubles.py`). The game itself
  does not call it before WS1 builds `native/mod` in (request 1).
- `src/mods/mods.goose`: `boot` and `poll` are real. `frame` (pages), `sync` and `manifest` (playing together) are still empty.
- `Shared` reaches the screens of the host, not yet those of guests.

## Not built

Shader hooks, engine patches, the editor. `agonc shader` and `agonc patch` answer with one sentence.

## Never checked

A real phone, a real Android system, a real Windows PC.

## Requests to other workstreams

1. **WS1, build:** add `mod` to `FOLDERS` in `scripts/program.py` (only `mod.c`), define `AGON_MODS`, and pack `agonc` and
   `libagonmod` / `agonmod.dll` with `native/mod/build.py` (`agonc(system)`, `library(system)`). Build them in the preparation of
   `scripts/test.py`: the first time takes longer than a test may. Pin the Goose source, later glslang. Publish
   `agonmod-source-v<version>.zip` (`build.py source <file.zip>`), because TinyCC is LGPL.
2. **WS1, checker:** `scripts/contracts.py` stops at `'"'`, `\"`, `//` inside a text, and brackets as characters.
3. **WS1, tools:** the shared zig cache belongs to its first user; other chats need their own. No SDL for Windows is pinned.
4. **WS4, WS5, WS8:** `sin`, `cos`, `tan`, `atan2`, `cbrt`, `tanh`, and on Windows also `exp` and `pow`, give other bits on other
   systems. What every device calculates by itself needs `core::exact_…`.
5. **WS6, WS7:** a colour is a `u32` `0xAARRGGBB`; without alpha it counts as opaque.
6. **WS7:** `sends` of a page holds `<mod>:<name>`. A function of `mods` will take it; it is not defined yet.
7. **WS8, WS1:** mods must hear before a world closes (`on_stop`). `mod_detach` only runs at the end of the app.
8. **Everyone:** `const for` may make 100,000 nodes in the whole game.
9. **WS4:** units the bridge sends in `matter::Brush`, because the contract names none: `heat` 1/256 K, `charge` millivolts, `move`
   1/2^24 cell of its level per step, `amount` 65536 for all of it.
10. **WS5:** lasting effects are parts of the kinds `effect_heat`, `effect_wind`, `effect_pull`, `effect_spring`, `effect_drain` with the knobs
    `radius`, `kelvin_per_second`, `speed`, `strength`, `material`, `litres_per_second`, `kelvin`. They are missing in `parts/`.
11. **WS8:** the bridge reads `Person.look` as 1/32768 of half a turn, first sideways, then up. Please confirm.
12. **Whoever owns them:** `docs/STATUS.md` and `README.md` still say that implementation has not started.
