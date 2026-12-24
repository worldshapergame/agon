# WS1 — Foundation, GPU Core, Shell & Ship ("Shipwright") — status

## Handover (read this first)

Last update: 2026-12-24 13:30 UTC. **Landed: 0.0.26 (`6981ac3`).** Next: WS2 applies `ws1-for-ws2.patch`, WS3 lands v0.0.30; then, with the owner's word, merge that and nothing else, run all tests, land. Still open: a tick on the phone under 16.7 ms. It is at 45.6 on the virtual phone, which draws in software: 2.7 times too long.

### Where it stands, 2026-12-24, 12:38 to 13:38 UTC (no landing in this turn)

**Before WS1 may land: WS2 must apply [`ws1-for-ws2.patch`](ws1-for-ws2.patch).** Without it `mods/whole_phone_together` fails, and then my own runner stops my own landing. **The patch alone is not enough.** With it the menu works (its last form of 13:23: three runs of three, five times each), and then the same test fails at its next check, "both see the same number, two seconds apart at most", in every run so far, because the phone falls behind (see *For WS8* below). So one of these has to come, too: WS8 lets a slow guest catch up, or WS2's test asks less of a phone without a graphics chip.
Then the owner's word, and then only on top of WS3's v0.0.30.

| Job | State |
| --- | --- |
| The whole run on the merged state, with the real virtual phone | **146 tests: 145 passed, 1 failed, none "not tested", 1,926 s** (12:38:35 to 13:10:41 UTC, one run, code `391ae6e`; 232 s of it compiling, 294 s waiting for the phone). `world` (33) and `matter` (35) are in it, all passed. **Failed: `mods/whole_phone_together`**, the known fault of the test itself: it presses Back once too often and leaves the game. That is WS2's, with the patch. `mods/whole`, which failed last time beside the starting phone, passed. Commits after `391ae6e` change only this file and the patch for WS2 |
| The new order on the real virtual phone | **proven.** The other 144 tests were done at 13:01:36; only then `test.py` switched the phone on by itself. It was on after 294 s (beside other tests it had taken 618 s). Then one test at a time, and the phone went off by itself. A watcher looked once a second which tests run, see below |
| A test that tests nothing stops the run | **proven with the real program.** `test.py --stop` with a phone that really cannot start (its folder lay on a disk with 2.0 GB; the emulator wants more): `NOT TESTED`, the test behind it is not run any more, exit code 3. `land.py` lands nothing then (`app/land` has that case) |
| Older numbers | "139 tests, all passed" (11:26 UTC) was 137 passed and 2 not tested, see below |

The last lines of the whole run, as they came (the log of the failed test left out):

```
ok      world/view (9.6 s)
        switching a virtual phone on …
ok      a virtual phone is on (294 s)
FAILED  mods/whole_phone_together (123.3 s)
ok      mods/whole_phone (126.7 s)
slow    longer than 120 s: mods/whole_phone_together 123 s, mods/whole_phone 127 s
146 tests, 1 failed (mods/whole_phone_together), 1926 s
exit code 1
```

What the watcher saw (it began 9 s after the phone was switched on):

| UTC | Phone | Tests that ran |
| --- | --- | --- |
| 13:01:45 to 13:06:28 | starting | none |
| 13:06:29 to 13:08:32 | on | `whole_phone_together` alone |
| 13:08:33 to 13:10:39 | on | `whole_phone` alone |
| 13:10:45 | off, looked at by hand | none |

The run in which a test could test nothing (13:10:44 to 13:10:57):

```
        switching a virtual phone on …
NO PHONE  starting android-16 …
FATAL        | Your device does not have enough disk space to run avd: `agon`.
NOT TESTED mods/whole_phone_together (0.4 s)
    not tested: no virtual phone is on. python3 tools/phone.py on android-16
stopped 1 tests were not run
2 tests, 1 NOT TESTED (mods/whole_phone_together), 12 s
exit code 3
```

**For WS8: a guest on a slow phone falls behind the host.** **On the virtual phone it falls further and further behind.** Measured with my patched copy of WS2's test: the computer is the host, the virtual phone the guest, both numbers read every 3 s for 27 to 39 s, nothing else running (13:18 to 13:30 UTC):

| Run | Ticks a second, computer | Ticks a second, phone | Pictures a second, phone | Pictures times 8 | Behind at first | Behind at the end |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | 59.3 | 40.0 | 5.1 | 41 | 6.1 s | 18.7 s |
| 2 | 59.6 | 55.7 | not in the log |  | 2.3 s | 4.0 s |
| 3 | 59.7 | 39.4 | 4.7 | 38 | 5.2 s | 14.3 s |
| 4 | 58.7 | 29.3 | 3.6 | 29 | 7.2 s | 20.4 s |

- **The most likely place:** `src/session/session.goose:351`. A guest that is behind gets 8 ticks for each picture, not more. The ticks measured are the pictures times 8, where the log has both. So a guest that draws fewer than 7.5 pictures a second cannot keep up, however quick its ticks are. Not proven to the end: I did not try another number there, it is WS8's file
- **Run 2 was easier:** in that run the phone's log has no large picture of the land after it joined; its shaders were still being made after 42 s
- **WS6's remedy is not enough here.** `rests()` in `src/main/game.goose` gives the world twice the time of a land picture before the next one, on drivers without a chip. It counts the time of the chip (by the log about 30 to 60 ms here), but a whole picture takes 140 to 250 ms on this phone
- **Nobody tells the player.** `docs/MULTIPLAYER.md` §5 says a device that cannot keep up "falls behind and is told so". The log of the phone has no such line, and I found no code for it
- **A real phone:** not measured. Above 7.5 pictures a second this limit is not reached

### Where it stands, 2026-12-24, 11:38 to 12:38 UTC (no landing in this turn)

| Job | State |
| --- | --- |
| Merge of v0.0.29 (`dc95afe`, WS6) | **done, `1a9cf8d`.** Exactly the five conflicts that were predicted, nothing else. In `native/vk/vk_pipeline.c`, `tests/render/store_test.c`, `.goose` and `THIRD_PARTY.md` I took mine: WS6's side of each is byte for byte an older state of my own file (compared by hash with `8e23b9b`, `a3a942f`, `2967726`), so nothing of WS6 is lost. `images/INDEX.md` was made again by the tool. `platform/sources/` and `agonmod-source-v0.0.28.zip` go: `artifacts/` holds the same source for 0.0.23 to 0.0.28 |
| WS6's repair in `native/platform/window.c` | **in, the file is byte for byte WS6's.** Seen on the virtual phone in the merged state (12:10 UTC): Home button while playing; 4 s later the world's file is still the old one, at 7 s it is written (5.6 s after Home, 5,648 to 8,368 bytes), nothing is drawn meanwhile, and 20 s later the game is back with the land (picture `images/*-android16-merged-0029-back-after-home-button.png`). Plain v0.0.28, tried the same way: it drew on behind the home screen (29 pictures in 5 s, by its own log), and the file was not written within the 4 s I looked |
| `whole_phone_together` on plain v0.0.28 | **fails there, too: two times of two, at the same line.** So it is WS2's test and goes to them, with the evidence below and a patch. The game does what `UI_SPEC.md` says |
| "Not tested" counted as passed | **closed, `a337a00`.** It is counted by itself, named in the last line, and the exit code is 3, so `land.py` lands nothing |
| Tests on the phone | **one after the other, at the end, beside nothing else.** `test.py` switches a virtual phone on when all others are done, and off at the end (`e8da5c2`). My first form started it beside the others: that took so much of the processor that `mods/whole` failed. The price: a landing takes 6 to 10 minutes longer, and it needs `/dev/kvm`; without a phone nothing lands |
| All tests on the merged state | **not all: 78 of 146 tests, 12:15 to 12:36 UTC, on `68b620f`.** **76 passed, 2 failed, none "not tested", 1,269 s** (340 s of it compiling). `mods/whole_phone`: passed (20 checks, 144.8 s). The two were run one after the other, on a phone that `test.py` had switched on itself. **Failed:** `mods/whole_phone_together`, the fault below, WS2's; here already at its first page, because it was the first start on a new phone. And `mods/whole`: two shaders took 41 and 45 s while the phone started beside it; **alone it passes, 45.3 s** (12:37), and `test.py` no longer starts a phone beside others. The new order (phone after all others) has only been run with a double, not yet with the real phone. **Not run on the merged state: `world` (33) and `matter` (35)**; there was no time left, because I had switched the phone off by mistake and waited 10 minutes for it again. Their files are WS6's v0.0.29, byte for byte, and they use `vk_pipeline.c`, which is mine. The whole run belongs before my landing, and `land.py` does it |

