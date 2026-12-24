# WS2 — Modding & Mod Manager ("Modsmith") — status and handover

Updated: 2026-12-24, 05:52 UTC. **WS2 has landed: base 0.0.23, commit `31e3a28`. The licence texts landed alone: base 0.0.25, commit `194cff6`.** Its own folders, its two patches in files of WS1 (allowed by the owner), and the time limit of the tests.

## Start here

**Done and checked:** the data layer, compiling mods on the device, the library, packs and load order, search, mods that arrive and
change while the game runs, the bridge between running mods and the game, the pages (manager, packs, settings, sharing), playing together (a guest gets the mods
of the host, and may always trust this host), the checker with JSON schemas and eight templates. And with everybody's newest work of the night, no doubles:
**the whole game with real mods** (21 checks), **two whole games playing together with mods** (15 checks), **the whole game with mods as an Android app**
on a virtual phone (20 checks). Commands and numbers are in the table below.

**New:** shader hooks compile on the device (`mods/shader`, `docs/MODDING.md` §23). Four causes of lost taps are found and repaired.

**What a player has of this now.** The base carries the compiler for mods, so code of mods runs in the normal game, on PC and in the APK. The start page has the button *Mods*.
(Before, the base had `HAS_MODS = false`: no button at all. An earlier report of WS2 said that the page was there and ran no code. That was wrong.)

**The start page does not show *Play together* yet.** The first landing try at 04:17 UTC found why it must not: the page stayed open after Ben had arrived, and its cross did nothing, because the
main program does not listen to it. That is `ws8-for-ws1.patch`, which WS1 has in its branch. So `HAS_NET` stays `false` here, and `whole_together_test.py` says "not tested" until WS1 lands.
Then it runs in every landing. It passed (15 checks) in the copies that had all patches.

**The landed app on the virtual phone (04:54 UTC, Android 16, the same source built for a PC chip): 18 checks passed.** A code mod runs 1.6 s after the tap, a mod with rules after 0.4 s, a saved
file after 3.0 s. The mods and their numbers are there again after swiping the game away. The start page, the page Mods and two panels of mods were looked at.

**"Play together" on the phone needs 1 tap, not 4** (04:56 and 04:58 UTC, `whole_phone_together_test.py`, 7 checks passed; five more times later: 1 tap each; a copy of 0.0.23 with `ws8-for-ws1.patch`, not landed). The phone joined a game on the PC, compiled the mods of the PC in 1.3 s, and
right after the world had arrived the page opened at the first tap (after 2.1 and 0.8 s, with the menu before it).

**The page Mods tells the truth about code.** A mod that is on counts as running only when `native/mod/mod.c` said so (`mods_attached`). Otherwise its row and its own page say
"Its code does not run: …" with the reason, or "Its code is being made ready and does not run yet." When no code can run at all, the top of the page says it too. The same for shader hooks: **no shader of the engine
calls a hook yet**. What the page says about that: see the table below.

## What a mod can change today, and what it cannot

This is about the app that lies in the base, 0.0.23 and later. "Seen" means: a mod did it in the running game, and I read the result in the log or on a picture.

**One thing stands above all others: the app does not draw the world yet** (`LAND = false` in `src/main/game.goose`). It shows a test scene. The world is there and is calculated, but nobody sees it.
So what a mod changes in the world can be true and still not be visible.

**How we know it.** **SEEN**: it happened in the running game, and the log or a picture showed it. **READ**: only read in the code, nobody has watched it. Do not promise a line with READ.

