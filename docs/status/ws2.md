# WS2 — Modding & Mod Manager ("Modsmith") — status and handover

Updated: 2026-12-24, 13:00 UTC. In the base from WS2: the workstream itself (0.0.23, commit `31e3a28`) and the licence texts (0.0.25, commit `194cff6`).
**Not in the base yet, waiting for the owner's word. The base 0.0.29 (`dc95afe`) is joined into `-android10` only (`-sideways` has 0.0.28, `-inside` 0.0.27):**

- `freebuff/6d31ffee3ac72679abf98ae5-inside` (`9a06872`): the compiler inside the game, whole sentences on every page, the page Mods that says what does nothing yet. Its state before the base was joined in is `ab56f7d`.
- `freebuff/6d31ffee3ac72679abf98ae5-sideways`: all of that, and the pages for a phone held sideways and for Android's keyboard. The steps for landing: "How landings go" below.
- `freebuff/6d31ffee3ac72679abf98ae5-android10`: `…-sideways` and one repair more, for the keyboard on Android 10 (see below). **This is the one to land; `…-sideways` is right without it too.**

## Start here

**Done and checked:** the data layer, compiling mods on the device, the library, packs and load order, search, mods that arrive and
change while the game runs, the bridge between running mods and the game, the pages (manager, packs, settings, sharing), playing together (a guest gets the mods
of the host, and may always trust this host), the checker with JSON schemas and eight templates. And with everybody's newest work of the night, no doubles:
**the whole game with real mods** (21 checks), **two whole games playing together with mods** (15 checks), **the whole game with mods as an Android app**
on a virtual phone (20 checks). Commands and numbers are in the table below.

**New, on the branch: the compiler of mods runs inside the game.** No second program is started any more, on no system. `agonc` is a library now (`libagonc.so`, on Windows `agonc.dll`) that the game loads
when the first mod with code needs it, and it works on a thread of its own. When it crashes on the code of a mod, the game goes on and the page says so. How it works: `docs/MODDING.md` §22.

Shader hooks compile on the device too (`mods/shader`, `docs/MODDING.md` §23). Four causes of lost taps are found and repaired.

**New, on `-sideways`: the phone held sideways, and the keyboard.**

- **Sideways** (a window that is wide and lower than 600 points) the list of the page Mods has the whole height and scrolls, and its lower buttons stand beside it. Before, one and a half rows were left.
- **The keyboard is an edge of the screen.** Java tells how high it is (`AgonActivity.java`, `nativeKeyboard`), `native/platform/window.c` adds it to the lower edge, and `host::safe_insets()` gives that to everybody. So **every** page
  stands above it, not only Mods. Android 10 does not say the height: see "The keyboard on Android 10" below.
- **A page without a list that does not fit scrolls** (`card` and `scroll` in `scripts/standin/ui.goose`). So "Create" on the page New world can be reached sideways with the keyboard open.
- With both together the first mod that was found stands right under the search; "Show only", "Sort" and the notes come back when the keyboard goes.

**What a player has of this now.** The base carries the compiler for mods, so code of mods runs in the normal game, on PC and in the APK. The start page has the button *Mods*.
(Before, the base had `HAS_MODS = false`: no button at all. An earlier report of WS2 said that the page was there and ran no code. That was wrong.)

***Play together* is in the game since 0.0.26** (WS1 and WS8), so `whole_together_test.py` runs in every landing now. With the base 0.0.26 joined into this branch it passes (06:41 UTC): the two games show the same number, a tap of the guest reaches the world of the host, a saved file changes both after 1.5 s.

**The landed app on the virtual phone (04:54 UTC, Android 16, the same source built for a PC chip): 18 checks passed.** A code mod runs 1.6 s after the tap, a mod with rules after 0.4 s, a saved
file after 3.0 s. The mods and their numbers are there again after swiping the game away. The start page, the page Mods and two panels of mods were looked at.

**"Play together" on the phone needs 1 tap, not 4** (04:56 and 04:58 UTC, `whole_phone_together_test.py`, 7 checks passed; five more times later: 1 tap each; a copy of 0.0.23 with `ws8-for-ws1.patch`). The phone joined a game on the PC, compiled the mods of the PC in 1.3 s, and
right after the world had arrived the page opened at the first tap (after 2.1 and 0.8 s, with the menu before it).

**The page Mods tells the truth about code.** A mod that is on counts as running only when `native/mod/mod.c` said so (`mods_attached`). Otherwise its row and its own page say
"Its code does not run: …" with the reason, or "Its code is being made ready and does not run yet." When no code can run at all, the top of the page says it too. The same for shader hooks: **no shader of the engine
calls a hook yet**. What the page says about that: see the table below.

## What a mod can change today, and what it cannot

This is about the game with this branch in it. In the base (0.0.23 to 0.0.27) the same lines hold on a PC, but on a phone the compiler of mods is still a second program there.

**New with the base 0.0.29: the app draws the world** (`LAND = true` in `src/main/game.goose`), so what a mod does can be seen: see "Mods that can be seen" below.
What it still does not draw is loose matter: water, honey or lava that a mod pours is calculated and stays unseen.

**How we know it.** **SEEN**: it happened in the running game, and the log or a picture showed it. **READ**: only read in the code, nobody has watched it. Do not promise a line with READ.

