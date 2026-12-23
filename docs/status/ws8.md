# WS8 — Session, Multiplayer & Saves ("Link") — status

## Handover (read this first; refreshed 2026-12-23, 17:55 UTC)

- **Branch:** `freebuff/fa335ffbefd90ee6bd38e381`, here and on GitHub under the same name. Here it has every small commit, on GitHub one commit per
  finished piece with the same files. `freebuff git push` answers "This chat has no connected GitHub repository", so `publish.py` (below) sends
  the commits through the GitHub account that is connected. A file over 48 KB cannot go that way (`docs/ARCHITECTURE.md` has 152 KB: I do not change it).
  `--land` also moves GitHub's `freebuff-base` forward, sources only, as WS4 and WS6 do
- **Done and tested** (plans: `docs/plans/ws8-session-core-and-replay.md`, `docs/plans/ws8-saves.md`)
  1. Session core: all 35 commands, ticks, rights, undo and redo, rules as data, packed orders, check values, the clock of guests
  2. World files: saving, autosave, save points, going back, tidying up, damaged files, regions that lie only in the file
  3. Recordings: `session::recording` gives the last 5 to 10 minutes, `tools/replay.py` plays them again with the real packages
- **Half done:** nothing in the code. The plan for the network is written: `docs/plans/ws8-packets-and-joining.md`
- **Next, in this order** (each at most an hour, then test, note, push)
  1. Piece A, packets: `native/net/`, `src/net/`: handshake, encryption, flows, a test over a bad line in one program
  2. Piece B: joining a running world and following it, `tools/nettest.py` with separate processes
  3. Piece C: only what is missing is sent, repair, coming back after a long break, the next host
  4. The player's body: `src/player/`
  5. Piece D: mods and pieces over the net; the sheets Play together and Join
- **To go on:**
  ```bash
  cd /workspace/chats/fa335ffbefd90ee6bd38e381 && git log --oneline | head -5 && git status --short
  python3 scripts/contracts.py check                    # 3 s: every package matches its contract
  python3 scripts/test.py session                       # my 13 tests, 3 minutes
  python3 tools/replay.py --make /tmp/a.agonplay && python3 tools/replay.py /tmp/a.agonplay     # a recording with the real packages
  python3 /workspace/homes/fa335ffbefd90ee6bd38e381/ws8/publish.py "WS8: what is new" [--land]    # HEAD to GitHub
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

## Additions to the contract (nothing that was there has changed)

`session::trouble`, `about`, `section`, `new_world`; `travel` and `between_ticks` for the clock of guests; `Playback`, `play_back`, `feed`, `compare`,
`differs` for recordings.

## Requests to other workstreams

- **Everybody:** `const for` may make 100,000 nodes in the **whole program**, counted once per type and again at every call that has a block. The game
  stood at 87,488 because of my rules and commands; now 17,072. Lists of names with flat rows cost almost nothing, loops over fields of an
  enum cost most (30 kinds with 4 fields: 1,120 nodes per loop)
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