| What a mod wants to do | Today | How we know it |
| --- | --- | --- |
| Its own code for the world (`world.goose`) | **works** | **SEEN** on PC and on virtual phones (which ones: below). It runs every step of the world, keeps its numbers over a restart, and a saved file takes effect without closing the game |
| The rules of the world: `rules/`, `set_rule` | **works** | **SEEN**: gravity 9.81 became 3.7 |
| Its own panels: text, buttons, switches, sliders (`screen.goose`) | **works** | **SEEN** (05:50 UTC): a panel with a line of text, a button, a switch and a slider; each answered a click |
| Tell its world code something from a button | **works** | **SEEN**: the message arrived |
| Dig a hole, take it away again, ask what is at a place | **works, but not visible** | **SEEN** in the log: after digging a ball of 3 m the free space there was 3.0 m; after taking it away 0.0017 m as before. A ray down from 600 m met the land after 597.9 m |
| Move a player, tell a player something, choose by chance, its own settings | **works** | **SEEN**: moved up by 25.0 m, "Hello from the probe" on the screen, `random` gave 0.69, the setting gave 4.0. The moving is not visible |
| Sounds: `sounds/` | should work | **READ**: the package `audio` reads the folder. Nobody has listened |
| New kinds of land: `terrain/` | should work, not visible | **READ**: `world` reads the folder and "New world" offers them. The land itself is not drawn |
| Your name and colour: `profile/` | should work | **READ**: `session` and `app` read it |
| The colours of the sky and the light: `light/` | **only the quality setting** | **READ**: the renderer is not in the app yet (WS6) |
| Where buttons stand: `ui/` | **only `layout`** | **READ**: the real `ui` is not there yet |
| New materials, and changing water or iron: `matter/` | **does nothing** | **SEEN**: "there is no material called iron". Nobody reads the folder (WS4) |
| Pour, heat or build with a material (`pour`, `turn`, `build`) | **does nothing** | **SEEN**: `build` gives the number 0 and nothing stands there; after `pour` the place is empty |
| Machines: `parts/`, `place`, `wire`, `on_part` | **does nothing** | **SEEN**: "there is no part called lamp". `logic` is a stand-in |
| Tools and brushes: `tools/`. Things to place: `builds/` | **does nothing** | **READ**: `build` is a stand-in |
| Other keys: `controls/`. Other languages: `text/`. Ready worlds: `worlds/` | **does nothing** | **READ**: nobody reads these folders |
| How things look: `shaders/` | **does nothing** | **SEEN**: the code is checked and compiled. **READ**: no shader of the engine calls it. Waits for WS6 |
| Lines, rings, letters and lamps in the world (`line`, `ring`, `text_at`, `light`) | **does nothing** | **READ**: these four functions are empty on the engine's side. WS1 has filled `text_at` on its branch |
| Change the engine itself: `patch/` | **does nothing** | **READ**: not built, the compiler answers with one sentence |

**The example "fireworks"** can run, but it shows nothing today: it waits for something to catch fire and then pours embers. Nothing can burn yet.

@PHONES@

**The page Mods says all this now** (`src/mods/today.goose`, on the branch, **not landed**): "Does nothing yet: …" for a whole mod, "A part does nothing yet: …" for a part of it, and at the top "Agon does
not show the world yet. What mods change in it cannot be seen." `scripts/check_moddable.py` compares the two lists behind it with the code. When WS4 or WS6 land, the sentences go away by themselves or the check fails.

**Long lines: the rule, for every page.** In 0.0.23 to 0.0.25 a phone shows "Its code does not run: the compiler of mods stopped" and not the rest; the log had the whole sentence, so no test saw it. Now, in this order:

1. A text goes on in the next line, broken at a space, while there is room for lines. A row of a list has room for three small lines, a button for two.
2. Then its letters get smaller, down to capitals of 6 points.
3. Only then it ends with three dots, and the log says `ends with dots: …` with all of the text (`AGON_DETAILS=1`). So nobody takes half a sentence for all of it, and tests can look for it.
4. In a field that is being typed in, the end is shown.

It is one function, `write_text` in `scripts/standin/ui.goose`, and all pages go through it: `app`, `mods`, `net` and the panels of mods. **WS7: the real `ui` has to keep this rule.** @LINES@

## Must-do for every build: the source of TinyCC

**Beside every published APK (and every PC build) lies the file `agonmod-source-v<version>.zip`.** Without it we may not publish: TinyCC, which turns the code of mods into machine code, is under the
LGPL, and that licence asks for its source. This is not done yet for 0.0.23, 0.0.24 and 0.0.25.

1. `python3 native/mod/build.py source build/agonmod-source-v<version>.zip` makes it, in a second. For 0.0.25: 214 files, 1,053,650 bytes (06:14 UTC). It has TinyCC as we use it, `native/mod/`, and what builds the library again.
2. Put it where the APK is published, side by side, with the same version in its name.
3. No file, no release. WS1 owns the builds: `scripts/build_android.py` and `scripts/land.py` are the places to make this happen by itself. The duty stands in `THIRD_PARTY.md` §4 too.

## For WS1: how you land, step by step

**You have already solved the nine files.** Your merge `524c4e9` (04:45 UTC) holds the base 0.0.23. I compared all nine with my own solution: they say the same. I also merged your newest
commit `f1d26aa` with the licence patch, which is in the base now as 0.0.25: **no conflict**, and the licence texts are found in your form of `scripts/program.py`.

1. `git status`: nothing may be open. Commit what is.
2. Look that no other landing runs. Then `python3 scripts/land.py`. It fetches the base and merges it by itself.
3. It stops only when a file conflicts. Then run the `git merge …` that it prints, and go through this list from top to bottom. "Yours" is `git checkout --ours -- <file>`,
   "the base" is `git checkout --theirs -- <file>`. **These two words are only right on your own branch, with the base merged into it.**

