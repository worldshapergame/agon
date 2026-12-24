# WS2 — The mod manager, packs, and the bridge of the 52 functions

Owner: WS2 (Modsmith). Design: `docs/MODDING.md` §16 to §22, §25 (binding), `docs/ARCHITECTURE.md` §10.9,
`docs/MULTIPLAYER.md` §12, `docs/plans/contract-mod-api-v1.md`. This file says how `src/mods` is built and how it is checked.
The data layer and compiling on the device have their own plan: `ws2-data-layer-and-on-device-compile.md`.

## 1. What it does

1. Knows every mod on the device: own ones, imported ones, the examples.
2. Keeps packs. The active pack decides which mods are on, in which order, with which settings and choices.
3. Makes the running set out of the pack: data through `data::open`, code through `agonc` and `libagonmod`.
4. Carries handler calls to the mods and their 52 functions back to the engine.
5. Shows all of it: the pages **Mods**, **Packs**, **Make**, the page of one mod, import, consent.
6. In a game with others: gives the host's set to guests and takes it from a host.

## 2. Files of `src/mods`

| File | Content |
| --- | --- |
| `mods.goose` | The contract of §10.9: `Lists`, `Reach`, `boot`, `poll`, `frame`, `sync`, `manifest` |
| `library.goose` | What is on the device: scanning, `mod.json`, automatic tags, hashes, import, export, bin, copies of a mod |
| `packs.goose` | The active pack and all others: read, write, switch, share, import, update with preview |
| `order.goose` | From the pack to the running set: versions, needs, clashes, load order; sentences about what is wrong |
| `search.goose` | The words and filters of the search field, sorting |
| `code.goose` | The life of the code: job for `agonc`, cache, the unit, sentences about mistakes, mods that were stopped |
| `live.goose` | The start, saved files that take effect at once, the start after a crash |
| `turns.goose` | The queue of handler calls, the answers, the change from one unit to the next, faults, costs |
| `bridge.goose` | The 52 `mx_*` exports |
| `memory.goose` | `State`, `Shared` and `Local` between two units, in the world file, on the way to guests |
| `shapes.goose` | The structs that cross to the mods, same text as `mods/sdk/agon.goose` |
| `pages.goose` | The pages |
| `together.goose` | Playing together: the set of the host, files for guests, changes in one tick, `Shared` for guests; the pack of a world |

State is global in this package (contract §10.9), because the `mx_*` exports get no parameter for it. The game may have 512 growable
lists in all (`goose check --stacks`), so this package uses few and flat ones: a list of all entries with the number of their
pack, instead of a list per pack.

### 2.1 What is on the device

- A mod lies in `mods/<author.name>/` (own, can be changed), in `store/<hash>.agonmod` (imported, never changed, unpacked in
  `cache/mods/<hash>/`), or in `assets/examples/<author.name>/` (comes with the game).
- All `mod.json` files are read into one flat document (`data::parse`), and tags, needs and settings are looked up there. Nothing is copied.
- Automatic tags come from the names of the folders, so scanning opens one file per mod.
- The hash of a mod is BLAKE2b over its sorted file list and contents. An own mod has no hash in a pack: the pack always means its
  present state. It gets one when it is shared.
- A deleted mod is moved to `bin/`, with the day in its name, and really goes after 7 days.

### 2.2 Packs

- `packs/<name>.json` as printed in `MODDING.md` §17. The first one is *My mods* (`packs/my-mods.json`).
- **On means: listed in the active pack.** Turning a mod off keeps its settings, with `"on": false` in its entry. That is the one
  field more than in the printed example.
- Settings are kept as the JSON text they were written with. `data` reads them from the pack, so there is one place for them.
- Turning on also turns on what the mod needs; turning off names those that need it. Both answers come as a list of ids before anything
  changes, so that the page can ask.

### 2.3 Order

Input: the entries that are on. Output: the running set, and one sentence for every entry that cannot run (`needs someone.jars 1.2
or newer`, `someone.jars is not on this device`, `never together with …`, `made for a newer game`).

- The player's order counts. A mod is only moved back when something it needs comes later.
- A circle of needs is named and leaves its mods off.
- *Sort for me*: `needs` first, then `after`, then by content (libraries, materials, parts, tools, rules, world, code, screen, language).

### 2.4 The life of code

- **The job** is one file with the code of all running mods in it: written once, in the background, and nothing can change meanwhile.
- **Key** = hash of this job and of the engine (`core::simulation_id`). The result lies in `cache/code/<key>/`: `job.txt`, `said.txt`, `unit.c`. The same set
  starts without calling `agonc`.
- Otherwise `host::compile("code", folder)` starts. The old unit runs until the new one is ready.
- A mod whose new text has a mistake goes on in its last good version, also when other mods change meanwhile: a second round takes its text from the job
  of the unit that runs. A mod that never worked is left out.
- After a fault the mod is off until its files change or the player turns it on again; a new unit without it is ordered.
- **Hot reload**: one own mod per frame, ten rounds a second at most: names and times of its files. When a round found something else than before and the next round
  the same again (nobody is still writing), everything is read again: data through `data::open`, code through a new job.
