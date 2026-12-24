# WS1 — The shell: start screen, worlds, settings, About (`src/app/`)

Owner: WS1. Step 8 of `docs/WORKSTREAMS.md` §4. Content: `docs/UI_SPEC.md` §11. Contract: `docs/ARCHITECTURE.md` §10.6.

## 1. What the player gets

- **First start:** a new world already runs. Large button **Start**. No setup, no question.
- **Every other start:** the last world runs behind the start screen. Large button **Continue** with its name and when it was
  last played. A tap beside the buttons continues too. Below: New world, Worlds. *Check this phone* stands there until it was
  done once on this graphics driver.
- **Back** on the phone, **Esc** on a PC, a tap beside a page: always one step back. In the world they open the quick menu.
- **Quick menu:** Play together, Mods, Worlds, Settings, Save now, Reset view, About.
- **Worlds:** newest first, with name and time. A tap opens the page of that world: Open, Share, Copy, Rename,
  Delete. An open world is saved before it is copied. Delete asks once and moves the file into the trash; from there it can come back for 7 days.
- **New world:** name, seed (a number or any word), kind of landscape. *Create* at the bottom.
- **Settings:** Graphics, Controls, Audio, Together, About. A change counts at once; there is no *Save*.
- **About:** version, device, graphics chip, Check this phone, all documents and licences as readable text.
- Files: an `.agon` file that is opened or dropped on the window becomes a world and opens.
- **Messages** stand at the top for a few seconds: what happened in the first line, what it means in a smaller second one.
  Example: "This device plays alone", "Its graphics driver does not promise exact numbers."

## 2. How it is built

- **One list of open pages** in `App`: `pages[]`, the last one is on top. `show(page)` adds, `back()` takes away. All ways to
  leave a page end in `back()`. `Mods` and `Together` are pages too, but `mods` and `net` draw them; the root program asks
  `app::shown(g)` for the page on top.
- `app` draws only with the widgets of the contract of `ui` (§10.5), so it works with every `ui` that keeps the contract.
  What it relies on, and what WS7 therefore has to keep:
  1. a text after a line break in a `button` is a second, smaller line;
  2. after `list` each visible row is exactly one widget; then the page goes on below the list;
  3. widgets of a `card` go from top to bottom over its whole width;
  4. `tr` returns the key itself when there is no text for it. The keys of the shell are the English texts.
- **The row Mods is shown as soon as the packages of WS2 are in the build**, and the sentence that settings are not kept yet goes away then: `has_data` in
  `src/app/app.goose`, true when `data` has read the files of the base game. Nobody has to switch it. Play together and Join are always there.
- **The world behind** is drawn by `render`. As long as `render` draws nothing, the root program shows the test scene of the
  solver there (`src/main/check.goose`, `behind`).
- **`ui` does not exist yet.** `scripts/standin/ui.goose` is a plain, working one: cards, buttons, switches, sliders, text
  fields, lists that scroll. `contracts.py` uses it only while `src/ui/ui.goose` is missing, and compares it with the contract
  like a real package. Mods page and join page can use it as well.
- **`session` (WS8) writes the worlds.** It opens its files itself, so the shell gives it whole paths (`host::storage_path`). A new world is
  saved after its first tick and again until `session::about` can read the file: then it is there after a crash too (`keep` in
  `src/main/game.goose`). The landscape chosen on the page *New world* reaches it as soon as WS3 numbers the landscapes.

## 3. What is kept, and where

| What | Where |
| --- | --- |
| Worlds | `worlds/<name>.agon`, written by `session` |
| Trash | `worlds/trash/<day> <name>.agon`; older than 7 days: removed at start |
| About this device: last world, exact numbers yes or no, driver, when the page Check this phone was done, size of the window | `device.txt`, one line each: `key value` |
| Settings | the kinds `light`, `ui`, `sounds`, `profile`, chosen with `data::choose` (`ARCHITECTURE.md` §13.1) |

A name that is not allowed as a file name is changed, not refused: letters that Windows forbids become `-`. Two worlds never
have the same name; the second becomes `Dunes 2`.

## 4. Additions to contracts

- `app`: see its block in `ARCHITECTURE.md` §10.6. New: which page is open (`show`, `shown`), what a new world shall be
  (`fresh`), what became of a wish (`opened`), the free part of the screen (`room`), notes about this device (`chip`,
  `untested`, `tested`, `leave_check`, `close`), and the wishes `Save`, `ResetView`, `Leave`.
- `core::Profile`: name, colour, language, ask before someone joins, may others continue. It is the kind `profile`, item
  `player`, read by `app`, `player`, `net` and `ui`.
- `host`: `storage_move(from, to)`, `leave()`. The window opens in the size that `device.txt` names.
- Wishes to WS7 (`ui`): a row with a picture, two lines and a second button; a choice of three; which button of a page is the
  main one. To WS8 (`session`): seed and landscape for a new world; name, number of edits and picture of a world file without
  opening it.

## 5. How it is checked

- `tests/app/shell_test.py`: the program in a window, used like a player: first start, a new world, renaming, the trash and
  back, settings, texts, a dropped world file, a second start that continues the last world. Buttons are found by their text:
  with `AGON_DETAILS=1` the program writes the place of every button into its log whenever they change.
- `tests/app/app_test.goose`: names, dates, trash, `device.txt`, wrong and damaged content of it.
- `tests/app/lost_test.py`: the graphics driver gives up behind the start screen; the message, and the world behind the pages.
- Pictures of every page on a phone upright and turned, and in a PC window, looked at one by one.
- The same on the virtual phone (`test.py --device`).