| | File | Take | Then |
| --- | --- | --- | --- |
| 1 | `docs/ARCHITECTURE.md` | yours | in `agon_frame_end` the line `if LAND && world::warm() {` must go on with `session::show_own(s, w);` |
| 2 | `images/INDEX.md` | the base | `python3 tools/screenshot.py --index` writes it anew |
| 3 | `scripts/build_android.py` | yours | nothing. It has to call `program.mod_programs(…)` |
| 4 | `scripts/build_pc.py` | yours | nothing. The same |
| 5 | `scripts/program.py` | yours | in `licences()` keep these three lines of the base: `sys.path.insert(0, str(ROOT / 'native/mod'))`, `import build`, and `**build.licences(),` as the last entry |
| 6 | `scripts/standin/ui.goose` | the base | `git apply docs/status/ws8-names-over-heads.patch`. The buttons stay numbered with `u.number`, not with `u.base` |
| 7 | `scripts/test.py` | the base | nothing. The limit is 300 s, and all tests are compiled first |
| 8 | `src/app/app.goose` | yours | nothing. `HAS_MODS`, `HAS_NET` and `HAS_DATA` are gone, `has_data` is there |
| 9 | `src/main/game.goose` | yours | the same line as in 1: `session::show_own(s, w);` before `world::prepare_frame` |

4. `git add` these files, `git commit --no-edit`, and `python3 scripts/land.py` again.
5. New for you in this landing: with *Play together* in the game, `tests/mods/whole_together_test.py` runs for the first time (about 1 min 40 s). I did not run it on your branch. In my own copy, with your
   and WS8's patches of the night, it passed with 15 checks (02:11 UTC). If it fails for you, that is new, and its last lines say which button was missing.

## How landings go: the order, and one rule

**The rule: land small, land early, one landing at a time.** A landing takes about 25 minutes (0.0.23: 109 tests in 1,308 s, then the APK; before the change below 103 tests took 1,951 s). When two run side by side, the slower one has to begin again, and each makes the tests
of the other one slower. So: before you start, ask whether another landing runs; while one runs, nobody lands and nobody measures on the same computer.

**The order now.** WS3 (0.0.22), WS2 (0.0.23), the new `land.py` (0.0.24) and the licence texts (0.0.25) are in. What is still open, counted at 03:52 UTC, small and needed by others first:

1. **WS1.** Its branch holds the base 0.0.24 already. Touches the same files as WS2 (`src/app`, `src/main`), so it goes first. It also brings *Play together* into the game.
2. **WS8**, 8 commits. `src/session`, `src/net`.
3. **WS4**, 43 commits. Matter. Large, and WS6 draws what it makes. Better in two or three parts.
4. **WS6**, 25 commits. `src/render`, the last one, because it draws the world of WS3 and the matter of WS4.

Tried with `git merge-tree` at 03:53 UTC: WS8 fits on WS2 without a conflict; WS4 only touches the same place in `docs/MODDING.md`; WS6 only `images/INDEX.md`, which `land.py` makes
anew. For WS1 see the steps right above.

**What changed in `scripts/test.py`, so that a landing does not fail by bad luck:**

- A test is stopped after 300 seconds, not after 120. `world/clear` takes 84 s alone and took more than 120 s beside another test. That stopped a landing at 03:01 UTC. The limit is there
  for a test that hangs. A test that takes more than 120 s is named at the end of the list, so it does not stay unseen.
- All tests are compiled first, four at a time. Then they run, two at a time as before. So no compiler takes the processor from a test that measures. At 04:04 UTC compiling took 430 s with
  nothing in the cache; after that `mods/pages` took 21.5 s (106 s before), `app/shell` 31.9 s, `app/check` 61.4 s.

**Next, in this order:**

1. Shader hooks: the places where the engine calls them (`ws2-for-ws6.patch` has the sky; the rest is listed in `docs/MODDING.md` §23), the numbers `MAT_…` in the job
   (`src/mods/hooks.goose`), passes of mods.
2. What stands under "Half done" and "Not built": engine patches, the editor.

**The patches of WS2 for others**

| Patch | For | What it does |
| --- | --- | --- |
| `ws2-for-ws6.patch` | WS6 | the renderer calls the hook `sky`, and finds a pass by the name of its shader. Fits on WS6's `dec7fa8`, not on the base |

`whole_phone_test.py` and `whole_phone_together_test.py` say "not tested" when no virtual phone is on. `whole_test.py` runs in `scripts/test.py` now (33.9 s, 16 checks).

**To go on in another chat:** check out `freebuff/6d31ffee3ac72679abf98ae5-land` (the branch without `-land` is older). Then:

- Set `ZIG_GLOBAL_CACHE_DIR` to a folder of your own, or compiling fails with a permission error.
- Git has no name here. Give it one only in your shell: `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME`, `GIT_COMMITTER_EMAIL`.
- `python3 scripts/fetch_toolchain.py build test`. Zig comes slowly from its own site (140 KB/s here); its official mirrors have the same file.
- For Android as emulated code: `qemu-aarch64-static` from Ubuntu's package `qemu-user-static`, then `QEMU=<path> python3 tests/mods/unit_test.py android`.

- **State:** running. Branch `freebuff/6d31ffee3ac72679abf98ae5` (before: `freebuff/2bb7d87818c7409148ab1168`)
- **Plans:** `docs/plans/ws2-data-layer-and-on-device-compile.md`, `docs/plans/ws2-manager-packs-and-bridge.md`

## Done, and checked by a run

| Piece | Command that checks it | Last result |
| --- | --- | --- |
| Data layer `src/data/`: JSON with comments, units, formulas, merging, conflicts, saving | `python3 scripts/test.py data` | 3 tests passed. 200 materials with 20 mods: read 6.8 ms, table 6.6 ms |
| Mods compile on the device: `native/mod/`, `mods/sdk/agon.goose` | `python3 tests/mods/unit_test.py` | 8 of 8, 3.7 s. 20 mods: `agonc` 188 ms, TinyCC and start 19 ms, one frame 0.045 ms |
| The same as Windows code (Wine) | `python3 tests/mods/unit_test.py windows` | 10 of 10. Recursion without end stopped after 5 to 15 ms, about 157,000 calls deep; stack 16 MB, 64 KB kept free |
| The same as arm64 Android code (emulated processor) | `QEMU=<path>/qemu-aarch64-static python3 tests/mods/unit_test.py android` | 10 of 10, about half a minute |
| What is on the device, `src/mods/library.goose`: installed mods with automatic tags, copies, sharing, importing, bin, versions | `python3 scripts/test.py mods/library` | passed, 32 s (almost all of it compiling). 229 mods: reading them 6.0 ms, hashes of all their files 10.8 ms |
| Packs and load order, `src/mods/packs.goose`, `order.goose`: turning on with needs, circles, clashes, moving, sorting, settings and conflict choices that reach the data, two versions of one mod, update with undo, a pack as one file, labels | `python3 scripts/test.py mods/packs` | passed. A pack taken to a second device gives the same order and the same world hash. 200 mods (fast compile without optimising): load order 5 ms, the whole start 31 to 45 ms |
| Finding mods, `src/mods/search.goose`: every filter with its opposite, sorting, chips | `python3 scripts/test.py mods/search` | passed. A search among 519 mods: 2.3 ms |
| Mods arrive, change and break while the game runs, `src/mods/code.goose`, `live.goose`: compiling in the background with a cache, a saved file takes effect, a mistake is told and the last good version keeps running, a mod with a fault is left out, a start without mods after a crash | `python3 scripts/test.py mods/live` | passed. A data mod is on after 4.9 ms, a saved data file after 297 ms; new code after 222 ms, a saved code file after 498 ms, a mistake told after 479 ms; a new folder in `mods/` is in the list after 201 ms; the next start takes the C text from the cache: 2.7 ms |
| The bridge, `src/mods/turns.goose`, `bridge.goose`, `memory.goose`: all 52 functions, 24 kinds of actions, events, `State` in the world, faults, wrong names, the six examples, settings | `python3 tests/mods/bridge_test.py` | 9 of 9: the three code templates run too, panels never cover each other or an open page, and their cross folds them. In the test every other package is a double made from its block in `docs/ARCHITECTURE.md` |
| The pages, `src/mods/pages.goose`: mods, settings, questions before a change, conflicts, load order, packs, bin, sharing, files from others, the start after a crash | `python3 tests/mods/pages_test.py` (`--show` prints every page) | 16 checks passed, 51 s (almost all of it compiling); the cross, Back and Esc too. Two devices: a pack shared by the first gives the second the same world hash. With 516 mods an open page costs under 0.01 ms per frame; making it again 0.37 ms on average, 5.2 ms at most |
| Playing together, `src/mods/together.goose`: the list of the host, the question to the guest, files by hash, changes in one tick, `Shared` for guests, a guest takes over, a world remembers its pack | `python3 tests/mods/together_test.py` (`--show` prints both sides) | 5 checks passed; about 3 minutes with compiling. Two programs with a real socket; `session` and `net` are doubles. The host changed its mods four times, and every tick ran with the same data on both sides. 10 harmful lists refused. A trusted host is not asked about: only this very key, never for graphics or engine code, also after a restart, and it can be taken back. `Shared` took 2.0 to 2.7 KB a second; the budget is 2 KB, new code on a guest asks for everything again |
| The checker, `scripts/check_moddable.py`, the schemas in `mods/sdk/schemas/`, the templates in `mods/sdk/templates/` | `python3 tests/mods/moddable_test.py` | passed, 3.4 s; in the joined copy with the real packages too, 24 s. The 52 functions and 26 structs are the same in all places. 12 files of the base game, 8 templates and 12 examples have no mistake with the real structs. 11 kinds of mistakes, made in a copy, are all found |
| What mods cost in the running game | `python3 tests/mods/bridge_test.py --time` | 20 mods: 0.015 to 0.023 ms per frame on average, 0.063 to 0.096 ms in a tick with 29 orders. Without mods 0.0003 ms |
| **The whole game with real mods**, in the joined copy: the page Mods, turning on, code, rules, a material, building, a panel with a button, a saved file, a mistake, closing, starting again | `python3 tests/mods/whole_test.py` (`--pictures` saves what the window shows, `--show` the log) | 21 checks passed at 02:06 and at 02:14 UTC, 47 s, with everybody's newest work. New code runs 302 and 534 ms after the tap, rules after 100 ms, a saved file after 0.9 and 1.0 s; the longest picture while a mod is turned on: 16 and 53 ms on a computer without a graphics chip; the world remembers `State` over a restart. A hook `sky` is in the picture 5.6 and 2.1 s after it was turned on (5 shaders; 1.5 s and more of it is the software driver making them ready, `agonc` needs 0.4 to 0.5 s). A mistake in it is named with file and line, and the hook is back 1.4 s after the repair |
| **Two whole games together**, in the joined copy: Ana opens her world with two mods, Ben joins without any | `python3 tests/mods/whole_together_test.py` (`--pictures`, `--show`) | 15 checks passed at 02:11 UTC, 1 min 41 s, with everybody's newest work. Ben is asked 41 ms after "Let in", and has fetched and compiled the mods 2.0 s after his yes (1.2 s at 02:08, 0.9 to 1.0 s before). Both see the same number, his tap reaches her world, a saved file changes both after 1.5 to 1.6 s, no tick differed. He leaves, and his own world is there again at once. He switched on "Always trust", so he gets her new mod without a question when he comes again (5.8 s after "Let in", most of it the world). At 02:08 the test itself gave up too early: WS8's new page shows only "Cancel" while the world arrives. It waits for that now |
| **The whole game with mods as an Android app**, in the joined copy: Android 16, a virtual phone with a PC processor, used with a finger | `python3 tools/phone.py on android-16`, then `python3 tests/mods/whole_phone_test.py` (`--pictures`, `--show`), at last `python3 tools/phone.py off` | 20 checks passed three times this night: 00:12, 00:55, and at 02:14 UTC with everybody's newest work, 2 min 27 s; the phone starts in 58 to 165 s. New code runs 1.3 to 1.8 s after the tap, rules after 0.4 to 0.6 s, a saved file after 2.1 to 2.3 s (every tap goes through `adb`, and the phone draws without a graphics chip). Compiled there, run there. When other machines on the same host took much processor time, single taps got lost and Android ended the game while it closed (it gives an app about two seconds); the test says so with a NOTE and checks that nothing is lost. The page Mods, searching with Android's keyboard, Back, going to the home screen and coming back, swiping away, starting again |
| **Code of mods as arm64 in the real APK** (`build_android.py --try`), Android 11, virtual phone with a translator, once by hand | not a test in the repository | The mod ran: gravity 9.81, a ball built and taken away, its button, `on_stop`, clean end. The compiler itself had to be started by hand: in this translator no program can start another one, even `fork` alone crashes. **So nobody has seen `agonc` being started by the game on an arm64 phone** |
| The game of this branch alone still starts and passes WS1's tests, now with the real data layer, `mods::boot` and `mods::poll` | `python3 scripts/test.py app` (alone: see below) | 5 tests passed with the base 0.0.17. `app/check` failed at first ("the program complains"): `render` does not read `light/` while the landscape is off, so 20 fields of the base game looked like mistakes. The log leaves fields of the base game out now that nobody has read yet; `check_moddable.py` checks them |
| Shader hooks: `native/mod/shaders.cpp`, `src/mods/hooks.goose` | `python3 tests/mods/shader_test.py` (`--picture <hook.glsl> <from.png> <to.png>` puts a `finish` hook on a picture) | passed at 01:58 UTC. All 47 shaders of the engine: 0.55 to 1.1 s, valid. One hook: 0.2 to 0.4 s. The results run on the software driver and give the right numbers: two mods in both orders, an endless loop stopped after 945 rounds, matter through the exact pass. 16 kinds of mistakes, each with file, line and a plain sentence, 0.3 s; the mod without a mistake is built all the same. Built for Windows, arm64 and the virtual phone, started only on Linux so far |
| Contracts | `python3 scripts/contracts.py check` | passed: 14 packages, 4 stand-ins |