**What the gap means for older numbers.** `mods/whole_phone` and `mods/whole_phone_together` are in the base since 0.0.23 at the latest. Every whole run since then that had no phone on counted two too many: "139 tests, all passed" was 137 passed and 2 not tested. That holds for the runs of all chats, not only for mine. All other tests were looked at for a way out before their end:

- Six tests of mine (`app/check`, `desktop`, `lost`, `shell`, `taps`, `audio/game`) and WS2's `mods/whole`, `mods/whole_together` leave at once where there is no Linux. All our runs are on Linux, so there they really tested. They say "not tested: " now
- `session/crash_test.goose:65` (WS8) leaves where a second process cannot be started, with other words. On Linux it runs. **For WS8:** let it print `not tested: ` there
- Some tests do less when a variable is set (`AGON_ONLY`, `AGON_LOOK` and others). A whole run takes these variables away now, and says so
- `app/runner` is new: small tests of its own, played by the real `test.py`. Four old faults, put back on purpose, were each noticed: "not tested" as passed, exit code 0 for it, phone tests side by side, a phone that stays on (tried with the first form, 11:46; the second form passes the same tests and one more)

**Why `whole_phone_together` failed: the test leaves the game by itself.** The menu is not lost, as I wrote at 11:38; the game is not in front any more.

- **Plain v0.0.28** (`git archive c58c7d9`, built from nothing in a folder of its own; `vk_pipeline.c`, `save.goose`, `window.c` and the test compared by hash with the commit): **failed two times of two**, 12:01 and 12:03 UTC, at the same line with the same words as with my work (two of two, 11:33 and 11:37)
- **At the failure Android's home screen is in front** (`com.android.launcher3`), in both runs. What the test pressed, seconds after its beginning (12:01):

| s | Pressed | Buttons afterwards |
| --- | --- | --- |
| 68.8 | *Play together* | the page opens: *Leave* … |
| 70.2 | Back | the quick menu comes |
| 71.8 | **Back, in the quick menu** | **the game leaves the screen.** `UI_SPEC.md` §4.5 wants it so: "from menu → background the app", and `src/app/app.goose:103` does it |
| 77.8 to 111.5 | Back, 17 times | nothing: they go to the home screen |

- The loop of the test presses Back as long as *Play together* is there, and that button is in the quick menu. On the computer the same key (Escape) only closes the menu, so there the test is right. `whole_phone_test.py` knows this and takes the cross
- **No record says that this test ever passed.** `docs/status/ws2.md` line 175 names "Playing together on Android" among the things that were not tested. With no phone on, it counted as passed: the gap above
- **For WS2: [`ws1-for-ws2.patch`](ws1-for-ws2.patch)**, two places in the test, and a missing folder that hid the real message behind a `FileNotFoundError`. I did not put it into their files. **With the patch on the merged code** (12:15) the fault is gone: *Play together* opens at the first tap, five times of five. Two earlier forms of the patch were not good enough, both because they pressed Back a second time: after a first start the software driver kept the game waiting for 35 s, and the list of players changed the buttons in the wrong moment
- **Behind it a second one shows up, never reached before:** `both see the same number, two seconds apart at most: 2113 1683`. The phone sees the number of the computer 430 ticks late, 7 s. One run, with a compiler beside it. My first guess, the dear tick of 45.6 ms, was not the best one: see *For WS8* above. **For WS2 and WS8:** shall a slow guest skip, or may the test be milder on a phone without a graphics chip?
- **My first plain run (12:00) does not count:** my own recorder had cut the waiting time of the test from 40 to 20 s

### Where it stands, 2026-12-24, 10:37 to 11:37 UTC (no landing in this turn)

| Job | State |
| --- | --- |
| All tests on the merged state | **139 tests, all passed, 1,114 s, on `c334c44`** (base v0.0.28, begun 11:08, ended 11:26 UTC, one run, nothing cut short). Two of the 139, `mods/whole_phone` and `mods/whole_phone_together`, only say "not tested" when no virtual phone is on, and count as passed: only the other 137 tested something in that run. **With the phone on, afterwards:** `whole_phone` alone: **passed, 20 checks, 80 s** (11:35). `whole_phone_together`: **FAILED two times of two** (11:33 and 11:37, the second time alone on the phone). The named fault is below this table.<br>A run before it, on `69ba5aa`, was stopped by me at its first failure: `app/check` still expected the store file that is no longer written. The test knows the new rule now |
| The slow first start of 52.7 s | **the machine, not the game.** Evidence below |
| The store when the driver hands back nothing | **done, tested:** nothing is written any more when the driver hands back up to 64 bytes. Before 163 ms in one start (middle; up to 2,720), now 1 to 2.5 ms. Table below |
| Ready to land | **both commits are in, on 0.0.28.** `2967726` (source of TinyCC inside every APK): in, `git merge-base --is-ancestor 2967726 HEAD`. WS8's `07182ec` (worlds of 0.0.27 open again): in as `cc8672c`, the same three files, taken with `cherry-pick -x`; `tests/session/save` has the case.<br>**After WS6 has landed** I merge the base: in `native/vk/vk_pipeline.c`, `tests/render/store_test.c` and `.goose` take mine (theirs is byte for byte the form I began from), in `THIRD_PARTY.md` mine, too, `platform/sources/` goes (it is in `artifacts/` now), `images/INDEX.md` is made by the tool. Then all tests again, then land. WS6 (`6b2cfc9d`) has both commits, WS3 (`eb9beeb4`) neither, looked at 10:56 UTC |

**Solved at 12:03, see above: the test leaves the game by itself.** What I wrote at 11:38 about "the menu does not come back on the phone of the guest" (`mods/whole_phone_together`, a phone joins a world of the computer). The phone joins, gets the mods, sees the counter and opens *Play together* the first time. Then the test closes the page and opens it again, five times in a row. In one of these the menu does not come for 40 s, though the test presses Back again and again (`"Leave" does not come; there are ['Say hello', 'x']`). The world goes on meanwhile: the counter still arrives, and pictures are drawn.

- **Not known:** the cause, and whether it also happens on v0.0.28 without my changes. Those are `native/vk/vk_pipeline.c` and WS8's one line in `src/session/save.goose`; neither has to do with the menu, but that is no proof
- **Next, before any landing:** the same test on plain `c58c7d9`. If it fails there too, it goes to WS2, whose test it is (`24c770f7`)
- **A gap in my `scripts/test.py`:** with a phone on, it starts both phone tests at the same time. Both build the same APK, and one of them then reads a half-written file ("Malformed APK", 11:31). They have to run one after the other, and "not tested" must not count as passed

