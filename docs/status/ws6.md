# WS6 — Spectral Path Tracer ("Prism") — status

## Handover (read this first; refreshed 2026-12-24, 13:05 UTC)

**A plain picture for Philipi's phone (11:31 to 12:55 UTC), not landed.** Base v0.0.29 (`dc95afe`), branch `freebuff/d4565e630e4e1c82f33b4191`. The app: `artifacts/Agon-v0.0.29-TEST-plain-38443c3.apk`, made from `38443c3`, in the branch since `f8242e2`: 10,924,063 bytes, sha256 `5f913fe6cd5ecce948de13878a519e57c85ce5e852a5bbdfc3656a449a66b472`, downloaded from GitHub without a login: the same file, the same signature as every Agon, arm64 only.
In that commit two switches in `mods/agon.base/light/weak.json` are on, `"plain": 1` and `"report": 40`; the commit after it sets both to 0 again, so nothing of it is on by default.

- **The plain picture** (`src/render/plain.goose`, `shaders/render/plain.comp`; `"plain": 1`, read when Agon starts): one ray for each pixel, then its colour, the sun, the sky and haze by one short formula. No wavelengths, no shadows, no light from other surfaces,
  no light that is learned, no lines of light, nothing remembered from picture to picture. Water and glass let the ray straight through and mirror only the sky. It asks for 4 shaders of the renderer instead of 22 (with those of the land 14 instead of 32), and for 3 images instead of 20
- **Its size follows the chip**: 432, 540, 640, 720, 900 or 1080 pixels along the short side. It begins with 720. After 40 pictures, or 0.5 s of the chip's work, it goes at once to the size that fits: at most 18 ms for a picture, up to 540 at most 40 ms (`plain_fit`).
  One ray for each pixel at 900 x 2000 costs the driver without a chip about as much as the whole full light at 1080 x 2400, which follows only 540 x 1200 rays. So a chip that is far too slow for the full light ends at 540 or 432 here, and the edges look soft, not blocky
- **The step-down is honest now** (`care_warm`, `care_picture` in `src/render/weak.goose`): slow pictures count only in a warm game. Warm means: all shaders are made, also those that come later, the first look at the land near the eye is done, and 10 s have passed since (`settle`).
  Leaving Agon begins the 10 s anew. A chip that gives up still counts at once. The log says when the game got warm and how many slow pictures did not count
- **The card with the log has two buttons** (it comes 40 s after the first picture in the TEST app): *Download* puts `agon-log <date> <time>.txt` into the phone's Downloads folder (no permission needed; on a PC into the user's Downloads folder), *Share* opens Android's share page. In a test build the card comes back 3 minutes after a download
- **The log says how the game runs** (only if `report` is above 0): every 10 s the pictures per second, the longest wait, the size, and what each pass of the chip took

**Seen on the virtual phone (Android 16, no graphics chip, 1080 x 2400; app data cleared before each start)**

| Start | limit for a slow picture | cold: slow pictures, the slowest | warm after *Start* | what happened |
| --- | --- | --- | --- | --- |
| driver with a filled store | 150 ms, 5 in a row | 7 in a row, 674 ms | 23 s | the full light stayed through the cold start; the old rule would have dropped it at the 5th picture, 16 s. Then 5 slow pictures in the warm game: one step down at 27.6 s, rightly |
| the same | 600 ms, a single one | none | 20.7 s | the full light for all 78 s; the note says `0 held` |
| store half filled | 600 ms, 2 in a row | 5 in a row, 2,985 ms | 28 s | the full light stayed through the cold start, one step down after two pictures over 600 ms in the warm game |
| **a true first start: the driver's store empty, two APKs being built beside it** | 1,200 ms, a single one | 2 in a row, **40,374 ms** | 110 s (picture 1 began after 55 s) | **the full light stayed, to the end of the run at 185 s; the note says `0 held`** |
In these runs `"software": 1` judges the driver without a chip like a real one (else it never steps down by its speed), and a small mod on the phone set the limits and `"plain": 0`. The base game's limits are 150 ms, 30 in a row.

- Pictures: `images/*-render-weak-phone-cold-start-keeps-full-light.png` (the 78 s run) and `images/*-render-weak-phone-true-first-start-keeps-full-light.png` (after 185 s)
- One more run broke off when this machine stood still from 12:16 to 12:39 UTC; it counts for nothing
- **Download, on the same phone, twice:** the card came, a tap on *Download*, and Android's own Downloads page shows `agon-log 2026-12-24 12-46.txt`, 3,102 bytes, owner `com.brainiac.agon`, not pending. Pictures: `images/*-main-phone-download-seen-in-androids-downloads.png`, `images/*-main-phone-download-the-log.png`
- **The plain picture on the virtual phone, the code of the app:** it began with 720 x 1600 and went at once to 432 x 960; then 2.5 to 3.1 pictures a second (the full light has 0.9 there), of the chip's 116 ms the picture took 60. This phone has no chip, so that says nothing about the Adreno.
  Pictures: `images/*-render-plain-phone-smallest-size.png`, `images/*-render-plain-beside-the-processors-picture.png`
- **Known flaws of the plain picture:** short dark dashes on some slopes; no shadows, so a cave is as bright as a wall outside; things in water are not where they would really be seen
- **Tests touched, each run once at the end:** `render/plain` (new), `render/weak` (31.1 s), `render/light` (6.7 s): 3 tests, all passed, 353 s; the schema of the data: 0 wrong. The whole suite was not run: nothing lands this turn

**What I changed in files of others for this, and why** (the owner asked for the button)
- **WS1, `platform/android/java/AgonActivity.java`** (`download`: MediaStore, the way since Android 10), **`native/platform/android.c`, `main.h`** (`android_download`), **`window.c`, `native/abi.h`, `src/host/host.goose`, the contract in `docs/ARCHITECTURE.md`** (`host::download(name, as_name, mime) -> bool`), **`src/main/game.goose`** (the card, `write_log`, `download_log`, the lines *warm* and *pace*)

**Next:** at most 8 pieces of the land together; how long `pages to pages` takes (1.45 s on the Adreno 810, the limit is about 2 s). Then: read Philipi's next log, above all the lines that begin with `pace:`.

### Before: the landing of v0.0.29 (11:32 UTC)

**Landed as v0.0.29 (`dc95afe`, 2026-12-24, 11:30 UTC).** The whole suite in that landing, nothing killed: **`145 tests, all passed, 2030 s`**, `render/light` and `render/store` in the same run.
`Agon-v0.0.29.apk`: 10,870,648 bytes, sha256 `091ccc1cdc7cb0d757042ae8f7ec8a67ba3ca21bbb2a0e1d46ae699db1012261`; downloaded from `freebuff-base` without a login: the same file. A world saved by the code of 0.0.27 opened on the PC and its land was drawn.
**Next, first of all:** at most 8 pieces of the land together. With that world one hand-over took 0.97 s on the PC (0.71 s before), and the drivers of phones give up after about 2 s

**What came with it (from 10:38 UTC on).** The base `c58c7d9` (WS4) is merged, without a conflict. Two commits of others came with it, both without a conflict, as the owner decided:
`07182ec` (WS8: worlds saved by 0.0.27 open again) and `2967726` (WS1: the source of TinyCC inside and beside every APK). The TEST app is out of `artifacts/`; it stays in the history at `75bddc6`.