| What a mod wants to do | Today | How we know it |
| --- | --- | --- |
| Its own code for the world (`world.goose`) | **works** | **SEEN** on PC and on virtual phones (which ones: below). It runs every step of the world, keeps its numbers over a restart, and a saved file takes effect without closing the game |
| The rules of the world: `rules/`, `set_rule` | **works** | **SEEN**: gravity 9.81 became 3.7 |
| Its own panels: text, buttons, switches, sliders (`screen.goose`) | **works** | **SEEN** (05:50 UTC): a panel with a line of text, a button, a switch and a slider; each answered a click |
| Tell its world code something from a button | **works** | **SEEN**: the message arrived |
| Dig a hole, take it away again, ask what is at a place | **works** | **SEEN** in the log: after digging a ball of 3 m the free space there was 3.0 m; after taking it away 0.0017 m as before. A ray down from 600 m met the land after 597.9 m |
| Move a player, tell a player something, choose by chance, its own settings | **works** | **SEEN**: moved up by 25.0 m, "Hello from the probe" on the screen, `random` gave 0.69, the setting gave 4.0. The moving is not visible |
| Sounds: `sounds/` | should work | **READ**: the package `audio` reads the folder. Nobody has listened |
| The land: `terrain/` | **works, and is visible** | **SEEN** (0.0.29, PC): one file covered all hills with snow, in the world that was open, and gave the grass back when it was turned off. A new kind of land in "New world": **READ** |
| Your name and colour: `profile/` | should work | **READ**: `session` and `app` read it |
| The colours of the ground, the sky and the light: `light/` | **works, and is visible** | **SEEN** (0.0.29): red grass; ten times the haze and a sun of 3 degrees |
| Where buttons stand: `ui/` | **only `layout`** | **READ**: the real `ui` is not there yet |
| New materials, and changing water or iron: `matter/` | **works** (since the base 0.0.28) | **SEEN** (09:59 UTC, on a PC): a mod added "syrup", it got the number 26 and 1,330 kg/m³; a mod made water boil at 353.15 K and not at 373.15; `set_value` made iron 5,000 kg/m³ |
| Build with a material (`build`), pour (`pour`) | **works** (since the base 0.0.28). What is built is visible since 0.0.29, what is poured is not | **SEEN** (09:56 and 09:59 UTC, on a PC): a ball of iron of 2 m stood there, the surface was 2.0 m away from its middle, and it was gone after `remove`. Poured water was there a moment later: `look` said water, 293 K, full. **The first `pour` on a device stops the world until the shaders of matter are ready: see "What the base 0.0.28 changes"** |
| Heat, turn, take, push, charge matter (`heat`, `turn`, `take`, `push`, `charge`) | should work | **READ**: the solver of WS4 has them. Nobody has tried them from a mod |
| Machines: `parts/`, `place`, `wire`, `on_part` | **does nothing** | **SEEN**: "there is no part called lamp". `logic` is a stand-in |
| Tools and brushes: `tools/`. Things to place: `builds/` | **does nothing** | **READ**: `build` is a stand-in |
| Other keys: `controls/`. Other languages: `text/`. Ready worlds: `worlds/` | **does nothing** | **READ**: nobody reads these folders |
| How things look: `shaders/` | **does nothing** | **SEEN**: the code is checked and compiled. **READ**: no shader of the engine calls it. Waits for WS6 |
| Letters in the world (`text_at`) | **works** (since 0.0.26) | **SEEN** (06:46 UTC): a small mod wrote "Letters of a mod" 4 m in front of the camera, and the picture shows it |
| Lines, rings and lamps in the world (`line`, `ring`, `light`) | **does nothing** | **READ**: these three functions are empty on the engine's side |
| Change the engine itself: `patch/` | **does nothing** | **READ**: not built, the compiler answers with one sentence |

**The example "fireworks"** was turned on in the arm64 app on the virtual phone (06:30 UTC): the page showed it as on, and 3.3 s after the tap the log said
`philipi.fireworks: its code is loaded, with on_event, on_part`. **SEEN**: its code is compiled, loaded and waiting. **Not seen: that one of its functions was called.** It only answers when something catches fire, and nothing
can burn yet (WS4). So a player sees nothing of it but its row.

**On which phones code of mods runs**

| Phone | Base 0.0.23 to 0.0.27 | Our two branches |
| --- | --- | --- |
| Virtual, Android 11, the arm64 app of real phones through a translator | **no**: the translator crashed when the game started the compiler | **yes, SEEN** with the base 0.0.27 (07:07 and 07:12 UTC): 20 checks passed on both branches, 4.5 s from the tap to running code |
| Virtual, Android 16, built for a PC chip | **yes, SEEN** (04:54 UTC, 18 checks) | **yes, SEEN** (06:51 UTC, with the base 0.0.26): 20 checks passed, 1.0 s from the tap to running code, "fireworks" loaded after 1.0 s |
| A real phone | nobody has tried | **nobody has tried.** It is the same kind of app as on Android 11, and it starts no second program any more |

It is slow because the translator is slow: the compiler alone took 6.5 s of 7.8 s there at 06:21 UTC, and about 0.1 s on a PC.

**The page Mods says all this** (`src/mods/today.goose`, on the branch, **not in the base**): "Does nothing yet: …" for a whole mod, "A part does nothing yet: …" for a part of it. At the top of the list stands since 0.0.29:
"Mods can change what you see: land, colours, light, sky, and things they build." and "What they pour cannot be seen yet." `scripts/check_moddable.py` compares it with the code: when the renderer gets a shader that looks at
loose matter, the check fails until the second sentence is gone (`--write` does it).
**One fault of ours is repaired with it:** the page forgot who reads which data as soon as a mod with nothing but code was switched. `data::open` empties that list, and when no data has changed, no package reads again. From then on the page said
"Agon does not show the world yet" over a drawn world (SEEN at 11:55 UTC), until some data changed. Now `data::open` keeps the list when it finds the same data as before (`asked` in `src/data/fill.goose`). The test `mods/pages` has this case.

