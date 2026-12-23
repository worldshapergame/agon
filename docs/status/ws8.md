# WS8 — Session, Multiplayer & Saves ("Link") — status

## Handover (read this first; refreshed 2026-12-23, 19:20 UTC)

- **Branch:** `freebuff/fef96017860ac1528c913175`, on GitHub under the same name. `freebuff git push <branch>` works in this chat, so the old
  `publish.py` is not needed any more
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
- **Next, in this order** (each at most an hour, then test, note, push)
  1. Fewer repeated bytes for files: 3.3 MB took 1.4 s and 4.49 MB on the line. Smaller orders: a place of a player takes 17 bytes and a point of a
     stroke 16; `MULTIPLAYER.md` §4 wants 7 and 4. Upload is 3.0 to 3.9 KB/s, the budget 3
  2. Piece C: the next host when the host goes away; only what is missing is sent (now a guest gets the whole snapshot); coming back after more than a minute
  3. The player's body: `src/player/`
  4. Piece D: pieces over the net; the sheets Play together and Join (with WS7), the list of mods itself (with WS2)
- **To go on:**
  ```bash
  git fetch origin freebuff/fef96017860ac1528c913175 && git merge --ff-only FETCH_HEAD    # in a new chat: the work so far
  python3 scripts/fetch_toolchain.py                    # once per machine, about 2 minutes. The first build after it takes 8 minutes on 2 cores
  python3 scripts/contracts.py check                    # 3 s: every package matches its contract
  python3 scripts/test.py net                           # the two network tests, about a minute: first this
  python3 scripts/test.py session net                   # my 15 tests, 5 minutes on 2 cores
  python3 tools/nettest.py --short                      # a host and three guests as real processes, 25 s (without --short: seven guests, 45 s)
  python3 tools/nettest.py --spoil                      # the control: a guest with a changed world must be noticed
  python3 tools/replay.py --make /tmp/a.agonplay && python3 tools/replay.py /tmp/a.agonplay     # a recording with the real packages
  python3 scripts/test.py                               # everything: 11 minutes on 2 cores, before every landing
  freebuff git push freebuff/fef96017860ac1528c913175
  ```

## What was measured

Everything on the build machine (4 cores, Linux), with stand-ins for world, matter and circuits (`tests/session/toy/`), because the real
packages of WS3 and WS5 are not in the base yet. No phone was measured.

| What | Result |
| --- | --- |
| The same orders on two devices | 4 players, 3,000 random ticks, 566,689 bytes of orders: every tick equal. One changed bit was noticed every time |
| Size of an order in a list | place of a player 17 bytes (the first one 22), point of a stroke 16, start of a stroke 36, shape 40, knob 13; an empty tick 1 byte |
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
| Host and 7 guests, 45 s, all walk and build; cable, Wi-Fi, mobile, far, bad (60 to 140 ms each way, 10 % lost) | 13,990 ticks of guests compared with the host's: all equal, and 437 check values |
| Joining in the middle | cable 183 ms, Wi-Fi 183 to 217, mobile 517 to 617, far 1,117, bad 1,817; the world was 60 to 100 KB |
| How far a guest is behind the host | 84 ms on cable and Wi-Fi, 117 mobile, 167 far, 217 bad |
| From an own command to its effect in the own world (the preview hides it) | 100 ms on cable and Wi-Fi, 183 mobile, 283 far, 334 bad |
| Connection gone for 5 s, back from another address | goes on by itself, no tick missing |
| Bytes, with the heads of UDP and IP | a guest gets 9.5 to 15 KB/s (with the world it joined; 8 players), and sends 3.3 to 3.6 KB/s |
| Time per frame for the network, debug build | host with 7 guests 0.09 ms, worst 2.4; guest 0.03 ms, worst 2.5 (keys, once at joining) |
| A guest whose world is changed by hand (`--spoil`) | wrong for 28 ticks, noticed at the next check value, right again after half a second |
| `tests/net/wire`: 100,000 invented, repeated, changed or shortened packets | none was taken |
| 300 times nonsense with the right key, from guests and from the host | no crash; the one who writes it is sent away |

## Additions to the contract (nothing that was there has changed)

`session::expect`, `send_again`, `first_list`, `is_wanted`, `pack_commands`, `take_commands`, `has_deed`, `arriving` for `net`. **The host must call
`session::autosave` every frame**, also in a world without a file: it makes the snapshot for somebody who joins.

`session::trouble`, `about`, `section`, `new_world`; `travel` and `between_ticks` for the clock of guests; `Playback`, `play_back`, `feed`, `compare`,
`differs` for recordings.

## Requests to other workstreams

- **Everybody:** `const for` may make 100,000 nodes in the **whole program**, counted once per type and again at every call that has a block. The game
  stood at 87,488 because of my rules and commands; now 17,072. Lists of names with flat rows cost almost nothing, loops over fields of an
  enum cost most (30 kinds with 4 fields: 1,120 nodes per loop)
- **WS1:** `scripts/contracts.py` takes `//` inside a text for a comment (`"agon://..."` stops it). Windows needs `ws2_32` and `iphlpapi` when it links. On Android the
  multicast lock while a world is open to others or the page Join is shown
- **WS1:** `app::world_file` as a whole path (files opened from other apps copied first); `session::new_world(seed, style)` before `open` for a fresh
  world; the list of worlds can use `session::about` and `session::section(file, "picture")`; Play mode for `player::frame`; a way to flush
  appended files to the disk; a button "Report a problem" that writes `session::recording` to a file and shares it
- **WS2:** `data::write`, so that the session's section can get new fields without a new version
- **WS3:** level 127 holds what belongs to no region and the table of all regions with their hashes; which regions are in memory follows from the
  exact state alone; equal state gives equal region hashes; `begin_tick` says no until the regions near players are there; a way to say which
  regions an edit needs; taking a `detach` back; places on a piece are `at + turn × (scale × place)`
- **WS4:** `matter::hash` should answer "0, there" for a tick in which no matter ran (now it never answers in a world without matter; the session goes on
  without that part); `matter::write` takes the state at its first call and also arrives when it is called again and again inside one frame; what `Brush.move` means;
  how `Take` can be undone better
- **WS3, WS4, WS5:** no function of the contract brings the rules (gravity, air temperature, breaking, sea level) into `world`, `matter` and `logic`
- **WS5:** `logic::place` with an id that exists keeps its wires; `solid::Broken` holds one brick: how are larger parts told?
- **WS6:** where the sun stands: I will make it follow from the tick and two rules, so that it is the same for everybody
- **WS7:** the first `StrokePoint` has step 0; a stroke without points is a tap; who sends `Use` and `Hold` in Play?

## Open decision (Philipi)

The meeting server for games over the internet (`tools/relay/`) is not started: `docs/PLAN.md` §10 leaves open where it runs. Without it, games in
the same network work, and by address where the router allows it.

## Where the documents do not fit

- `docs/MULTIPLAYER.md` §10 lets check values travel with the order lists, `ARCHITECTURE.md` §12 in parcels: I follow `ARCHITECTURE.md`
- `docs/ARCHITECTURE.md` §12.4: "temporary name, flush, rename" for every save. A save appends to the file instead, so that nothing that was
  written ever changes; the temporary name is used where a file is written whole
- The plan file that was named to me (`ws8-session-core-and-replay.md`) was not in the repository; I wrote it new