- **Safe start**: `cache/starting` is written before mods are loaded and removed after 300 good frames, or earlier when the
  player closes the game (`mods_closed`, called by `mod_detach`) or a phone puts it into the background after 30 frames. When it is there at the start, no code runs until the
  player chose: start without mods, turn off the mod changed last, or try again.

### 2.5 The queue of calls

`mod.c` asks for one call after the other (`mods_next`). At the first question of a phase the whole queue is filled:

| Phase | Calls, in this order |
| --- | --- |
| Input | `on_input` per gesture |
| World | the tick, `on_start` for mods that did not have it, `on_action` per order, `on_message`, `on_event`, `on_part`, `on_tick`, then `Shared` and `State` |
| Screen | the frame, `on_open`, `on_camera`, `on_tool`, `on_frame`, `on_ui`, `on_note` |
| Start | `State`, `Shared`, `Local` for mods that go on; rows of opened folders |
| Stop | `on_stop` for mods that leave, then `State`, `Shared`, `Local` of all others |

Events nobody listens to are not queued (`calls` lines of the unit). At most 256 events and 256 parts per tick; more are dropped and the log
says so once per world.

### 2.6 `State` with the world

`State` is saved by the engine through `session::keep(s, "mod:<id>", bytes)`: with every tick in which it changed, or every 64 ticks when it is larger than
4 KB. Large ones take turns, each in a tick of its own, so that no tick has to save them all. A section `mods:at` holds the tick of the last save. When it is missing or another one at the next tick, the world is another one now (opened, gone back,
taken over from a host): every mod gets its `State` from there and `on_start` again.

`Shared` reaches screens on the host directly. To guests it goes in pieces of 120 bytes as `Say` with `Talk.Note`, name `#shared`, all pieces of one
state in one tick (§2.9).

### 2.7 The bridge

- Places: metres × 16 → whole cell and 1/32768 parts, never through the camera. Sizes choose the level: the finest one in which the radius is at most 16 cells ("about 1/16 of the size", `ARCHITECTURE.md` §4.7).
- Commands are only taken in the world's turn. A screen function that would change the world is already refused by `agonc`; this is the second wall.
- Unknown names do nothing and are logged once per mod and name.
- Ids: 1, 2 and 4 in the upper half say shape, part or effect, piece.
- Kinds of parts placed in the open tick are remembered until the next one.

### 2.8 Pages

`pages.goose`. They are written against the `ui` contract (`ARCHITECTURE.md` §10.5) alone: cards, buttons, switches, sliders, fields, lists.

- **A page is a flat list of rows.** It is made again only when something changed, and once a second for costs. Only the rows on the
  screen are drawn. So an open page costs almost nothing, with 5 mods or with 500.
- **What a row does** is one line in `perform`. The work is done by functions of the other files, so tests call the same functions as a finger.
- **Back** goes to the page before, also when that was the page of another mod or pack. A page whose mod is gone is skipped.
- **The cross, Android's Back and Esc** do the same as the button that leads back: Back, Not now, OK. On the first page the page Mods closes. For this the main
  program calls `mods::steps` before `app::events`, and `mods::closes` after `mods::frame`.
- **Panels of mods and pages.** `mods::room` tells which part of the screen no page hides. A panel that does not fit in there is not drawn.
- **Before a change that brings more with it** (needs another mod, stops another one, uses graphics code, changes the engine, deletes) the
  page asks once, in plain sentences.
- **Sliders and texts** wait 250 ms after the last touch. Then the value goes to the data and into the pack.
- **By themselves** come: a file from others, and the page after a crash. `mods::sync` shows them, also while no page is open.
- **Every text** is written `t(all, "key", "English")`. The item `mods.<key>` of `text/` replaces it, so every language and every mod can
  change it.

### 2.9 Playing together

`together.goose`. The rules for players stand in `MULTIPLAYER.md` §12.

**The set.** The host writes what runs as text: ids, versions, hashes, sizes, order, settings *for everyone*, choices. Its id is a hash of that text.
The same id means the same mods.

**A guest comes**

1. It reads the list. Every value is checked first. A wrong one means: no visit, and one sentence that says so.
2. It looks for each mod here, by the hash of its files: in the store, among the examples, among its own.
3. When something is new, or brings graphics or engine code, the page *Mods of this world* asks. There the player can switch on *Always trust mods from Ana*.
   From then on this host is not asked about any more, except for mods with graphics or engine code. A host is known by its key (`net::host_key`), never by its
   name. The keys stand in `mods.json` under `trusted`. The page *Packs* has a button for each of them that takes the trust back.
4. It fetches what is missing, unpacks it into `cache/guest/`, and checks the hash. A damaged file is fetched again, three times at most.
5. The own pack is set aside, the set of the host comes in. Own screen mods stay on, behind it. Personal settings come from the own pack.
6. The world hash has to be the one of the host. Then `net::ready`. The host gives `UseMods` with its hash when it opens the world, or `net` lets nobody in.
   Until the world of the host has arrived, no world code runs: the player's own world is still open, and code of others must never touch it.