`python3 scripts/test.py data mods` runs the contracts and all of these tests together. With the base 0.0.17 it takes more than 8 minutes here, because every test compiles a larger program.
So give it time, or run it in parts, as on 2026-12-24 between 00:31 and 00:55 UTC: contracts, data (3), library, packs, search, together, live, bridge, pages, moddable, unit. All passed in the end. `mods/moddable` failed once: since 0.0.17 the game reads `sounds/`, and the example Honey used two fields that nobody reads (`file`, `on_pour`). They are out of the example, and `data/merge` brings its own sound file and event now.

`scripts/test.py app` failed once ("the window stays empty after it was hidden") while two other heavy tests ran on the same four
processors, and passed alone, with and without my change. It waits a fixed 1.5 s for the window. Run it alone.

Sizes: `libagonc.so` 6,240,760 bytes (2.2 MB of it glslang and the text of the shaders), `libagonmod.so` (arm64) 512,368, `agonc.exe` 6,257,664, `agonmod.dll` 610,304.

The first run builds the Goose compiler and TinyCC and takes one to two minutes.

**In a copy with the newest work of WS1, WS3, WS4, WS6 and WS8, 2026-12-24:** `unit`, `bridge`, `pages`, `moddable`, `together` pass (02:17 to 02:23 UTC). `moddable` failed first, and rightly: WS3 and WS6 had new
fields (`copies`, `sea_…`, `waves_frames`) that the schemas did not know; `check_moddable.py --write` made them new. In the joined copy with all patches `whole_test.py` passed once more at 02:23 UTC; the two-game and the phone test ran before the change in `native/vk/vk_pipeline.c`.
`live` and `shader` passed at 01:58 UTC, before the join. The tests of the other workstreams were not run after the join.
Do not start several of the Python tests side by side by hand: two of them build the same file, and one fails. `scripts/test.py` takes care of that.