**Long lines: the rule, for every page.** In 0.0.23 to 0.0.25 a phone shows "Its code does not run: the compiler of mods stopped" and not the rest; the log had the whole sentence, so no test saw it. Now, in this order:

1. A text goes on in the next line, broken at a space, while there is room for lines. A row of a list has room for three small lines, a button for two.
2. Then its letters get smaller, down to capitals of 6 points.
3. Only then it ends with three dots, and the log says `ends with dots: …` with all of the text (`AGON_DETAILS=1`). So nobody takes half a sentence for all of it, and tests can look for it.
4. In a field that is being typed in, the end is shown.

It is one function, `write_text` in `scripts/standin/ui.goose`, and all pages go through it: `app`, `mods`, `net` and the panels of mods. **WS7: the real `ui` has to keep this rule.** Checked at 07:35 UTC by `tests/mods/lines_test.py`: all 12 pages in windows of 360 x 740 and 740 x 360 points, no text ends with dots.

## Mods that can be seen (base 0.0.29)

Merged on 2026-12-24 at 11:55 UTC (`dc95afe`, WS6) into `…-android10`. One clash, in `tests/mods/whole_test.py`: WS6 and WS2 had both changed how the test opens the page Mods. WS6's way stays; it waits until the page has answered.

**The whole suite on the code of `06b63c8`: `148 tests, 2 failed, 2401 s`** (12:14:12 to 12:54 UTC, one run, nothing cut short; 1,186 s of it compiling, the virtual phone ran beside the first six minutes). Both failures were WS2's:

- `mods/library` counts the example mods that come with the game and expected 12. There are 14 now. **The number in the test was changed**, nothing else in it
- `mods/pages` found a mistake in a repair of this turn (see "One fault of ours" above). The repair is a narrower one now; the rule of the test was not touched

After it: `mods/library mods/pages mods/packs mods/search data`: **7 tests, all passed, 224 s** (12:58 UTC). **The whole suite has not run again since then, and the app has not been built again.** So "all in one run" is not met yet on this base.
**The arm64 app on the virtual phone (Android 11), the code of `06b63c8`: `whole_phone_test.py`, 22 checks passed, 143 s** (12:17 to 12:20 UTC, while the suite was still building beside it).
**`whole_phone_together_test.py` with WS1's repair: not run yet**, there was no time left beside the suite.

**Two mods that change the world on the screen.** They come with the game (`mods/examples/`), so a player finds them in the list. Pictures of the arm64 app: `artifacts/ws2-base-0.0.29/`.

| Mod | What it is | Seen on the phone |
| --- | --- | --- |
| `philipi.stone-block` | 10 lines of code: a block of granite, 2 m wide, 6 m in front of the player | **SEEN**: `phone-1-mod-off.png`, `phone-2-stone-block-on.png`. The second one is after closing the app and starting it again, see the fault below |
| `philipi.red-ground` | one data file: grass gives back red light | **SEEN**: `phone-red-1-off.png`, `phone-red-2-on.png`, a few seconds after the tap. No restart needed. (The torn dark place in the second one is the stone block of the run before) |

Also **SEEN** on a PC with small mods made for it: `terrain/` covered all hills with snow in the open world, and gave the grass back when it was turned off; `light/sky.json` made haze.
**SEEN to be invisible:** a mod poured lava in front of the player. Its code ran, and the picture shows none: no shader in `shaders/render` looks at loose matter.
**Not seen:** a shader hook for the sky (`shaders/sky.glsl`). The engine builds its shaders with it (`whole_test.py` checks that), but two pictures on a PC showed no stripe where I expected one, about 20 s after the switch. Nobody knows yet whether that was too early or a fault. Next step for WS2.

**A fault for WS3 (or WS6): something newly built is torn in a large picture.** The block stands in the air above the ground, where no fine pieces of land were made before.

- **SEEN** in a picture of 1080 x 2400, on the phone twice and on a PC once: right after building only shreds or half of the block are there, and it stays so for more than 60 s and 16 pictures (`phone-3-stone-block-right-after.png`)
- **SEEN**: in a small window (420 x 760, PC) the same block is whole
- **SEEN**: close the app and start it again, and the block is whole on the phone too. So the world is right, and the mod too; only the drawn land is not made anew everywhere
- **READ**: `tell_edits` in `src/world/pages.goose` means to make such pieces at once ("Something new can lie where no ray has needed fine pages so far"). The cause is not found. WS3 has changed this file a lot for its next landing (`354ff8a`): try it there first
- **To see it:** `AGON_WINDOW=1080x2400`, open a world, turn on "stone-block", close the page

**`whole_phone_together_test.py` was our fault.** WS1 found it (`68b620f`): the test pressed Back once too often, and in the quick menu Back leaves the game. Their repair is in.

## What the base 0.0.28 changes

Merged on 2026-12-24 at 09:53 UTC (`c58c7d9`, WS4) into `…-sideways` (`35b1191`) and `…-android10` (`456c2f9`). **No clash at all**, the whole program type-checks, `check_moddable.py --write`: 0 wrong, nothing to renew.
Tests after it: `python3 scripts/test.py data mods app`: 27 of 27, 346 s (10:06 to 10:12 UTC, on `456c2f9`, no file changed). **Not run again after this merge:** the tests of matter, world, net and session, and the app on a phone.

**What mods can do now, SEEN in the whole game on a PC (09:56 to 10:07 UTC):**

