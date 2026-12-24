# WS8: the sheets Play together and Join (`src/net/sheets.goose`)

Owner: WS8. What the player sees: `docs/MULTIPLAYER.md` §14. Drawn with the widgets of `ui` (`docs/ARCHITECTURE.md` §10.5), like the pages of
the shell (`docs/plans/ws1-shell.md` §2). State: **built** (`src/net/sheets.goose`, `tests/net/sheets_test.goose`).
Three things came out differently than planned, see §2a.

## 1. One page, five faces

`app` has one page for both, `Page.Together`: *Play together* in the quick menu and *Join* on the start screen open the same one. What it shows follows from
`net::status(n).state` alone, so it is right again after a lost connection, too.

| State | Title | From top to bottom |
| --- | --- | --- |
| `Off`, `Lost` | Play together | what went wrong the last time, if anything; **Open this world to others** (only if one is open); a field *Address of another world*, which begins with the own network, *192.168.1.*; the worlds nearby, *Join dunes*: a tap joins; "Looking for open worlds in the same Wi-Fi. They show up here by themselves." From the first touch on, what stands above the field stays: a world that comes later stands below it, else the field would lose the keyboard while somebody types |
| `Looking`, `Joining`, `AskMods`, `Loading` | Joining | what happens now: *Looking for it*, *Waiting for the host's yes*, *Comparing the mods*, *Loading the world, 45 %*; **Cancel** |
| `In`, joining, no place in the world yet | name of the world | *Almost there. The newest pieces are still coming.*; **Cancel**. As soon as the own place is there, the page closes itself |
| `Hosting` | Playing together | *Address 192.168.1.20* (a tap copies it); switches *People nearby can see this world*, *Ask me before someone joins*; *New people may: build* (a tap changes it); everybody with role and delay; **Stop sharing** |
| `In` | name of the world | everybody with role and delay; **Leave** |
| `Hosting`, a name was tapped | that name | role (a tap changes it), *Give the world to Ana*, *Remove* |

- **Where the page with the field stands:** on a PC at the bottom, like all others. On a phone at the top, always, because the keyboard takes the lower half and `host` does not tell how high it is. In a phone that lies, *Join this address*
  stands beside the page: below the field the keyboard would cover it.
- While the first face is open, `look_around` runs: that is what fills *Nearby*.
- **At the door:** if the host wants to be asked, a small card stands at the top of the screen, also when no page is open: "Ana wants to join", the number that both
  screens show, *Let in*, *Not now*. So it needs a function of its own that the root program calls in every frame.
  Panels of mods get only what is left beside it (`net::beside_door`): they lay over *Let in* once.
- There are no codes and no links: the owner has decided on 24 December that there is no extra server. The host's device does the meeting part, and players join its address. The field says so when somebody types a code.

## 2. What is missing for it

| What | Where | Note |
| --- | --- | --- |
| The page must be able to close | `net::closed(n) -> bool`: true once after the cross was tapped; the root program then calls `app::back(g)` | request to WS1, one line |
| The card at the door | `net::door(n, s, u)`, in every frame | request to WS1, one line |
| Own name | `core::Profile` (kind `profile`, item `player`), read in `session::reload`; without one the name of the device (`host::device_name`) | today `Net.name` is set only by tests |
| The host's name for the others | the host's `Person` has an empty name since the world was begun. `Join` for somebody who is there already takes away the list of own actions, so undo would be gone. `Join` of the person who hosts must only change name and colour | `src/session/act.goose`, `join`; with a test that undo still works afterwards |
| Name of the world | from the file: `worlds/Dunes.agon` is *Dunes* | today `Net.world` is set only by tests |
| *Others may continue without me* | a switch on the page of the host, only for the owner; it changes the rule `goes_on` of this world | see §2a |
| The rows in the menus | `HAS_NET = true` in `src/app/app.goose` | WS1 has said that whoever lands the page may set it |

## 2a. What came out differently

1. **`goes_on` does not follow `Profile.keep_open`.** `docs/MULTIPLAYER.md` §9 says: chosen once per world, starts at no, because with yes the guests learn each other's addresses.
   `Profile.keep_open` starts at yes, so every shared world would have told them without anybody choosing it. Now it is a switch on the page itself. The switch in WS1's
   settings does nothing; WS1 is asked to take it away.