## Half done

- In the whole game nobody says yet which place is under the mouse (`build`, WS7, is a stand-in). So a mod cannot follow the pointer there, and the small game
  shows its points but not its button "Begin here". With doubles both work.
- `src/mods/mods.goose`: everything of the contract is real now.
- A mistake in a shader hook: the hook of this mod goes out of the picture until it is repaired. Code of mods keeps its last good version, hooks do not yet.
- World code that calls `note`, `tell` or `sound` too often is not slowed down yet (`MULTIPLAYER.md` §12).
- "Always trust" covers mods with code, but never mods with graphics or engine code. `docs/MULTIPLAYER.md` §12, 3 says how.
- Lost taps. Four causes are found, all where touches are handed out (`src/host/host.goose`) or in the stand-in `ui` (`scripts/standin/ui.goose`). All are repaired in
  the base now, with a test (`tests/app/taps_test.py`):
    1. A button is known by a number that counts the panels before it. When a panel comes or goes between press and release, the tap is lost. The start page does this itself: a message
       takes the place of its first small panel (`src/app/pages.goose`, `start_page`). Panels of mods do it when a world arrives.
    2. Letters typed in the same picture as a tap on a field that already has the keyboard are replaced by the old text (1 of 16 searches here).
    3. **Two quick taps in one picture.** `ui` knows one touch per picture. When the first finger goes up and the next one comes down in the same picture, the second press moves the first
       tap away and is ignored itself: both are lost. Now a new touch after a finished one waits for the next picture (`host::poll`).
    4. **A press on a page that is just being drawn for the first time.** `ui` asked only the panels of the picture before whether the finger is on a panel. The new page was not among them,
       so nothing heard the tap, and `app` could even take it for a tap beside the page and close it. A page with a list also had its lower buttons in the wrong place in this one picture.
  Measured with two quick taps in the real game (Start page, *Worlds*, then *New world* 0 to 100 ms later), 2026-12-24: before the repair 22 of 40 pairs went wrong, in 11 of them both
  taps were lost; from 100 ms on all were right. After it all 24 of 24 count (03:12 UTC).
- The pages were seen drawn by WS1's small stand-in for `ui`, in a window of 900 x 700 and on a virtual phone (411 x 914 points). There the search field reaches 6 points
  into the button below it, because the stand-in gives a field with its name 70 points and my rows have 56. The real `ui` (WS7) does not exist yet.
- Whether a panel of a mod is folded is forgotten when the game ends.
- The height of a mod's panel is calculated from the heights in `docs/UI_SPEC.md`, because `ui::card` wants it before the rows are there. Letters are counted, not
  measured: about 28 in one line.
- `ui/`, `sounds/`, `matter/`, `parts/`, `tools/`, `controls/` and `text/` have no JSON schema: the packages that own them do not read them yet.
- Templates for tools, panels and sounds are missing for the same reason.
- The schemas were checked with a small checker of our own. No editor was tried.