- **Materials have names, 25 of them.** `material("iron")` is a real one, and `value(…, "boil_start")` of water says 373.15 K.
- **A mod builds with them:** a ball of iron of 2 m stands there (its surface is 2.0 m from its middle), and is gone after `remove`. The note "materials have no names yet" in our test is gone, and 18 checks pass, not 16.
- **A mod adds its own and changes others:** "syrup" from a file (1,330 kg/m³), water that boils at 80 °C from a file, iron of 5,000 kg/m³ from `set_value`.
- **A mod pours:** water was there a moment later (`look`: water, 293 K, full).
- The page Mods no longer says "Does nothing yet: materials", for example in the rows of "hot-springs" and "Geyser". That went by itself.

**What stays as it was:** nobody sees any of it, because the game does not draw the world yet. `look` does not name the material of a shape that `build` made, only of loose matter. WS4 has read in its own code that poured matter finds no ground yet and would fall through the land; nobody has tried it.

**New, for WS4 and WS1: the first pour can stop the game.** The shaders of matter are made in the background from the moment a world opens. A pass whose shader is not ready makes the whole game wait (`pipeline_bind`, `native/vk/vk_pipeline.c`). SEEN on a PC
without a graphics chip, with the shaders not made before: a mod poured soon after the start, and no tick came for almost 20 s, until the test gave up. That the shaders were the reason is READ, not measured. With the shaders ready it is 0.1 to 0.9 s. How long a real phone needs: nobody knows.
`world` has `warm()` for this; `matter` needs the same, so that a brush waits and not the game. "Geyser", "Honey" and the template "World code" pour. Mods that only build are not concerned.

## The keyboard on Android 10

Android 10 does not tell a game how high the keyboard is. On `-sideways` the game takes half of the screen then. **Tried on 2026-12-24 on a virtual phone with Android 10 (built for a PC chip): not good enough.** The lower buttons do
stand above the keyboard, but upright it begins at 571 points and the game assumes 457: a strip stays empty, and the mod that was searched for is out of sight.

**The repair is on its own branch, `freebuff/6d31ffee3ac72679abf98ae5-android10`**: `-sideways` and one change in `AgonActivity.java`. The game asks the part of Android that shows the keyboard, four times a second while a text is typed.
It touches phones with Android 10 only; newer ones go the same way as before. Pictures: `artifacts/ws2-android-10/`. Seen with it:

- Android 10: the game says 901 pixels, and the keyboard covers 901 of 2,400. The searched mod is in sight, upright and sideways, and "Create" on the page New world can be reached and works.
- `sideways_phone_test.py` on Android 10: **9 of 12, then it stops.** Its rule wants 20 points between the middle of the lowest thing and the keyboard. On the page New world the field "Seed" is cut off by the edge of the card that scrolls, and
  misses that by less than one point. It does not lie under the keyboard. The rule was not changed. What comes after it ("Create") was checked by hand.
- `whole_phone_test.py` on Android 10: **14 of 20, then it stops.** Code of mods runs 1.2 s after the tap. The test cannot swipe an app away there: Android 10 wants the number of the stack, not of the task. By hand: the game closes in 2.6 s, and
  the mod hears of it. Not checked there: starting again after that.
- The arm64 app with the repair on Android 11: `sideways_phone_test.py` 12 of 12, as before.
- `python3 tools/phone.py on android-10` starts such a phone (new, on that branch only).
- **All tests of a landing on that branch: 115 of 115 in one run, 831 s** (08:31:32 to 08:45:22 UTC, commit `99138a3`, no file changed before or after).

## A build to try on a real phone

**`artifacts/Agon-v0.0.27-TEST-not-the-base-ws2-mods-9d99b8b.apk`**, 7,586,777 bytes, SHA-256 `005a7eba70878b8098fc12d9942c349e7a4d6822d21e090c48633d80bb4efc37`.
It is **not the base**: it is the branch `…-sideways` at commit `9d99b8b`, on the base 0.0.27, for arm64 phones with Android 10 or newer. The source of TinyCC in it lies beside it: `agonmod-source-v0.0.27-TEST-ws2-mods-9d99b8b.zip`.
It draws no land (`LAND = false` in `src/main/game.goose`), like the base.

**It goes over an installed Agon 0.0.27** and keeps the worlds: it has the same name for Android, the same key and the same number. So Android shows it as Agon 0.0.27 too. A newer base goes over it later. Over a newer Agon it cannot be installed.

**What to try, 1 minute:**

1. Agon > Mods, phone held sideways. *Make a mod*, type a name, then *Start with: small game*. The page of the mod opens, and its switch is on.
2. Close the pages with the cross. **At the left stands a panel "Small game, Points: 0". That panel is drawn by code that the phone has just compiled.** Its button "Begin here" does not come yet: the game does not tell mods where the finger is (WS7).
3. If it does not work, the page of the mod says why, in one sentence: "Its code does not run: …". That sentence is what WS2 needs, with a picture of it.

**Seen with exactly this file** on the virtual phone (Android 11, arm64 app through a translator, 08:14 to 08:24 UTC). Pictures: `artifacts/ws2-test-build/`.

- Installed over `Agon-v0.0.27.apk`: a world made before is there again.
- Sideways, with a finger only: a new mod was made, and its code was loaded 11.2 s after the tap (4.9 s in an upright run before; the computer was building something else in both). Then `its code runs, on_tick was called`, and the panel is on the picture.
- "fireworks": loaded 4.3 s after the tap. It shows nothing, because nothing can burn yet.
- `sideways_phone_test.py`: 12 of 12. `whole_phone_test.py`: 20 of 20, new code runs 3.4 s after the tap. No error in the log.
- **Not seen: a real phone.** This is the first file for one.

