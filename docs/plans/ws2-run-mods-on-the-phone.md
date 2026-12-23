# WS2 plan 1: compile and run mods on the phone, and never let one break the game

Workstream WS2, Modding & Mod Manager. Written 2026-12-23. Version 0.0.3.

## 0. Read this first: this plan was written without the design docs

The workspace this plan was written in did not contain them. `freebuff-base` had no files there and commit
`3bf2351` did not exist. So this plan contains only two things:

- what the launch message asks of WS2,
- facts from real runs of the pinned compiler, Goose v2026.6.

It does not repeat or guess the 52 functions of the mod API, or any package interface. Before any code is
written, compare this file with `docs/ARCHITECTURE.md`, `docs/plans/contract-mod-api-v1.md` and
`docs/plans/ws2-data-layer-and-on-device-compile.md`. **Where they differ, they win**, and this file is
corrected.

## 1. What it does

- A mod's behaviour is plain Goose text. The game compiles it on the device, in memory, and runs it at once.
  Nothing to install, no internet, no files to build.
- Phone and PC use the same path, so a mod that works on one works on the other.
- A changed mod is compiled again and swapped alone, while the game and the other mods keep running.
- A mod that fails is switched off by itself. The player sees which mod, which file, which line and why.
  The game and all other mods go on.

## 2. What real runs showed

"PC" is Linux x86-64. "Phone code" is the same program built for Android arm64 with NDK r27c, run in an
emulator (QEMU). Stand-in mods were used, because the six example mods were not available.
Repeat it with one command: [tests/mods/phone_path](../../tests/mods/phone_path/README.md). Rows marked (once)
were measured by hand and are not part of that test.

| Question | Answer |
| --- | --- |
| Does the pinned compiler build for Android? | Yes, unchanged. Goose and its bundled TinyCC become one library of 5.9 MB (arm64, stripped). |
| Does the whole path work as phone code? | Yes: Goose text, to C, to arm64 machine code in memory, to running. Also with 16 KB memory pages, which newer phones use. |
| How long does one mod take to load? | PC: 3 ms for the smallest, 19 to 28 ms for one full of generic maths, 41 ms for a 314-line program (once). **On a phone: not measured.** |
| How long do 20 small mods take? | PC: about 90 ms as 20 separate programs, 17 ms as one program (once). |
| What does one call into a mod cost? | PC: 0.2 to 0.5 µs, or 1.5 to 2.8 µs with a time limit. |
| How much memory does a mod take? | PC: about 0.1 MB each, plus what it stores. 50 reloads of one mod leave nothing behind, on PC and as phone code. |
| How fast is mod code? | About 2.5 times slower than optimized code in one whole-number loop (251 ms against 99 ms, once). TinyCC does not optimize. |
| Can several mods be live at once? | Not as Goose ships: it stops with "a program is already started in this process". Yes with our change (§3.3). 20 mods, 100 rounds, 0 wrong. |
| Can a mod call the game's Goose code? | **No.** Goose stops the program: "called by C that Goose code called, before it returned". The API needs another way in (§3.4). |
| Does a crash in a mod stop the game? | Reading outside a list: no. Endless recursion or endless memory: **yes, as Goose ships**, it ends the whole process. No with our change. |
| Does a compiled Goose game survive bad mods in its own process? | Yes. 200 ticks with one good and four bad mods. The game's own 200,000 numbers stayed right. |
| Do phone and PC calculate the same? | Whole numbers, `+ - * /`, `sqrt`, `floor`, `round`: same. **`sin`, `cos`, `tan`, `atan2`, `cbrt`, `tanh`: different.** `exp`, `log`, `pow`: same here, but nothing guarantees it. |

## 3. How it is built

All of this lives in `native/mod` and `src/mods`.

### 3.1 Front end: Goose text to C

The pinned compiler, built as a library, with its `main` renamed. No line of it is changed, so a new Goose
version is a new download, not a merge.

### 3.2 Back end: C to machine code in memory

TinyCC, which Goose already bundles. It writes no program file, which matters because Android does not let
an app start programs from its own storage.

### 3.3 Runtime: three changes, made from outside

Goose's runtime source is included in our file and adjusted there, not edited:

1. **Several mods live.** The runtime's per-program state is about 100 bytes. It is swapped before and after
   each call into a mod.
