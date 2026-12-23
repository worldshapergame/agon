# Phone path test

Compiles mods the way the phone does (Goose text, to C, to machine code in memory) and tries to break the
game with bad ones. The plan it belongs to is
[ws2-data-layer-and-on-device-compile.md](../../../docs/plans/ws2-data-layer-and-on-device-compile.md).

This is a test of the method, written before the mod API was available. It is not the game's mod library, and
the functions its mods call (`game_say`, `game_heat`, `game_cells`) are not the real API.

```bash
export GOOSE_SRC=/path/to/goose-2026.6                  # the source tree
export GOOSE_BIN=/path/to/goose-v2026.6-linux-x64       # the Linux release
export NDK=/path/to/android-ndk-r27c                    # optional, with QEMU: the phone part
export QEMU=/path/to/qemu-aarch64-static
python3 tests/mods/phone_path/run.py --time
```

The first run builds the Goose compiler and takes about three minutes. Later runs take about 20 seconds.

| Needed | From | SHA-256 |
| --- | --- | --- |
| Goose v2026.6, Linux | `github.com/aardappel/goose/releases/download/v2026.6/goose-v2026.6-linux-x64.tar.gz` | `76a4b32b72f8af6e2dbe117a7bcb39318a95781c1f0292e27bc946a83702640b` |
| Goose v2026.6, source | `github.com/aardappel/goose/archive/refs/tags/v2026.6.tar.gz` | `310b99af2f80c3ec87417c8e3141dd89735492a56730366a0dee119d2910f0e9` |
| Android NDK r27c | `dl.google.com/android/repository/android-ndk-r27c-linux.zip` | |
| QEMU | Debian or Ubuntu package `qemu-user-static` | |

| Folder | What |
| --- | --- |
| `host/compiler.cpp` | The unchanged Goose compiler as a library. |
| `host/runtime.c` | The three changes to Goose's in-memory runtime that keep a bad mod from ending the game. |
| `host/host.c` | Runs the mods on a second thread and checks the results. |
| `game/` | A compiled Goose game that has the mods in its own process. |
| `mods/` | `quiet` and `api` behave. `bad_index`, `recurse`, `runaway` and `forever` do not. `numbers` compares phone and PC. |