Built twice, the second time from nothing in an empty folder: all parts are the same, bit for bit, but `libagonc.so`. The compiler library carries the name of the folder it was built in (`…/build/mod/stage/agonc.goose`). To repair later: such names have to go, so that everybody gets the same file.

## Must-do for every build: the source of TinyCC

**Beside every published APK (and every PC build) lies the file `agonmod-source-v<version>.zip`.** Without it we may not publish: TinyCC, which turns the code of mods into machine code, is under the
LGPL, and that licence asks for its source. **It is still missing for 0.0.23 to 0.0.27.**

**Where it goes.** Not into the APK: **beside** it, in the main folder of the repository, in the same commit, with the same version in its name. In the APK lies what the source belongs to:
`lib/arm64-v8a/libagonmod.so` (the only file with TinyCC in it), the licence `assets/docs/licenses/TinyCC.txt`, which the page Settings > About > Licences shows, and `assets/docs/THIRD_PARTY.md`, which names the zip.

**The steps**, in a clean folder at the commit of the APK (Linux, Python 3, internet):

    V=$(cat version.txt)
    python3 native/mod/build.py source agonmod-source-v$V.zip        # one second, about 1 MB, 215 files
    git add agonmod-source-v$V.zip                                   # into the same commit as Agon-v$V.apk

**The check** that it is the right source: it builds the library again, and that is the same file as the one in the APK, bit for bit.

    mkdir /tmp/look && cd /tmp/look && unzip -q <folder>/agonmod-source-v$V.zip
    python3 native/mod/build.py library android                      # 7 s when the compilers are there, else it fetches them first
    sha256sum build/mod/android/libagonmod.so
    unzip -p <folder>/Agon-v$V.apk lib/arm64-v8a/libagonmod.so | sha256sum      # the same number

Done so at 07:01 UTC for 0.0.26: both are `3921307d99e5…`. The library in `Agon-v0.0.27.apk` is the same file (07:37 UTC).

**What is in the zip** (`source_zip` in `native/mod/build.py` puts it together): TinyCC as Goose brings it, unchanged (`tinycc/`); Goose's licence and runtime files that the library uses (`goose/`); all of `native/mod/` and
`native/abi.h`; `src/data/words.goose`, `src/data/fields.goose`, `mods/sdk/agon.goose`; what builds it: `tools/pins.json`, `scripts/steps.py`, `scripts/fetch_toolchain.py`; `THIRD_PARTY.md`, `version.txt`, and a `README.txt` with these steps.

**For WS1, one line:** `git apply docs/status/ws2-for-ws1-source.patch` lets `scripts/build_android.py` write the zip beside each new APK (one call, `program.mod_source(ROOT / f'agonmod-source-v{version}.zip')`, and the old zip
goes with the old APK) and lets `scripts/land.py` take it into the commit (one more name in `MADE`).

## How landings go: the order, and one rule

**The rule: one landing at a time, and only on the owner's word.** The owner looks first that nothing else is landing. A landing takes about 25 minutes (0.0.23: 109 tests in 1,308 s, then the APK). When two run side by side,
one of them has to stop, and each makes the tests of the other one slower. While one runs, nobody lands and nobody measures on the same computer.

**In the base:** WS3 (0.0.22), WS2 (0.0.23), the new `land.py` (0.0.24), the licence texts (0.0.25), WS1 (0.0.26), WS8 (0.0.27), WS4 (0.0.28). **The lane now:** WS6, WS3, then this branch.

### The landing of this branch, step by step

There are three branches. `…-inside` is the compiler inside the game with the base 0.0.27. `…-sideways` is `…-inside` and the pages for a phone held sideways and for Android's keyboard. **Land `…-sideways`, or better `…-android10`: that is `…-sideways` and the repair for Android 10.**

1. **Wait for the owner's word.** It comes when nothing else is landing.
2. **Merge the newest base:** `git fetch https://github.com/worldshapergame/agon freebuff-base`, then `git merge FETCH_HEAD`. Done on 2026-12-24 with 0.0.27 (`d254057`) and 0.0.28 (`c58c7d9`): no clash. After WS6 and WS3 it is 0.0.30, if each lands once.
3. **Files that may clash:**

   | File | With whom | What to do |
   | --- | --- | --- |
   | `images/INDEX.md` | everybody with new pictures | nothing by hand: `land.py` makes it anew |
   | `docs/MODDING.md`, the row `rules/` of the table of folders | WS4 with WS8, so WS4 meets it first and not we | keep the row of the base: it has `goes_on` |
   | `scripts/standin/ui.goose` | WS1; WS7 when the real `ui` comes | `struct Ui`: keep all new lines. The rules of `write_text`, `scroll` and `field` have to stay |
   | `src/mods/today.goose`, line `CALLS_EMPTY` and the two lists | never a clash, but it gets old | step 4 |

   Tried at 07:08 UTC with the newest commits of WS4 (`1c70ddb`), WS6 (`fccb7d0`), WS3 (`a35ddbf`), one after the other, then ours: nothing of ours clashes, and the whole program type-checks. It does so only with
   `docs/status/ws4-check.patch`, which WS4 has to bring along: without it `src/main/check.goose` asks for `Matter.gravity`, which is gone.