2. **Out of memory or call depth ends the mod's call**, not the process.
3. **A time limit per call.** It counts the CPU time of the mod's own thread. The first version used a normal
   timer. It crashed when mods ran on a second thread, as they do in an Android game, because the signal went
   to the wrong thread.

### 3.4 The door between game and mod

- Game to mod: a call to the mod's exported functions.
- Mod to game: C functions only. A read looks at memory the game lends for the length of that call. A change
  is added to the mod's change list.
- The game applies the change list after the mod has returned normally. A mod that is stopped halfway has
  changed nothing.

### 3.5 Choices, and why

| Choice | Why | Price |
| --- | --- | --- |
| One program per mod, not all mods in one | A bad mod is switched off, and a changed mod reloaded, without touching the others. | About 4 ms more per mod to load on PC. |
| Memory limit of 16 MB per growing list | With Goose's default of 2 GB, a runaway mod would fill a phone's memory before anything stopped it. | A mod that needs more must be able to say so. How is for the docs to settle. |
| Our own copy of `sin`, `cos` and the rest, given to mods under the same names | Mod authors can use all maths and multiplayer worlds stay equal. | A small maths library in `native/mod`, checked on every platform. |
| No cache of compiled mods | Loading is fast enough that a cache would only add a way to run old code. | Check again once a phone has been measured. |

### 3.6 Multiplayer

A slow phone reaches a time limit that a fast PC does not. So a device must never decide alone to switch a
mod off. The host decides, and tells everyone from which tick the mod is off. How this is sent must come from
`docs/MULTIPLAYER.md`.

## 4. Interfaces

None are written here, on purpose. Each is copied word for word when the docs are available:

| Needed | From |
| --- | --- |
| The 52 functions, and which ones read and which ones change the world | `docs/plans/contract-mod-api-v1.md` |
| The C functions of `native/mod`, and what `src/mods` and `src/data` offer the other packages | `docs/ARCHITECTURE.md` |
| When in a tick mods run, and how many milliseconds they get together | `docs/ARCHITECTURE.md`, `docs/PLAN.md` |
| How a mod switched off by the host reaches every player | `docs/MULTIPLAYER.md` |

One thing to check first: every API function that returns something must be answerable from lent memory,
without running the game's Goose code (§2, §3.4).

## 5. How it is verified

| Test | Passes when | State |
| --- | --- | --- |
| Good and bad stand-in mods, PC and phone code | All good mods stay right after each bad one is stopped | Runs now |
| A compiled Goose game with mods in its process | The game's own data is right at the end | Runs now, PC only |
| Same numbers on PC and phone code | Every function a mod may use gives the same bits | Runs now for whole numbers, `+ - * /`, `sqrt`, `floor`, `round`. The others are shown, and must match once our maths library exists |
| 50 reloads of one mod | Memory does not grow | Runs now |
| The six example mods through the same path | Each compiles, runs and does what its description says | Waits for the docs |
| The mod SDK against the contract | Exactly the 52 functions, same names and types | Waits for the docs |
| `scripts/check_moddable.py` | Reports no problems | Waits for the docs |
| The same on a real phone | All of the above, plus load times | Needs an APK and a phone |

## 6. Not verified yet

- **A real phone.** Android must allow machine code made in memory. It does for browsers and other apps that
  compile while running, but only a phone can prove it for this app. This is the first thing to test when an
  APK exists.
- **Windows.** Stopping a mod uses Linux and Android signals. Windows needs its own version.
- **Loading on a second thread** while the game runs, so a reload does not cause a stutter.
- **Mods with shaders.** Not looked at here.

License: TinyCC is LGPL 2.1 and Goose is Apache 2.0. Both need an entry in `THIRD_PARTY.md` if they are not
there yet. TinyCC must stay in its own library file, `libagonmod.so`, as planned here.

## 7. Order of work

1. Compare this plan with the docs and correct it.
2. `native/mod`: compile, start, call, stop, unload, with the three runtime changes.
3. The maths library, until the number test passes for every function.
4. The API's door (§3.4), then `mods/sdk`, then the six example mods.
5. A test on a real phone as soon as an APK exists.

Then, each with its own plan file first: the mod manager (tags, search, order, conflicts, switching on and
off), then modpacks (save, switch, share, export, import).