## The joined copy

    git clone https://github.com/worldshapergame/agon build/others/all, there: git checkout -B whole origin/<this branch>
    git merge origin/freebuff/<branch> for each other workstream with newer work (list: git branch -r)
    git apply docs/status/ws2-for-*.patch (leave out what the base has already)
    python3 scripts/build_pc.py linux, then: python3 tests/mods/whole_test.py --pictures and python3 tests/mods/whole_together_test.py --pictures
    python3 tools/phone.py on android-16 (it builds the APK), then: python3 tests/mods/whole_phone_test.py --pictures, then: python3 tools/phone.py off

The build takes two and a half minutes. The joined copy of the numbers above is branch `freebuff/6d31ffee3ac72679abf98ae5` at `f518693`: WS1 `8370ea9`, WS3 `9e455be`, WS4 `a479567`,
WS6 `dec7fa8`, WS8 `9ee7fb4`, the base 0.0.18, and the patches of WS2 as they lie in that commit. WS4's `ws4-check.patch` is applied there to `src/main/check.goose` (WS1's file),
because the program does not type-check without it. 14 packages are real; `logic`, `ui`, `build` and `solid` are still stand-ins.
The program for Windows was built with the patch before the base 0.0.17; nobody has started it.

## What the checker says is missing (joined copy, 2026-12-23)

- `light/quality`: the shell writes `size`, `rays`, `rate`, `show_speed`; the renderer reads `scale`, `short_side` and others. So the slider "Picture size"
  changes nothing (WS1, WS6). `size`, `rays` and `rate` have no unit, limits or help.
- No value in the base game: `ui/layout` (5 fields), `sounds/volume` (2), `profile/player` (5), `rules/world` `sea_waves`, `sea_wave_length`, `sea_wave_direction`,
  `sea_temperature`, `terrain` `water_level` and `water`.
- `sounds/` is not read by `audio`, `profile/` not by `net`.

## Not built

Engine patches, the editor, passes of mods (`shaders/passes/`). `agonc patch` answers with one sentence.

## Never checked

A real phone (above all: that the game starts `agonc` there), a real Windows PC. Playing together on Android. Playing together over a real network, with bad lines, or with more than one guest, in the whole game.

## Requests to other workstreams

1. **WS1, build: done in this landing, by WS2.** What it holds: `mod.c` and `AGON_MODS` in `scripts/program.py`, `agonc` and `libagonmod` beside the program
   and in the APK, the rows for the pages in `src/app/app.goose`, and `src/app/pages.goose` asks for its own items only (it read all of `light/`, so each field of the
   renderer counted as a mistake: 30 of them). Checked on Linux with 18 checks. Pin the Goose source, later glslang. Publish
   `agonmod-source-v<version>.zip` (`build.py source <file.zip>`), because TinyCC is LGPL.
   New in it since 22:46 UTC, found on the virtual phone:
    - **No code mod could run on Android.** SDL cannot start programs there ("That operation is not supported"), so `agonc` never ran. `native/platform/compile.c` asks the
      system itself now (`posix_spawn`), on Android and on Linux; Windows keeps SDL. Also: it reads what the compiler says after it has looked whether it ended. Before, its last
      words could get lost. When it crashes, the log names the signal, and the page Mods says that it stopped without an answer (that part is in `src/mods/code.goose`).
    - `src/main/game.goose` calls `mods::steps`, `mods::closes` and `mods::room`: the cross of the page Mods did nothing, Back left the whole page at once, and panels of
      mods lay over open pages. The three functions stand in the block of `mods` in `docs/ARCHITECTURE.md`; that is in the patch too.
   **WS1 with WS8, not in the patch:** the world goes on while another app is in front (150 ticks in 6 s with the home screen in front). `docs/ARCHITECTURE.md` §8.1 says that it pauses.
   It costs battery. Only with guests in the world it has to go on.
2. **WS1, checker:** `scripts/contracts.py` stops at `'"'`, `\"`, `//` inside a text, and brackets as characters.
3. **WS1, tools:** the shared zig cache belongs to its first user; other chats need their own. No SDL for Windows is pinned.
4. **WS4, WS5, WS8:** `sin`, `cos`, `tan`, `atan2`, `cbrt`, `tanh`, and on Windows also `exp` and `pow`, give other bits on other
   systems. What every device calculates by itself needs `core::exact_…`.