4. **Bring the lists up to date:** `python3 scripts/check_moddable.py --write`, look at the change, commit. When WS4 and WS6 are in, materials and the drawn world are there, so sentences like "does nothing yet" go away.
   Tried at 07:22 UTC on everybody's joined work: "0 wrong", 2.5 minutes. It wrote three files anew: `src/mods/today.goose` (the hook `sky` is called now, so the page stops saying that it does nothing),
   `mods/sdk/schemas/matter.json` (new) and `mods/sdk/schemas/rules.json`. **WS4 and WS6 need the same command after their own merge**, or the test `mods/moddable` can stop their landing: it compares these files with the code.
5. **The quick tests first, so that a mistake shows in the first five minutes:**
   `python3 scripts/contracts.py check` (8 s), then `python3 scripts/test.py --stop mods/unit mods/inside mods/moddable mods/lines mods/whole mods/pages`, then `python3 tests/mods/unit_test.py windows` (it is not among the tests of the landing).
6. **The arm64 app:** `python3 scripts/build_android.py --try`, `python3 tools/phone.py on android-11`, then with `AGON_SLOW=3`: `python3 tests/mods/whole_phone_test.py --pictures` (20 checks) and
   `python3 tests/mods/sideways_phone_test.py --pictures` (12 checks), then `python3 tools/phone.py off`. **Never two builds of one folder at the same time:** at 06:57 UTC that packed old game code into the app, and nothing complained.
7. **Land:** `python3 scripts/land.py`. It merges once more, runs all tests (115 now; 16 to 26 minutes, as the computer is), builds the APK with the next number and moves the base. **Nothing else runs on the computer meanwhile.**
   **Rehearsed on the base 0.0.27: 115 of 115 tests passed in one run, 969 s** (2026-12-24, 07:55:59 to 08:12:08 UTC, commit `0c34558`, no file changed before or after, nothing else on the computer).
   A run before it (07:20 to 07:46, on `e276fae`) had 114 of 115: `mods/pages` failed, because its old rule wanted every card as wide as a list, and sideways the lower buttons stand in a narrower column. The rule was changed
   (`f6eba88`), not the game, and the run above is the proof with the new rule. (A run begun at 07:52 was broken off by WS2 after three minutes, without a failure: a file was changed by mistake while it ran.)
8. **The version:** one more than the base that it lands on. **0.0.31**, if WS6 and WS3 land once each before; 0.0.29, if it were the next one.
9. **After it:** put `agonmod-source-v<version>.zip` beside the APK (see above), start exactly this APK on the virtual phone, and look at the page Mods.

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

`whole_phone_test.py` and `whole_phone_together_test.py` say "not tested" when no virtual phone is on. `whole_test.py`, `inside_test.py` and `lines_test.py` run in `scripts/test.py`.

**To go on in another chat:** check out `freebuff/6d31ffee3ac72679abf98ae5-sideways` (it holds `…-inside`; the others are older). Then:

- Set `ZIG_GLOBAL_CACHE_DIR` to a folder of your own, or compiling fails with a permission error.
- Git has no name here. Give it one only in your shell: `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME`, `GIT_COMMITTER_EMAIL`.
- `python3 scripts/fetch_toolchain.py build test`. Zig comes slowly from its own site (140 KB/s here); its official mirrors have the same file.
- For Android as emulated code: `qemu-aarch64-static` from Ubuntu's package `qemu-user-static`, then `QEMU=<path> python3 tests/mods/unit_test.py android`.

- **State:** running. Branch `freebuff/6d31ffee3ac72679abf98ae5-sideways`
- **Plans:** `docs/plans/ws2-data-layer-and-on-device-compile.md`, `docs/plans/ws2-manager-packs-and-bridge.md`

## Done, and checked by a run