2. **Whoever was let in is not asked for again.** The test showed it: Philomena gave her world to Ana, and then Ana was asked whether Philomena may come in. `net` knows the keys of
   those who were let in (`family`), and a key cannot be copied. *Send away* forgets the key.
3. **`session::reload` alone does not bring a new name.** With the real settings of WS2, Ana typed her name and was still called "Linux PC" on the page: `data::choose` changes the
   data at once, but `reload` comes only when files or mods have changed. Now `session::settings(s, d)` looks once per frame whether the profile is another one (one line in the patch for WS1).

Found by the same test: **a host whose disk is full** let guests wait at "Loading the world, 0 %" for ever, because the world for guests goes through the save file. Now the host tries
ten times, then the guest reads "The host cannot save its world right now, so nobody can come in."

## 2b. The smaller tools, added later

1. **Others may keep a copy** (switch of the owner, rule `copies`, starts at no). Then every guest has the button *Keep a copy* on its page. It writes the world as it is now into
   `worlds/` (`session::keep_copy`, the next frames of `autosave`), under the name of the world, or "Dunes 2" when there is one already. The name comes from somebody else, so letters that
   no file may have become "-". Opened later, it belongs to whoever kept it.
2. **Undo everything by Ana** (owner only, two taps): the command `Undo` with entry 0, which the session has had from the start. It reaches as far back as the list of actions does: 512.
3. **Block for this world** (owner only): the key of that device goes into the section `net:blocked` of the world. So it stays blocked after a restart, and at the next host, too (§6e of
   the plan for packets). Whoever is blocked reads "The owner of this world does not let you in any more.", and nobody is asked. *Blocked devices: 1* on the page of the host takes it back, for all
   at once. Somebody who deletes the files of Agon has a new key; then the host is asked as for anybody new.
4. **Played before**: up to 8 worlds, four of them on the page, below those nearby; with the address of that time (`net/before.txt`). At home an address may have changed the next day: then the
   world stands under *Nearby*, if it is open.
5. The page of a person is a list now, because it can have six buttons and has to fit into a small window.

6. **Go to Ana**: on the page of a person, for the host and for guests (a guest's tap on a name opens that page, too). `session::visit(s, who)` keeps the wish; `player` puts the own body and the
   camera two metres beside her in the next frame, behind her if there is room and no wall between, else at another side, else exactly where she is. Only for whoever may fly: the others are
   checked for how fast they are. Afterwards no page lies in front of the world: `net::to_world(n)` is true when `net::closed(n)` is.

## 2c. Buttons, the address field and a silent line (24 December)

1. **Blue is only the next step,** never the way back and never the end. Blue are: the first world nearby (*Join dunes*), *Join this address* as soon as something is typed, *Let in*,
   *Go to Ana*, and *Open this world to others* when there is nothing to join. Quiet are *Stop sharing*, *Leave*, *Back*, *Cancel*. One such button stands alone below the page, always at
   the same place (`foot`).
2. **The address field begins with the first three numbers of the own network,** so it is seen as a field, and only the last number has to be typed. The beginning alone counts as
   nothing. A whole address behind it counts alone (`whole_address`).
3. **A silent line is said aloud.** After 3 s without a word: "No answer from the host. Waiting for 57 s more", or "This device is in no network. Waiting for …". Again every 15 s, then "The
   connection is back". Beside the name stands "no answer for 12 s" instead of the milliseconds. Before, a pulled cable meant 60 s of a world that stands still, without a word.

## 3. How it is checked

1. `tests/net/sheets_test.goose`: the real page on the small `ui`, taps at the places that `ui` writes down; two devices in one program (`tests/net/pair`): open, be asked,
   let in, change a role, give the world away, remove, stop. And: undo of the host still works after the world was opened to others.
2. Two real windows on one computer: one opens its world, the other one finds it under *Nearby* and joins. Pictures of every face, upright and wide, looked at one by one.
3. Every text is a key for `ui::tr`, in English.

## 4. Not in this piece

The badge on the status pill (WS7), codes and links (open decision).