- **Leaving Agon while the land loads is no result.** A phone tells the game that another app is in front, and Android may end it then without a word. Now the note in `cache/light.txt` goes back to what it was before this start (`care_left`), and nothing of the land is drawn while Agon is away (`leaves`, `away` in `src/main/game.goose`).
- **Why it failed before, and more than the light with it:** SDL 3 puts "the app goes to the background" into no queue, only watchers get it (`SDL_SendAppEvent`), and Agon waited in the queue. So on Android the game never knew that it was left: it drew on in the background, and **it did not save the world at that moment**, as `src/app/app.goose` means it to.
  Now `native/platform/window.c` (WS1's) uses "minimised" and "restored", which do come through the queue at the same moments
- **A start that was cut off in its first picture** offers the card *Send the log?* 9 s after the world opens, also when it was two in a row and only the simplest picture is left
- **Seen on the virtual phone** (10:45 to 10:47 UTC, the merged state): home button while the land loads, the app ended: the note is empty, the world's file was written at that moment, and the next start draws the whole light. Home button and back: the land comes, no picture was begun in between.
  Two crashes by hand (`kill -9`): low, then the simplest picture, and there the card came after 8.6 s. Picture: `images/*-render-weak-virtual-phone-left-while-loading.png`. Test of the rule: `render/weak`
- **The notes belong to one version of Agon** and one driver. So a wrong note of an older version is not read any more, and each new version tries the whole light again
- **Still open:** hand over at most 8 pieces of the land together (see below); the button *Send it* on a real phone; whether the time limit is what ended the game on the Adreno 810

**Small steps for everybody (2026-12-24, 09:26 to 10:37 UTC).**

- **The first look at the land goes to the chip in 192 small pieces** (12 rounds of 16, `look_around` in `src/world/pages.goose`), each at most a quarter of what a usual picture makes, each handed over by itself.
  They are spread over frames while the coarse land and the loading line are seen: one piece in the first frame, then as many as the chip can do in about 0.2 s, and short ones are handed over together, at most 0.06 s. No chip gets a big piece before it is known what it can do
- **Every pass of the light goes by itself** in the first 90 pictures. Later short passes go together until they take 8 ms (`hand_over` in `src/render/weak.goose`, `piece_ms` in `weak.json`)
- **The log is a file on Android too**: `log.txt`, and `log-before.txt` from the start before. The phone's own Files app shows them under *Agon*. A card *Send the log?* joins both and opens Android's share page. It comes when a chip gave up, and in the TEST app also 25 s after the first real picture (`report` in `weak.json`, 0 in the trunk)
- **A healthy slow chip is no longer taken for a bad one.** Before, "this chip can do it" was noted after 60 pictures. Whoever closed Agon earlier got the low light next time. Now 6 pictures and 1.5 s of the chip's work are enough (`good_ms`). Whoever leaves earlier leaves no result

**What the small pieces cost** (seconds from *Start* until a real picture begins; when picture 2 begins, the first one is on the screen)

| Where | way | picture 1 | picture 2 | picture 8 | longest piece of work for the land |
| --- | --- | --- | --- | --- | --- |
| virtual phone, 2 cores, whole light, first start | 12 rounds in one frame (`f27c492`) | 5.9 | 8.4 (one try more: 10.0) | 14.9 (18.6) | 0.41 (0.58) |
| the same | 192 pieces, each by itself (`f25381c`) | 14.4 | 15.5 | 26.1 | 0.22 |
| the same | **192 pieces, short ones together** (`ab4d694`) | **9.1** | **9.8** | **15.8** | **0.18** |
| virtual phone, low light, second start | 12 rounds (`f27c492`) | 6.0 | 7.9 (7.9) | 10.4 (10.8) | 0.19 |
| the same | **short ones together** (`ab4d694`) | **8.1** | **8.5** | **10.6** | below 0.10 |
| PC, software driver, 412 x 915, a saved world | everything in one piece (before 24 December, 09:00) | 3.5 | 7.3 | 9.5 | 3.80 |
| the same | 12 rounds (`f27c492`) | 3.2 | 7.0 | 9.6 | 0.44 |
| the same | 192 pieces, each by itself (`c81faef`) | 7.3 | 7.7 | 10.1 | 0.08 |
| the same, 10:33 | 12 rounds (`f27c492`) | 3.6 | 7.7 | 10.4 | 0.64 |
| the same, 10:33 | **192 pieces, short ones together** (`ab4d694`) | **7.5** | **7.9** | **10.1** | **0.71** |

- Measured with `phcost.py`, without screenshots (each stops the virtual phone for 1 to 2 s), with the driver's cache already filled. The numbers of `ab4d694` come from its code with one other number (`good_ms`)
- **Where the time went:** on the virtual phone every hand-over and every frame is dear by itself. So pieces that are measured as short now go together
- Picture 1 begins later than before, because it now waits for the land. The first picture on the screen is what counts: **1.4 s later on a first start, 0.6 s with low light.** The coarse land stands there after 0.3 to 1 s, as before
- **To do: hand over at most 8 pieces together** (`fitting(HAND_MS / one, pages.together, 48)` in `keep_pace`). On the PC one hand-over took 0.71 s, where 0.06 s was meant: the pieces before it had less to make, so the guess was too low. It is below the 2 s of the drivers, but nearer than it should be. The TEST app has this too
- About 5 of these seconds are two shaders of the land (`world/blocks.comp`, `world/bake.comp`), made one after the other on 2 cores. That is the next place to cut

**The whole suite, once, nothing killed** (10:03:48 to 10:32:52, code of `ab4d694` with `report` at 0, base v0.0.27 inside): **`119 tests, 1 failed, 1744 s`**

- **Failed: `render/light`**, and the fault was in the test: it did not compile, because I had handed over a value without a name. Repaired in `5a2cc71`; alone it passes (`1 tests, all passed, 34 s`). So the demand "both in the same run" is **not met yet**
- `render/store` (4.3 s) and `render/weak` (29.9 s) passed in the whole run
- The next whole run is the one of the landing on v0.0.28

**Seen on the virtual phone with the app of `ab4d694`:** the card *Send the log?* came 41 s after *Start*; its button opened Android's share page with `agon-report.txt`. After a first start of 41 s the note said `0 held`, and the start after it had the whole light.

**Open fault: SLOW STARTS** (for the next turn)

- **Seen:** virtual phone, whole light. 2026-12-24, 09:22 and 09:23 UTC, code of `f27c492`: picture 2 not within 36 s, then only after 37.1 s. The same start took 9.4 s at 08:59 (`b735686`) and 11.5 s at 09:24
- **Seen again** at 09:50 to 09:52 with `f25381c`, three starts in a row: no real picture within 45 s; no second one within 45 s; picture 2 after 32.6 s
- **What it was there:** the app waited for the graphics driver (`vkGetQueryPoolResults`), one step of the light took 8.0 s and another 5.3 s. The driver of the virtual phone is a program on the PC: it makes its machine code at the *first use* of a shader and keeps it in a cache on the PC. That phone had been started with an empty cache.
  The next start, with the app's own files cleared but the cache filled, had no step longer than 0.27 s and picture 2 after 13.3 s (I stopped the app in the middle for a look, so this number is too high)
- **Not proven for the two starts at 09:22:** the cache of that phone is gone. They look the same (long single steps)
- **Next:** start the virtual phone always with a cache that stays (`MESA_SHADER_CACHE_DIR`; best inside `tools/phone.py`, which is WS1's). And ask the log of the real phone whether its driver also works at first use: then the first pictures have single long steps there too

**A weak or crashing graphics chip no longer ends the game (2026-12-24, 08:28 to 09:20 UTC).** Branch `freebuff/d4565e630e4e1c82f33b4191`, still on the base **v0.0.27** (`d254057`): the new base of WS4 was not there yet at 09:25

- **What most likely killed the Adreno 810.** The first real picture went to the chip as **one** piece of work: 12 rounds of the first look at the land (`look_around` in `src/world/pages.goose`, up to 48,000 pages) and all passes of the light behind it.
  A Qualcomm driver ends a piece of work that takes longer than 2 s, and the game then gets `VK_ERROR_DEVICE_LOST`. WS3 came to the same place on their own.
  **Copied here:** with a pretended watchdog of 1.5 s, the way before loses the chip in the very first real picture, after all shaders and the coarse land, just like on the phone. The new way passes the same watchdog.
  **It is not proven for the real phone.** No log of it is here. Memory looks innocent: the picture needs 64 MB at 1280 x 2772, the whole game about 300 MB, the largest buffer is 17.7 MB
- **Three steps of light** (`Care` in `src/render/weak.goose`). 0: the whole light. 1: `low`, the same light with less of everything. 2: only the land that the processor draws, with flat light. A lost chip, a refused shader, missing memory or
  pictures that are far too slow lead one step down. A note says it in plain words. `cache/light.txt` keeps it for the next start; another driver begins anew. If a first picture takes the whole app with it, the next start begins one step lower
- **All its numbers** are in `mods/agon.base/light/weak.json` (`low` and `weak`), with words for the data editor. A mod can change them
- **The chip is asked first** (`ask_limits` in `native/vk/vk_device.c`): the log has lines that begin with `chip can:` with memory, largest buffer, largest workgroup, largest pictures. `gfx::device_info` has the same numbers, and the sizes follow them (`care_limits`, `resize`)
- **When a chip gives up, the log says at what:** `the chip was at work on: …`, how much memory was in use, and the longest piece of work before. That is the line to ask the owner of the phone for
- **To make any driver weak:** `AGON_WEAK=1500,384` (a piece of work of more than 1500 ms loses the chip; 384 MB of memory and no more; 0: as it is). Test: `render/weak`

**What the low step costs and brings** (software driver, window of 1280 x 2772 like the Xiaomi; other work ran beside it, so take the seconds as rough):

| | whole light | low |
| --- | --- | --- |
| picture, and light followed for | 1080 x 2339, 540 x 1170 | 540 x 1169, 270 x 586 |
| images and buffers of the light | 64 MB | 23 MB |
| land near the eye | 32,768 pieces, 1,000 made in a picture | 16,384 pieces, 250 made in a picture |
| a new picture every | 1.86 s | 0.48 s |
| left out | nothing | mirrors in water and glass, light that goes on from wall to wall, lines of light under water |
| beside the whole light (`render/weak`, the same land) | | squares of 40 pixels are 0.6 of 255 apart, the worst 3.5; it looks softer |

The simplest step is 17.8 of 255 beside the whole light: no shadows, flat light, squares of about 5 pixels in a window 412 wide.

**Proof runs, 08:44 to 09:25** (nothing ended the game in any of them)

| Where | How weak | What came out |
| --- | --- | --- |
| PC, software driver, 412 x 915 | not at all | real picture begins after 10.7 s, whole light, nothing lost; longest piece of work 1.1 s |
| the same | watchdog 1.5 s | after 11.0 s, whole light. Lost once, before the start page: there this driver makes its first machine code |
| the same, **handed over in one piece as before** | watchdog 1.5 s | **lost at the first real picture** (3.6 s); low; lost again; simplest picture, which stays |
| the same | 384 MB | low, real picture after 4.9 s |
| the same | 256 MB | not enough room even for low: simplest picture |
| the same | 128 MB | before the repair of the blocks **black**, now low, after 9.5 s. The matter solver finds no room for its buffers there (11 errors), so nothing burns or flows on the chip |
| virtual phone, 2 cores | not at all | coarse land after 0.5 s, real picture after 6.5 s, whole light |
| virtual phone, slowed driver | 512 MB, watchdog 2 s | low from the start, coarse land after 3.8 s, real picture begins after 57.7 s. **Then lost**: this driver makes machine code at first use, and that alone takes more than 2 s. In the next start lost once in the start page; the game went on both times as far as it was watched |
| virtual phone, the app ended in its first picture before | the next start begins with **low** and says why in the log | coarse land after 0.6 s, real picture begins after 6.5 s, on the screen by 9.9 s, then one every 0.45 s (whole light: 1.3 s) |

- Tests, on the code of `f27c492` (the game itself was compiled with `-O1` there): `render`, `gfx`, `host`: 24 tests, 23 passed, 475 s. `render/light` failed, because it did not know the new file; repaired, passes alone. `render/weak` took 133 s beside others
- **Not seen in a run, only type-checked** (`d685286`): the note about a begun picture is written before its land is made; the loading line stands lower under a long note
- Pictures: `images/4744250-20261224-0909-render-weak-…` (five, the last one from the phone)

**What I changed in files of others, and why**

- **WS1, `native/vk/vk_pipeline.c`** (since `d254057`; the owner asked for shaders that are kept):
  - lines 28, 187 to 194 and 475: a shader that somebody waits for goes before the others; else the longest first
  - lines 36, 37, 40 and 517 to 530: up to three threads instead of one, half the cores at most
  - lines 123 to 185: `StoreHead`, `cache_store`, `store_if_due`: the shaders are written to `cache/pipelines.bin` while the game runs, not only at its end, because Android ends an app without asking. A damaged file, or one of another chip or driver, is not shown to the driver
  - line 199: no low priority on Android, because such threads run on the slowest cores
- **WS1, today:** `vk_device.c` (`ask_limits`, `weak_read`, more numbers in `gfx_device_info`), `vk_frame.c` (`frames_say_lost`, the longest piece of work, the pretended watchdog in `submit`), `vk_memory.c` (`block_bytes`: smaller blocks below 1 GB; `room_for`: the pretended
  end of memory), `vk_resource.c` (`resources_again`: a thing that finds no room after a loss is gone, before the whole game ended), `abi.h` and `src/gfx/gfx.goose` (`DeviceInfo` has 122 bytes, before 82), `tests/host/shapes_test`, the block in `docs/ARCHITECTURE.md`
- **WS2, `tests/mods/whole_test.py`:** new `answer()` (line 158): after a key or a tap it waits until other buttons are there, before 0.4 s. `page()` and `world()` use it. Why: without a chip a picture of the land takes a second, and a key pressed twice closed the page again
- **WS2, `tests/mods/whole_together_test.py`:** `together()` uses `answer()`; `join()` waits for "Join World" before it taps the address, because the page moves up at that moment; the two numbers are compared when Ben says a new one, and he has up to 30 s to catch up. **The limit is the same: 60 ticks**
- **WS3, `src/world/pages.goose`:** the first look in 192 small pieces, spread over frames (`look_around`, `keep_pace`, `allow`, `known`, `looked_share`; in `Pages`: `looks`, `looked`, `at_leisure`, `pieces`, `share`). Your branch `c697a76` has 48 rounds in one frame.
  In a conflict keep mine for `look_around`, because yours puts all of it into one frame, and keep your `renewed` (`if pages.renewed != gfx::renewals() …`): a chip that was opened again needs it
- **WS1, `native/platform/log.c` and `main.h`:** the log is a file on Android too, and the one of the start before is kept as `log-before.txt`

---

**Before this turn**


**Shorter first start, and the shaders are kept (2026-12-24, 06:54 to 08:40 UTC).** Branch `freebuff/d4565e630e4e1c82f33b4191`, code of `8463d6c`, on the base **v0.0.27** (`d254057`).

- **Stored while the game runs** (`native/vk/vk_pipeline.c`; WS1's file, the owner asked me to do it): `cache/pipelines.bin` is written when all shaders are made, and before that whenever two seconds of work would
  be lost. So who gives up in the middle keeps what is made. At the start it is read, but shown to the driver only if it is whole and from this chip and this driver; else all is made again.
  Test: `render/store`, with a driver that behaves like a phone's (`store_test.c`): the driver of this computer makes its machine code later and has nothing to store (32 bytes)
- **Up to three at once** instead of one: half the cores, at most three. The longest first, and before all what somebody waits for. On Android these threads have normal priority: with low priority they run on the slowest cores
- **The first picture needs 26 shaders instead of 32** (`Renderer.lean`, `make_more`). Mirrors, light that goes on more than once, and light bundled by water come later, one by one, while the game runs. Tests have all from the first picture on
- **Order:** start page, coarse land by the processor, the big shaders of the world, real picture, the rest. With a chip the big ones begin already behind the start page
- The line on the screen counts 26 parts, and the seconds from the moment the page closes

| Virtual phone, Android 16, 2 cores, no graphics chip | coarse land after *Start* | real picture begins | it stands on the screen at the latest |
| --- | --- | --- | --- |
| first start, try 1 (`61a8376`, 07:29, nothing else running) | 0.44 s | 6.0 s | 10.7 s |
| try 2 | 0.71 s | 7.8 s | 14.5 s |
| try 3 | 0.84 s | 7.1 s | 9.7 s |
| **trial, driver slowed on purpose**, nothing stored | 1.8 s (tests beside it) | **55.9 s** (57 s in an earlier run; **118 s** before this change) | 63.6 s |
| **trial, second start**, 72 shaders from the app's own file, none of the slow ones made | 0.8 s | **8.3 s** (`ce57b87`, 07:25) | 12.2 s |

- "At the latest" is the moment the second real picture begins. The real pictures need 3 to 7 s each there, because a processor draws them. That says nothing about a real chip
- **The real picture did not get quicker on this phone**: from the start of the app it takes 14 to 19 s, before 15 to 17 s. Its driver makes machine code later and gives nothing to store (32 bytes), and it does one thing at a time. The gain
  is only visible with the slow driver. That one is a guess of a phone: Arm's times for a Mali (blocks 17.0, bake 14.9, mine 10.1 s on a core of this PC) times 2.8, and it waits instead of working
- **What decides a first start now is one shader: `world/blocks.comp`** (48 of the 56 s in the trial), then `world/bake.comp` (42 s beside it). Nothing of mine is in the way any more. **WS3:** two halves of `blocks.comp` would nearly halve the wait
- Found on the way and repaired: the start page came only after 10 s on this phone (now 4 to 5 s), because the big shaders were asked for before its first picture. The loading line lay under the note "This device plays alone", and it
  waited one second, in which this driver froze the picture without it. Its seconds counted from the start of the app
- **Still black:** the first 4 to 5 s after the app is opened, before its first picture (some first shots show it). That is before *Start*, on this phone; how long it is on a real one is not known
- Pictures: `images/4744347-…-render-phone-three-tries-loading-line-below-the-note.png`, `images/4744347-…-render-phone-loading-line-counts-with-a-slow-driver.png`
- To do the trial again: `ws6-tools/trial/` (`make.py` puts the slow driver into a copy of `vk_pipeline.c`; it is never committed)

**All tests, one run, `8463d6c` on base v0.0.27 (`d254057`), begun 08:10, 983 s:** 118 tests, **117 passed, 1 failed**. The one was `render/store`, my own new test: it ended while a shader was still being made. Repaired in `79feff5`, passes alone with the checker on; not run again with all others

- Before that a run on `61a8376` was cut off by a restart of the runner after 66 tests: 65 passed, `mods/whole_together` failed. That one opens two whole games. It had never run with the land drawn, and it found this:
  **without a graphics chip a guest fell behind the host for good.** A picture of the land takes about a second there, and a guest may catch up at most 8 ticks for each picture. Now the world gets twice the time of a picture before
  the next one (`rests` in `src/main/game.goose`); with a chip nothing changes. The guest stands still once, for some seconds, and is level again after 3.4 s (12 ticks apart)
- **WS2:** I changed your two tests `whole_test.py` and `whole_together_test.py`: they wait for the answer of the window instead of 0.4 s, and until the other world has shown up before they tap the address. The limits of what is right are the same
- The three tries on the phone are from `61a8376`. `rests` came after them and has not run on the phone: it begins only after the first real picture

**The first start on a real phone (2026-12-24, 05:54 to 06:54 UTC).** Philipi's Xiaomi (Adreno 810) showed no picture for four minutes after *Start*. What was found and changed:

- **Why the virtual phone never showed it:** it has no graphics chip. Its driver runs on this computer, takes every shader at once, makes the machine code later, and this computer keeps that outside of the app.
  A real driver makes all shaders **before** the first picture, on the phone, and the app has to keep them itself
- **The work:** Arm's compiler needs **41.7 s of one core of this PC** for the 31 shaders: `world/blocks.comp` 17.0, `world/bake.comp` 14.9, the 21 of the renderer 10.1 together. They are made one after the other on **one** thread
  with the lowest priority (`native/vk/vk_pipeline.c`), so on a phone likely on one of its slow cores. If such a core is four to six times slower than this PC's (a guess, not measured), that is three to four minutes
- **Keeping them:** `pipelines_close` writes them **only when the app closes by itself**. Android simply ends apps. So every start may be a first start. Proven on the PC (ended hard: no
  store; closed properly: `cache/pipelines.bin` is there) and on the virtual phone (after the first start its folder `files/` holds `device.txt`, `packs` and `worlds`, and no `cache`)
  (Repaired since, see above.)
- **Not the cause, as far as one can see from here:** memory (54 MB for the pages of the land by plan, 28 MB for the renderer's lists, 50 MB for the app). **Not known:** how fast the Adreno draws the real picture once all is ready. WS1's
  first report from this phone had 78.9 ms for a tick instead of 3.8
- **Now there is a picture at once** (`src/render/early.goose`, `shaders/render/early.frag`): after *Start* the processor draws the land itself, with WS3's `world::ray`: sky first, then 20 x 44 squares, then 80 x 176 while nobody
  moves. It needs one tiny shader. It follows the view (test `render/early`), but on a phone nobody can turn the view yet: a new world begins in Build mode, and `build` is still a stand-in.
  A line counts from the first second on: "The light is loading", "12 of 32 parts ready, 47 s". **A screenshot of that line from the real phone tells which step takes so long.** When all is ready
  and it took more than 30 s, the game says how long. The line has no cross: a cross counts as an open page (`app/shell` failed on it)
- Test: `render/early`

| Virtual phone, Android 16, 1080 x 2400, no graphics chip | something on the screen | coarse land | real picture on the screen |
| --- | --- | --- | --- |
| nothing stored anywhere (06:23) | in the first shot | 5.1 s (since then a frame gives it 60 ms instead of 8) | 93 s; then Android restarted itself, because its own screen waits for the same driver |
| three tries, shaders stored on this computer, app new (`beb8d36`, 06:26) | in the first shot, 1.1 s | 1.2, 1.2 and 4.0 s | **7.1, 6.5 and 8.2 s** |
| second start, the app keeps its files (06:36, tests beside it) | in the first shot | 2.4 s | 13.7 s |
| **trial: driver slowed down on purpose**, 118 s for all shaders (06:28) | in the first shot | in the shot of 2 s | after 118 s; all 22 shots before show the land and the counting line, none is black |

- A shot takes 1 to 5 s itself there, so these are upper limits
- These numbers are from `beb8d36`. Since then only the loading line changed (no cross, a dark band behind it, `d68c347`); that has not run on the phone

**Tests on the merged state (base v0.0.24 and my work)**

- All tests, `032baf3`, 06:19: 91 of 114 ran, 87 passed, 4 failed. 23 of WS3's world tests did not run: I stopped there, because others waited for the lock
- `render app mods/moddable mods/whole` on `beb8d36`, 06:42: 21 tests, 15 passed, 6 failed. All six were mine: `render/display`, `optics`, `sky` and `spectral` did not compile (`early.goose` used `clock` without
  importing `os`), `app/shell` (the cross of the loading line counted as an open page), `mods/moddable` (`mods/sdk/schemas/light.json` was older than the code)
- After the repair, 06:45: `render/display`, `optics`, `sky` and `spectral` pass, each run alone.
  Then as one real test run of the repaired state: `app/shell` 36.4 s, `render/display`, `optics`, `sky`, `spectral`, `early`: **6 tests, all passed** (06:48). `check_moddable.py`: 0 wrong (06:47)
- `mods/moddable` passes (06:51, 10.1 s). WS3's 23 world tests were compiled on this state; 8 passed before I stopped at 06:53. I ended `rays` and `rays_edits` in the middle, so they have no result; the other 13 have not run
- The loading line without a cross, seen on the PC (06:48): `images/4744390-20261224-0649-render-loading-line-without-a-cross-pc.png`. With four compilers beside it the first land came 2.2 s after *Start*; alone it was 0.5 to 0.6 s.
  Until then the start page stays on the screen
- **The base is v0.0.26 now** (`6981ac3`, WS1). A merge into this branch was tried without changing files: two conflicts, `src/main/game.goose` (WS1's `together()` and `world::create` beside my early picture) and `images/INDEX.md`.
  Not merged: all numbers above belong to the base v0.0.24. **Before landing: merge, solve these two, run all tests again**
- The phone went away once after the trial, while a compiler ran beside it. Not looked into
- **WS2, WS8:** `mods/whole` failed once in a fresh copy: WS3's new shaders had to be made for the first time, the program stood still for a minute, and the test waits 15 s.
  With the shaders made it passed (06:38, 73.0 s)

**The game draws the world since 04:03 UTC** (`LAND = true` in `src/main/game.goose`): hills from `terrain/hills.json`, grass, soil, gravel, granite and snow in
their colours, sky, sun by the day, and the bodies of the other players. Pictures: `images/4744556-…-render-game-first-world-pc.png`, `images/4744552-…-render-players-bodies-with-shadows.png`.

- **What the grey plane of WS3 and WS8 was.** Nothing in the picture was broken: the land really was flat. In the base v0.0.21 the package `data` was only a stand-in, so nobody read
  `terrain/hills.json`, and `world` made "endless flat ground" of a material without a number. **WS2's data layer landed with v0.0.23**, so the base can have hills now
- **The land's materials** (`src/render/land.goose`, `render::dress`, called in `reload_all`): every name of a landscape gets a number and a look. First counts
  `mods/agon.base/light/ground.json` (light that comes back at eight wavelengths; my own estimates of usual values, not measured), then the color of the recipe in `matter/`, else grey.
  Numbers: the solver's if it knows the material, else from 3,840 on. **WS4:** grass, gravel and snow have no recipe yet. Whoever digs there gets a number the solver does not know
- **Recipes that say nothing about light were taken for glass** (absorption 0). Now something is clear only with the tag `clear`, or if it says that it takes a little. **WS4:** please tag water, ice and glass
- **Bodies** (`src/render/people.goose`, `shaders/render/people.glsl`, test `render/people`): head, body, arms and legs that walk, each player with another shirt. A stand-in until
  bodies are pieces of WS3's world (`add_piece` and `set_piece` do nothing in the base). `show_people` in `game.goose` puts them in. The own body has no shadow yet
- **The hook for the sky of WS2** is in (`ws2-for-ws6.patch`)
- **The sun:** `matter::sun_way` is not in the base, only on WS4's branch. The renderer keeps its copy of the same rule (`sun_of_day`) until then
- **PC without a graphics chip:** land **4.7 s and 6.2 s** after the tap on *Start* (two runs, 05:28, shaders stored). At 04:56 it was 9 to 10 s. The very first time, with no shader stored,
  it took 30 to 40 s (not run again since)
- **Building takes longer:** with WS2's data layer `game.c` has 393,000 lines, and the compiler needs about 2.5 minutes for it

**The phone (virtual, Android 16, 1080 x 2400, everything drawn by the processor), measured 2026-12-24, 05:00 to 05:31 UTC**

| | From the tap on *Start* to a drawn world | What it waits for |
| --- | --- | --- |
| Very first start, no shader stored anywhere | **about 95 s**, then Android itself restarted | the software driver makes machine code of each shader when it is first used. All programs of the virtual phone share this driver, so Android's screen stood still too, and Android gave up (`SYSTEM_RESTART`, 05:02:04). The game did not hang and did not crash |
| Shaders stored in the driver, app new, tapped at once | **8.3 s** (05:25, newest state; before the repairs 11 to 14 s) | until all shaders are handed over (6.3 s after the world was asked for), then the first picture |
| the same, but the start page stood for 6 s before the tap | **6.4 s** (05:31) | the first picture |
| Second day of a player (app keeps its store) | not measured again since the start page has its new rule | |

- The times are those of the first shot that shows land. A shot takes some seconds itself there, so the land may have come a little earlier
- **Start page:** the land stands behind the buttons only if there is a graphics chip. On a driver without one a picture of the land takes a second and the buttons would stick, so there the test cubes stay
  (`render::by_processor`). Seen on the PC and on the virtual phone. **Nobody has seen the land behind the buttons on a real chip**
- So that the driver keeps its shaders: `MESA_SHADER_CACHE_DIR=$PWD/build/mesa-cache-phone python3 tools/phone.py on android-16`. Without it every virtual phone starts at 95 s. **WS1:** good as the default in `tools/phone.py`
- A picture takes 1.1 to 1.4 s there. That says nothing about a real phone
- **A real phone makes its shaders before the first picture, in the background.** Arm's own compiler (malioc, Mali-G715, on one core here while other work ran) needs **4.7 s for all 21 shaders of
  the renderer, and 30 s for the 10 of the world: `world/blocks.comp` 17 s, `world/bake.comp` 15 s.** So on the first start a real phone would show no land for half a minute or more. **WS3:** these two are
  what a player waits for. Measure with `ws6-tools/mali_time.py`
- When *Start* was tapped in the first moment the phone showed **black** until the land was there. When the page had stood for 6 s it stayed until the land came, not black
- The log says it by itself now: `land: picture 1 begins 7.3 s after the world was asked for`
- **The first picture was white**, 11 times too bright: the eye began with a wrong sign. Repaired and seen

**What stands on which branch**

- `freebuff/d4565e630e4e1c82f33b4191`: my work on the base **v0.0.24** (`f466a0e`), merged 05:46. It holds nothing of others that has not landed. **This is what may land, but only after all tests have run on it**
- `freebuff/d4565e630e4e1c82f33b4191-land`: old, on v0.0.21, from the time when WS2's work was not in the base. Not needed any more
- What was run on which: the phone, the PC times and 11 of 11 + 5 of 5 tests ran on v0.0.21. What ran after the merge stands in the last line of this part
- **After the merge (05:46 to 05:53):** the PC program builds and draws the land (`images/…-render-game-world-on-pc-base-0-0-24.png`). Land **65.6 s** after *Start* the first time (WS3's shaders are new in
  this base, so the driver made them again), **9.0 s** with stored shaders while a compiler ran beside it. **No test and no phone has run on the merged state yet.** Seven tests were started and stopped at the time limit
  before the first one began: the build of the mods' compiler for the tests takes minutes the first time

**Open, in this order**

1. The teal sky is gone since the eye gets only half used to the colour of light (`"colors": 0.5` in `light/eye.json`, seen on the phone: `images/…-sky-blue-again.png`). The half is my choice by eye, not a
   measured number. The picture of that run is rather dark; I have not looked for the cause yet
2. The bodies were seen in the test only, not yet in two real games that play together
3. The shadow of the yellow ball in the pool is too blue: red, green, blue 0.98, 1.12, 1.22 of the truth (grain 0.09, 0.05, 0.06)
4. The green of the grass is still too strong for my eyes, and the ground has no texture

| Number (all run on 2026-12-23 and 24) | Before | Now |
| --- | --- | --- |
| Rays in WS3's landscape, by count, sun 38° high, from 1.7 m / 60 m | 8.0 / 7.7 ms | 4.2 / 4.5 ms, through the door that is in the repository |
| All of the picture with them, by count (limit 8.2) | about 11.5 ms (reckoned, not run) | 7.6 … 8.2 ms |
| **Sun only 8° high**: rays by count, 60 m | not measured | 6.6 ms, so all of it **about 9.9 … 10.7: over the limit** |
| Light in the landscape beside the exact picture, full size, 1.7 m / 60 m | 0.993 / 0.989 | 0.994 / 0.995 |
| the same, squares of 12 inner pixels: 95 of 100 are off by less than | 6.4 % (60 m) | 4.3 % / 6.3 % (the exact picture itself still has grain: 16 frames) |
| the same, the darkest 3 of 100 places: light | 0.948 / 0.926 | 0.972 / 0.996 |
| the same with the sun 8° high, 60 m: light | 0.929 | **0.94 … 0.96: a strip of sunlight is missing** (see below) |
| The same bodies in WS3's world and in the test world (`render/door`): squares of 8, 95 of 100 are off by less than | 48 % | 9 % |
| Colour difference in the moving pool, squares of 16: half / 95 of 100 are under | 1.95 / 4.24 | 1.42 / 3.71 (run again 05:33, my work alone on v0.0.21; at 02:10 it was 1.41 / 3.57) |
| Floor in the shade under water beside the truth: red / green / blue | 1.14 / 1.07 / 0.96 | 0.98 / 1.03 / 1.01 (run again 05:33) |
| Colour difference to the truth, `noon` / `evening` / `optics` | 0.55 / 2.09 / 0.35 | 0.57 / 2.09 / 0.35 |
| The same bodies through both doors (`render/door`), run again with v0.0.21 | light 1.001, 95 of 100 squares under 9.35 % | **worse: 0.990 and 12.1 %.** My shaders for it did not change, WS3's `trace.glsl` did |
| Render tests, on my work alone on the base | 10 of 10 | **11 of 11** (new: `render/people`). App tests there: **5 of 5** |

- The limit of all tests is 300 s since v0.0.22 (`LIMIT` in `scripts/test.py`), so my own exception for three tests is gone. With an empty `build/mesa-cache` the software driver first makes about 95 s of machine
  code. With stored shaders they take 49, 57 and 35 s

- **Branch:** `freebuff/d4565e630e4e1c82f33b4191`, on GitHub under the same name. `freebuff-base` (`7b5dc58`, v0.0.18, with WS3's world) is merged into it; all 8 render tests pass on that
- **Landed:** everything up to 17:17. **Not landed:** what came after `cdebc75`: sharp caustics, cheap rays, water
- **Done in this chat, and checked**
  - **The renderer reaches WS3's real world now, in the repository** (`shaders/render/world.glsl`). Two worlds are behind that door: `WORLD=1` is the
    game's, WS3's `trace.glsl`; `WORLD=0` is the few bodies of the test scenes. The game gets the real one without doing anything; a test says
    `shows_stand_in: true`. New test `render/land` (54 s): WS3's landscape beside an exact picture that the test makes itself
    (`shaders/render/exact.comp`): sun 38° high, from 1.7 m: light 0.995, 95 of 100 squares less than 2.9 % off; sun 8° high, from 60 m: 0.948 and 14.9 %.
    (Small pictures, 240 × 108 inside, few frames; the numbers in the table are from a phone's full size)
  - **The same bodies through both doors** (new test `render/door`, 55 s): gold, glass, a pool, matt balls, once in WS3's world and once in the test world. It
    found four faults, now repaired: gold was speckled black (a ray that went on from a mirror met the same mirror again); rays went on behind glass
    and mirrors as thin as at their start and asked WS3's world for much finer pages than needed; paths of sunlight began 200 m up, and WS3's world
    is as fine for a ray as the farthest place it may get to needs, so they saw blocks of half a metre: light under water was missing in blocks, the bright spot
    behind glass and the glow beside gold were missing (now they come down in four pieces, `find_down`); and `render::look_of` stopped the program at its first call.
    Now both pictures have the same light (1.000), half of all squares of 8 are under 0.55 % off, 95 of 100 under 9.2 % (before: 1.15 and 48)
  - **WS4's recipes become looks by themselves** (`take_recipes` in `render::frame`), also when somebody turns a knob. `render::clear_ones(m, out)` tells which
    of them light goes through; whoever loads the recipes has to give that list to `world::clear_recipes`
  - **Still wrong in WS3's world, seen in `render/door`:** a bright line, one or two pixels wide, at the foot of the white wall, and faint borders across the balls.
    Both come from the way out of the surface as `t_normal` gives it: where wall and floor meet it takes the mean of both, and that faces the sun more than either
  - **Rays cost 4.2 and 4.4 ms instead of 8.0 and 7.7** (two views, 1.7 m and 60 m above the ground). For the first time these are real rays: this
    renderer drew WS3's landscape through WS3's own `trace.glsl` (their branch, `74f10c6`) at a phone's full size, and every step was counted.
    What was wasteful, and what each repair saved: plan, §4
  - **All of the picture with those rays: 7.6 … 8.2 ms**, by Arm's compiler (plan: 5.8 … 8.2). Without rays 3.3 … 4.1.
    The old 3.4 ms for rays was only a guess; the truth was about 8, so before these repairs the picture took about 11.5 (reckoned, not run).
    Counted again at 02:43 through the new door on v0.0.18 (`ws6-tools/countsync.py`, `count3.sh`)
  - **The picture stayed the same.** All 8 render tests pass. Colour difference to the truth (half of the picture is under it): `noon` 0.58,
    `evening` 2.09, `optics` 0.35; before these repairs 0.55, 2.09 and 0.35. Light: 1.000, 0.960, 0.987; before 1.000, 0.960, 0.988.
    **One thing had not stayed the same, and this file said it had:** in the landscape one of the savings took light away. See below
  - **Three faults in water are gone.** Looked at beside the truth in the whole pool with moving water
    (`images/4744845-20261223-2314-light-water-moving-beside-truth.png`: the truth above, ours below):
    - What waves mirror has clean edges: each pixel finds it for itself now (`light.comp PASS=2`)
    - No borders of cells and no dark notches from near by: of the wider cells a pixel reads three and blends them
    - The floor in the shade has its true colour. Red, green, blue beside the truth: 0.96, 1.01, 1.00; before 1.14, 1.07, 0.96. The wall in the
      shade under water: 1.05, 0.96, 0.99 at most; before up to 1.38, 1.13, 1.03. Two causes: Specter's numbers for water took too much blue,
      and light that came through water was treated as three colours and not as wavelengths
    - Colour difference in the pool, squares of 16 pixels: half are under 1.44 (before 1.95), 95 of 100 under 3.57 (before 4.24)
  - **The landscape has an exact picture now, and it found a fault.** Its old reference was this same renderer in a slow setting, so faults of
    both stayed hidden. Now a plain path tracer goes through WS3's landscape: every path by itself, 8 surfaces deep, no memory, no filter, no
    shared rays (`ws6-tools/land/exact.py`; it needs WS3's branch, so it is not in the repository). The sun's light was right (0.999 of it).
    Light from sky and ground was too little: on a steep slope by 24 %, at the edge of a hollow by 43 %. The cause was a saving of the same
    evening: bounce rays that begin three times as wide as they are off the surface. Now they begin once as wide: these places get 0.95 to 1.00
    of that light, and it costs 0.1 to 0.2 ms. Picture: `images/4744772-20261224-0027-light-landscape-repaired.png`
  - **With a low sun two more things came out** (`images/4744747-20261224-0052-light-landscape-evening-sun.png`)
    - A strip of sunlight on a hillside was nearly gone. A ray to the sun looks at the far world in blocks as large as the sun's disc is
      wide there; that makes a far ridge too high. With a low sun the door now lets it look up to twice as fine. That repaired it on WS3's
      older branch (1.013), **but not on the world that landed** (0.96 after 48 frames, 0.94 after 128). There the world itself gets coarser with time
      (WS3's `pages.sharp`: 1 % in each frame while its memory for pages is more than 85 % full), and with it the far ridge higher.
      The exact picture is drawn in the same coarser world, so it is no longer exact there either
      Measured at full size from 60 m after 96 frames (`ws6-tools/coarse.sh`): coarseness 4.8 with the low sun, 4.3 with a high one; it begins at 2.0, 1.4 is
      the finest. With the high sun the light stays right (0.994).
      **This is a fault of this renderer, not of WS3's:** their own viewer draws the same view at the same size, and there it gets finer (1.82 after 96 frames).
      So some of our rays ask for far more pages than the picture needs. Tried so far, after 32 frames: rays that look for water as coarse as their squares: no
      change; rays by which remembered light looks around a pixel wide and not a quarter of one, together with bounce rays that begin one pixel wide and not half
      a one: 2.43; the bounce rays alone 2.53. The change for remembered light is in: in the small near view of `render/land` 95 of 100 squares are now less than 2.9 % off (before 5.0 %), coarseness
      1.92 (before 2.10). The one for bounce rays is not in, as nobody looked yet at what it does to hollows
    - Rays to a low sun run much farther. So **8.2 ms are kept with a high sun only**
  - **The sun goes as the world's day does** (`render::sun_of_day`): the rule of WS4's `matter::sun_way` word for word, checked against 33 numbers their
    own code gave (0.0 off). It is a copy for now, because their function is not in the base. When it is: in `render::frame` ask `matter::sun_way(m, m.now)`,
    and `sun_of_day`, `DAY_LENGTH`, `DAY_START` go. Test pictures keep a fixed sun (`follows_day = false`).
    A sun that moves does no harm: beside one that stands where it ends, 95 of 100 squares are less than 0.4 to 1.2 % off by day, 2.9 % just before sunset
    (`picture.py … day <tick> <ticks a frame>`, `ws6-tools/day.py`)
  - Remembered light was broken in large landscapes: only the first 4,096 of 33,000 waiting patches ever got their look. Repaired
  - **Lines of light under water are sharp** (earlier today): 0.980 of them in the right places in still water, 0.912 in moving water (1 is perfect)
- **Not in these milliseconds:** waiting for memory outside the chip; a view full of water. That one costs 0.5 to 0.9 ms more, so it may go over 8.2
  (reckoned from single counts, not run). **No phone was measured**
- **From others** (looked at 01:48): WS3's `trace.glsl` is in. WS2's data layer (`src/data`) is not. `matter::sun_way` is only on WS4's own branch
  (`c1ef8826…`, `src/matter/light.goose`), and `Matter` in the base has no rules of the day yet, which it needs
- **Next, in this order**
  0. The low sun: 9.9 … 10.7 ms have to get under 8.2. Of that 2.4 ms are rays to the sun (`sun.comp PASS=2`, `light.comp PASS=1`, 60 m). First idea: beams of
     8 × 8 pixels tell only from where on nothing is in the way; let them also tell where *everything* is in the shade of a far ridge
  1. See the picture in the running app and on a phone, with the real milliseconds of every pass (`gfx::times`), as soon as the app shows it
  2. When WS2's data layer is there: the body of `read_light` in `src/render/light.goose` becomes `return data::item(d, "light", name, v);`
  3. **First of all: which rays make WS3's memory for pages run short** (see above). Leave out one kind of ray after the other and look at the coarseness after
     32 frames (`AGON_LAND="60 -6 38 40 2400 1080 32 1"`, 45 s each). Then the strip of sunlight with a low sun again
  4. Speed control: inner size by the measured milliseconds; `hooks.glsl`; `lamp`
- **To go on** (from the workspace of the chat, on this branch):
  ```bash
  git log --oneline | head -5 && git status --short
  python3 scripts/test.py --show render                                            # 90 s on four cores; also fetches the tools
  export PATH=$(dirname $(find /tmp/agon-toolchain -name goose -type f | head -1)):$PATH
  python3 -m venv /tmp/venv && /tmp/venv/bin/pip install numpy pillow              # for the comparisons
  goose build -o /tmp/truth tests/render/truth/truth.goose && /tmp/truth check
  python3 tests/render/budget.py --parts --compiler <malioc>                       # 15 s; Arm Performance Studio, free of charge
  python3 tests/render/study/counts.py                                             # a phone's full size, two views: 80 s
  # lines of light beside the truth. Two truths, still (0) and moving (0.4 s), 100 s each on every core; then half a minute each
  for n in 1 2; do /tmp/truth picture tests/render/study/near.scene 480 270 100 /tmp/still$n.pfm $n 0 only
                   /tmp/truth picture tests/render/study/near.scene 480 270 100 /tmp/moves$n.pfm $n 0.4 only; done
  python3 tests/render/picture.py pool 64 64 1                                     # builds the program: again after every change in src/
  /tmp/venv/bin/python tests/render/study/phone.py /tmp/still1.pfm,/tmp/still2.pfm
  /tmp/venv/bin/python tests/render/study/phone.py /tmp/moves1.pfm,/tmp/moves2.pfm moves
  # the whole pool, moving
  python3 tests/render/picture.py pool 960 540 96 --exposure 0.00004 --out pool-moves moves       # 60 s
  /tmp/truth picture tests/render/golden/pool.scene 960 540 420 /tmp/pool-moves.pfm 1 1.6         # 7 minutes
  /tmp/venv/bin/python tests/render/study/pool.py /tmp/pool-moves.pfm build/pictures/pool-moves.pfm /tmp/beside.png
  # rays in WS3's landscape: a copy of their branch in /tmp/land; then this renderer into it, both views, what they cost (tools as above, in ws6-tools/)
  python3 ws6-tools/landsync.py && ws6-tools/land2.sh new 24                       # 75 s
  # WS3's landscape at a phone's full size beside the exact picture, with what is in the repository: three views, 2 minutes each; then where it is off
  ws6-tools/fullland.sh full && python3 ws6-tools/fromlight.py full-60 && python3 ws6-tools/exactdiff.py full-60x full-60o 60
  # what the rays cost: a copy of the repository in /tmp/count (git archive HEAD), then its rays counted, 4 minutes (HIGH=1: without the low sun, 1 minute)
  python3 ws6-tools/countsync.py && ws6-tools/count3.sh
  # the pool of render/door from above, in WS3's world, and how many paths of sunlight get where: 25 s
  ws6-tools/one.sh name
  freebuff git push freebuff/d4565e630e4e1c82f33b4191
  ```
  All decisions: `docs/plans/ws6-spectral-core-and-first-light.md`
- **Done before and tested** (all of it landed)
  - Exact truth renderer (`tests/render/truth/`), three scenes with their truth pictures
  - Spectral core, metals, glass, water, gloss and the eye in Goose; sky and sun
  - Eye rays, sun with soft shadows, bounced light, remembered light, filter, gathering at output size
  - Caustics with parted colours; light under water; mirrors and glass stay sharp while walking
  - Display as Specter's: CAM16 as a colour cube, a light meter, an eye that adapts
  - The kind `light`: `mods/agon.base/light/{sky,eye,quality}.json`, `src/render/light.goose`, `render::reload`
  - `add_pass`, `use_pipeline`; `Stats` tells the chip's milliseconds of every frame; the picture follows the window's size by itself
  - Seen in the real program in a real window, in a copy in which the page Check this phone is closed (`ws6-tools/app-trial/`)
- **Beside the full truth** (measured at 17:16, before today's work on caustics; `render/golden` gives the same for `noon` and `evening` since): median
  colour difference (CIEDE2000; about 1 can just be seen): `noon` 0.51, `evening` 1.70, `optics` 0.44; light 1.000, 0.951, 0.990

---

Updated: 2026-12-23

- **State:** running; first light, shadows and caustics stand, on a stand-in for the world
- **Plan:** `docs/plans/ws6-spectral-core-and-first-light.md`
- **Gives to others:** `render`, the finished picture and its times, the kind `light`, passes for mods
- **Screenshots:** in `images/`, names with `light-`: glass, gold and gem; evening sky; water with caustics; the real program; WS3's land
- **Never run yet:** on a phone. In the real program only as a trial on a PC: it opens on the page Check this phone and shows the
  picture only when that page is closed, and closing it ends the program

**What does not look right yet**

- Glass as the eye sees it: no parted colours, no light that goes back and forth inside. Prism and gem are too dark in places
- An eye under water is not handled
- What is seen through moving waves is only as fine as the inner size
- Light from waves that moves over a dry wall is too soft: the finished picture still joins 16 frames there
- From near by the edge of the sunlit floor under water is soft and uneven; the truth has a clean line there. Paths are 4 cm apart, and each fades out over that
- The sunlit floor under moving water is 3 % too dark, its red 5 %. 2 % of that is missing in the direct light, in the bright lines, and only when the water
  moves (still: 1 %). It is not the cells: seven of their settings changed nothing (`ws6-tools/lost.py`)
- Landscape: far rocks at the edge of what a pixel can show differ from the exact picture; the darkest corner of a hollow is too bright
- Shadows of things that nearly touch are too light within a few pixels
- The evening sky lacks 4 to 9 % of its red and green
- No sunlight by way of glass or water beyond 256 m
- Faint bands on the rough copper ball in `optics`

**Requests to other workstreams**

- **WS1:** let the app show the picture when the page Check this phone is closed, and its passes' times (`gfx::times`) on the phone.
  Nobody calls `render::resize`; `frame` now looks at `gfx::surface_size()` itself, so nothing is left to do there
- **WS2:** a reader for one item by its name (`data::item`) in the contract: the items of `light` have different fields
- **WS3:** in `trace_open`, `T_TRY(6)` 0.5 instead of 1.0, or another way to keep far ridges from growing: see the low sun above. And `trace.glsl` that finds the next *other* recipe inside clear matter, says what lies at a point, and tells what moves
- **WS4:** in `MaterialRecipe`: how strongly colours part, thin films, and whether a thing is clear; how a water surface moves
- **WS8:** where the sun stands: `render::frame` is not told

**Where the documents do not fit**

- `ARCHITECTURE.md` §7.1 has no pass for caustics; §7.2 names neither Specter's caustics files nor `appearance`
- `ARCHITECTURE.md` §10.8: `table<T>` cannot name items that have different fields
- `docs/STATUS.md` and `README.md` say that nothing is built yet