| Piece | Command that checks it | Last result |
| --- | --- | --- |
| Data layer `src/data/`: JSON with comments, units, formulas, merging, conflicts, saving | `python3 scripts/test.py data` | 3 tests passed. 200 materials with 20 mods: read 6.8 ms, table 6.6 ms |
| Mods compile on the device: `native/mod/`, `mods/sdk/agon.goose` | `python3 tests/mods/unit_test.py` | 9 of 9 at 06:41 UTC; the new one: twelve jobs in one program, every third with a mistake. 20 mods: `agonc` 188 ms, TinyCC and start 19 ms, one frame 0.045 ms |
| The same as Windows code (Wine) | `python3 tests/mods/unit_test.py windows` | 11 of 11 at 06:41 UTC, with the compiler as a library, twelve jobs in one program too. Before that it could not even be built for Windows: Windows has a function `tell` of its own, and the memory of Goose grows in a handler that `inside.c` had left out. Both repaired |
| The same as arm64 Android code (emulated processor) | `QEMU=<path>/qemu-aarch64-static python3 tests/mods/unit_test.py android` | 10 of 10 on 2026-12-23. **Not run again** since the compiler is a library |
| **The compiler inside the game**, `native/mod/inside.c`: many jobs one after the other, stopping in the middle, crashes on purpose | `python3 tests/mods/inside_test.py` | passed at 06:22 UTC. 30 jobs of code 93 ms each and 30 of shaders 337 ms each in one program, and it does not grow. Stopped at 120 different moments: at most 72.5 ms until it stood still. 60 crashes on purpose: the program always went on; 36 times the next job was right, 12 times the compiler asked for a new start of the game |
| **No sentence is cut off**, on all pages in narrow windows, 360 x 740 and 740 x 360 | `python3 tests/mods/lines_test.py` (`--pictures`) | passed at 07:35 UTC, 106 s: all 12 pages upright and lying, no text ends with dots |
| **Sideways, and the keyboard**, in the arm64 app: where the lower buttons stand while the keyboard is open, whether they answer, the list, scrolling, the page New world | phone on, then `AGON_SLOW=3 python3 tests/mods/sideways_phone_test.py --pictures` | **12 checks passed** at 07:11 UTC, Android 11, arm64 app, base 0.0.27, "fireworks" on and its code loaded. Sideways the keyboard begins at 198 points from the top, and the middle of the lowest button is at 162. Android 16 (PC chip): 12 passed at 07:20 UTC |
| What is on the device, `src/mods/library.goose`: installed mods with automatic tags, copies, sharing, importing, bin, versions | `python3 scripts/test.py mods/library` | passed, 32 s (almost all of it compiling). 229 mods: reading them 6.0 ms, hashes of all their files 10.8 ms |
| Packs and load order, `src/mods/packs.goose`, `order.goose`: turning on with needs, circles, clashes, moving, sorting, settings and conflict choices that reach the data, two versions of one mod, update with undo, a pack as one file, labels | `python3 scripts/test.py mods/packs` | passed. A pack taken to a second device gives the same order and the same world hash. 200 mods (fast compile without optimising): load order 5 ms, the whole start 31 to 45 ms |
| Finding mods, `src/mods/search.goose`: every filter with its opposite, sorting, chips | `python3 scripts/test.py mods/search` | passed. A search among 519 mods: 2.3 ms |
| Mods arrive, change and break while the game runs, `src/mods/code.goose`, `live.goose`: compiling in the background with a cache, a saved file takes effect, a mistake is told and the last good version keeps running, a mod with a fault is left out, a start without mods after a crash | `python3 scripts/test.py mods/live` | passed. A data mod is on after 4.9 ms, a saved data file after 297 ms; new code after 222 ms, a saved code file after 498 ms, a mistake told after 479 ms; a new folder in `mods/` is in the list after 201 ms; the next start takes the C text from the cache: 2.7 ms |
| The bridge, `src/mods/turns.goose`, `bridge.goose`, `memory.goose`: all 52 functions, 24 kinds of actions, events, `State` in the world, faults, wrong names, the six examples, settings | `python3 tests/mods/bridge_test.py` | 9 of 9: the three code templates run too, panels never cover each other or an open page, and their cross folds them. In the test every other package is a double made from its block in `docs/ARCHITECTURE.md` |
| The pages, `src/mods/pages.goose`: mods, settings, questions before a change, conflicts, load order, packs, bin, sharing, files from others, the start after a crash | `python3 tests/mods/pages_test.py` (`--show` prints every page) | 16 checks passed at 07:36 UTC, 42 s (almost all of it compiling); the cross, Back and Esc too. Its rule for the layout is new since the buttons stand beside the list: a list is 280 points wide or more, a column of buttons 200 or more and at least one button high (48), and no two cards lie on each other. Two devices: a pack shared by the first gives the second the same world hash. With 516 mods an open page costs under 0.01 ms per frame; making it again 0.37 ms on average, 5.2 ms at most |
| Playing together, `src/mods/together.goose`: the list of the host, the question to the guest, files by hash, changes in one tick, `Shared` for guests, a guest takes over, a world remembers its pack | `python3 tests/mods/together_test.py` (`--show` prints both sides) | 5 checks passed; about 3 minutes with compiling. Two programs with a real socket; `session` and `net` are doubles. The host changed its mods four times, and every tick ran with the same data on both sides. 10 harmful lists refused. A trusted host is not asked about: only this very key, never for graphics or engine code, also after a restart, and it can be taken back. `Shared` took 2.0 to 2.7 KB a second; the budget is 2 KB, new code on a guest asks for everything again |
| The checker, `scripts/check_moddable.py`, the schemas in `mods/sdk/schemas/`, the templates in `mods/sdk/templates/` | `python3 tests/mods/moddable_test.py` | passed, 3.4 s; in the joined copy with the real packages too, 24 s. The 52 functions and 26 structs are the same in all places. 12 files of the base game, 8 templates and 12 examples have no mistake with the real structs. 11 kinds of mistakes, made in a copy, are all found |
| What mods cost in the running game | `python3 tests/mods/bridge_test.py --time` | 20 mods: 0.015 to 0.023 ms per frame on average, 0.063 to 0.096 ms in a tick with 29 orders. Without mods 0.0003 ms |
| **The whole game with real mods**: the page Mods, turning on, code, rules, a material, building, a panel with a button, a saved file, a mistake, closing, starting again | `python3 tests/mods/whole_test.py` (`--pictures` saves what the window shows, `--show` the log) | 16 checks passed at 06:39 UTC with the base 0.0.26: new code runs 0.3 s after the tap. Before, in the joined copy: 21 checks passed at 02:06 and at 02:14 UTC, 47 s, with everybody's newest work. New code runs 302 and 534 ms after the tap, rules after 100 ms, a saved file after 0.9 and 1.0 s; the longest picture while a mod is turned on: 16 and 53 ms on a computer without a graphics chip; the world remembers `State` over a restart. A hook `sky` is in the picture 5.6 and 2.1 s after it was turned on (5 shaders; 1.5 s and more of it is the software driver making them ready, `agonc` needs 0.4 to 0.5 s). A mistake in it is named with file and line, and the hook is back 1.4 s after the repair |
| **Two whole games together**, in the joined copy: Ana opens her world with two mods, Ben joins without any | `python3 tests/mods/whole_together_test.py` (`--pictures`, `--show`) | 15 checks passed at 02:11 UTC, 1 min 41 s, with everybody's newest work. Ben is asked 41 ms after "Let in", and has fetched and compiled the mods 2.0 s after his yes (1.2 s at 02:08, 0.9 to 1.0 s before). Both see the same number, his tap reaches her world, a saved file changes both after 1.5 to 1.6 s, no tick differed. He leaves, and his own world is there again at once. He switched on "Always trust", so he gets her new mod without a question when he comes again (5.8 s after "Let in", most of it the world). At 02:08 the test itself gave up too early: WS8's new page shows only "Cancel" while the world arrives. It waits for that now |
| **The whole game with mods as an Android app**, in the joined copy: Android 16, a virtual phone with a PC processor, used with a finger | `python3 tools/phone.py on android-16`, then `python3 tests/mods/whole_phone_test.py` (`--pictures`, `--show`), at last `python3 tools/phone.py off` | 20 checks passed three times this night: 00:12, 00:55, and at 02:14 UTC with everybody's newest work, 2 min 27 s; the phone starts in 58 to 165 s. New code runs 1.3 to 1.8 s after the tap, rules after 0.4 to 0.6 s, a saved file after 2.1 to 2.3 s (every tap goes through `adb`, and the phone draws without a graphics chip). Compiled there, run there. When other machines on the same host took much processor time, single taps got lost and Android ended the game while it closed (it gives an app about two seconds); the test says so with a NOTE and checks that nothing is lost. The page Mods, searching with Android's keyboard, Back, going to the home screen and coming back, swiping away, starting again |
| **The arm64 app of real phones with mods**, Android 11, a virtual phone with a translator | `python3 scripts/build_android.py --try`, `python3 tools/phone.py on android-11`, then `AGON_SLOW=3 python3 tests/mods/whole_phone_test.py` | **20 checks passed at 07:07 (`-inside`) and 07:12 UTC (`-sideways`), base 0.0.27**: the game compiles the mods by itself. Code runs 4.5 and 4.7 s after the tap, gravity 9.81 becomes 3.7, "fireworks" is loaded after 2.8 s, a saved file after 3.2 s, a mistake is named with its line, and after a new start the mod remembers |
| The game of this branch alone still starts and passes WS1's tests, now with the real data layer, `mods::boot` and `mods::poll` | `python3 scripts/test.py app` (alone: see below) | 5 tests passed with the base 0.0.17. `app/check` failed at first ("the program complains"): `render` does not read `light/` while the landscape is off, so 20 fields of the base game looked like mistakes. The log leaves fields of the base game out now that nobody has read yet; `check_moddable.py` checks them |
| Shader hooks: `native/mod/shaders.cpp`, `src/mods/hooks.goose` | `python3 tests/mods/shader_test.py` (`--picture <hook.glsl> <from.png> <to.png>` puts a `finish` hook on a picture) | passed at 01:58 UTC. All 47 shaders of the engine: 0.55 to 1.1 s, valid. One hook: 0.2 to 0.4 s. The results run on the software driver and give the right numbers: two mods in both orders, an endless loop stopped after 945 rounds, matter through the exact pass. 16 kinds of mistakes, each with file, line and a plain sentence, 0.3 s; the mod without a mistake is built all the same. Built for Windows, arm64 and the virtual phone, started only on Linux so far |
| Contracts | `python3 scripts/contracts.py check` | passed: 14 packages, 4 stand-ins |

