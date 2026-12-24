# WS1 plan: contracts, boot, GPU layer, first APK (milestone M0)

Owner: WS1 (Shipwright). Written before the code, 2026-12-23. The design is `docs/ARCHITECTURE.md`; this file
only says how WS1 builds its part, in which order, and how each piece is checked.

## 1. What this delivers

1. **Interfaces** every other chat compiles against: `core`, `host`, `gfx`, `app`, `audio`, `main`,
   `native/abi.h`, `native/vk/vk.h`, `shaders/common/`. The whole program type-checks from the first commit.
2. **Toolchain** pinned in `tools/pins.json`, one command to get it.
3. **Boot**: a window on Windows and Linux, an activity on Android, a clean end on all three.
4. **GPU layer**: Vulkan 1.1 with the required features of `ARCHITECTURE.md` §5.1, swapchain, frame loop.
5. **The exact pass**, and the page **Check this phone** with the known solver scene.
6. **The ship**: `Agon-v0.0.3.apk` in the root with all docs inside, PC builds beside it.

## 2. Contracts: one source, no copies

`ARCHITECTURE.md` §10 says each owner copies the block of their package into the named file. WS1 does not
write into the folders of others. So that everything compiles before all owners have started:

- `scripts/contracts.py` reads the Goose blocks of `ARCHITECTURE.md`. For a package without an entry file
  it makes a **stand-in** in `build/tree/src/<package>/`: the block with bodies that return neutral values.
  Packages that exist are copied there as they are. All checks and builds use this tree.
- `python3 scripts/contracts.py start <package>` writes that same text into `src/<package>/` for the owner to
  begin with. It never overwrites a file.
- `python3 scripts/contracts.py check` type-checks the whole program and every stand-in, and compares every real
  package with its block: a declaration that is missing or differs fails.

When every package exists, the tree equals `src/` and the stand-ins are gone by themselves.

Interface: `check`, `start <package>`, `tree` (makes `build/tree`), and the same as functions for the other
scripts.

## 3. The boundary to C

`native/abi.h` describes every symbol that WS1's Goose code declares as `extern fn`. Rules:

- Names begin with their package: `core_…`, `host_…`, `gfx_…`, `audio_…`. WS8 (`net_…`) and WS2 (`mod_…`)
  keep theirs in `native/net/net.h` and `native/mod/mod.h`; `abi.h` includes them when they exist.
- Three shapes cross: numbers, flat structs by reference, and byte lists. `Bytes` is a read-only slice, `Out`
  a growable list that C appends to with `out_add`. Layouts are those of the pinned Goose (spec §7.10); a
  test in `tests/host` sends every struct both ways.
- An event crosses as one flat `RawEvent`, and `host.goose` turns it into `host::Event`. So C never needs to
  know how Goose lays out an enum.
- C keeps no Goose memory after a call returns.

## 4. GPU layer

Files as in `ARCHITECTURE.md` §5.1. Decisions that are not written there:

| Question | Decision | Why |
| --- | --- | --- |
| How is Vulkan found? | loaded while running, on every platform | a missing driver gives a readable text instead of a program that does not start |
| Copies and barriers | `write_buffer`, `write_texture` and `read_later` put the barrier they need themselves; between two shaders the caller says `barrier()` | a forgotten barrier after a copy is the most common mistake |
| When are pipelines ready? | one compiler thread makes all of them; the first `run` of one waits for it | one way for engine and mods, and a fast start |
| Descriptor sets | made from the SPIR-V, kept per pipeline, a new one only when a number points to something else | nothing to do in a normal frame |
| Turned displays | `shaders/common/screen.glsl` turns the last pass; number 64 of `bindings.glsl` is a small buffer of `gfx` with the turn and the size | the phone needs no extra copy; screen shaders stay simple |
| Nobody draws the screen | `frame_end` clears it | never garbage on the screen |

### A driver that gives up (`ARCHITECTURE.md` §5.1: "a lost device is made again")

Drivers hang, get updated, or a graphics card is pulled. Vulkan then says "device lost", and everything on the chip is gone.

1. **`gfx_frame_begin` makes the device again.** Surface, swap chain, memory, pipelines, all of it (`device_gone` and
   `device_again` in `vk_device.c`). The handles keep their meaning: same sizes, same shaders, same numbers. So no package
   has to notice.
2. **What only the processor wrote is still there.** `gfx` keeps a copy of what `write_buffer` and `write_texture` brought, as
   long as no shader writes to that thing and it has at most 16 MB: fonts, tables, recipes. That a shader writes is read from
   its SPIR-V: a buffer without `readonly`, an image.
3. **What shaders calculated is empty.** `gfx::renewals()` counts. When it grows, the root program calls `reload` of every
   package, which makes such things again, and opens the world from its last exact state. Old tickets of `read_later` never
   come; their numbers are not used again.
4. **Not endlessly.** If the device cannot be opened within five seconds, or is lost six times in a minute, Agon says so and
   ends.

Test: `tests/gfx/lost_test.goose` pretends the loss (`AGON_LOSE`), again and again: contents, order and hashes afterwards, no
memory that grows, Vulkan's checker silent. Pretended means: the driver is healthy. What a really broken driver does can
only be seen on a device where it happens.

## 5. Order of work

| Step | Result | Checked by |
| --- | --- | --- |
| 1 | interfaces, stand-ins, `contracts.py`, landed in `freebuff-base` | `goose check` of the whole program |
| 2 | `core` with real bodies, `native/exact/`, `exact.glsl` | `tests/core/*_test.goose`; the exact pass on the solver listing gives its known hashes |
| 3 | `native/platform/`, `host` | window opened, screenshot read; storage, zip and png tests |
| 4 | `native/vk/`, `gfx` headless and with a window | `tests/gfx/*_test.goose` on lavapipe, with the validation layer: no message |
| 5 | `build_shaders.py`, `build_pc.py`, `build_android.py`, `test.py`, `check_docs.py`, `land.py` | the packages themselves; an APK that installs and starts |
| 6 | Check this phone, first version | hashes equal to `docs/plans/ws4-solver-prototype.md` |
| 7 | shell and sound, first version | screenshots, tests of the mixer |

## 6. What can be checked here, and what not

The build machine is Linux without a graphics chip. So: Linux builds run for real on a software Vulkan driver;
the Windows build runs in Wine, which is not Windows; the APK runs in an Android emulator, which is not a
phone. Speed on a phone, real drivers, touch and heat need Philipi's phone and the page **Check this phone**.
Each report says which of these was used.

## 7. Docs that change with this

`ARCHITECTURE.md` only where WS1 owns the text and the code adds something (§5.1, §5.2, §8, §9), `docs/STATUS.md`,
`docs/status/ws1.md`, `THIRD_PARTY.md`, `README.md` (stage and build commands).