7. When the guest leaves, the own pack comes back. It was never changed on the disk. **Keep** puts a mod into the store for good.

**A change while guests are here**

| Who | What |
| --- | --- |
| Host | does not take the change yet. It sends the new list |
| Guests | fetch the files, then say `#ready` |
| Host | when all are ready, or after 20 seconds: takes the new data and gives `UseMods` and the note `#set` in one tick |
| Everybody | runs that tick with the old data, and the next one with the new data |

The next change waits until everybody has said `#on`, 60 seconds at most. Changes that only the host sees (its own settings) need none of this.

**World hash.** Only what a mod brings *to the world* counts: world kinds, matter hooks, patches, and the settings for everyone of these mods. A language or a night vision
changes nothing. So each player may have their own.

**`Shared` for guests.** 2 KB a second in all, a share of it for each mod. A mod that sent too much waits alone, and then only its newest state is
sent. New screen code on a guest asks for everything once (`#shared?`).

**A guest takes over.** It goes on with the same set and hands out the files itself. World code gets its `State` from the world.

**A world remembers its pack** in its section `mods:pack`. When mods of it are off, the player is asked once.

**Names with `#`** belong to the game. A mod that sends one loses the `#`. A guest takes them only from the world itself (`from` 255), never from another player.

## 3. How it is checked

| Test | What |
| --- | --- |
| `tests/mods/library_test.goose` | On an empty device: folders become mods, tags are right, damaged `mod.json` is named and skipped, export and import give the same hash, damaged and hostile files are refused, bin |
| `tests/mods/packs_test.goose` | Turn on and off with needs, order, circles, clashes, two versions of one mod, switch, export, import, update with preview and undo, settings and choices reach `data` |
| `tests/mods/search_test.goose` | Every filter of §16 with its opposite |
| `tests/mods/live_test.py` | The real `src/mods`, `src/data` and `agonc`, frame by frame: data and code arrive, change, break, are repaired; stopped mods; cache; the start after a crash; no compiler |
| `tests/mods/bridge_test.py` | The real `src/mods`, `src/data`, `native/mod` and `agonc`, with doubles for `session`, `matter`, `world`, `logic`, `ui` that write down what arrives: all 52 functions become the commands of the contract, every handler is called with the right values, the six examples run, faults, hot reload, `State` in the world, going back, a guest |
| `tests/mods/pages_test.py` | The pages with a double for `ui` that presses buttons by their text. First device: make a mod, settings, questions, conflicts, packs, finding, the bin, sharing, the start after a crash, another language, 500 mods. Second device: a damaged file, a pack from the first one, the same world hash |
| `tests/mods/together_test.py` | Two programs with a real socket between them. A guest comes, the host changes its mods four times, the guest leaves and comes back; a guest takes over; damaged files and harmful lists; a world remembers its pack. Doubles for `session` and `net` add up which data each tick ran with, so one tick with other data is noticed |
| `scripts/check_moddable.py`, with `tests/mods/moddable_test.py` | The 52 functions, structs and examples are the same everywhere. `reload` of every package reads the base game, then each template and each example: no mistake. Lists fields without a value in the base game. Makes the JSON schemas and the language template. The test makes 11 kinds of mistakes in a copy, and each is found |

| `tests/mods/whole_test.py` | The whole game in a real window, no doubles, used like a player: the page Mods, turning on, code, rules, a material, building, a panel, a saved file, a mistake, closing, starting again. It needs the build of `docs/status/ws2-for-ws1.patch`; without it, it says "not tested" |
| `tests/mods/whole_phone_test.py` | The whole game as an Android app on a virtual phone (WS1's `tools/phone.py`), used with a finger: the same as `whole_test.py`, and also leaving the game, coming back, Back, and swiping the game away. Without a virtual phone that is on, it says "not tested" |
| `tests/mods/whole_together_test.py` | Two whole games in two windows on one computer, real `session` and `net`: a guest without mods joins, plays, taps a button of the mod, changes along, leaves; then he trusts her and comes again for a new mod, without a question. It needs WS8's version 0.0.16 too |

## 4. What needs others

| Who | What |
| --- | --- |
| WS1 | `native/mod` in the builds, `agonc` and `libagonmod` in the APK, a call before a world closes (`on_stop`) |
| WS8 | `session` with orders, `submit_world`, `keep`; `net` with files by hash; until then doubles. What they have to do for mods: `docs/status/ws2.md`, requests |
| WS7 | `ui`; `sends` of buttons and keys → `mods::message(name)` |

## 5. Not in this step

Engine patches (`MODDING.md` §6, §24) need the engine code they change; `agonc` answers those jobs with a clear sentence until then. Shader hooks came
later (`docs/plans/ws2-data-layer-and-on-device-compile.md`). *Edit from computer* needs `tools/mod.py`.
