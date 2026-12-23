# WS2 — Modding & Mod Manager ("Modsmith") — status and handover

Updated: 2026-12-23, after the piece "mods as Windows code". Updated after every piece.

- **State:** running. Branch `freebuff/2bb7d87818c7409148ab1168`
- **Plans:** `docs/plans/ws2-data-layer-and-on-device-compile.md`, `docs/plans/ws2-manager-packs-and-bridge.md`

## Done, and checked by a run

| Piece | Command that checks it | Last result |
| --- | --- | --- |
| Data layer `src/data/`: JSON with comments, units, formulas, merging, conflicts, saving | `python3 scripts/test.py data` | 3 tests passed, 21 s. 200 materials with 20 mods: read 6.8 ms, table 6.6 ms |
| Mods compile on the device: `native/mod/`, `mods/sdk/agon.goose` | `python3 tests/mods/unit_test.py` | 8 of 8, 3.7 s. 20 mods: `agonc` 188 ms, TinyCC and start 19 ms, one frame 0.045 ms |
| The same as Windows code (Wine) | `python3 tests/mods/unit_test.py windows` | 10 of 10, 11.4 s. Recursion without end stopped after 5 to 15 ms, about 157,000 calls deep; stack 16 MB, 64 KB kept free |
| The same as arm64 Android code (emulated processor) | `QEMU=<path>/qemu-aarch64-static python3 tests/mods/unit_test.py android` | 10 of 10, 58.6 s |
| Contracts | `python3 scripts/contracts.py check` | passed before `src/mods/library.goose` existed |

Sizes: `libagonc.so` 4,089,512 bytes, `libagonmod.so` (arm64) 512,368, `agonc.exe` 4,146,688, `agonmod.dll` 610,304.

The first run builds the Goose compiler and TinyCC and takes one to two minutes.

## Half done

- `src/mods/library.goose` (installed mods, store, import, export, bin): written, **never compiled**.
- `src/mods/mods.goose`: only the block of the contract with neutral bodies.

## Next, each about an hour

1. `library.goose` compiled, with `tests/mods/library_test.goose`
2. `order.goose` and `packs.goose` with a test
3. `search.goose` with a test
4. `code.goose`, `memory.goose`, `bridge.goose` with the 52 `mx_*` and `tests/mods/bridge_test.py`
5. `pages.goose` (manager, packs, settings) with `tests/mods/pages_test.py`
6. `together.goose` (`sync`, `manifest`)
7. `scripts/check_moddable.py`, JSON schemas, templates
8. The whole game with real mods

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
9. **Whoever owns them:** `docs/STATUS.md` and `README.md` still say that implementation has not started.