`python3 scripts/test.py data mods` runs the contracts and all of these tests together. With the base 0.0.17 it takes more than 8 minutes here, because every test compiles a larger program.
So give it time, or run it in parts, as on 2026-12-24 between 00:31 and 00:55 UTC: contracts, data (3), library, packs, search, together, live, bridge, pages, moddable, unit. All passed in the end. `mods/moddable` failed once: since 0.0.17 the game reads `sounds/`, and the example Honey used two fields that nobody reads (`file`, `on_pour`). They are out of the example, and `data/merge` brings its own sound file and event now.

`scripts/test.py app` failed once ("the window stays empty after it was hidden") while two other heavy tests ran on the same four
processors, and passed alone, with and without my change. It waits a fixed 1.5 s for the window. Run it alone.

Sizes: `libagonc.so` 6,560,864 bytes and `libagonmod.so` 512,368 (both arm64), `agonc.dll` 6,608,384, `agonmod.dll` 610,816.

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
- `ui/`, `sounds/`, `parts/`, `tools/`, `controls/` and `text/` have no JSON schema: the packages that own them do not read them yet.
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

A real phone. A real Windows PC. Playing together over a real network, with bad lines, or with more than one guest, in the whole game. Playing together on the arm64 app.

## Requests to other workstreams

1. **WS1, build: done in this landing, by WS2.** What it holds: `mod.c` and `AGON_MODS` in `scripts/program.py`, `agonc` and `libagonmod` beside the program
   and in the APK, the rows for the pages in `src/app/app.goose`, and `src/app/pages.goose` asks for its own items only (it read all of `light/`, so each field of the
   renderer counted as a mistake: 30 of them). Checked on Linux with 18 checks. Pin the Goose source, later glslang. Publish
   `agonmod-source-v<version>.zip` (`build.py source <file.zip>`), because TinyCC is LGPL.
   New in it since 22:46 UTC, found on the virtual phone:
    - `native/platform/compile.c` (WS1's folder, written anew by WS2 on the branch): it loads the library of the compiler and starts no program. Before, the compiler was a program: SDL cannot start one on Android,
      `posix_spawn` could, and the translator of Android 11 crashed on it.
    - `scripts/standin/ui.goose` (WS1's file, on the branch): `write_text` holds the rule for long lines, see above.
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