5. **WS6, WS7:** a colour is a `u32` `0xAARRGGBB`; without alpha it counts as opaque.
6. **WS7, pages:** a way to put two or three things side by side in one row (a mod takes two rows now: switch and "More about…"). Long labels must wrap, lists must scroll. Texts of the pages are `mods.<key>` of `text/`; all of them have
   English in the code, `text/en.json` may replace them.
   **WS1:** `mods::sync()` must run in every frame, also while no page is open: it shows a file from others and the page after a crash. Files
   ending in `.agonmod` and `.agonpack` belong to `mods`, worlds to `app`.
   **WS7:** `sends` of a page holds `<mod>:<name>`. A function of `mods` will take it; it is not defined yet.
7. **WS8, WS1:** mods must hear before a world closes (`on_stop`). `mod_detach` only runs at the end of the app.
   **Done by WS3 in 0.0.19:** `world::reload` made the whole land new whenever any data changed. A mod that only changes gravity then stopped the
   picture for 4.6 s here; with the patch 57 ms. The land stays when `terrain/` did not change.
   **WS4:** `matter::reload` reads `matter/` now, thank you. Still open: a row's number may be another one when mods change, so a world has to keep the names of its recipes.
8. **Everyone:** `const for` may make 100,000 nodes in the whole game.
9. **WS4:** units the bridge sends in `matter::Brush`, because the contract names none: `heat` 1/256 K, `charge` millivolts, `move`
   1/2^24 cell of its level per step, `amount` 65536 for all of it.
10. **WS5:** lasting effects are parts of the kinds `effect_heat`, `effect_wind`, `effect_pull`, `effect_spring`, `effect_drain` with the knobs
    `radius`, `kelvin_per_second`, `speed`, `strength`, `material`, `litres_per_second`, `kelvin`. They are missing in `parts/`.
11. **WS8:** the bridge reads `Person.look` as 1/32768 of half a turn, first sideways, then up. Please confirm.
12. **Whoever owns them:** `docs/STATUS.md` and `README.md` still say that implementation has not started.
13. **WS8: taken over at 23:01 UTC, thank you.** What follows is what the patch held, tried with two whole games:
    - After a tick with `UseMods { world_hash }`, `open_tick` answers false until `reload` brought data with this hash, on the host too. When the
      data already has it, nothing waits. Only then does no tick run with other data than on the other devices. (Not proven by a test: two whole games agreed without it
      too, as long as only code changed and no matter lay in the world.)
    - `net` checked the bytes of a file against the hash in the list. That hash is the one of the files inside a mod, so every mod was refused. `mods` checks it
      after unpacking, and asks again up to three times. One step of `tests/net/mods_test.goose` is changed for this.
    - A first page *Play together*: open this world, type an address, join, leave. Throw it away when yours is there. Its cross does nothing yet: `ui::card` is false once
      when it is used, and the main program has to hear of it (as with `mods::closes`).
    - A tick that differs from the host's stands in the log now.
    - Your tests `net` and `session` with the patch, before your version 0.0.14: 14 of 15 passed. Not run again with 0.0.14.

    The rest of what `mods` counts on:
    - `Say` orders with `mod` 65535 come from the game itself. From a guest (`Message`, names `#ready`, `#on`, `#shared?`) they have to be
      allowed for every role. The bytes in `text` must arrive unchanged: `Shared` travels in them, they are not always text.
    - `net::ready(world_hash)`: let the guest in when the host has this world hash at that moment, else wait. A guest may come while the host is
      just changing its mods.
    - `net::set_manifest` may be called again at any time. Guests that are in need the new text too.
    - `net::wanted` names each hash once.
    - After a guest left, `kept` must not answer with sections of the host's world any more.
    - `net::host_key` is used now. Please name it in the block of `net` in `docs/ARCHITECTURE.md`.
14. **WS1 with WS4:** `src/main/check.goose` sets `stuff.gravity`, which `matter::Matter` does not have any more. `docs/status/ws4-check.patch` of WS4 repairs it.
    **WS1, graphics:** `gfx::graphics_from_spirv`, like `compute_from_spirv`. The hook `finish` belongs into `final.frag`, which is no compute shader.
    **WS6, WS4, WS7:** the other hooks: include `../mod/<hook>.glsl`, call `hook_<name>`, see `ws2-for-ws6.patch`. The file in `shaders/mod/` is the empty function.
15. **Everyone who owns a data folder:** ask for one item by its name with `data::item(d, "light", "sky", sky)`. With `data::table` and a comparison of names a field
    in the wrong item stays unseen. After changing a struct: `python3 scripts/check_moddable.py --write`.
16. **WS1, sounds:** `docs/MODDING.md` promised `"file": "jar.ogg"` for a sound and tables like `on_pour` (which matter makes which sound). `src/audio` knows neither. The manual says "later" now.
    About lost taps see "Half done".
17. **WS1, texts:** names in `text/` have room for 48 bytes. Whole sentences as keys (`ui::tr(u, "For now they last until Agon ends: …")`) are cut there. Short keys,
    like `mods.<key>`, are safe.
