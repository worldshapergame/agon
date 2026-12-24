# WS8 — Session, Multiplayer & Saves ("Link") — status

## For every branch before it lands

The repair for worlds from before 0.0.28 (`07182ec`) is in the base since 0.0.29 (`dc95afe`, WS6). Whoever has merged 0.0.29 has it; nothing to do any more. The patch file stays for older branches: [ws8-saves-repair.patch](ws8-saves-repair.patch).

## Handover (read this first; refreshed 2026-12-24, 14:00 UTC)

- **Branch:** `freebuff/fef96017860ac1528c913175`, on GitHub under the same name (`freebuff git push <branch>`). The base v0.0.29 (`dc95afe`) is merged in (`e5c7f12`, 11:50); only `images/INDEX.md` was in conflict
- **"The menu does not come back for 40 s" (`mods/whole_phone_together`): found, no fault of the game.** The test leaves the game. With a listener at each Back (12:26, this branch on 0.0.29, virtual Android 16):

  ```
  60.7 s  key Escape: in front com.brainiac.agon ['Leave', …]         -> com.brainiac.agon ['About', 'Reset view', 'Save now']      the page closes, the menu is there
  62.0 s  key Escape: in front com.brainiac.agon ['About', …]         -> com.android.launcher3                                      Back in the menu: the home screen
  63.9 s  key Escape: in front com.android.launcher3 []               -> com.android.launcher3 []                                   … and so on for 40 s
  AssertionError: "Leave" does not come; there are ['Say hello', 'x']                                                               the same words as in WS1's two runs
  ```

  - Back in the menu puts the game in the background, and it goes on there: `docs/UI_SPEC.md` §4.5 asks for it. That is why the counter still ran
  - **WS2 had mended its test the same morning** (`37a3865`, 04:57, "the phone test does not leave the game any more"), and it was green then. That commit never came into the base: 0.0.29 has the test from before (`24c770f`). Its lines are taken from there, unchanged (`7bec381`)
  - **A second cause, seen with that repair in** (12:30): all five openings worked, but the last one counted 3 taps instead of 1. In the same moment the phone wrote `the longest piece of work for the chip: 8503 ms`: it has no graphics chip, and the first picture of the land's light held
    everything up. The test tapped again after 3 s, and pressed Back again after 1.5 s. Now it does one thing and waits until the page has changed (`once`, as `answer` in WS2's test for the PC). A lost tap still fails the test: then the menu stays, and a second tap is counted
  - **Three runs after that: passed (12:30), passed (12:32), failed (12:33).** The menu came at the first tap in all fifteen openings. The third run failed at the check behind it: "both see the same number, two seconds apart at most: 1880 1696". That one is **a fault of WS8**, next point
- **A slow guest falls further and further behind the host (measured by WS1: 14 to 20 s): repaired here in three parts, not landed.** **On the virtual phone (14:06, `python3 tests/net/late.py`, new, the join of WS2's test, build of 14:01 on 0.0.29): the delay is 0.2 s in 38 of 40 seconds and 1.5 s at most, phone and computer both do 60 ticks a second; after a stop of 6 s it is 0.8 s within the first second.**
  - **Again on the merged v0.0.30** (14:24, build of 14:15): 40 s, most seconds 0.2, at most 1.7 s; after the stop of 6 s level again after 3 s; with ten balls of sand poured one after the other (14:27 to 14:29) the phone does as many ticks a second as the computer (35 of 37, 14 of 14, 9 of 9: the computer
    itself is slow then, both draw without a graphics chip) and is 1 to 3 s behind, that is 10 to 40 ticks
  - **What stays, and is not of the clock:** the first big light picture on a phone without a graphics chip still holds the whole game up for up to 50 s, because its driver builds the shaders then (`longest piece of work: 8074 ms, primary` and more, 42779 ms at the first ball of sand). No tick, no picture and no
    note comes in that time; whoever joins in this moment stands still. Afterwards it catches up in seconds (50 s behind: under 2 s after about 3 s)
  1. **The clock** (`session::clock`): a guest that was behind got at most 8 ticks in a picture. The host does 60 in a second and does not wait, so below 7.5 pictures a second it fell behind for ever. Now all missing ticks are due, and time decides how
     many run in a picture: up to three times as long as everything else took, never longer than 0.6 s. At 30 pictures a second and more it stays at 8. `session/clock` (55 s) plays it in real time: 200 ms for a picture, 20 s behind: under 2 s after 0.7 s. With 5 ms for each tick on top
     and 6 s behind: under 2 s after 2.6 s, the slowest picture 0.8 s
  2. **The chip:** in a world with loose matter there was a second limit, which nobody had seen. A tick needs what the chip found out four ticks before, and work goes to the chip only at the end of a picture: never more than 4 ticks in one, whatever the clock says. New test
     `session/slow_guest` with the real solver, 1,088 awake bits of sand, 20 pictures of 200 ms: without waiting for the chip **173 ticks behind after 4 s, at most 4 in a picture**; as the game does it now **2 ticks behind**. It needs one value more in WS4's `matter::late` (usual: as before):
     [ws8-for-ws4-late-waits.patch](ws8-for-ws4-late-waits.patch), and it is in the code of this branch
  3. **The player is told** (`late_line` in `src/net/sheets.goose`): from 2 s on, for as long as it lasts, with a new number every 5 s: "You are 8 s behind the others. What you see is old. This device is catching up." Or "This device is too slow for this world", if it gets no better.
     At the end "You have caught up again". The host says its own tick four times a second for that (packet part 4, version 4 of the packets): what has *arrived* is not enough, after a halt the phone was 50 s behind and believed it was level. Beside the own name on the page, too. `net/sheets` (66 s) plays it. **Not built:** that the host hears of it and lowers `limits.awake_matter` (`docs/MULTIPLAYER.md` §5 says now that it is missing)
  - **The virtual phone itself crashes sometimes** (12:24 and 12:27): Android starts again in the middle, `kernel_panic` in `goldfish_sync_timeline_signal`, the emulator's own graphics driver, each time when a drawing game was ended by force. Then the next command says "device offline". It is
    not a result of the test; wait for `getprop sys.boot_completed` and run it again
- **Joining on 0.0.29, phone and computer** (`python3 tests/net/devices.py pair`, virtual Android 16, the merged state without the new clock): the phone types the address, Ana's side is asked after 2.27 s, in after 0.35 s, both names in both lists, *Leave*, and the phone is in its own world again (12:35).
  - **Joining again works** (12:52, exit code 0): the phone leaves, stands in its own world, opens the page, taps *Join World 1, played before* and is in Ana's world 0.70 s later, without a new question; both names are in both lists again (`images/4744027-20261224-1252-phone-joined-again-after-leaving.png`). Then the other way round: the computer joins the phone's world, asked after 0.32 s, in 0.82 s after *Let in*
  - Found by it: after a visit the address field still held the old address, and whoever typed behind it got "There is no device with this name." It is empty again now (`f98696e`), and *Join World 1, played before* stands below it. `net/sheets` passed with it (12:54, 76 s)
  - **The first picture of the land takes a fresh phone without a graphics chip up to a minute** (`the longest piece of work for the chip: 54128 ms`), and no button answers meanwhile. WS1 has measured the same (52.7 s). A test has to wait for it
- **Saving on 0.0.29, with real matter: the same after opening again.** New test `tests/session/matter_test.goose` (passed 12:25, 184 s with compiling, on `569909d`): the real session, the real world and the real solver. Water and sand are poured, a ball is taken out of them, a hole is cut into the land; saved
  in full motion, the first world closed, a second one opened from the file alone. Number of bits, kg of each material and a number over every word of every bit are equal, and in **180 of 180 ticks** afterwards both histories have the same check number. At the end 2,872 bits of sand (742.9 kg) and 4,507 of water (526.4 kg)
  - **The same in the whole game, by a window, is written and not passed yet:** `tests/session/matter_window.py` (not one of the tests that always run). Its first try saw no matter. Read in the code, not proven: a mod's `agon::pour` with a radius of 0.35 or 0.5 m makes bits half as big, 46,000 to 137,000 of them, more than there is
    room for, and then nothing at all is poured, without a word. With 0.51 m it are 18,000. For WS4 and WS2, see *Requests*. And poured matter still finds no ground in the game (WS4 knows), so it falls through the land
- **Done on 24 December, 10:24 to 11:12, nothing of it landed** (on the merged 0.0.28):
  1. **The keyboard no longer covers the address field** (repair 1 below). On a phone the page *Play together* stands at the top, always, so nothing jumps when the keyboard comes. Upright the field and *Join this address* stand above the
     keyboard. In a phone that lies there is room for the title and the field only, so there the button stands beside the page. On a PC everything stays where it was. `stand_high` and `flat` in `src/net/sheets.goose`; test `net/sheets`;
     on the virtual phone (Android 11) both ways of holding it: `images/4744144-20261224-1055-phone-keyboard-below-the-address-field.png`, `images/4744137-20261224-1102-phone-lying-keyboard-below-the-address-field.png`. With the final APK the phone typed the
     address of a window on this computer, tapped *Join this address* with the keyboard still up, and was in 0.15, 0.14 and 0.19 s after *Let in* (three runs of `python3 tests/net/devices.py pair`): `images/4744135-20261224-1104-phone-types-an-address-and-joins-with-the-keyboard-up.png`
  2. **The panel of a mod makes room for the question at the door** (repair 2 below). While somebody asks, the mods get only the part of the screen beside the question (`net::beside_door`). In a phone held upright a panel at the upper edge is gone for so
     long and comes back after the answer; in a wide window it stays at the left. Tests: `net/sheets`, and `python3 tests/net/windows.py --wifi`, which now answers the question in the world with the panel open: both ways over the line `home`, in after 0.53 and 0.47 s, 25 and 25 holes in both worlds, saved and opened again, exit code 0 (162 s, built from `df1cd56`).
     `images/4744141-20261224-1058-a-mod-makes-room-for-the-question-at-the-door.png`. It needs one line in WS1's `src/main/game.goose`, see *Requests*
  3. **An APK for trying out, not the base:** [Agon-0.0.28-with-save-repair-not-the-base-arm64.apk](../../artifacts/Agon-0.0.28-with-save-repair-not-the-base-arm64.apk), 9,030,567 bytes,
     `sha256 309554d840a7661ad69027082019815f136605d26d311cdfa14775bcf73b5c3c`, built from `4de33bf`: the base 0.0.28, the repair of old worlds, and 1 and 2 from here. Inside it says 0.0.28, too, so only the file name tells it from the landed one.
     **It plays together only with programs built from the same state,** because the rules by which two devices recognise the same game count `src/session`. On the virtual phone (11:00): 0.0.27 installed fresh, World 1 made and saved, this APK installed over it:
     *Continue* is there and opens World 1. A second world of 0.0.27, from a PC with 50 holes, laid beside it: it opens, was saved again on the phone, and the program for Linux counts 50 of 50 holes in what came back.
     `images/4744137-20261224-1102-the-apk-with-the-save-repair-opens-a-world-of-0027.png`. Not tried on a real phone. The whole suite did not run on this state
  4. **The computer joins the phone** with the same APK, over the bridge: in after 1.45 s, `devices.py pair` passed in 87 s (11:08). Two runs before it did not reach the end of this half: the first was cut off by my own time limit of 200 s; in the
     second the tap on the address field **missed**, because in that moment *Join Fifty holes* appeared and on a PC the page grows upwards. The test now looks whether its typing arrived and taps again. **Still open, small:** on a PC the field
     moves by one row in the moment in which a world nearby shows up; not on a phone, there the page grows downwards
  5. **Tests on this state:** `net/sheets` 115 s, `session/save` 91 s, `session/file` 16 s, `session/hostile` 6 s: passed. `mods/whole_together` (WS2's, two whole games with mods, 240 s with building the game): 15 checks passed. Not run: the rest of the suite, a real phone, Windows
- **Landed in `freebuff-base` as 0.0.27** (`d254057`, 24 December, 07:03, with the owner's yes, nobody else in the lane): everything of WS8 up to 06:46, on top of 0.0.26 (`6981ac3`, WS1). Its parent `e222a34` is the commit that was
  tested; the landing itself changed only the APK, `version.txt`, `README.md` and `docs/STATUS.md`. **112 tests, all passed, 854 s** (41 of them compiling), 17 minutes with the APK
- **Checked again on the landed tree** (the second folder set to `d254057` as GitHub gives it, no file changed)
  - the game built from it, in two real windows (07:04 to 07:05): the start page says 0.0.27 and has *Join*, the menu has *Play together*. Ben finds *dunes*, Ana lets Ben in, both names on both pages; all 12 pages of
    `python3 tests/net/windows.py` in 60 s, both games ended with exit code 0. I looked at the pictures: `images/4744373-20261224-0706-landed-0027-two-windows-play-together.png`
  - the whole suite, `python3 scripts/test.py`, 07:05:32 to 07:29:54: **112 tests, all passed, 1,462 s** (537 of them compiling), no file changed afterwards. `mods/whole_together` really ran, 78 s
- **The measurements of 0.0.27 in one table** (24 December, 07:36 to 08:10 and 09:32 to 10:16). Where the table does not say 0.0.28, the build is exactly the landed tree `d254057`: the Linux and the Windows program built from it, and its own APK
  (`sha256 ecaa804f…`, the same on the phone). The test is the commit of this branch that holds the script. (The runs with the phone and the first two on Windows were made with the same steps from a scratch folder; `tests/net/devices.py` holds them since `124aa8e`.) "In" is from the tap on *Let in* until the guest stands in the world

  | What | Test | Seconds | Result |
  | --- | --- | --- | --- |
  | Virtual phone, fresh: icon to start page, tap to world, tap to *Play together* | `649bd89` | 1.9 / 0.8 / 0.54 | pass |
  | The same, second start | `649bd89` | 3.0 / 0.8 / 0.78 | pass |
  | Line `home`, Ben joins Ana, a whole game | `207cb23` | asked after 0.21, in 0.41 | pass |
  | … 30 edits, one after the other, in the world of the other one | | middle 0.12, longest 0.18 | pass |
  | … 20 fast taps by both at the same time, until both worlds are the same and stay so | | 0.16 after the last tap | pass: 25 and 25 holes in both |
  | Line `home`, Ana joins Ben, a whole game | `207cb23` | asked after 0.25, in 0.37; edits 0.13, longest 0.21; settled after 0.16 | pass: 25 and 25 in both |
  | Line `busy`, Ben joins Ana, a whole game | `207cb23` | asked after 0.40, in 0.59; edits 0.18, longest 0.39; settled after 0.25 | pass: 25 and 25 in both |
  | Line `busy`, Ana joins Ben, a whole game | `207cb23` | asked after 0.41, in 0.81; edits 0.16, longest 0.26; settled after 0.24 | pass: 25 and 25 in both |
  | Ana's saved world, opened again, both lines | `207cb23` | | pass: all 50 holes |
  | **0.0.28**, merged into this branch: line `home`, both games as above | `f30763a` | in 0.43 and 0.35; edits 0.14 and 0.13, longest 0.23; settled after 0.20 and 0.16 | pass: 25 and 25 in both, saved and opened again |
  | **0.0.28**, the landed APK on the virtual phone, fresh: icon to start page, tap to world, tap to *Play together* | `124aa8e` | 3.0 / 1.4 / 0.6, second start 3.4 / 1.1 / 0.6 | pass. One run each, by another script than for 0.0.27, so no comparison |
  | **0.0.28** opens a world that 0.0.27 saved | `f30763a` | | **fail:** `World 1 cannot be opened`, see below |
  | … with the repair of this branch, two worlds | `07182ec` | | pass: 50 of 50 holes |
  | The phone joins the computer, three times | `124aa8e` | in 0.17, 0.17, 0.26 | pass |
  | … once more, in the first minute in which this Android had a network | | **in 7.29** | **slow.** The game drew nothing for 12 s: between `1798105380.292 agon: Cancel` and `1798105392.220 agon: buttons:` no line. In these seconds the log is full of Google's own programs that update themselves. Not in three further runs. That Google's programs were the cause is likely, not proven |
  | The computer joins the phone, by address, three times | `124aa8e` | in 1.33 and 0.94 at most, the tap of the phone included; the first run had no usable time | pass, but only over a bridge, see the next line |
  | The computer joins the phone by the button *Join World 1*, which appears by itself | `124aa8e` | gave up within 15 | **fail:** "Nobody answers there. Is the world open to others, and are both in the same network?" The router inside of the virtual phone lets nothing in from outside (50 packets sent, none arrived). So this way is **not tested**, it needs a real phone |
  | Two windows of the Windows program, in Wine, three times | `124aa8e` | in 0.10, 0.06, 0.06 | pass |
  | The address field on a phone | `649bd89` | | **fail:** the keyboard covers the field and the button, repair 1 below |
  | *Let in* while a mod shows a card | `649bd89` | | **fail:** `ana … ben does not get in; there are ['Cancel', 'x']`, repair 2 below |

  - No game dropped anybody: no "No answer", no "connection is back", no "was another one here" in any log; every game ended with exit code 0. While both tapped as fast as they could, one world was at most 3 (`home`) or 4 (`busy`) holes behind
  - What the players saw of each other: the same holes, the same names, the same rights. **Not the same water:** see *What two players do not share* below
  - The lines, measured there and back with 200 packets: `home` 11 / 21 / 31 ms (least, middle, most), 1 % lost; `busy` 40 / 83 / 125 ms, 8.5 % lost. The rules of the lines are assumptions, see the older table below
  - Pictures: `images/4744219-20261224-0940-landed-0027-home-wi-fi-25-holes-each-in-both-worlds.png`, `…-busy-wi-fi-…`, `images/4744202-20261224-0957-landed-0027-a-computer-joins-a-phone.png`,
    `images/4744202-20261224-0957-landed-0027-a-phone-joins-a-computer-after-30-s.png`, `images/4744201-20261224-0958-landed-0027-what-the-game-says-when-joining-fails.png`
- **0.0.28 does not open any world of 0.0.27** (found 24 December, 10:13; it is in the base and in the landed APK). "World 1 cannot be opened", and no *Continue* on the start page. Seen on the virtual phone (0.0.27, a world made and
  saved, then `Agon-v0.0.28.apk` installed over it), and on Linux with two other worlds: one with 50 holes, and one from the Windows program that nobody had touched. The file stays as it is, nothing is deleted.
  `images/4744184-20261224-1015-merged-0028-does-not-open-worlds-of-0027.png`
  - Why: up to 0.0.27 `matter::write` wrote nothing, so the part for matter in the file is empty. Since 0.0.28 `matter::read` calls an empty part damaged, and `load_state` in `src/session/save.goose` then refuses everything. No
    matter gets lost by opening such a world, because there never was any in it
  - Repair: one condition in that line, on this branch, **not in the base**. An empty part means "no matter". Commit `07182ec`. Tested on the merged 0.0.28: both old worlds have *Continue* again
    and open, the one with 50 holes has all 50; `session/save` has a new case that fails without the repair and passes with it; `session/file` and `session/hostile` pass. The whole suite did not run, and the APK with the repair was built an hour later (see *Done* above). `images/4744176-20261224-1023-repaired-0028-opens-a-world-of-0027.png`
  - **Everybody who lands before WS8 lands a game that refuses the old worlds.** `git cherry-pick 07182ec` brings the repair alone: it changes one line of the game and two files of its test, and fits on `c58c7d9`
- **The base 0.0.28 (`c58c7d9`, WS4) is merged in here:** `f30763a`, no conflict. Only this note, pictures and `tests/net/{lan,windows}.py` differ from the base. WS4 touched no file of WS8. What it changes for playing together:
  - the materials have names now, so a mod can build with "iron"; a hand can take a loose block (patch `ws4-for-ws8-carry.patch`)
  - matter in a saved world has number 6; matter with another number is refused as a whole (`src/matter/saves.goose`, `src/session/save.goose` line 500)
  - `ws8-when-ws4-lands.patch` and `ws4-for-ws8-carry.patch` both still fit (`git apply --check`; the first one was made again after `07182ec`, the same change with other lines around it); neither is applied. They are the next piece
- **0.0.27 on a phone, over lines like Wi-Fi, on Windows** (07:31 to 08:10, no landing, everything built from exactly `d254057`). All four worked; the faults that showed are the list *Repairs for the next landing* below
  1. **The landed APK on the virtual phone** (Android 11, `sha256 ecaa804f…` in the repository and on the phone, installed fresh; it draws in software on this computer, so its speed says nothing about a real phone). By the phone's own
     clock, from the tap, a little too long and never too short. `images/4744336-20261224-0743-landed-0027-apk-on-the-virtual-phone.png`

     | | Fresh | Second start |
     | --- | --- | --- |
     | Icon to start page | 1.9 s (2.8 s in a run before) | 3.0 s |
     | *Start* or *Continue* to the world | 0.8 s | 0.8 s |
     | *Play together* to its page | 0.54 s | 0.78 s |

     About 10 to 13 pictures a second, 6 to 8 while another game ran on the same computer. No crash
  2. **Two whole games over a line like Wi-Fi:** `python3 tests/net/windows.py --wifi` and `--wifi busy` (new; 95 s each). Every packet passes the line's rule twice, at the sender and at the receiver. The numbers of the lines are
     assumptions, nobody has measured a real Wi-Fi with Agon. The people, their names, one mod, two holes in the ground; Ana taps *Save now*; both games end with exit code 0; the saved file, opened again, has both holes

     | Line | Rule, each time | Measured there and back (200 packets) | Ben joins Ana | Ana joins Ben | An edit reaches the other one |
     | --- | --- | --- | --- | --- | --- |
     | `home` | 5 ms, up to 4 ms more or less, 0.5 % lost, 30 Mbit/s | 8.5 / 20.3 / 34.7 ms, 0.5 % lost (up to 4.5 % in other runs) | 0.35 s | 0.31 s | after 61 to 230 ms |
     | `busy` | 20 ms, up to 15 ms more or less, 2 % lost, 3 Mbit/s | 46.7 / 84.8 / 122.8 ms, 8.5 % lost | 1.03 s | 0.52 s | after 139 to 267 ms |

     Joining is from *Let in* to the world without a page. An edit is seen by a log that is written ten times a second, so its times are up to 0.1 s too long. The question at the door came after 0.21 to 0.25 s (`home`) and 0.35 to 0.76 s (`busy`). `images/4744314-20261224-0805-landed-0027-two-games-over-a-line-like-wi-fi.png`, `…-two-games-over-a-busy-wi-fi.png`
  3. **The Windows program**, two windows, in Wine and not on a real Windows: Ben finds the world by himself, is in 0.10 s after *Let in*, both lists right, exit code 0 twice. No mods and no slow line there.
     `images/4744310-20261224-0809-landed-0027-two-windows-programs-play-together.png`. Each window needs a Wine folder of its own (`WINEPREFIX`): in a common one the first window hears no taps. Building it took 9 minutes
  4. **The virtual phone joins a window on this computer** (address 10.0.2.2, typed): asked after 0.41 s, in 0.13 s after *Let in*, about 40 s together, no world was another one.
     `images/4744313-20261224-0806-landed-0027-a-phone-joins-a-computer.png`. After a start the virtual phone may be in no network: `adb root`, then `cmd wifi connect-network AndroidWifi open`
- **Repairs for the next landing** (1 and 2 are done on this branch, `df1cd56` and `4de33bf`, not landed; see *Done on 24 December, 10:24 to 11:12* above; 3 is decided, not built)

  | | What fails in 0.0.27 | Repair | Whose file |
  | --- | --- | --- | --- |
  | 1 | **On a phone the keyboard covers the whole page *Play together*:** the address field and *Join this address*. The player types blind; only after Back, which closes the keyboard, the button can be tapped. Seen upright, Android 11 | On a phone the page with the field stands at the upper edge: about 260 points high, the keyboard begins at about 510 of 800. In `src/net/sheets.goose`, `frame`. Try it on the virtual phone, also lying | WS8 |
  | 2 | **The card of a mod lies over the question *ben wants to join*** (both at the upper edge). A tap on *Let in* presses the mod's button. On the page *Play together* the question can be answered. `images/4744314-20261224-0805-landed-0027-fault-a-mod-covers-the-question-at-the-door.png` | `net` says which part of the screen its question needs, and `src/main/game.goose` line 69 gives `mods::room` only the rest. A test: a mod with a card, a guest at the door, tap *Let in* | WS8, one line for WS1 |
  | 3 | **"This device plays alone" is said at the first start and then not kept:** the graphics driver of the virtual phone does not promise equal numbers (ARCHITECTURE.md §5.1), yet *Play together* lets it open its world and join. It joined; no difference showed in 40 s | `app` hands `device.exact` to `net`; the page says it. **Decided by the owner (24 December, 10:24): such a device may join others, with a clear warning on the page. The other way round, so that others join it, never without a warning.** Not built yet | WS8 and WS1 |

- **What two players do not share in 0.0.27, and not by a fault of the net:** the coloured blocks and the water are the test scene of the solver, which every device runs for itself until there is land (`LAND` in `src/main/game.goose`), so
  the two pictures of one world differ there. And nobody can add matter, not by a mod either: `matter::reload` does not read `matter/` yet (WS4, step 5d), "there is no material called iron". So the test carves
- **Landed before as 0.0.21** (`dacae25`, 24 December, 03:27): everything up to 02:43.
  Before that `app/check` and `app/shell` passed on the plain base 0.0.19 (75 and 34 s), and `app/check` on 0.0.20 with my work (60 s). Three runs: the first was stopped by me at 02:54, because WS3 landed 0.0.20
  meanwhile; the second stopped at `world/clear` (a time limit, see *Requests*); the third: **88 tests, all passed, 834 s**, and the APK. The last push I made by hand, with exactly the commit of the
  script: see the request to WS1 about `land.py`
- **Rules of the owner:** commit and push after each piece, at least every 20 minutes; after 70 minutes stop and write the report
- **Order of landings, set by the owner on 24 December (03:52):** (1) the repaired `land.py`, alone and small; (2) WS1, and nobody else during that time; (3) then this branch, after the whole suite on its newest
  state. The yes for (3) is given. State of (1), branch `<this branch>-landpy`, four runs:

  | Began | What happened |
  | --- | --- |
  | 03:56 | 53 tests passed, then WS3 landed 0.0.22: stopped |
  | 04:08 | `world/clear` stopped by the time limit after 131 s beside another test. Nothing wrong found; 84 s alone, says WS2. Since 0.0.23 the limit is 300 s |
  | 04:26 | **92 tests, all passed, 940 s**, the APK built; in that minute WS2 landed 0.0.23. The new script saw it and pushed nothing, as it should |
  | 04:42 | **landed at 05:12 as 0.0.24 (`f466a0e`): 110 tests, all passed, 1,670 s**, and the APK. The script did its own push from a second folder; my own folder stayed as it was |

- **No landing without the owner's word.** The next one goes by the same list: *Landing WS8, step by step* below. It worked as written on 24 December, 06:46 to 07:04
- **WS1's branch is merged in here already** (owner's order, 24 December, 05:50): WS1's `0976cae` (05:49, with the base 0.0.25) and this branch are commit `421b061`; the tested state is **`174a4e8`** (one line more, in
  `tests/net/windows.py`). Only `images/INDEX.md` was in conflict; all 33 pictures of both sides are in it. Not one of WS1's files is another one than on its branch
- **The merged game in two real windows** (`174a4e8`, 05:53): *Join* on the start page, *Play together* in the menu, for both. `python3 tests/net/windows.py` went through all 12 pages in 65 s: name kept after a restart, Ben finds
  *dunes*, Ana lets Ben in, both names on both pages, a copy kept, Ben blocked and not asked for again; both games ended with exit code 0. I looked at the pictures: `images/4744444-20261224-0555-merged-with-ws1-two-windows-play-together.png`.
  The base alone showed none of it then (0.0.24, the same switch in 0.0.25): only WS1's landing was missing. It is in since 06:08
- **The whole suite on the merged state, two runs**
  1. `174a4e8` (WS8 and WS1), 05:54:49 to 06:17:40, 1,370 s, 514 of them compiling: **111 of 112 passed, one failed:** `mods/whole_together`, WS2's test of two whole games. It ran for the first time with my newest page:
     without *Play together* in the game it says "not tested" and counts as passed (so also in my 112 of 112 on `4cfba50`)
  2. **`c96b89b`** (with the repair and the base 0.0.26), 06:19:17 to 06:44:33, 1,516 s, 677 of them compiling: **112 tests, all passed, in one run.** `mods/whole_together` really ran, 78 s. After it, on the same build,
     `python3 tests/net/windows.py`: all 12 pages again, 60 s, both games ended with exit code 0
- **What had failed, and it was my mistake:** while somebody types an address, a world comes nearby. On my new page it stands above the field, `ui` counts the widgets above a field to know it again, so the field lost the keyboard and what
  was typed went nowhere. The page in the base has no such fault. Now what stands above the field stays from the first touch on, and a world that comes later stands below it (`keep_top` in `src/net/sheets.goose`).
  `net/sheets` tries both, a world that comes and one that goes, and passed at 06:19 (89 s with compiling)
- **Next:** `python3 tests/net/windows.py --lan` in the joined copy `build/others/all` (this branch is merged in there, `4bd1747`, type-checks, not built, not run)
- **The whole suite before the merge** (`4cfba50`, base 0.0.24 merged in; later commits change only this note and `images/`): **112 tests, all passed, none failed**. 111 of
  them in one run, 05:21:03 to 05:48:03, 27 minutes (712 s of them compiling, because the folder was new). There the runner of the chat restarted and cut off the last test, `world/view`; I ran it alone on the same
  state at 05:49: passed, 13.9 s. So the run has no summary line of its own. Slowest: `world/building` 94 s, `session/replay_tool` 79 s; the limit is 300 s
- **Still not tested, also in 0.0.27:** real Wi-Fi, real phones, two phones together, a real Windows, mods on the virtual phone, `windows.py --lan` with the four kinds of lines
- **Is anything in the base a copy of work that its owner had not landed?** Looked at every file and every long line of the base 0.0.23 (04:43): no. `native/platform/compile.c` is the same as on WS1's branch, but WS2 wrote
  it (its patch of 23 December, 22:44), and WS1 had taken this patch early. In the game two comment lines in `rules/world.json` were written first by WS4; WS8 took them over on 23 December, 22:09
- **Decided by the owner on 24 December:** there is no extra server. The host's device does the meeting part, players join its address. A rented server may come later, for playing with
  strangers. And the grey land (no. 8 below) is not WS8's any more: the list of what it is not went to the Architect and to WS6
- **WS1 has taken both patches of WS8** (`65e653a`, 04:22: the name stays after a restart, names over heads). Nothing to do for WS1 here any more
- **New between 02:43 and 03:50** (on this branch, not in the base)
  1. **Blue is only the next step** (plan `ws8-sheets.md` §2c): *Join dunes*, *Join this address*, *Let in*, *Go to Ana*, *Open this world to others*. *Stop sharing*, *Leave*, *Back* are quiet
     now and stand alone below the page. **The address field begins with the own network** (*10.7.0.*), so it is seen as a field, and only the last number has to be typed. `net/sheets` passed (67 s, 03:33).
     Two real windows went through all pages (62 s, exit code 0). Before and after: `images/4744582-20261224-0337-together-blue-next-step.png`
  2. **A silent line is said aloud** after 3 s. Found with a cable that stayed out: for 34 s the game had said nothing. Then every 15 s with the time that is left, and "The connection is back"; the list says "no answer for 12 s" instead of the milliseconds
  3. **A slow friend no longer holds up the others at the door.** Found with `lan.py`: Dan on Wi-Fi waited 2.7 to 2.9 s, because the host waited until Cleo (256 kbit/s) had read her whole
     state. Now up to 6 states lie side by side (`Session.images`, `tests/session/door_test.goose`). Now Dan is in after 0.2 s while Cleo reads. In the test five guests come to a world of 603 KB, the slow one
     first; each opens the state of its tick, all equal to the host's
  4. **Real networks:** `tests/net/lan.py` (processes) and `tests/net/windows.py --lan` (two whole games). Each device has a network of its own in the kernel: an address, a cable, a switch.
    
     | `lan.py`, 24 December 03:31, four runs at the same time, 87 s | Result: every tick of every guest equal to the host's (or to the next host's), nobody needed the world a second time |
     | --- | --- |
     | Ben's cable out for 5 s; Finn's too, and he comes back with another address | the world rested 5.1 and 5.5 s, then went on |
     | Cleo, 256 kbit/s | in after 2.0 s, never more than 0.7 s of rest, 7.1 KB/s |
     | Dan leaves and comes back; Eva is killed (`kill -9`) and starts again | in again after 0.2 s each |
     | Gil's cable stays out | told after 3.0 s, again every 15 s, over after a minute; plugged in, joined again after 0.2 s |
     | the host's cable out for 8 s | all three waited 8.0 to 8.1 s, same world |
     | the host's cable stays out, others may go on | Ana led after 5.1 s, found at her own address |

     Two whole games (`windows.py --lan`, joined copy, 03:43, both ended with exit code 0, no world was another one): Ben sees the world of Ana by himself, types only the last number of her address and
     is in after less than 1.7 s; his cable is out for 20 s: both pages say it, and the same world goes on; he leaves and comes back twice over 256 kbit/s: 3.9 s each, 3 of them the waiting of the
     test. (I had written that the second time was Wi-Fi. It was not: `tc … change` had kept the limit of the slow line. Corrected in `lan.py` on 24 December, 03:58.) Picture: `images/4744576-20261224-0343-together-cable-out.png`
  5. **Repair only what is wrong, first half** (plan `ws8-packets-and-joining.md` §6f, `src/session/repair.goose`, `tests/net/repair_test.goose`). It needs nothing from WS4: the guest names the regions
     and the files of pieces that it has, by their hashes, and the host leaves these out. In the test one shape is wrong: 328,512 bytes instead of 624,928, right again after 0.22 s instead of 0.43 s,
     22 regions and pieces stayed. What still comes whole: matter, circuits, and what belongs to no region (300 KB of the 328 are one placed piece). If a second difference comes within 10 s, everything is
     sent. Found on the way: equal regions of two devices have equal hashes, but not equal bytes (another order), so only the hash counts
     **No radio:** this computer has no Wi-Fi card (one virtual cable card, no `ieee80211`, no rights to load a driver), so nobody has tried Agon over Wi-Fi yet. Instead `lan.py radio` (03:58, 04:00): lines that behave
     like it, with assumed numbers. Two runs, every tick equal, nobody needed the world a second time. A phone that saves power (packets in bundles every 60 to 110 ms): in after 0.7 to 1.0 s, an own deed acts after
     233 ms (300 for 19 of 20), before 84 on a good line; far from the router, 9 % lost in bursts: 181 ms (317); a gap of 1.5 s every 8 s: the world rests 1.6 s each time and goes on
  6. **Checked on this newest state** (03:29 to 03:52, base 0.0.21 merged in): `net/sheets`, `net/wire`, `net/heir`, `net/pieces`, `net/repair` (new), `session/door` (new), `session/save`, `session/recording`,
     `session/replay`, `session/hostile`: passed. `lan.py`: 4 of 4 right, twice. `nettest.py --spoil`: 36 wrong ticks after a change by hand, then right again. **Not run on it:** the whole suite, `net/land`,
     `net/mods`, `nettest.py --short/--away/--pieces`, `windows.py --wide`, WS2's test of two games with mods. The two real windows ran without the repair (no. 5): it came a few minutes later
- **Numbers of 01:35 to 02:45** (each from a run on 24 December, on 4 cores, debug build; *joined copy* is a trial copy of the
  game made of everybody's newest branches: 14 real packages)

  | Check | Result |
  | --- | --- |
  | `net/land` (new): two devices build in the **real world of WS3** | 2,400 ticks and 20,000 places equal, 630 edits; on flat ground here, on real hills in the joined copy |
  | `nettest.py --alone` (new): the host is killed, one guest is left | it leads after 5.0 s (before 58 s). Control: a host that only stands still for 12 s keeps its world, 1,082 of 1,082 ticks equal |
  | `nettest.py --short`, `--spoil`, `--away`, `--pieces` (real processes, 02:42) | every world equal. A world changed by hand: 42 wrong ticks, then right again. The host killed: Ana led after 5.3 s. Pieces of 100 KB: there after 0.9 to 7.0 s |
  | `net/heir`: what mods remember, when the host vanishes | 19 ticks (0.3 s) old, before 257; 20,187 worlds compared, all equal |
  | `net/land`, places to begin in the real hills | 40 worlds with 8 guests each: 0 of 40 hosts and 0 of 320 guests without room for a body (before: up to 2.1 m inside of a slope) |
  | `net/sheets` | passed after the last change, 58 s: also a tap while three other worlds come nearby |
  | Two real windows, joined copy, upright and wide, with the new words | every page, exit code 0 both times; I looked at the pictures |
  | Two real windows, *Go to ana* and *Go to ben*, joined copy | they stand 2 m from each other on the ground and look the same way; the names hang over the heads |
  | The whole suite, `scripts/test.py` | **not finished:** 87 tests, stopped after 16 for lack of time. Instead every test that my changes can touch, each on its newest state: all 6 of `net`, all 13 of `session`, both of `player`, `world/regions`, `world/saved`, `app/app`, `app/lost`, `app/shell`: passed. `app/desktop` failed once beside other work and passed alone afterwards. **`app/check` failed twice:** it taps 1.5 s after the start, and with 0.0.18 the game then still waits 3 to 5 s for a shader. WS1 writes that this is cured on its branch (`731badf`); I did not run it there. Not run: `matter`, `render`, `host`, most of `world` and `gfx` |
  | WS2's test of two whole games with mods (`whole_together_test.py --pictures`, `AGON_SLOW=4`), joined copy, new words | 15 of 15 checks passed at 02:35: Ben is asked, gets the files, compiles them, both see the same counter, a file that Ana changes is in both games after 5.8 s, no tick was another one |
- **Faults and gaps now** (first the ones that a player meets)

  | No. | What is wrong | Who can cure it |
  | --- | --- | --- |
  | 2 | Name, volume and layout of the controls are lost with every start | the name is cured since 0.0.26; the others: WS1 and WS2 |
  | 3 | Names over heads are not drawn: `ui::text_at` is empty in the stand-in | cured since 0.0.26 |
  | 4 | The host's whole **device** is gone (switched off, out of the Wi-Fi) and only one guest is left: it waits for a minute. When only the game died: 5 s | on purpose: one alone cannot know whether its own line is broken |
  | 5 | A world that differs: the matter, and what belongs to no region, come again as a whole | WS4: `matter::write` for single regions, plan `ws8-packets-and-joining.md` §6f, half 2 |
  | 6 | Gravity, air, heat and sea of a saved world do not reach the matter | patch `ws8-when-ws4-lands.patch` is ready, waits for WS4 in the base |
  | 7 | Whoever joins while a piece is being placed waits for its file, 2.7 s for 100 KB on a bad line. The page says so | WS8 |
  | 8 | With `LAND = true` nobody sees hills or other players' bodies in the game, only a flat grey plane under a sky, in my trial copy. **Not WS8's any more** (owner, 24 December). What it is not: the anchor of the camera, the height of the players (4 mm above the ground), WS6's `dec7fa8` or `b07a911`. Not measured: whether the pages of the land were ready | Architect, WS6 |
  | 9 | Nobody has tried it on real phones, on Windows or over radio (Wi-Fi). The networks of `lan.py` are real for the program (addresses, cables, a switch, lost packets), but they lie in one computer | the owner, WS1 |
- **New on 24 December, 01:33 to 02:43**
  1. **Go to Ana** (plan `ws8-sheets.md` §2b no. 6): from the page of a person, for the host and for guests; two metres beside her, never behind a wall
  2. **Clearer words on the page.** Seen in the pictures: nothing said that a tap on *dunes* joins it, and the big button *Open this world* right below looked like the way in. Now: *Join dunes*,
     *Open this world to others*, *Address of another world*
  3. **A lone guest goes on after 5 s** when the host's game has died: the host's device itself says that nobody listens there (`net_hear_refusals`, plan `ws8-packets-and-joining.md` §6c)
  4. **What mods remember goes out every second** when it is little (10 s only for more than 10 KB)
  5. **Four faults that only the real land showed.** In Build mode everybody began at the place 0/1.7/0, hundreds of metres inside of the hills, and with *Go to Ana* the camera did not go
     along. Whoever joined began up to 2.1 m inside of a slope. And in some worlds the very first place was a cleft without room for a body. All three are cured (`player::frame`,
     `session::room_near`, `session::ground`). The fourth is no. 8 in the list above
  6. **The list of worlds stands still while a finger is on the page.** Before, a world that came nearby in that moment moved the rows: the tap was lost, or could have opened another world.
     Control: without this line `net/sheets` fails at exactly that place
  7. **My branch and WS1's newest (`731badf`) fit together** (02:26): only `images/INDEX.md` conflicts, and that file is made by a tool (`python3 tools/screenshot.py --index`). With
     `ws8-for-ws1-rest.patch` and `ws8-names-over-heads.patch` the whole program type-checks. It was not run in this form. These two patches need my branch: `net::to_world` is new
- **How the pages look** (picture `images/4744582-…`): clean, readable, in one line, everything in reach of the thumb, upright and wide. The first blue thing the eye meets is now what most people came for.
  Still not perfect: the button alone below the page has its text at the left, the others below a page of WS1 in the middle (that is how the stand-in of `ui` paints a quiet button)
- **New since 0.0.16 (on my branch only; the owner has said: do not merge into the base)**
  1. **What mods remember goes to the next host** (plan §6e, `src/session/memory.goose`, `tests/net/heir_test.goose`). Every 10 s what has changed goes to every guest; whoever is
     handed the world gets the newest at once. In the test, on a line that loses one packet in 20: 200 KB arrived everywhere; the host vanished: the next one remembered everything up to
     257 ticks (4.3 s) before; left on purpose and *Let lead*: at most 3 ticks. 20,183 worlds compared, all equal
  2. **The player's name.** With the real settings of WS2 everybody was still called "Linux PC". Two reasons. `session` read the settings only at the start: now `session::settings(s, d)` looks
     once per frame. And the base game has no item `player` in `profile/`, so `me/profile/chosen.json` changed something that is not there, and name and colour were lost with every
     start, also for the pages of WS1. Cure: `mods/agon.base/profile/player.json`. Both are in `ws8-for-ws1.patch`. In two real windows Ben now reads "dunes / ana, 1 of 8 players", and
     Ana "ben wants to join"
  3. **The same with two whole games and WS2's real world code** (joined copy of all branches): Ana's mod counts, her game closes at 1371, after 0.3 s Ben's game leads and counts on from
     1375; no tick was another one; both end with exit code 0. With `kill -9` at about 1339: Ben goes on from 1173 (166 ticks, 2.8 s of memory lost), after 58 s, because one guest
     alone waits a minute
  4. **The smaller tools** (plan `ws8-sheets.md` §2b, `tests/net/sheets_test.goose`): *Others may keep a copy*, *Undo everything by Ana* (two taps), *Block for this world*, *Played before*. Tested
     with taps on the real page and two devices in one program, and used in two real windows (upright): the copy stands under Worlds and opens; whoever is blocked reads it, and the host is not
     asked. *Undo everything* only in the test, because nobody can build in the game yet
  5. **WS2's own test of two whole games with everybody's newest code** (their branch `eb4b740`, base 0.0.17, WS3, WS4, WS6, mine): 12 of 12 checks passed, first try, with `AGON_SLOW=4`
  6. `tests/net/wire` writes rubbish with the right key in all kinds of parcels now, and 3,000 damaged rounds of what mods remember: nothing crashed
  7. Devices with 0.0.16 and with this branch do not understand each other: `net` is version 3
  8. **Found with `nettest.py --pieces` at 00:30: a guest that had just joined could do nothing, and nobody told it.** In 4 of 9 runs the piece of the guest on the bad line never came into the
     world. The network was not the reason: this guest joined while somebody else placed a piece of 100 KB, waited 2.7 s for that file, and had no place in the world yet. Its own device turned
     its order down at once ("you may not"). Now the page *Joining* stays until the guest has its place ("Almost there. The newest pieces are still coming."), and the test program waits for it, too. After the
     change: 4 of 4 runs right, 3 of them with the early join that had failed before
  9. **The whole suite** (`scripts/test.py`, 00:09 to 00:23): 56 of 57 tests passed. `net/wire` failed: my new lines in that test forgot that its players change rules at random. The game was right.
     Cured, passes since (60 s). The page (no. 8) was changed after that; `net/sheets` passed again (73 s)
  10. `nettest.py --short`, `--spoil`, `--away` with `net` version 3, all three at the same time: all equal; 45 wrong ticks after a change by hand, then right again; the next host led after 5.2 s
  11. `tests/net/windows.py`: two real games go through all pages by themselves, upright and `--wide`, each about 100 s, pictures in `build/windows/`. Both passed in the joined copy, and I looked at the pictures. `--memory`: Ana's game closed at 1800,
     Ben's goes on from 1803 after 0.3 s. `--memory --kill`: killed at 1500 or a little later, goes on from 1119 after 58 s: at least 6.4 s of what the mod remembers are lost (promised are 10 s)
  12. After the last change also `net/heir`, `net/mods`, `net/pieces` and `net/wire` once more: all passed (67 to 76 s each)
- **Done and tested** (plans: `docs/plans/ws8-session-core-and-replay.md`, `docs/plans/ws8-saves.md`)
  1. Session core: all 35 commands, ticks, rights, undo and redo, rules as data, packed orders, check values, the clock of guests
  2. World files: saving, autosave, save points, going back, tidying up, damaged files, regions that lie only in the file
  3. Recordings: `session::recording` gives the last 5 to 10 minutes, `tools/replay.py` plays them again with the real packages
  4. Multiplayer, pieces A and B (`docs/plans/ws8-packets-and-joining.md`): sockets, encryption, packets, joining in the middle, following, leaving and
     coming back, a connection that breaks and comes back from another address, noticing and repairing a difference, the host going back to a save
     point with guests in the world. Tested with up to 8 real processes over bad lines
  5. The same mods, or not at all (plan §6b; `src/net/blobs.goose`, `tests/net/mods_test.goose`, `tests/net/pair/`): a guest gets a place in the world only
     if its list of mods and its world hash are the host's; files come by their hash; the host can be asked; a device that needs the state again five
     times in two minutes leaves and says why
  **The whole suite passed on this state:** 39 tests in 641 s on 2 cores. `tools/nettest.py --short`: all equal
- **Why `tests/net/wire` failed before:** the test itself was wrong. Its host player does things at random, and in tick 15815 an `Undo` took back that
  player's own last deed: the rule `players` from 1 to 8. So the world was full again. Seen with a print of the orders of that tick. Now nobody acts
  before the last guest is in
- **New since then:**
  1. **Fewer repeated bytes.** The packets for files were full, the note before was wrong: 951 of 4,489 KB went twice, because a packet that was only overtaken by
     others counted as lost. Now this device waits longer after such a mistake, and what has arrived does not go again: 3,565 KB for 3,300 KB of files, 76 KB twice
  2. **Smaller orders:** a pose takes 4.4 bytes on average, a point of a stroke 5.0, carrying 3.7, with the head of its group (before 17, 16, about 30). A guest sends
     2.4 to 2.7 KB/s, on a fast line in the same network up to 3.7, because it sends 60 packets per second there. The form of lists is number 2 (`PACKED`)
  3. On lines that lose more than one packet in 20 the host sends every list three times instead of twice: the guest on the bad line stood still for 21 to 36
     frames of about 1,960, before 71 to 141
- **Piece C, the next host: done** (plan §6c, `docs/MULTIPLAYER.md` §9, `src/net/heir.goose`, `tests/net/heir_test.goose`, `tools/nettest.py --away`)
  1. The host leaves, hands over, or vanishes: somebody else goes on with the same world, and nobody needs a new state. Only if the rule `goes_on` is 1
  2. With real processes: the host was killed with `kill -9`, after 5.2 to 5.3 s Ana led, all ticks equal; the host's device came back, was player 0 again
     and got its world back
  3. Whoever comes back within 30 seconds goes on in its own world and gets only the lists that are missing
  4. Found on the way and fixed: a guest that was **sent away** led the world on alone; whoever was behind got its lists too slowly (7.2 s, now 5.4 s)
  5. Two mistakes in the tests themselves: `--spoil` changed its value back in every second frame, so sometimes there was nothing to notice; the host of
     `nettest.py` counted its time from before it was open
  6. **The whole suite passed on this state:** 40 tests in 277 s on 4 cores (graphics and the rest at the same time, two tests each)
  7. Not done: the `State` of world code every 10 seconds (needs world code from WS2); sending and repairing one region alone
- **The player's body: done** (plan `docs/plans/ws8-player.md`, `src/player/`, `tests/player/`): walks, runs, sneaks, jumps, climbs, flies, goes up steps, slides down what is too
  steep; keys, mouse and fingers; camera; poses in the short forms (4.7 bytes each in a minute of walking). **In the game nobody can walk yet:** the main program has to say
  when Play mode is on (two lines, see the request to WS1). Tested on the toy world, because the real world of WS3 is not in the base
- **Piece D, first half: saved pieces over the net: done** (plan `docs/plans/ws8-packets-and-joining.md` §6d, `src/session/fetch.goose`, `tests/net/pieces_test.goose`, `tools/nettest.py --pieces`)
  1. `PlacePiece` with a file that only one device has: the file travels to everybody who lacks it, once. Before, everybody else refused the command
  2. Four real processes, each places a piece of 100 KB of its own: there after 0.9 s (Wi-Fi), 3.5 s (the host: waits for the slowest guest), 5.2 s (bad line), 7.8 s (its line broke
     for 5 s in the middle). All worlds equal, everybody has all four files
  3. The first version let a guest on a bad line stand still for 53 seconds, because the host waited only 2 seconds for it. Now the piece comes later and nobody stands still
  4. A piece that waits is overtaken by later commands of the same player. If the host vanishes meanwhile, `finished` says `Gone` for it; whoever leads next keeps its own
  5. On a line that loses one packet in ten a file goes with only about 35 KB/s. A better way to find the right speed there is not begun
  6. Open: nothing limits how many pieces one builder may send. Each is at most 16 MB, all of them stay in memory and in the world file, and everybody who joins gets them all
- **Landed:** the page Play together and my half of the mods are in `freebuff-base` as 0.0.16 (`8715c3b`), with `scripts/land.py`: 57 tests in one run, all passed, 899 s.
  `tools/nettest.py --short --spoil --away --pieces` before that: every world equal; the host killed, Ana led after 5.2 s. The title of that commit says "landed as 0.0.15": that is
  wrong. 0.0.15 is WS1's, it came into the base while my first run was going on, so I joined it and tested everything again
- **Landed before:** the player's body and the pieces are in `freebuff-base` as 0.0.14 (`a280fa5`), with `scripts/land.py`: 53 tests in one run, all passed, 830 s.
  Three runs before that failed only because the build machine was slow: up to 65 % of its processor went to others (`steal` in `/proc/stat`), then tests hit their limits. Look there first
  when tests fail that have nothing to do with your change. With a quiet machine `matter/fire` takes 42 s, with a slow one more than 120
- **For WS1, done:** `tests/session/crash` no longer passes or fails by luck. 20 of its 40 kills now come as soon as a part of a save is really in the file. 13 runs one after the
  other: all passed, 15 to 25 kills each time in the middle of a save (before 1 to 11), and it is faster
- **Landing:** only with `scripts/land.py` (`docs/WORKSTREAMS.md` §1 rule 12). `2b8154e` came into the base by hand, because the script of that time did not know GitHub;
  its version and its APK were made by WS1 with 0.0.12
- **The page *Play together* and *Join*: done** (plan `docs/plans/ws8-sheets.md`, `src/net/sheets.goose`, `tests/net/sheets_test.goose`, pictures in `images/`)
  1. Open a world, find worlds nearby, join by address, the question at the door, everybody with role and delay, change a role, send away, hand the world over, leave
  2. Others see the player's name (settings, else the name of the device) and the name of the world (its file). Whoever leads is renamed without losing its undo
  3. **In the game of the base nobody sees the page yet:** it needs a few lines in WS1's files. They are ready: `docs/status/ws8-for-ws1.patch`
  4. Found by the test and by looking at two real windows, and fixed: a host with a full disk let guests wait for ever; whoever had handed over its world had to ask for
     being let in; a world with two addresses stood twice in the list; on a slow device the tap that opened the page also pressed the switch below it
     (*Ask me before someone joins* went off without anybody wanting it); a picture that took longer than half a second closed the page of a person
  5. Not as planned: `goes_on` does not follow the setting `keep_open`, it is a switch on the page and starts at no (plan §2a)
- **The list of mods over the net, with WS2:** my half is in. See *For WS2 (Modsmith)* below. Tried in a joined copy (all branches of 22:10 UTC, their patches, mine) with WS2's own test of two
  whole games: **11 checks passed**, "no tick was another one on the two devices" among them. One full run. The three runs before it stopped at waiting times: twice Ana's shaders
  needed longer than the 6 s that the test gives them (12 to 22 s here), once Ben needed longer than 15 s to make Ana's land. In a run with time stamps that took 6.6 s, in one single
  picture, on a graphics card that is only calculated. How long it takes on a real one, nobody has measured
- **Next, in this order** (each at most an hour, then test, note, push)
  1. When WS4 is in the base: `patch -p1 < docs/status/ws8-when-ws4-lands.patch`. Then `session` hands gravity, the warmth of the air, `heat_speed` and the sea to the matter before a step,
     when one of them has changed: by the command `Rule`, by undo, or because a saved world has others. Without it WS4's matter keeps what it read from the data. Tested with the toy matter
     in the joined copy (`session/commands`); it does not build without WS4's `matter::Rules`
  2. Repairing only what is wrong, second half. **Waits for WS4:** `matter::write(m, only: RegionKey[:], out)`, like `world` has it, and how many regions around belong to it. Until then all
     matter comes once more (1.1 MB for 8,704 particles). Also open: placed pieces belong to no region, so they come again, too; the same list of hashes could spare whoever comes back later most of the world
  3. ~~*Jump to them*~~: done, *Go to Ana*
- **To go on:** (two real windows, once the patch for WS1 is in: `python3 tests/net/windows.py`, with `--wide`, `--memory`, `--memory --kill`)
  ```bash
  git fetch origin freebuff/fef96017860ac1528c913175 && git merge --ff-only FETCH_HEAD    # in a new chat: the work so far
  python3 scripts/fetch_toolchain.py                    # once per machine, about 2 minutes. The first build after it takes 8 minutes on 2 cores
  python3 scripts/contracts.py check                    # 3 s: every package matches its contract
  python3 scripts/test.py net                           # the five network tests, about four minutes: first this
  python3 scripts/test.py session net player            # my 20 tests, 5 to 11 minutes on 4 cores
  python3 tools/nettest.py --short                      # a host and three guests as real processes, 25 s (without --short: seven guests, 45 s)
  python3 tools/nettest.py --spoil                      # the control: a guest with a changed world must be noticed
  python3 tests/net/lan.py                              # real networks: cables out, a slow line, leaving and coming back; 90 s. In the joined copy: tests/net/windows.py --lan, two whole games
  python3 tools/nettest.py --pieces                     # everybody places a saved piece that only it has; 45 s
  python3 tools/nettest.py --away                       # the host is killed, another one goes on, the owner comes back; 36 s. These modes may run at the same time
  python3 tools/replay.py --make /tmp/a.agonplay && python3 tools/replay.py /tmp/a.agonplay     # a recording with the real packages
  python3 scripts/test.py                               # everything: 11 minutes on 2 cores
  python3 scripts/land.py --check                       # merges the base, tests everything, builds the APK; without --check it also lands. Change no file meanwhile
  freebuff git push freebuff/fef96017860ac1528c913175
  ```

## Landing WS8, step by step

**Done on 24 December, 06:46 to 07:04, exactly as it stands here: 0.0.27.** For the next landing change the numbers: the commit and the title of the base in step 2, the title in step 4, the versions in steps 9 and 10. Only after the
owner's word. Plan 30 minutes; 20 if the suite has
just run in the same folder with the same version number (another number makes every test compile anew, about 10 minutes). Copy the lines as they are; behind `→` stands what must come out.
If something else comes out, stop there: until step 8 nothing has left this computer except my own branch.

**Do all of it in one turn.** When a turn begins, the system takes over git's data of every second folder, and git then refuses to work there (*dubious ownership*, seen on 24 December, 05:14). So a landing folder of the
last turn is useless, and a landing that is still running when the next turn begins would stop with the same words (not tried).

**Rehearsed on 24 December, 05:20 to 05:22, with these lines:** steps 1, 2, 5, 6, 7 here; steps 3 and 4 in a clone, with WS1's newest (`f1d26aa`, 05:19) in the place of the base, and again for real at 05:50 (at 05:55, in a clone, an imitation of WS1's landing joined with the merged branch without any conflict); step 8 with `scripts/test.py` instead of
`scripts/land.py`; step 10 on the landing of 0.0.24. The rehearsal found one wrong line in step 5, it is repaired. Not rehearsed: the push itself, which is what landed 0.0.24.

0. In every new terminal first:
   ```bash
   cd /workspace/chats/fef96017860ac1528c913175
   ME=freebuff/fef96017860ac1528c913175;  GH=https://github.com/worldshapergame/agon;  LOG=/tmp/ws8-land.log
   G="git -c user.name=Freebuff -c user.email=cloud@freebuff.local"
   ```
1. Is my folder clean?
   ```bash
   git status -sb
   ```
   → one line, `## freebuff/fef96017860ac1528c913175`
2. Is WS1 in the base?
   ```bash
   git fetch -q $GH +refs/heads/freebuff-base:refs/agon/base
   git log --format='%h %cd %s' -1 refs/agon/base
   git show refs/agon/base:src/app/app.goose | grep -c HAS_NET
   ```
   → `6981ac3 … Agon v0.0.26: WS1: …`, then `0` (seen at 06:13). Another title: somebody else has landed since; go on only if the owner knows it
3. Take the base into my branch:
   ```bash
   $G merge --no-edit refs/agon/base
   ```
   → `Already up to date.`, because 0.0.26 is merged here since 06:13. If somebody else has landed since and `images/INDEX.md` is in conflict all the same, a tool makes it (else leave this line out):
   ```bash
   python3 tools/screenshot.py --index && git add images/INDEX.md && $G commit --no-edit
   ```
   Then always:
   ```bash
   python3 scripts/contracts.py check;  python3 scripts/check_docs.py
   ```
   → `whole program type-checks, every package matches its block` and `documents: … are right`. Another file in conflict: solve it, and run its tests before going on
4. Give the landing its name. The first line of the last commit becomes the title in the base:
   ```bash
   $G commit --allow-empty -m "WS8: Play together: blue is only the next step, a silent line is said, no waiting behind a slow friend, repairs send half" -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
   freebuff git push $ME
   ```
   → `"ok":true`
5. Make the second folder anew. The first and the last line keep what is compiled already (without it about 5 minutes more); they may say *No such file*, then there was nothing to keep:
   ```bash
   mv build/others/land/build build/others/land-build
   git worktree remove build/others/land
   git worktree add build/others/land $ME-land
   git -C build/others/land merge --ff-only $ME
   mv build/others/land-build build/others/land/build
   ```
   → `HEAD is now at …`, then `Fast-forward`. If it says *missing but already registered*: `git worktree add -f …`. Never `git worktree prune`: the other chats' folders are in the same list
6. **The commit that I expect to land:** both must say the same. Write it down, it is `TESTED`:
   ```bash
   git rev-parse HEAD;  git -C build/others/land rev-parse HEAD;  git -C build/others/land status -sb
   ```
   → twice the same commit, then one line, `## …-land`. The base below it: `git diff --stat c96b89b HEAD` shows only `docs/status/ws8.md` and `images/`: then it is what the suite has tested. Two different ones: stop, the wrong state would be tested (it happened in the rehearsal of 24 December)
7. Is the machine free, and is the new `land.py` there?
   ```bash
   grep -c only_made build/others/land/scripts/land.py;  uptime
   ```
   → `2`, and a load below 1
8. Land. From here on change nothing in `build/others/land`:
   ```bash
   (cd build/others/land && exec setsid python3 -u scripts/land.py) > $LOG 2>&1 < /dev/null & echo $! > $LOG.pid;  sleep 20;  ps -o pid,args -p $(cat $LOG.pid);  cat $LOG
   ```
9. Look at it every few minutes:
   ```bash
   grep "^──\|^FAILED\|tests,\|another chat\|landed" $LOG;  grep -c "^ok" $LOG;  git ls-remote $GH refs/heads/freebuff-base
   ```
   → at the end, after about 30 minutes: `112 tests, all passed`, the APK with the next version (`Agon-v0.0.27.apk`), `landed … in freebuff-base on GitHub`.
   Between `── APK` and `landed` do not commit or push in my own folder: for these seconds its HEAD points to the landing.
   `FAILED`: the base is untouched; read the lines behind it. `another chat was faster`, or `ls-remote` shows another commit than step 2: somebody else landed. Stop with
   `kill -TERM -- -$(cat $LOG.pid)`, tell the owner, begin again at step 2. For a second try the landing gets a new branch, because the old one may hold a commit of the first try. In step 5 this line stands
   for both lines with `$ME-land` (tried, too): `git worktree add -b $ME-land2 build/others/land $ME`
10. Is it really in, and only what was tested?
    ```bash
    git fetch -q $GH +refs/heads/freebuff-base:refs/agon/base
    git log --format='%h %s' -1 refs/agon/base;  git rev-parse refs/agon/base^;  git diff --stat refs/agon/base^ refs/agon/base;  git status -sb
    ```
    → `Agon v0.0.27: WS8: Play together: …`; then exactly `TESTED` of step 6; then four files: the APK, `README.md`, `docs/STATUS.md`, `version.txt`; then my own branch as in step 1
11. Afterwards: `$G merge --no-edit refs/agon/base`, the numbers into this handover, push. Then two windows on exactly the base: *Play together* must be there and work

## What was measured

Everything on the build machine (4 cores, Linux), with stand-ins for world, matter and circuits (`tests/session/toy/`), because the real
packages of WS3 and WS5 are not in the base yet. No phone was measured.

| What | Result |
| --- | --- |
| The same orders on two devices | 4 players, 3,000 random ticks, 566,689 bytes of orders: every tick equal. One changed bit was noticed every time |
| Size of an order in a list, with the head of its group | place of a player 4.4 bytes on average (the first one 23), point of a stroke 5.0, carrying 3.7 (first 29), start of a stroke 30, shape 34, knob 7; an empty tick nothing |
| Saved, opened again, played on | 16 different runs of up to 7,593 ticks with 25 to 42 saves each: every following tick equal. Up to 565 regions lay only in the file |
| Size of a save | 600 shapes in 145 regions: 58,256 bytes; again without a change 23,920; with one more shape 24,272 |
| Tidying up | 595,328 bytes became 162,608 |
| Killed while saving (`kill -9`) | 40 times: the last finished save opened every time |
| File cut off at 300 places | always the save before the cut, or a clear "no" |
| 400 files with one wrong bit | about 340 lost nothing, 39 opened the save before, 16 lost one region, 5 were refused; no crash |
| 500 files with right check sums and wrong content | 47 opened and ran on, 453 were refused; no crash |
| Damaged orders from a guest | 73,000 read or taken: no crash |
| Recordings | 3,000 ticks of wild play: 314,240 bytes. Played again: 101 of 101 check values equal (host), 100 of 100 (guest). 12 orders with one changed bit: all 12 caught, within a second. 300 damaged files: no crash |
| Recording with the real packages of today | 899 ticks played again in 96 to 144 ms, 29 check values equal; one changed bit in tick 401 is reported as "from tick 391 to 420" |

**Multiplayer** (each device a process of its own with real sockets; between them a program that delays, loses, doubles and mixes up packets)

| What | Result |
| --- | --- |
| Host and 7 guests, 45 s, all walk and build; cable, Wi-Fi, mobile, far, bad (60 to 140 ms each way, 10 % lost) | 13,943 ticks of guests compared with the host's: all equal, and 432 check values |
| Joining in the middle | cable 151 to 284 ms, Wi-Fi 201 to 284, mobile 651 to 1,012, far 1,134 to 1,653, bad 1,618 to 2,167; the world was 60 to 100 KB. Measured on 2 cores, before on 4 |
| How far a guest is behind the host | 61 to 88 ms on cable and Wi-Fi, 112 to 128 mobile, 165 to 179 far, 213 to 214 bad |
| From an own command to its effect in the own world (the preview hides it) | 100 ms on cable and Wi-Fi, 183 mobile, 283 far, 334 bad |
| Connection gone for 5 s, back from another address | goes on by itself, no tick missing |
| Bytes, with the heads of UDP and IP | a guest gets 4.7 to 9.6 KB/s (with the world it joined; 8 players), and sends 2.4 to 2.8 KB/s, on fast lines up to 3.7. The host sends about 50 KB/s to seven |
| Time per frame for the network, debug build | host with 7 guests 0.16 to 0.24 ms, worst 12; guest 0.05 to 0.12 ms, worst 11 (keys, once at joining). On 2 cores that 8 programs share; before on 4 cores 0.09 and 0.03 |
| A guest whose world is changed by hand (`--spoil`) | wrong for 28 ticks, noticed at the next check value, right again after half a second |
| `tests/net/wire`: 100,000 invented, repeated, changed or shortened packets | none was taken |
| The host is killed (`nettest.py --away`, `kill -9`; guests on Wi-Fi, mobile and bad) | the next host leads after 5.2 to 5.3 s; 4 runs, one of them `--wild`: every tick equal, nobody needed a new state |
| The same in one program (`tests/net/heir`), 0 to 20 % lost, 5 to 80 ms each way | vanished: plays on after 5.3 to 6.4 s. Left on purpose: 0.2 to 1.0 s. The owner takes it back: 0.5 to 1.5 s. About 10,700 ticks compared per run, all equal |
| Two real windows on one computer (trial copy with `ws8-for-ws1.patch`), upright and wide | the open world stands under *Nearby* within a second; in the world 1.0 to 1.3 s after *Let in*; every page used and looked at; both end with exit code 0 |
| What mods remember, for the next host (`tests/net/heir`, 5 % lost, 20 to 35 ms) | 200 KB at every guest within 13 s; the host vanished: 257 ticks (4.3 s) old, promised are 10 s; left on purpose, *Let lead*: at most 3 ticks |
| The same with two whole games and WS2's world code (joined copy) | closed: the counter goes on from 1375 after 0.3 s, last seen at the old host 1371. `kill -9`: from 1173 after 58 s, last seen about 1339 |
| Two real windows with typed names (joined copy, software graphics, up to 40 % of the computer taken by others) | in the world 2.5 s after *Let in* in one run, 6.7 s in another; every page of the piece used once, both end with exit code 0 |
| The data of a guest comes 2 s after the change of the mods (`tests/net/mods`) | it stands still meanwhile, then 6 ticks behind the host; no tick with other data. Two changes at once: the world comes again after 20 s |
| The body (`tests/player`) | walks 4.0, runs 8.0, sneaks 1.5 m/s; jumps 1.2 m at 30, 60, 90, 144 and 240 Hz; 60,000 frames at random between 200 bodies: at most 10 mm inside of one; 2^50 cells away exactly the same walk |
| 300 times nonsense with the right key, from guests and from the host | no crash; the one who writes it is sent away |

## Additions to the contract (nothing that was there has changed)

`player`: `Player.playing` (Play mode is on), `Player.jumps` (the jump button of the UI is held), `player::fingers(p, u)` (before `frame`: which fingers the UI has),
`Player.hands.stick` (from where to where the left thumb pulls, for drawing the stick). `Pose.at` is the place of the feet; the ways to stand are in `player.goose` (`STANDS` to `BUILDS`).

`session::visit(s, who)` and `may_visit`: the wish to go to somebody; `player` fulfils it in the next frame.

For the next host (`net` calls them): `session::standing`, `welcome_back`, `goes_on`, `going_on`, `lists_after`, `lead`, `last_list`. For the sheets:
`net::beside_door(n, free)`: what is left of a part of the screen while somebody asks at the door. The main program gives it to the panels of mods.

`net::give(n, s, who)` hands the world over and stays (*Take it back*); `net::leave` hands over by itself if the rule allows it.

For the page Play together, called by the main program: `net::closed`, `net::to_world` (true when it closed because the player arrived or went to somebody: then no page may lie in front), `net::door`, `net::news`, `net::home`; `net::host_key` for `mods`. In `session`, called by `net`: `introduce` (whoever leads says its
name), `cannot_show` (the world cannot be written, so nobody can get it), `waits_for_data`, `ask_again`; `Session.profile`, `Session.data`, `Session.no_data`. `session` reads the data kind `profile`, too.
The call for *Nearby* has another form: `net` has version 2, so devices with 0.0.14 or older cannot join newer ones.

`session::piece_parcel` and the parcels 5 to 8 for files of pieces (`take_parcel` hands them on). `session::expect`, `send_again`, `first_list`, `is_wanted`, `pack_commands`, `take_commands`, `has_deed`, `arriving` for `net`. **The host must call
`session::autosave` every frame**, also in a world without a file: it makes the snapshot for somebody who joins.

`session::trouble`, `about`, `section`, `new_world`; `travel` and `between_ticks` for the clock of guests; `Playback`, `play_back`, `feed`, `compare`,
`differs` for recordings.

## For WS2 (Modsmith)

Your patch `ws2-for-ws8.patch` is taken over by hand, please do not apply it any more. What is different from it:

| Yours | Now | Why |
| --- | --- | --- |
| `net` does not compare the bytes of a file with the hash | the same | your `unpack` does it, up to three times; I read it |
| `open_tick` waits after `UseMods` until `reload` brought the data, on the host too | only **guests** wait (`session::waits_for_data`) | if the host waited for data that never comes, everybody would stand still |
| no way out | after 20 s the guest asks for the whole world again | with two changes at once a guest may only have the second one. The ticks between cannot run then, and your `#set` for the second one lies in them. Tested |
| the first page | my own: `src/net/sheets.goose` | |
| a tick that differs is written into the log | the same words | |

Your questions:

- **`Say` with `mod` 65535:** a `Message` of the game is allowed for every role, also when the rule `say` says nobody. All 120 bytes arrive as they were sent. Tested with every value of a byte that fits
- **`Person.look`: yes.** 1/32768 of half a turn; first sideways (0 looks along -z, positive to the left), then up
- **A key of the host that nobody can copy:** `net::host_key(n)` gives it, and true, while you are with a host
- **`net::ready`** while the host changes its mods: an answer to an old list does not count, the guest gets the new list. `set_manifest` may be called at any time; guests inside get
  the new text; `wanted` names each hash once. All of that is in `tests/net/mods_test.goose`
- **After leaving:** `net::home(n)` is true once, then the main program opens the own world again, and `kept` knows nothing of the host any more. Comes with my patch for WS1
- **`heat_speed`** is a rule of `session` now, with the same lines in `rules/world.json` as WS4 wrote

- **`State` for the next host is there** (since 24 December, plan `ws8-packets-and-joining.md` §6e). Every 1 to 10 s (1 s for less than 1 KB) all sections that you write with `session::keep` go to every guest, if they have
  changed; whoever is handed the world gets the newest at once. You have nothing to do: `mods:at` has another tick then, so your `is_another_world` takes `State` from the world. Please
  keep a `State` small: a large one that changes all the time goes to every guest again every 10 s
- **Names that begin with `net:`** are mine now among the sections (`net:blocked`: devices that the owner has blocked). `mod:` and `mods:` stay yours

What you have to know about the page:

- **New words since 24 December, 01:50.** The button is *Open this world to others*, the field *Address of another world*, a world in the list *Join dunes*. The beginnings that your tests look for
  (`Open this world`, `Address`) are the same. Also new: a guest can tap a name, and *Go to ana* brings the player there
- **It closes by itself as soon as the world is there**, also after your question about the mods. Your test knows it since `304e4c0`. New: it waits until the
  guest has its place in the world (`session::person(s, session::me(s)) != null`). Before that every order of this guest is turned down, also one of a mod. Usually that is a few pictures later
- On a slow computer your two games need more time than the tests give them: `AGON_SLOW=4` makes all waits of `whole_test.py` four times as long
  (`docs/status/ws8-for-ws2.patch`, four lines, fits your `cc882e4`; the rest of that patch you have already done yourself, thank you)
- A name typed in the settings was lost with the next start, because the base game has no item `player` in `profile/`: your log said it ("there is no "player" to change"). My patch for WS1 adds it
- While the lists are compared (`AskMods`) my page shows nothing, because yours stands at the same place
- *Close it* is called **Stop sharing**. And the host is asked first: **Let in**

## Requests to other workstreams

- **Whoever lands next, WS1 and WS2 (24 December):** the base has an old `tests/mods/whole_phone_together_test.py`. Take the one of this branch (`f98696e`): `git checkout f98696e -- tests/mods/whole_phone_together_test.py`. It is WS2's own repair `37a3865` and one helper more
- **WS2 (24 December):** what else was in `37a3865` and later on your branch and is not in the base? `whole_phone_test.py` differs there, too
- **WS4 (24 December):** please take [ws8-for-ws4-late-waits.patch](ws8-for-ws4-late-waits.patch): `matter::late` gets a last value `wait`, usually false, so nothing changes for whoever calls it today. With it a slow guest can catch up in a world with loose matter
- **WS4 and WS2 (24 December):** a ball poured by a mod with a radius just below a step (0.35 m, 0.5 m) seems to pour nothing, silently. Not proven, see *Saving on 0.0.29* above. A smaller number of coarser bits, or a line in the log, would help whoever writes a mod
- **WS2 (24 December):** on a phone held upright the first line of *Mods of this world* is cut off: "This world was last used with the pack My mods. These" and no more (seen on the virtual phone, a world with a mod that is not on this device)
- **WS1 (24 December):** one line of your `src/main/game.goose` is changed on this branch, in `df1cd56`: `mods::room(…)` gets `net::beside_door(n, app::room(g))` instead of `app::room(g)`, so no panel of a mod lies over *Let in*. It comes with the
  landing of WS8; please keep it when you change that line
- **WS1 (24 December):** every other page with a field has the same fault that *Play together* had: on a phone the keyboard may cover the field (*Your name* in the settings, *New world*, *Rename*, the search of WS2's page *Mods*). **Not looked at
  one by one**, it follows from pages standing at the bottom. One cure for all: `host` says how high the keyboard is, for example in `safe_insets`, and the pages stand above it. For addresses a keyboard with digits would be good, too: now it opens with letters

- **Everybody:** `const for` may make 100,000 nodes in the **whole program**, counted once per type and again at every call that has a block. The game
  stood at 87,488 because of my rules and commands; now 17,072. Lists of names with flat rows cost almost nothing, loops over fields of an
  enum cost most (30 kinds with 4 fields: 1,120 nodes per loop)
- **WS1:** `scripts/contracts.py` takes `//` inside a text for a comment (`"agon://..."` stops it). Windows needs `ws2_32` and `iphlpapi` when it links. On Android the
  multicast lock while a world is open to others or the page Join is shown
- **WS1:** `app::world_file` as a whole path (files opened from other apps copied first); `session::new_world(seed, style)` before `open` for a fresh
  world; the list of worlds can use `session::about` and `session::section(file, "picture")`; Play mode for `player::frame`; a way to flush
  appended files to the disk; a button "Report a problem" that writes `session::recording` to a file and shares it
- **WS1, please take `docs/status/ws8-for-ws1.patch`** (two files, tried in two real windows): `HAS_NET = true`; the card at the door in every frame; the page closes; short news ("Ana is here
  now"); after a visit the own world opens again; and Play mode for the player's body. Your setting *Others may continue without me* does nothing any more, please take it away: it is chosen per
  world on my page and starts at no, as `docs/MULTIPLAYER.md` §9 says. **In `ui`:** a tap that begins and ends in one picture presses everything that is drawn at this place in the
  same picture, also a page that the tap has just opened. My page leaves out its first picture; others may need it too
- **WS1, WS2, seen on the way:** the volume and the layout of the controls are lost with every start, as the name was: no file of the base game adds the items `volume` (`sounds/`) and
  `layout` (`ui/`), so the game says "there is no "volume" to change" and leaves the player's choice out. Tried in the joined copy with a `chosen.json` for each. The name has its cure in
  `ws8-for-ws1.patch`; these two I leave to you, because other code reads the same folders. And *Settings* can only be reached from inside a world: whoever begins with *Join* cannot say a
  name before
- **WS1:** in `src/main/game.goose`, before `player::frame`: `p.playing = b.mode == build::Mode.Play; player::fingers(p, u);`. Without that the body only follows the camera
- **WS3:** `world::distance` must leave out the pieces 1 to 16 (the bodies of the players) for walking, else everybody stands in their own body as soon as bodies have a look. The body asks for
  8 to 25 distances per frame. To stand on something that moves, it would need to know which piece it stands on
- **WS3, WS4:** where is a liquid? Without an answer on the CPU nobody swims (`swim_speed` is there, unused)
- **WS7:** the stick and the jump button of `UI_SPEC.md` §9 have to be drawn; Play mode reads the fingers itself, `build` should leave them alone then
- **WS1:** when a phone that hosts goes to the background, call `net::give` with another player, or `net::leave`; else the others wait five seconds
- **WS2:** the new rule `goes_on` (*Others may continue without me*, 0 or 1) belongs in the list of `docs/MODDING.md`
- **WS2:** `data::write`, so that the session's section can get new fields without a new version
- **WS3:** level 127 holds what belongs to no region and the table of all regions with their hashes; which regions are in memory follows from the
  exact state alone; equal state gives equal region hashes; `begin_tick` says no until the regions near players are there; a way to say which
  regions an edit needs; taking a `detach` back; places on a piece are `at + turn × (scale × place)`
- **WS1: `scripts/land.py` is repaired** (24 December, on the owner's order, by WS8; test `tests/app/land_test.py`, 13 cases, 12 s; the old script passes 2 of them). `freebuff git push <branch>` always sends
  the HEAD of the chat's own folder. From a second folder the old script therefore sent something else, and untested work got into the base if that folder held the newest base. Now: (1) that HEAD points to the
  tested commit for the seconds of the push, under git's own lock, no file changes; (2) the commit goes to the own branch first, and the base moves only when exactly this commit has arrived on GitHub; (3) an
  edit or a commit in the folder of the landing while the tests run stops the landing (before, `git add -A` took it along untested). Looked back at all landings: since 0.0.12 the last commit of each holds only
  files of the build. Three of 0.0.3 (23 December, 17:57 to 18:11) hold more: `src/matter/scenes.goose`, `tests/matter/cost_test.goose`, two notes of WS4; every full run since then has tested them
- **WS1, WS3:** `world/clear` hit the limit of two minutes in my first landing on 0.0.20 (beside another test, while others used the machine), and passed in 69.8 s in the second. It needs a line in
  `LONGER`, or fewer rays
- **WS4:** `matter::hash` should answer "0, there" for a tick in which no matter ran (now it never answers in a world without matter; the session goes on
  without that part); `matter::write` takes the state at its first call and also arrives when it is called again and again inside one frame; what `Brush.move` means;
  how `Take` can be undone better
- **WS3, WS4, WS5:** no function of the contract brings the rules (gravity, air temperature, breaking, sea level) into `world`, `matter` and `logic`
- **WS5:** `logic::place` with an id that exists keeps its wires; `solid::Broken` holds one brick: how are larger parts told?
- **WS6:** where the sun stands: I will make it follow from the tick and two rules, so that it is the same for everybody
- **WS7:** the first `StrokePoint` has step 0; a stroke without points is a tap; who sends `Use` and `Hold` in Play?

## The meeting server: decided

The owner on 24 December: no extra server. Whoever opens the world does the meeting part on its own device, players join its address. In the same network worlds are found by themselves; from outside by
address, where the router allows it. `tools/relay/` stays empty. `docs/PLAN.md` §10 row 3 still calls this open: that file is not mine, whoever keeps it may write the decision in.

## Where the documents do not fit

- `docs/MULTIPLAYER.md` §10 lets check values travel with the order lists, `ARCHITECTURE.md` §12 in parcels: I follow `ARCHITECTURE.md`
- `docs/ARCHITECTURE.md` §12.4: "temporary name, flush, rename" for every save. A save appends to the file instead, so that nothing that was
  written ever changes; the temporary name is used where a file is written whole
- The plan file that was named to me (`ws8-session-core-and-replay.md`) was not in the repository; I wrote it new