**Why one first start took 52.7 s and others 37 s** (virtual Android 16, draws in software; the driver's own store emptied before each start, so all have the same work). A start has two parts: until the first real picture begins, the game works.
After that it only waits: the software driver makes machine code for the picture, on this computer, outside the phone

| UTC | Code | What was special | First picture begins | Then waits | Stands |
| --- | --- | --- | --- | --- | --- |
| 08:00 | new | phone just switched on | 12.4 | 35.9 | 48.3 |
| **10:04** | **new** | **phone just switched on** | **11.7** | **41.0** | **52.7** |
| 10:08 | old | | 7.5 | 40.2 | 47.7 |
| 10:11 | old | | 7.5 | 40.7 | 48.2 |
| 10:13 | new | | 6.2 | 31.4 | 37.6 |
| 10:15 | new | | 6.5 | 30.0 | 36.5 |
| 10:44 | new | phone just switched on | 12.5 | 33.5 | 46.0 |
| 10:45 | new | | 7.8 | 31.7 | 39.5 |
| 10:46 | new | | 8.1 | 33.6 | 41.7 |
| 10:48 | old | | 5.9 | 27.8 | **33.7** |
| 10:49 | new | **two busy programs beside it, on purpose** | 8.9 | **46.1** | **55.0** |

- **The wait follows the clock, not the code.** From 10:04 to 10:12 it was 40 to 41 s, for the new and for the old code. The same old file, byte for byte, needed 47.7 s at 10:08 and 33.7 s at 10:48: 14 s of difference that no code can have made
- **Load makes it long, tried on purpose:** with two busy programs on this computer the same start takes 55.0 s. The computer was then busy with 3.8 of its 4 processors, else with 2.9 to 3.1
- **About 5 s more come from Android itself:** three starts were the first after the phone was switched on, and in all three the first picture began after 12 s instead of 6 to 9. At 10:44 the game used 0.24 of the phone's two processors, Android's own programs 1.79 (its
  screen, start page, installing, writing to the disk)
- **The game's own log says the same:** the two large shaders took 2.3 and 2.3 s at 10:04, 1.8 and 2.1 s at 10:13. Between the first picture and the second one its log has one shader of 22 ms, nothing else
- **What I cannot show:** who loaded the computer at 10:04. Nobody wrote the load down then, and I do not see the programs of others. From now on `phonestart.py --watch` writes it beside each start
- **So: no fault of the game, closed.** What stays true: 30 to 40 s of waiting for the software driver are in every one of these starts, and say nothing about a real phone

**What storing nothing costs, and what it costs now** (virtual Android 16; `native/vk/vk_pipeline.c`)

| | Before | Now |
| --- | --- | --- |
| Reading the file at the start | 0.06 ms, 76 bytes | no file |
| Writing it | 3 to 24 ms, only at the very first start (later its content is the same) | never |
| Questions to the driver in one start | 4 to 11 rounds, two questions each | **1 question** |
| All of it in one start | **58 to 2,720 ms, middle 163 ms** (15 starts); in 6 of the 15 more than a second | **1 to 2.5 ms** (3 starts: 2.5, 1.8, 1.1) |

- **Saved: about 0.16 s in the middle, up to 2.7 s in the worst start.** A player hardly feels it: it is time of the thread that makes shaders, not of the picture, and the long waits come after the first picture
- **Not the file was dear but the question.** The driver of the virtual phone answers only when it has finished the picture it is drawing, and in software that is about a second
- **The rule:** up to 64 bytes hold no shader (the driver's own head has 32, the virtual phone gives 20, Mesa's driver for Adreno 36 before its first shader; with one small shader of ours it hands back 3,790 bytes or more, five tried). Then nothing is written, and the driver is asked again only
  when four times as many shaders are made, and when the game ends. My first try asked again at twice as many: that fell into the first pictures and cost 866 and 881 ms, so I threw it away
- **The Xiaomi keeps its store:** a driver that hands shaders back is asked and written exactly as before, from the first answer on. An old file with nothing in it is deleted at the next start
- **Test:** `render/store`. A driver that hands back none: 6 shaders, no file, the old small file is gone. Then the same driver begins to hand them back while the game runs: the file is there with all six. And when it begins only at the end: there, too

### Where it stands, 2026-12-24, 09:49 to 10:49 UTC (no landing in this turn)

| Job | State |
| --- | --- |
| The base v0.0.28 (`c58c7d9`, WS4) | **merged, clean**, no conflict: `d9dc88d` |
| Why the store has 76 bytes | **found:** the driver of the virtual phone hands back no shader, only its own name. An Adreno driver hands back megabytes; see "Does a driver hand back its shaders?" |
| `new` and `old`, first and second start | **were not lost:** both ran to the end at 08:00 to 08:19 UTC and are in the tables below. Run again all the same, one at a time: six rows below |
| The source of TinyCC | **For 0.0.23 to 0.0.28 in `artifacts/`** (one file, with a table), **for 0.0.28 also beside its APK** in the main folder. `check_source.py` says right for 0.0.25 to 0.0.28; 0.0.23 and 0.0.24 have the same library, their licence text lies only in `assets/sdk/licenses/`. **Inside the APK:** in every one that this branch builds, proved at 10:19 UTC on a build of the merged state (10.07 MB). The six published files themselves cannot be changed any more |
| Which patch | WS2's `ws2-for-ws1-source.patch` (`0c345586`), in since `2967726`, with the source inside the APK and the check added. **WS6, WS3, WS2: whoever lands first, please `git cherry-pick 2967726`**, else the next versions come without the source again. Tried by Git at 10:02 UTC: no conflict on any of the three branches |
| Tests of the merged state | `gfx`, `render`, `app`, `host`, `matter`: **60 of 60 passed** (754 s, to 10:36 UTC). **Not run on this state:** `world`, `session`, `mods`, `player`, `net`, `audio`, `core`, `data`; the full run belongs to the landing |

**Third series, one run after the other, 2026-12-24 from 10:03 UTC** (virtual Android 16, newly started, **draws in software**; the same two apps as at 08:00: the land of WS6's `bf2d5fb`, only `vk_pipeline.c` differs). Seconds; page: from the start of the app;
the others from the tap on *Start*. "Driver's store emptied": the software driver keeps finished shaders on this computer, outside the phone and the game; `--cold` empties that before a start

| Code | Start | Driver's store emptied | Page | Rough view | Real picture begins | It stands | Our store |
| --- | --- | --- | --- | --- | --- | --- | --- |
| **new** | first | was empty | 6.5 | 4.1 | 11.7 | 52.7 | 76 bytes |
| **new** | second | no | 9.2 | 11.1 | 30.5 | 30.5 | 76 bytes |
| old (v0.0.27) | first | yes | 4.2 | 2.2 | 7.5 | 47.7 | no file |
| old (v0.0.27) | second | yes | 3.7 | 2.2 | 7.5 | 48.2 | no file |
| **new** | first | yes | 4.1 | 1.2 | 6.2 | 37.6 | 76 bytes |
| **new** | second | yes | 3.5 | 1.7 | 6.5 | 36.5 | 76 bytes |

- **On the virtual phone the store gains nothing, and that is measured now.** With the driver's store emptied, the second start is as long as the first: `old` 48.2 and 47.7 s, `new` 36.5 and 37.6 s. The quick second starts of 08:00 to 08:20 UTC
  came from the driver's store on this computer, not from the game
- **`new` 37 s and `old` 48 s are no proof that `new` is quicker.** One run each, one after the other, on a computer that others use, too; the first run of `new` took 52.7 s
- The second row was disturbed by myself: a push ran beside it. At 08:02 UTC the same start had rough view 2.4, real picture 9.8, stands 11.8 s
- The game never crashed, and none of the 36 pictures was black. Before the series the whole virtual phone went down once, at 09:57 UTC, while my own small test program (`cache.c`) ran on it with `world/blocks`; I did not look for the cause
- **For WS6, only seen:** in the last picture of `old`, 99 s after *Start*, the sky is dark blue-green instead of blue (`images/`, 10:20 UTC). I do not know whether that is the evening

**Does a driver hand back its shaders?** Asked directly, without the game, with the game's real shaders (`tools/ws1/cache.sh`, 09:52 to 10:17 UTC). Two runs: the second one gives the driver what the first one got back

| Driver | Shaders | First time | Handed back | Second time |
| --- | --- | --- | --- | --- |
| The virtual phone's (llvmpipe, Mesa 26.2) | six of `render` | 0.1 s | **20 bytes: a piece of its name, no shader** | 0.2 s, nothing gained |
| Software driver of this computer (lavapipe 25.2.8) | `world/blocks` | 1.6 s | **32 bytes: its name, no shader** | 1.7 s, nothing gained |
| **Mesa's driver for an Adreno 810** (Turnip 26.3.3, the chip only played) | `world/blocks`, `world/bake` | **21.6 s** | **1,113,726 bytes** | **0 ms** |
| the same | the 83 others of `render`, `world`, `matter` | **63.5 s** | **4,463,278 bytes** | **1 ms** |

- **So the 0 kB are not a fault of our code.** The store file is our head (56 bytes) and what the driver gives. The virtual phone's driver gives nothing worth keeping, whatever we do
- **The real Xiaomi, in one line:** its Adreno 810 should hand back several megabytes and skip nearly all the waiting at the second start; **not measured**, because it runs Qualcomm's own driver and not Mesa's, and I found no published number for that one
- Our 76 bytes, looked at: 56 are our head, the other 20 are the beginning of the driver's own 32-byte head (`20 00 00 00 01 00 00 00 05 00 01 00 …`, then "26.2"), cut off by the driver. No shader is in there
- Seconds are of this computer, one thread; the chip's own processor needs other times. What counts is: megabytes back, and nothing to make the second time
- **What proves it on the Xiaomi:** WS6's trial app (`artifacts/Agon-v0.0.27-TEST-f25381c-ws6.apk` on their branch) has the same `vk_pipeline.c`, byte for byte. Start it, wait until the land stands, close it, start it again: is the second wait short, the driver hands its shaders back. In the log it is the line
  `… kB of stored shaders are there`; 0 there would mean that Qualcomm's driver keeps them itself or not at all

### Where the three jobs of 2026-12-24, 07:49 to 08:49 UTC stand (no landing in this turn)

| Job | State |
| --- | --- |
| 1. The report of the tick | **done**, the table below. It was pushed at 06:33 (`2a47994`), all eight runs, nothing is missing |
| 2. Shaders are kept, three at once | **on my branch, green, measured** on the virtual phone: with a trial driver as slow as we guess for a phone, 54 s instead of 119 s until the real picture on a first start, 9 s instead of 119 s on a second one. **No real phone has run it** |
| 3. The source of TinyCC | **done on my branch, proved on an APK**: inside and beside every APK that this script builds, and for the published ones in `artifacts/`. It reaches the shared base only when I land |

**2. Finished shaders are stored while the game runs, and up to three are made at once** (`native/vk/vk_pipeline.c`)

- **It is WS6's file, word for word** (their branch, `bf2d5fb`), not the two patches. WS6 took its patch back and put a newer form into its own code: stored as soon as two seconds of work would be lost, three threads, the longest first, and
  a file that is damaged or from another driver is not shown to the driver. WS3's patch for three threads fits only on the older form, and is not needed any more. WS6 lands before me: the same file on both sides gives no conflict
- Test: `render/store` (WS6's too, their state of 08:26 UTC, `72816f9`), with a driver that behaves like a phone's. All 23 tests of `gfx`, `render` and `app` passed at 08:33 UTC (158 s). Of `matter` 9 of 9 passed until 08:46 UTC. **Not run on this state:** `world`, `session`, `mods`, `player`, `net`, `audio`, `core`, `data`; the full run belongs to the landing
- **Tried to merge with WS6's newest state (`72816f9`):** only `images/INDEX.md` conflicts, and the tool makes that again (`python3 tools/screenshot.py --index`)

**Measured on the virtual Android 16, 07:59 to 08:27 UTC. It draws in software.** Seconds after the tap on *Start*. The land comes from WS6's branch (`bf2d5fb`), because the base itself draws none yet; only `vk_pipeline.c` differs between the files.
Command: `tools/ws1/phonestart.py`. One run each, so read whole seconds, not tenths

**A phone with a slow driver, as a trial.** The same game with a wait in front of each shader, as long as WS6 guesses for a phone (`blocks` 48 s, `bake` 42 s, the others 1.4 s each). It is a guess, not a phone

| Shader code | Start | Rough view | Real picture begins | It stands | Store |
| --- | --- | --- | --- | --- | --- |
| before | first | 1.8 | 118.8 | 121.0 | none |
| before | second | 1.7 | 118.7 | 121.4 | none: **as long as the first start** |
| new, one thread | first | 9.4 (again: 2.2 and 1.7) | 130.3 | 136.0 | 632 bytes: the names of 72 shaders |
| new, one thread | **second** | 1.9 | **8.8** | **14.4** | 632 bytes |
| new, three threads | first | 2.1 | **53.8** | **58.1** | 632 bytes |
| new, three threads | **second** | 1.6 | **6.9** | **11.3** | 632 bytes |

**The virtual phone with its own driver**

| Shader code | Start | Rough view | Real picture begins | It stands | Store |
| --- | --- | --- | --- | --- | --- |
| new, the very first run | first | 4.0 | 12.4 | 48.3 | 76 bytes |
| new | second | 2.4 | 9.8 | 11.8 | 76 bytes |
| new, again | first | 1.7 | 7.5 | 9.5 | 76 bytes |
| new, again | second | 2.3 | 9.9 | 14.5 | 76 bytes |
| before | first | 3.2 | 9.9 | 12.7 | none |
| before | second | 1.6 | 6.7 | 9.6 | none |

- **What it means:** between the two starts the game was ended hard, as Android ends an app in the background when it needs the room. The code before stores only when the game closes in order, so after a hard end the player waits the full time again.
  With the new code only the first start is long. I did not measure a start after an orderly end; there the code before should have its shaders, too
- **The first start gets shorter only with three threads.** The virtual phone has two cores, and there the rule (half the cores, at most three) gives one. The three-thread rows are a trial that always takes three
- **The rough view does not get slower:** 9.4 s was one disturbed run. Tried again by turns: new 2.2 and 1.7 s, before 1.6 s
- **A first start that is ended early is not lost:** ended hard after about 30 s, 34 finished shaders were already in the store (328 bytes)
- **With its own driver there is no gain to see,** and there cannot be: this driver gives the game nothing to store (76 bytes are the head of the file and an empty list). It keeps its shaders itself, outside the game; that is why the later runs are quicker, first starts too

**What the virtual phone cannot show, plainly:**

1. How long a real chip needs for the shaders. 48 and 42 s are WS6's guess from Arm's compiler
2. How big the store gets on a real phone, how long writing it takes, and how much of it the driver accepts at the second start. Some drivers may give little
3. Three threads on eight cores, and what they do to heat and to the game's own pictures
4. How quickly a real chip draws the land

So the first number that counts is a first and a second start on Philipi's phone. The game writes both into its log (`land: picture 1 begins … s after Start`)

**One black picture, not explained (for WS6):** in one of 12 starts the screen was fully black just after `land: picture 2 begins` (second start, own driver, 08:02 UTC). I took only one picture there, so I do not know how long it lasted.
In the last eight starts I took six pictures each, over 40 to 65 s, and none of the 48 was black. I did not look for the cause: the code is WS6's

**3. The source of TinyCC** (LGPL-2.1)

- `scripts/build_android.py` puts it **inside** every APK (`assets/docs/licenses/agonmod-source.zip`, 1.05 MB) and, when it lands, **beside** it (`agonmod-source-v<version>.zip`, WS2's patch). The PC packages get it, too (`build_pc.py all`, looked into both, Linux and Windows: the same file as in the APK; the comparison bit for bit is only for the APK)
- **The proof is a command:** `python3 scripts/check_source.py`. It builds `libagonmod.so` in an empty folder, with TinyCC from that file, and compares it with the one in the APK, bit for bit. The build does it with every APK and makes none without it.
  Tried with a wrong file, too: one changed word in TinyCC, and it refuses
- **Proved at 08:28 UTC on an APK that was built with it** (`build_android.py --try`, 94 s, 8.58 MB, the state of this branch): the source lies inside, 209 files, and the library built from it is the same, bit for bit
- **Of the published ones, 0.0.27 is the newest.** Its source lies beside it on this branch, and the same check says right. It is **not inside** that APK: the check without the second file says `NOT RIGHT`. Inside begins with the first version that lands with this script
- **0.0.23 to 0.0.27** all have the same library (`3921307d99e5…`), so one source file serves them all, 0.0.28 too: `artifacts/README.md`
- **Gap until I land:** WS4, WS6 and WS3 land before me with the old build script, so 0.0.28 to 0.0.30 come without the source again. **The way out: the first of them takes one commit along, `git cherry-pick 2967726`.** Tried by Git at 08:31 UTC on the
  newest states of WS4 (`0bff62a`), WS6 (`72816f9`) and WS3 (`7e21b8f`): no conflict on any of them (only the merge, I built no APK there). If nobody takes it, two commands per APK afterwards: `artifacts/README.md`

### The tick of the landed version (0.0.26, `6981ac3`), measured 2026-12-24 06:15 to 06:31 UTC

**The landed version is not under 16.7 ms and not close.** The middle of its four runs is 45.6 ms: 2.7 times too long, 28.9 ms too many. Its best second is 29.1 ms, still 1.7 times too long; its worst run has 83.1

**All these numbers are from the virtual Android 11, which draws in software** (two cores of this computer; *Check this phone*, solver scene, 25,536 particles). One series, old and new code by turns. All nine sums were right in all
eight runs

| UTC | Version | Commit | Code of the tick | One tick in each second, ms | **Middle** | Best second | Yardstick | Taken by others |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 06:17 | 0.0.18 | `7b5dc58` | old | 123.1, 105.7, 96.7, 100.8 | 103.2 | 96.7 | 3092 | 3 % |
| 06:19 | **0.0.26** | `6981ac3` | **new** | 41.5, 46.3, 71.1, 58.6 | **52.5** | 41.5 | 2460 | 4 % |
| 06:21 | 0.0.23 | `31e3a28` | old | 76.3, 61.5, 137.3, 148.1 | 106.8 | 61.5 | 4008 | 4 % |
| 06:22 | **0.0.26** | `6981ac3` | **new** | 34.6, 33.4, 29.1, 35.0, 37.9, 34.0, 33.1, 33.1, 34.9, 35.3, 46.4 | **34.6** | 29.1 | 2190 | 4 % |
| 06:24 | 0.0.24 | `f466a0e` | old | 150.3, 160.4, 152.1, 111.8 | 151.2 | 111.8 | 2582 | 9 % |
| 06:26 | **0.0.26** | `6981ac3` | **new** | 45.7, 91.5, 74.8, 134.9 | **83.1** | 45.7 | 2616 | 18 % |
| 06:28 | 0.0.25 | `194cff6` | old | 132.0, 156.7, 157.4, 167.5 | 157.0 | 132.0 | 1876 | 14 % |
| 06:30 | **0.0.26** | `6981ac3` | **new** | 38.7, 38.7, 43.3, 36.7, 30.2, 44.2 | **38.7** | 30.2 | 2602 | 17 % |

- **Old code against new code, back to back:** 103.2 / 52.5, 106.8 / 34.6, 151.2 / 83.1 and 157.0 / 38.7 ms. The new code is quicker in every pair, by 2.0, 3.1, 1.8 and 4.1 times. The fourth is too good: the computer was changing
- **Old code against old code is only the machine:** 0.0.18, 0.0.23, 0.0.24 and 0.0.25 calculate a tick with the same files, byte for byte, and yet show 103 to 157 ms here, 219 an hour before. No difference between these four says
  anything about the game. 0.0.26 is the first version with other code
- **The fairest comparison is inside one file:** 0.0.26 tries all ways itself, from the same moment. Best old way against the new one in the four runs: 82.9 / 45.6, 92.0 / 30.3, 110.7 / 65.1, 105.6 / 41.9 ms, so 1.7 to 3.0 times quicker
- **So of the step from 218.9 to 51.1 ms an hour before, both are true:** the larger part was the new code (which `2ae5518` had already), the rest was the machine
- **How to read the machine:** *Yardstick*: a fixed calculation on all four processors just before the start, millions of bytes in a second, more is quicker. *Taken by others*: the part of the processors that other machines on the same
  host took during the check. The yardstick does not foretell the tick (4,008 beside a slow one, 2,190 beside the quickest): half a second is too short to stand for a minute and a half. So trust the pairs, not one line
- **Complete:** the log of the series is still on the machine, all eight runs are in the table, the series ended by itself. The 38.7 ms (best 30.2) that the owner saw is the last run alone; the middle of the four runs of 0.0.26 is 45.6
- **Why some lines have more seconds:** the check goes on, up to 20 of them, while a tick stays under 40 ms, and stops after the first slower one from the fourth on. No old version got that far
- **On a real phone nobody knows.** The new way is only offered where a processor draws; a real chip keeps the old ways. The only number of a real phone is 78.9 ms, Xiaomi, the early APK

### What was cut, part by part (report of 05:40, before the landing; graphics in software)

**In short:** that turn cut the largest part, the cells, by 30 %, and with it the whole tick by 16 to 19 %. **16.7 ms is not reached:** the best second on the virtual Android 11 is 32 ms, the middle about 50. The world stayed the
same, bit for bit

**1. The parts** (on this computer without the phone: the same shaders, two versions in turns, 6 rounds; quickest tick / half of the ticks)

| Part of a tick | before this turn | now |
| --- | --- | --- |
| **Cells: particles are added to the grid** | 23.6 / 41.6 ms | **16.5 / 30.1 ms** |
| Particles: read the grid, follow the law, move | 11.8 / 23.8 ms | 12.6 / 21.7 ms |
| Nodes: the grid is joined and divided | 3.9 / 8.8 ms | 3.8 / 8.2 ms |
| Sort | 0.2 / 0.8 ms | 0.2 / 0.7 ms |
| **Together** | 39.6 / 75.0 ms | **33.1 / 60.7 ms** |

**2. The virtual Android 11** (*Check this phone*, one tick in each of four seconds, in the order in which they ran, 05:17 to 05:33 UTC). Others on the same machine took up to half of this computer, so the numbers jump by three times
even with the same file; small steps cannot be seen here

| File | ticks, ms | middle | sums |
| --- | --- | --- | --- |
| 0.0.18 | 242.7, 227.2, 210.6, 185.1 | 218.9 | nine right |
| last turn (04:27) | 121.3, 166.5, 164.7, 314.3 | 165.6 | nine right |
| with the first cut of this turn | 48.4, 39.5, 70.7, 43.6 | 46.0 | nine right |
| last turn (04:27), again | 56.2, 58.8, 49.2, 56.9 | 56.6 | nine right |
| **now, all three cuts** | **32.2**, 160.2, 38.9, 63.3 | **51.1** | nine right |

A further round broke off: the check did not end within 150 s. The quieter comparison is the one of 04:33: 0.0.18 110.3 ms, last turn 48.0


**3. What I cut, one after the other** (cells, quickest tick, in turns)

| Cut | before | after |
| --- | --- | --- |
| Whole numbers in three instructions instead of nine (the plain way costs this driver 90) | 19.5 ms | **15.6 ms** |
| Columns joined without reading empty places | 15.7 ms, again 14.1 | 14.4 ms, again 13.9 |
| The fullest columns side by side, so fewer threads wait | 15.7 ms | 14.9 ms |

Tried without gain and **not taken**: memory in words of 8 bytes, whole numbers by way of `uint`, two particles in one round, two other ways to join, fewer instructions for the particles' own numbers. All numbers:
`docs/plans/ws1-speed.md` §3, end. **Not cut:** particles, steps, exactness, picture; nothing of the law

**4. Which of my changes made the tick slower than 0.0.18? None.** In both files everything that calculates or measures a tick was the same byte for byte (36 shader sources, `src/gfx/check.goose`, `src/main/check.goose`). The
computer had become slower: 0.0.18 itself showed 75 to 109 ms, then 183 to 252, then 106 to 119, and today 185 to 243

**5. What is left until 16.7 ms**

- **The Xiaomi decides, not this phone.** All this is graphics in software. A real chip has one instruction for what costs 90 here, so the Xiaomi gains nothing from these cuts and keeps the older ways. Its only number is
  78.9 ms, from the early APK, before all the work for its chip. **Needed from the owner: *Check this phone* on the Xiaomi with 0.0.17 or newer, and its report**
- **The law itself.** Each particle needs 162 whole numbers in each step, cut off behind the point, and a third of all entries are mirror images at walls. Both can only become less when the law changes, and that is WS4's
  (request below)
- **No large waste is left that I know of.** The cells are 9,051 rounds in a step; with threads that never wait it would be 5,706, but every way I know to get there costs more for joining than it saves (counted, not built)

### State

- **Landed: 0.0.26, `6981ac3`, 2026-12-24 06:09 UTC.** 110 of 110 tests passed in 1,172 s, on `194cff6` (0.0.25). In it: everything of WS1 since 0.0.18. A first landing was stopped at 05:47, because the base moved while it ran.
  New rule of the owner: no chat starts a landing until the one before it has fully finished. Next: WS8, WS4, WS6, WS3
- **The Xiaomi shows no picture after *Start*** (owner, 2026-12-24). To cure by WS1 together with WS6; until then no numbers come from it. Every number from the virtual phone is graphics in software. Order of landings after this one: WS8, WS4, WS6
- **Architect's note** (their branch `freebuff/9ccea6b51ed630d667724fb5`, `docs/status/ws3.md`, "The numbers of the materials"; not in the base yet). My part is step 5: `let LAND = true;` and
  `if LAND { render::reload(r, d); render::dress(r, w, m, d); }` in `reload_all` of `src/main/game.goose`. **Not in yet, because it does not compile yet:** `render::dress` comes with the renderer of WS6 (branch
  `freebuff/d4565e630e4e1c82f33b4191`, which has both lines already). `LAND` stays `false` until that has landed, then WS4 with number 0 kept for air. After WS4: `stuff.rules = matter::Rules { .. };` in `src/main/check.goose`
- **Patches of others:** WS8's `ws8-for-ws1-rest.patch` and `ws8-names-over-heads.patch` are in my branch; WS2 landed its two itself (0.0.23, merged here): **code of mods runs in the normal game**
- **Before 0.0.26 nothing of WS1 newer than 0.0.18 was in the base:** `Agon-v0.0.25.apk` and older ones do not have the quicker first start and the cuts of the tick
- **The hooks of WS8 are in** (`ws8-for-ws1.patch`): *Join*, *Play together*, the card at the door, short news, the way back into the own world
- **Speed, before and after, on the virtual Android 11:** a first start moves after 1.6 s instead of 24.0, a second one after 2.5 instead of 5.0. Every device waited for the two largest shaders of the game, for a land
  that nobody sees yet (`LAND = false`). WS3 found the same and landed `world::warm`; both are joined. **The tick is as it was:** its arithmetic is near the floor of the law, and the virtual phone
  shows the same file with 75 to 252 ms, as busy as the computer is. What is slow on a real phone, only its report can say: `docs/plans/ws1-speed.md` §3
- **A tap could get lost** when a message at the top went away while the finger was down: the widgets of the stand-in were numbered by the cards before them. Now by the place of their card; `app/shell` tries it

| Number (solver scene, 25,536 particles) | One tick | One picture | Where it was measured |
| --- | --- | --- | --- |
| **Virtual Android 11, 0.0.26 as landed (`6981ac3`), four runs, 06:15** | **45.6 ms** (quickest second 29.1) | 119.8 ms | 2 cores of this computer, 4 to 18 % taken by others; graphics in software |
| Virtual Android 11, trial build, 05:32 | 51.1 ms (quickest second 32.2) | 196.2 ms | 2 cores of this computer, half of it taken by others; graphics in software |
| the same phone, build of 04:27, a quieter hour | 48.0 ms (32.9) | 141.2 ms | the same |
| the same phone, 0.0.18, minutes before that | 110.3 ms (106.3) | 244.1 ms | the same |
| the same phone, 0.0.17, the day before | 87.8 ms | 190.8 ms | the same, a quieter computer |
| Virtual Android 16, 0.0.17 | 130.4 ms | 213.9 ms | the same |
| Windows package in Wine, 0.0.17 | 96.1 ms | 101.4 ms | 3 cores, graphics in software |
| Xiaomi, Adreno 810, **the early APK** | 78.9 ms | 100.7 ms | the only real phone so far; nothing newer ran there |
| Goal | 3.8 ms | 16.7 ms | `docs/PLAN.md` §5 |

- **Where:** branch `freebuff/90148461568de874739c2f9f` (folder `/workspace/chats/90148461568de874739c2f9f`). It goes on from
  `freebuff/a5ef43ab8d5a74a400a2e6cd`. `freebuff git push <branch>` works now, so everything is on GitHub: sources, APK, pictures. The shared base is the
  branch `freebuff-base` **on GitHub**; `scripts/land.py` fetches it, and moves it there. The one in `/workspace/repo.git` is an empty old one
- **New: Agon can be heard.** Every button of the shell ticks softly, the end of *Check this phone* chimes, and the sliders *Everything* and *Effects* work (they are not
  kept yet: `data` is missing). `audio::play` gives sounds a place in the world. The loudspeaker opens with the first touch and is closed after a quiet minute, or when another app is in
  front. Checked over the samples that would reach the loudspeaker (`tests/audio/game_test.py`), never by an ear: how it sounds only the owner can say
- **0.0.17 is the one to use** (`141e64b`, all 57 tests; 0.0.16 came from WS8). **0.0.15 and 0.0.16 end at the first tap on the virtual Android 11, 0.0.17 does not.** The mixer
  had one instruction (`fcvtzs s18, s7`) that the translator of that virtual phone does not know. It belongs to every arm64 phone, so a real one should not mind; no real phone had
  them. No test on a PC can see this: look at every APK on that phone, and tap something
- **Exactly the APK 0.0.17** (sha256 `31a12f1a…`) ran on the virtual Android 11: first start, the whole check with all nine sums right, closed three times in the first seconds, and the
  loudspeaker as Android itself sees it (`tools/ws1/phonesound.py`): nobody has it before the first touch, Agon after it, nobody behind another app and after a quiet minute. The same on
  Android 16 with the whole test (same sources, built for a PC chip). Both PC packages were unpacked and played to the end of their check, Windows in Wine, which has no
  loudspeaker here: sound on Windows never ran. The loudspeaker took 83 and 353 ms to open on Android 11 and 1,032 ms on Android 16. No picture waits for it, but the first tick can be
  late. If the report of the real phone says more than about 100 ms there (line *Sound*), drop ticks that are too old, or open it when Agon starts
- **Tests are compiled ahead** (`scripts/test.py`): still two run at once, a third one is compiled meanwhile. A landing took 21 minutes for 82 tests
- **To know:** a virtual phone that is stopped with `kill -STOP` during a landing does not come back: `phone.py` gives it up, and the next script starts another one, Android 16
- **0.0.13 is landed** (`0dcd6ed`, all 50 tests). **Exactly this APK** (sha256 `0eeafa9e…`) ran on the virtual Android 11: first start, the whole check with all nine sums right, and three times left
  in the first seconds of a first start, which Android notes as normal ends. On Android 16 the whole test passed (same sources, built for a PC chip). Both PC packages were unpacked and
  played to the end of their check, Windows in Wine. Pictures: `images/`. On no real phone yet. In it:
  - **a quarter less memory traffic in each step of the solver scene**, same numbers bit for bit (`docs/plans/ws1-speed.md` §3): 13.5 MB for a step, now 10.3.
    At the speed of the phone's memory this alone took 5.2 ms of a tick and takes 4.0 now; the goal is 3.8. Counted, not measured: no real phone had it yet
  - **a mistake that players could meet is gone:** who closed Agon while it was still making a shader (the first seconds of a new version), or lost the driver then, let that
    thread work with a pass of the screen that was gone already. With a real driver that can be a crash. `app/shell` found it once by chance; now the thread rests
    first (`pipelines_rest` in `native/vk/vk_pipeline.c`), and `gfx/close` shows it each time
  - `scripts/build_android.py --try` and `tools/phone.py`: trying something on a phone no longer replaces the landed APK in the root
- **0.0.12 is landed** (`fb2735f`, 49 tests). **Exactly this APK** (sha256 `ef7cfc4d…`) ran on the virtual Android 11: first start, the whole check, all six sums of the
  world and all three of the matter right, no error in the log, pictures in `images/`. It was not on Android 16. In it:
  - a third less work for a phone in the solver scene, same numbers (`docs/plans/ws1-speed.md` §3); the report says what the chip can do; WS8's session is
    joined, so the shell opens and saves real worlds
  - **a mistake that players could meet is gone:** who closed Agon in the first seconds of a new world got "World 1 cannot be opened" for ever. The
    file had only its head of 16 bytes, for the self-test of the chip ran between making and saving it (3 to 6 s, up to 30 on a busy computer). Now the
    self-test runs first (0.15 s remain), and a file that was never saved is begun again (`never_saved` in `src/main/game.goose`)
  - `app/desktop` failed because of the same gap. It and `app/shell`, `app/lost` no longer depend on how busy the computer is. `AGON_LOSE=<file>`: the
    driver is lost each time that file appears
  - `scripts/land.py` works with the base on GitHub, and `scripts/build_android.py --next` in a copy that is fresh from there and has no APK

**Next, in this order**

1. **A report of the real phone from 0.0.17** (*Check this phone*, *Share*): only the owner can make it. Everything about speed waits for its line *What the chip can do in a second*
2. Speed, the top job, with that report. Is memory the slow part: `git apply tools/ws1/solver-b.patch` (another 0.2 to 0.8 ms less). Is it arithmetic: only another law helps (request to WS4 below)
3. Sound step 3 (`docs/plans/ws1-sound.md`), when `matter` sends its first events (M3)

After the next landing look at that APK again, one after the other, never two at once: `python3 tools/phone.py on android-11`, `python3 tools/ws1/phonecheck11.py Agon-v….apk`,
`python3 tools/ws1/phonesound.py`, `python3 tools/ws1/early.py`, `python3 tools/phone.py off`; `python3 tools/phone.py on android-16`, `python3 tests/app/phone.py`, `python3 tools/ws1/phonesound.py`, `… off`; `python3 scripts/build_pc.py all`, `python3 tools/ws1/pkg3.py linux`,
`… windows`. **A virtual phone takes 5 to 8 minutes to start on this computer:** each step out of a virtual machine costs 425 microseconds here (measured), far more than usual. `phone.py`
waits 20 minutes and takes two processor cores (`AGON_PHONE_CORES`). With other work beside it Android says "System UI isn't responding", and that box takes the taps

**To go on:** `cd /workspace/chats/90148461568de874739c2f9f && git status --short && git log --oneline -3 && python3 scripts/test.py gfx/check app/desktop`.
A landing takes 5 to 11 minutes: `nohup setsid python3 scripts/land.py -m "…" > /tmp/ws1/land.log 2>&1 &`. Do not change files while it runs

**Tools built for this work:** `tools/ws1/README.md` (the page in a window, cost of a shader on the Adreno 810)

**Numbers now.** Real phone: only the early APK, 78.87 ms a tick and 100.7 ms a picture; nothing newer was measured there. Window at phone
size, software graphics, before 0.0.12 and with it: a tick 57 to 80 ms, now 51 to 56; a picture of the start page 19.8 ms, now 17.0; water, fire and
solids 18.9 ms, then 15.8. Counted for the chip of the phone: 2.4 to 2.9 million instructions for a step, now 1.5 to 1.9

Updated: 2026-12-23 (milestone M0 reached: phone, Windows and Linux start; the shell is there)

- **State:** running
- **Plans:** `docs/plans/ws1-contracts-boot-and-gpu.md`, `docs/plans/ws1-check-this-phone.md`, `docs/plans/ws1-shell.md`,
  `docs/plans/ws1-sound.md` (steps 1 and 2 of 4 done), `docs/plans/ws1-speed.md`
- **Works, and was run** (how: "Last verification" below):
  - `core`, `gfx`, `host` with everything in them, except what the next point lists
  - The boot into a window on Windows and Linux and into an activity on Android; the frame loop with its fixed step; the
    swap chain on turned displays, on new sizes, after leaving and returning
  - The shell (`src/app/`): start screen, quick menu, worlds, new world, renaming, trash, settings, About, all documents as
    readable text
  - The page *Check this phone*, with a verdict in words for every result
  - `Agon-v<version>.apk` (arm64) with all documents and licences inside; for PCs `Agon-v<version>-windows-x64.zip` and
    `Agon-v<version>-linux-x64.tar.gz` (`python3 scripts/build_pc.py all`, into `build/pc/`). A clean checkout in another folder gives the same APK, byte for byte, in about half a
    minute (the tools were there already); no name of a folder of the building computer is inside. When a source is broken the
    build ends with an error and the old APK stays as it was
  - `scripts/`: `contracts`, `check_docs`, `fetch_toolchain`, `build_shaders`, `build_android`, `build_pc`, `icons`, `test`,
    `land`; `tools/`: `screenshot`, `phone`, `layout_check`, `bench`
  - On PCs one Agon runs for each folder: a second start hands over its file or link and ends. The program writes the file
    types `.agon`, `.agonmod`, `.agonpack` and `agon://` links for this user (`native/platform/desktop.c`)
- **Written, but never run:** pen, gamepad, gyroscope, haptics, clipboard, picking a file
- **A real phone ran it:** Xiaomi 2510ERA8BG, Adreno 810, an early APK. The world was right, all six sums (so exact calculation holds on a
  real Adreno), and it was far too slow: 78.9 ms for a tick, 100.7 ms for a picture. What was done: `docs/plans/ws1-speed.md`. The new
  state has not been on a real phone yet
- **Never tried:** a real Windows PC, a real graphics chip of a PC
- **Sound:** the mixer (`native/audio/mixer.c`) makes the samples of 64 voices and passed its test without a loudspeaker. Nothing
  uses it yet: `audio::play` and `audio::frame` have neutral bodies, and Agon is silent
- **When a graphics driver gives up** (§5.1), `gfx` opens the chip again within a moment, and Agon goes on. Run only with a
  pretended loss (`AGON_LOSE=90`: with every 90th picture; `AGON_LOSE=file`: each time that file appears), never with a driver that really broke
- **Not in the shell yet:** pictures and the number of edits in the list of worlds, a choice of the language
- **Next:** a new report from the real phone (*Check this phone*, *Share*); then sound (`docs/plans/ws1-sound.md`, step 3) when matter sends events
- **Stand-in that works:** `scripts/standin/ui.goose` replaces the neutral text of `ui` as long as `src/ui` is empty. It vanishes by itself
  with your first file. The one for `session` is gone: WS8's session opens and saves the worlds now
- **Requests to other workstreams:**
  - **WS8, `session::open`:** a file with only its head of 16 bytes is a world that was never saved. The root program looks for that itself now
    (`never_saved` in `src/main/game.goose`); better `open` says so
  - **All:** after a lost graphics device the root program calls your `reload`. Make again there what your shaders calculated
    once (tables, noise, atlases). What you wrote with `write_buffer` or `write_texture` is still there
  - **WS7, `ui`:** what the pages rely on stands in `docs/plans/ws1-shell.md` §2: a second line in a button, one widget for
    each visible row of a list, `tr` that returns the key when it has no text, a card with a title has a cross and returns
    `false` once when it is tapped. The tests find buttons by their text: with `host::log(0, …)` write `buttons:` and one line
    `text <tab>x y` for each widget whenever they change. Still missing in the contract: a row with a picture, two lines and a
    second button; a choice of three; which button of a page is the main one
  - **WS7, `build`:** read Back and Esc yourself once there is something to go back from in the world. Until then the shell
    opens the quick menu
  - **WS8, `session`:** a function that goes on from the last snapshot and the orders since then. Until it exists, the root
    program opens the last saved state after a lost device (`again()` in `src/main/game.goose`). A new world needs its seed
    and landscape (`app::fresh`). The list of worlds needs name, number of edits and picture of a file without opening it
  - **WS4, two changes of the law that the tick needs** (only you can decide, both change the known hashes and the mirror): 1. in the sums for the nodes (`int(…)` in `solver.comp`, and the same in yours) round to the nearest whole number and do not cut off behind the point: 162 times per
    particle and step one instruction of three less. 2. The exact mirror image at a wall, next line: without images the cells have a third less to add
  - **WS4, the law at a wall:** two roundings keep a mirror image from being the exact mirror of its particle: the middle weight `1.0 - a - c` (in `weights`; exact would be
    `1.0 - (a + c)`), and the place of an image at a high wall, which goes through a decimal (exact: whole numbers, `2 * wall - pos`). With both changed, walls along an
    axis need no images at all: a node at the wall takes the sums of the node on the other side with turned signs. In the solver scene images are 36 % of all entries
    (`docs/plans/ws1-speed.md` §3). It changes the known hashes, so it is yours to decide, and only worth it if your walls work like that
  - **WS3 (with WS6), before `LAND` becomes true:** the first picture waits for `world/blocks.comp` and `world/bake.comp` (300 KB each, three times the next largest shader): 5 s here, and a software
    driver then stands still for 23 s more. Ask `gfx::is_ready` for all your pipelines and let `prepare_frame` do nothing until they are there, or cut them into smaller ones. While `LAND` is
    false the root program does not call `prepare_frame`; it makes the flat world if there is none, and sets `w.anchor` itself. A function for that would be better
  - **WS2, `data`:** the settings write these fields with `data::choose`, also many times while a slider moves:
    `light/quality {size, rays, rate, show_speed}`, `ui/layout {left_handed, one_hand, invert_orbit, haptics, gyro}`,
    `sounds/volume {all, effects}`, `profile/player` (`core::Profile`)
  - **WS2, `data::Unit`:** a unit for Hertz, so that `"low_pass": "900 Hz"` from `docs/MODDING.md` §3 can be read
  - **WS7, `build`:** your buttons can tick like the shell's. Offer `build::clicked(b) -> bool` (true once after a tap), and `hear` in `src/main/game.goose` plays it
- **Found in the plan:** `session` writes world files, but the table of imports (`ARCHITECTURE.md` §1) does not let it use
  `host`. WS8 needs that line changed
- **Blockers:** none

## How to start as another chat

1. `git merge freebuff-base`
2. `python3 scripts/contracts.py start <package>` writes the block of your package from `ARCHITECTURE.md` into
   `src/<package>/<package>.goose`, with bodies that return neutral values. It never overwrites a file. From then on the
   file is yours. As long as a package has no file, the build makes the same text by itself in `build/tree/`, so the whole
   program always compiles.
3. `python3 scripts/contracts.py check` type-checks the whole program and compares every package with its block. A
   declaration that is missing or differs is an error; additions are fine.
4. Tests: a program `tests/<package>/<name>_test.goose` with `fn ::main()` and `assert`, or `<name>_test.py`.
   `python3 scripts/test.py <package>` runs those of one package; `python3 scripts/test.py --show <package>/<name>` also
   prints what one test says. The first run fetches the pinned tools (about 1.5 GB unpacked in `/tmp/agon-toolchain`).
5. `python3 scripts/land.py -m "what changed"` brings your work into `freebuff-base`. `--check` does everything except
   the last step.
6. Goose files name their imports with `import core;`. Only a root file (the game, a test) says where a package lies:
   `import core from "../../src/core";`. A package may have several files: `src/gfx/check.goose` begins with
   `namespace gfx;`, and `import gfx.check;` loads it.

## How to write a shader

- `shaders/<package>/<name>.comp`, `.vert`, `.frag`. The build finds it by itself. In Goose it is `gfx::compute("<package>/<name>.comp")`.
- `// build: PASS=0,1,2` in the file makes one variant for each value. Their names are `"matter/step.comp PASS=1"`.
- `// picture only` leaves out the exact pass. Without it every compute shader is made exact.
- Vertex and fragment shaders only read: `readonly buffer`. Compute shaders write.
- A struct that Goose fills or reads too gets its name behind the first line: `struct Mark {  // layout: gfx.CheckMark`, the
  same for a push block. Every test run then compares where each number lies, with the compiled shader
  (`python3 tools/layout_check.py --show`). In GLSL a number starts at a multiple of 4 bytes, a `vec2` at a
  multiple of 8, a `vec3` or `vec4` at a multiple of 16. Goose packs its structs: every field begins where the last one ends.
- The last pass calls `on_screen(position)` from `shaders/common/screen.glsl`, and `upright(gl_FragCoord.xy)` when it needs the
  pixel: phones build their displays in sideways.
- A mistake in a call gives a line in the log that names the shader and the number, never a crash.
- A test gets a graphics chip with `gfx::init(true)`. `gfx::screenshot()`, `gfx::read` and `host::png_write` save what it draws.

## Additions to the contracts

- `core`: `metres` also takes a `FinePos`; `exact_rcp(x)` and `exact_rsq(x)` are 1/x and 1/√x with the same bits as
  `exact.glsl`; `version(out)`; `simulation_id()` (what must be equal for playing together, §11)
- `gfx`: `AT_WORLD`, `AT_MATTER`, `AT_PICTURE`, `AT_UI`, `AT_MOD` (first number of each range), `flat(value)` turns a struct into
  push bytes, `headless_width/height/turn`, `screenshot()`, `is_exact()`. Copies place the barrier they need themselves; between
  two shaders you call `barrier()`. What is recorded inside the screen pass runs before its first `draw`. `times` lists the
  screen pass as "screen"
- `audio`: `Voice` (one sound as a flat record) and `order(kind, voice)`, which hands it to the mixer
- `gfx.check`: exact self-test, order test, format test, the solver scene, letters and boxes for the page Check this phone
- `host`: names of tools, mouse buttons, modifier keys and networks as constants; the names of keys stand in
  `src/host/host.goose`. The left mouse button is a pointer like a finger, with `tool` `MOUSE`

## Last verification

2026-12-23. `scripts/test.py`, 16 tests, about a minute, all passed, Vulkan's own checker watching:

| Test | What it shows |
| --- | --- |
| `core/core` | places, random numbers, sin, cos, exp, log |
| `core/exact_pass` | the exact pass on the solver, and 20,000 damaged shaders that are all refused without a crash |
| `gfx/check` | 262,144 numbers equal on the graphics chip and the processor; order of work and copies; 9 formats flat and deep; solver hashes at ticks 1, 2 and 10 |
| `gfx/screen` | the same picture on displays turned by 0, 90, 180 and 270 degrees |
| `gfx/tiles` | every tile of the picture of the scene has room for all its balls, on fine and on the coarsest pictures, from the first step to the calm sea |
| `gfx/lost` | twelve lost devices in a row, about 20 ms each: contents, picture and hashes afterwards equal, memory does not grow |
| `gfx/close` | closed 12 times and lost 12 times while a shader was being made: Vulkan's checker has nothing to say |
| `gfx/misuse` | about 100 wrong calls are refused with a clear line, and the work after them is right |
| `gfx/layout` | the comparison of structs finds gaps, exchanged fields, other kinds of numbers and other distances, and is silent when both are equal |
| `host/files` | saving, names that lead outside, damaged and hostile archives, pictures, compression, hash |
| `host/shapes` | every struct crosses between Goose and C unchanged, both ways |
| `app/check` | the whole program in a window: the page tapped like a player does, its report compared, the window resized, hidden, photographed, closed; no complaint until the last line |
| `app/app` | names, dates, trash, `device.txt`, also damaged ones; which page is open after which step |
| `app/shell` | the shell in a window, used like a player: first start, a world with a typed name, renaming, trash and back, settings, 30 pictures in a second, documents, a dropped world file, a second start that continues the last world |
| `app/lost` | the graphics driver gives up behind the start screen: the player is told, and the world behind the pages is there again |
| `audio/mixer` | over the samples: pitch, time, sides, waiting, never outside -1 to 1, exactly silent at the end, damaged records, orders from another thread |
| `app/desktop` | a second start on the same folder hands over a file, a link or nothing and ends within a second; the file types for this user are written |

`scripts/test.py --device`, about two minutes. It turns the phone, changes the size of the screen, goes through the pages, reads
a document out of the APK, runs the check, shares, leaves, returns, opens a link, goes back to the home screen, starts again
with the last world, swipes the game away. The pages stand upright each time, and Android notes each end as a normal one.
Passed on **Android 11 with the real APK** (that system runs programs for phones on a PC chip) and on **Android 16** with the
same program built for a PC chip.

The graphics driver inside both does not promise equal rounding. Agon says so ("This device plays alone"), although all its
numbers were right.

By hand: the Windows program in Wine (window with title and icon, the check, full screen, F12, closing; with the shell: a new
world with a typed name, deleting, documents; a second start, a double click on a world file, an `agon://` link, "Show the
file") and the unpacked Linux package. Wine does not see file types that belong to one user, so for the double click they
were copied to where it looks. Real Windows shows both together, says its documentation; nobody has tried it yet. All of
these give the six known hashes of the solver scene: phone, Windows and Linux programs, three compilers, two versions of the
software driver.

## Trying things

- `python3 tools/phone.py on android-11` starts a virtual phone with the newest build in about a minute, `do "tap 180 740"`
  plays, `shot file.png` photographs, `off` ends it. A real phone on the cable comes first.
- `python3 tools/screenshot.py --wine …` does the same with the Windows program, without `--wine` with the Linux program.
- `python3 scripts/build_pc.py all` makes both packages. They are not in Git.

## Screenshots

`images/INDEX.md`: Android 11 and 16, Windows, Linux.
