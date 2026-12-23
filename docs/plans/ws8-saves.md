# WS8 plan: world files: saving, going back, damaged files, recordings (step 2)

Owner: WS8. Written before the code, 2026-12-23. Design: `docs/ARCHITECTURE.md` §3.4, §12.4, §12.5 and
`docs/MULTIPLAYER.md` §8, §17; if this file seems to say something else, they win.

## 1. What it does

One file `<name>.agon` holds a world: the last state, older states to go back to, and all regions nobody is near. Saving costs
what changed since the last time. The same records, byte for byte, are what a guest gets when it joins (`ws8-packets-and-joining.md`),
so joining, coming back and repair need no form of their own.

| Part | File in `src/session/` | Result |
| --- | --- | --- |
| Records, index, reading and writing the file | `store.goose` | the only code that touches files |
| What a snapshot is made of, autosave, opening, going back | `save.goose` | `open`, `autosave`, `save`, `save_point`, `go_back`, `keep`, `kept`, `recording` |

## 2. The file only grows

ARCHITECTURE §12.4 asks for two things: only changed regions are written again, and a crash never costs more than the newest
save. Both together mean: **nothing that is written is ever changed.** A save appends what is new and then an index that says where
everything lies. An index counts only when it is complete and correct. So a save that was cut off never happened, and the one
before is still there, whole. The temporary name with flush and rename is used where a file is written whole: for a new world and when a
file is tidied up (§6).

```
"AGONWRLD", version (2), zeros (6)
record    a section: blocks one after the other
record    ...
index     blocks too, then the end mark: "AGONLAST", place of this index (8)
record    ... of the next save
```

- Everything starts at a multiple of 16 bytes. **Block:** `AGBK` (4), stored bytes (4), plain bytes (4), 1 squeezed or 0 not (4),
  hash (8, the first bytes of BLAKE2b of the plain bytes), then the bytes. A block holds at most 64 KB before squeezing, so one
  is made per frame without a hitch.
- **Section:** a name and, for the world, the key of a region. Its record lies in the file once per version.
- **Index:** version, tick, time, name (empty: an autosave), place of the index before it, whether it is complete or only says what
  is different from that one, the save points (name, time, tick, place), then per section: name, key, hash of the content, place, stored size,
  plain size; and the sections that are gone. After 64 differences a complete one is written.

**Opening** reads the last 16 bytes. If they are no end mark, it looks for the last good one from the end backwards. An index is good if
it and all indexes it builds on have the right hashes.

## 3. Sections

| Section | Content | Written |
| --- | --- | --- |
| `session` | everything in `Session` that is part of the exact state: rules by name, people, undo lists, open strokes, selections, jobs, ids, last poses | always |
| `world`, one per region | `world::write` with one key | if `world::regions` gives another hash than the index |
| `world`, level 127 | what belongs to no region, **and the table of all regions with their hashes**: after reading it the world knows what lies in the file, so `world::wanted` can ask for it | always |
| `matter` | `matter::write`: recipes, particles, results on their way | always |
| `logic` | `logic::write` | if its bytes changed |
| `piece:<hash>` | an `.agonpiece` that somebody used | once |
| `mod:<id>`, `pack`, `picture`, ... | `session::keep` | if its bytes changed |

The session section is packed by the same functions as orders (`pack.goose`), with their version in front. An unknown version is
refused with a sentence. When `data::write` exists, this section moves to it, so that fields can be added without a new version.

## 4. Saving while the game goes on

All sections are taken at **one tick**, in one frame: copies of bytes, and only of what changed. The matter comes from the
graphics chip some frames later, but as it was at that tick. Then one block per frame is squeezed and appended, and at the end the index.

- `autosave` is called every frame. It starts a save every 60 seconds if anything happened, and one named point every 5 minutes; the
  automatic points of the last hour are kept. `save` (closing, losing focus) does all of it at once.
- `save_point`, `go_back`, `keep` get no world, so they leave a wish: the next `autosave` or the end of the running tick does it.
- **Far regions:** between two saves `world::let_go` hands over regions; they are appended at once and wait for the next index. Before each
  tick `world::wanted` is asked, and what it wants is read from the newest record. If a region is still missing (a guest that has not got it yet),
  `begin_tick` says no and the tick waits.
- **Disk full, or the file cannot be written:** the game goes on, the last good save stays, the player is told (`session::trouble`), and
  the next try is a minute later.

## 5. Going back

A save point is an older index in the same file. `go_back` opens it as the state after the current tick. Later points stay in the list, so
going back can be undone. Guests get the state as if they joined.

## 6. Tidying up

Old versions of records stay until the file is opened or closed with more than half of it (and 4 MB) unused. Then what the newest state, the one
before it and the save points need is copied into `<name>.agon.part`. The old file becomes `<name>.agon.old`, the new one takes its name.
Opening falls back to `.old` if the new file is missing or has no good index, and removes it after the first new save.

## 7. Damage

| What is damaged | What happens |
| --- | --- |
| The end (power went off while saving) | the save before it, at most a minute older |
| A block of a region | an older version of that region from an earlier save; if there is none, the region is as if nobody had been there. The player is told how many |
| `session`, `matter`, `logic` or level 127 | the save before it, as a whole, because they must fit together |
| All indexes | the world cannot be opened, the file is not touched, the player is told |

## 8. Recordings

`AGONPLAY`, version, simulation id, then a complete world file with one state, then the tick, the packed orders of each following tick,
and the check values this device calculated. Every device keeps the orders of the last 2 to 4 minutes (two blocks of 7,200
ticks, before: 3,600), and there is an autosave every minute, so a recording always reaches back at least one minute.
`tools/replay.py FILE` runs it again without a window and names the first check value that differs, with the part (edits, matter, solids, circuits).

## 9. Interfaces

The functions of the contract. Additions, in the block of `ARCHITECTURE.md` §10.10:

```goose
fn trouble(s: const Session&) -> const u8[:];                    // what went wrong with the file, in words; "" if nothing did
struct About { name: u8[..48] = "", tick: i64 = 0, saved: i64 = 0, bytes: i64 = 0, mods: u64 = 0 }   // for the list of worlds
fn about(file: const u8[:], out: About&) -> bool;                // without opening it
fn section(file: const u8[:], name: const u8[:], out: u8[>..]&) -> bool;    // one kept section of a file, "picture"
```

## 10. Verification

| Test | What it shows |
| --- | --- |
| `tests/session/save` | at random ticks of wild play (strokes under way, big undo half done, paused, results on their way): saved, opened in a second world, equal, and still equal 100 ticks of orders later |
| `tests/session/file` | a file cut off at 300 places and with 300 wrong bytes: opens to a state that really was, or says it cannot; never a crash. Only what changed is written. Far regions come back equal. Points, going back, tidying up |
| `tests/session/crash` | a real process that saves all the time is killed with SIGKILL 20 times at random moments; the file always opens to the last complete save. A full disk: the game goes on and says so |
| `tools/replay.py` | a recording of the wild play runs again with equal check values; one with a changed order is caught |

## 11. What I need from others

| From | What | Until then |
| --- | --- | --- |
| WS1 | `app::world_file` gives a whole path (`/…/Agon/worlds/dune.agon`), because the session reads parts of files itself | tests do |
| WS3 | the region of level 127 as in §3; equal state gives equal region hashes on every device | toy does it this way |
| WS4 | `matter::write` called again and again inside one frame must arrive: it submits at the first call and asks for the fence afterwards. `save` on losing focus has no more frames | waits 2 seconds at most, then the last autosave counts |
| WS2 | `data::write` | packed form with a version |
