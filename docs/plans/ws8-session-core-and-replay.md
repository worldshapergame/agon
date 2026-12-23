# WS8 plan: the session: commands, ticks, exact replay (step 1)

Owner: WS8. Written before the code, 2026-12-23. Design: `docs/ARCHITECTURE.md` §10.10, §11, §12 and
`docs/MULTIPLAYER.md`; if this file seems to say something else, they win. The other steps have plans of their own:
`ws8-saves.md` (world file), `ws8-packets-and-joining.md` (network), `ws8-player.md` (moving around).

## 1. What it does

Everything that changes a world goes through one list of **orders**. The session collects commands, gives each a tick and a
place, runs the tick in the fixed sequence of §12.2, and keeps what is needed to undo. The same code runs alone, as host, as
guest, in a replay and in a test. Same start and same orders give the same world, to the bit.

| Part | File in `src/session/` | Result |
| --- | --- | --- |
| Types, functions of the contract, the tick | `session.goose` | `submit`, `open_tick`, `run_tick`, ... |
| What each command does, and its undo | `act.goose` | the only place that calls `[session]` functions of other packages |
| Orders as bytes | `pack.goose` | one form for network, replay and save file |
| Places in the frame of a piece | `frame.goose` | exact turning, from `+ − × ÷ √` only |
| Rules and roles | `rules.goose` | the data kind `rules`, numbers for `Command.Rule` |

`world`, `matter`, `logic`, `solid` and `data` are still stand-ins. Nothing waits for them: the code is written against their
contracts, and tests run it with small **toy packages** that keep real whole-number state (§8).

## 2. The life of a command

```
submit ─► inbox ─► order of the tick ─► mods may change or refuse ─► run_tick ─► finished
 (guest: net carries it to the host's inbox and brings the finished list of the tick back)
```

- `submit` returns the player's own number, 1, 2, 3, ... The number is part of the world's state (the newest one the host has
  ordered for each player), so a player who comes back never reuses one.
- The host closes the list at `open_tick`: joins, leaves and rights first, then players by slot and number, then world code. At
  most 64 commands of one player and 1,024 of world code per tick; what is left comes in the next tick. World code that says
  the same thing twice in one tick (same knob, rule, voltage, piece, material value) keeps only the newest.
- Every command is checked twice. **Shape** (`fit`): numbers in range, before it is taken at all, so nothing from the network
  is trusted. **Meaning**, while the tick runs, from the state alone: is it allowed, does the thing still exist, is it
  too much. Every device comes to the same answer, so an order that is refused does the same nothing everywhere.
- Only the answer of a mod's `on_action` cannot be recalculated by guests. It travels as `Order.refused`, with the new field
  `Order.why` (an addition to the contract: `Refusal` needs a reason).
- A newer `Pose` replaces an older one that is still waiting.

## 3. One tick

`open_tick` takes in what the chips found out in tick − 4 and may have to try again, because an answer is still on its way
(own GPU) or a region still in the file. It remembers how far it came, so nothing is taken in twice. Order inside the tick:
stored cells, places of pieces, bends, broken parts (each gets the next free id), then readings and events. Bodies of players
(pieces 1 to 16) are never moved by results.

`run_tick` executes the orders, continues big jobs (§5), runs circuits and matter unless the world is paused, and writes the
tick into the history. While paused, brushes wait (at most 4,096) and act when matter goes on.

**Ids.** One counter for edits, pieces and parts, starting at 64. World code takes ids from 0x80000000 up with `reserve`. Every
device moves its own upper counter past every id it sees, so the next host never gives one twice.

**Clock.** Alone and as host at about 60 Hz: one tick per frame, corrected only when a whole tick is missing or too much; at
other rates by time. At most 4 per frame; time beyond that is dropped. A guest follows the newest list it has, 2 to 8 ticks behind it
(from the measured unevenness), changes speed by at most 5 %, and runs up to 8 ticks per frame to catch up.

**Check values** at the end of every 30th tick: edits and bricks (with rules, people and undo lists of the session), moving
matter, solids, circuits. Matter and solids answer a few ticks later.

## 4. Strokes, places, selections

- A stroke with an edit act (`Add` to `Paint`) is **one edit** of shape `Stroke` that grows; `radius` × pressure gives the radius
  of each point. A stroke with a matter act (`Pour`, `Take`, `Heat`, `Charge`, `Push`) is one `matter::Brush` per point; a finger
  that stands still sends points with step 0. `amount` × pressure is the strength, `along` the direction.
- `StrokePoint.step` counts in 1/1,024 cell of the brush's level, like `world::StrokePoint`. The session adds the steps as
  whole numbers and converts once, so rounding never adds up. At most 4,096 points per stroke and 4 strokes at once per
  player; the radius is at most 1,000 cells of its level (a bigger brush uses the next level).
- **Frame of a piece:** a place `p` in it lies in the world at `at + turn × (scale × p)`, `p` counted from cell 0. Brushes on a
  moving piece are turned into the world when they act.
- **Selections** are lists of picked things per player and group: bricks of cells (one piece as source per group), shapes, pieces,
  parts. At most 16,384 things and 4 groups per player; a fifth group drops the oldest.
- `MovePicked.to` is where the selection's own frame goes: `at` 0, no turn and scale 1 mean "where it was". Cells become a new piece
  there; whole pieces, single shapes and parts in the selection are moved by the same turn. Parts whose place lies in the
  picked cells go along.

## 5. Undo

Each player has a list of up to 512 entries, newest last. Every entry owns a small list of **deeds**: what to do to turn it
around. Doing a deed writes the deed that turns *it* around, so undo and redo are one function that flips an entry.

| Done | Turned around by |
| --- | --- |
| shape or stroke added | remove it; and back: add it with the same id and all its points |
| shape changed or removed | the old values |
| brush on matter (`Pour`, `Take`, `Heat`, `Charge`) | the opposite brush at the same places. `Push` and `Take` of unknown matter cannot be undone |
| selection moved | cells: the new piece goes back to where it was; things: their old places |
| selection or piece deleted | the piece from its own bytes, with its parts and wires (up to 1 MB) |
| part placed or removed, wire, knob, rule, material value | the opposite, with the wires that hung on it |

- **Big changes are spread** over ticks by the session: 512 small steps per tick (a shape, a point of a stroke), the same for
  everyone. A job in progress is part of the state, so a guest can join in the middle of it.
- A new action drops the entries that were undone before it. `Undo` with entry 0 turns around everything that player did
  (the owner's tool). Somebody else's work needs the right `others`.

## 6. Rules and roles

`mods/agon.base/rules/*.json`, items `world`, `player`, `avatar`, `roles`, `limits`. Each value is a decimal in SI units with a name,
used as `gravity` or `world.gravity`. The four roles are steps, so a role is one number per ability: the lowest right that has it
(`owner` 0, `builder` 1, `player` 2, `watcher` 3). Numbers of rules follow the order of the fields in `rules.goose`; saves store
names, so fields can be added anywhere later.

## 7. Replays

**History:** every device keeps the packed orders of the last 7,200 ticks at least (two minutes: a broken connection is kept for one, and there is an autosave every minute), 14,400 at most. A **recording** is a snapshot and the orders since then:
`AGONREPLAY`, version, simulation id, snapshot, then per tick the packed list, and every 30 ticks the check values that this
device calculated. `tools/replay.py FILE` runs it without a window and compares the values. In the finished game it is part of a bug report.

**Packed orders** (`pack.goose`). A list is a row of groups, one per player: a byte with the slot and how many orders follow, the first number if it is not
the next one of this player, then the orders. An empty tick has no byte at all. An order is a byte that says what follows, then its fields. Whole
numbers have variable length (zigzag, 7 bits per byte), short texts carry their length.

- **Short forms** for what comes 30 times a second: the place of a player, a point of a stroke, the hand that carries something. They hold only the
  difference to the last one of this player, or to going on like the last one, whichever is shorter: three numbers of 0, 5, 8, 10, 13 or 16 bits each. So a
  pose takes 4.4 bytes on average, a point 5.0, carrying 3.7, with the head of the group (before: 17, 16, about 30).
- What they are compared with is the **trail**: per player the last number, place, step, look, stroke, piece in the hand. It is part of every snapshot and
  recording, so whoever begins there reads and writes the same bytes. That matters, because the bytes of every list go into the check value.
- A version number stands in front of every history; an unknown version is refused.

## 8. Verification

Toy packages in `tests/session/toy/`: same contract, small real state (lists of edits, pieces, stored cells, grains that
move and answer four ticks later, wires), and a check value over all of it. The same tests run again with the real packages when they arrive.

| Test | What it shows |
| --- | --- |
| `tests/session/commands` | every command does what §12.1 says, is refused for the right reason, and undo and redo give back exactly the same check value |
| `tests/session/pack` | every command and every one of the 94 short forms survives packing; random bytes and cut lists never crash and never give a value out of range; the sizes of `MULTIPLAYER.md` §4 |
| `tests/session/replay` | 3,000 random ticks of 4 players, recorded and run again from the start and from a snapshot in the middle: all check values equal. Control: one changed order must be noticed |
| `tests/session/rights` | what each role may do; range checks; floods are spread, never lost |
| `tests/session/clock` | ticks per frame at 30, 60, 90, 120, 144 Hz and with hiccups; a guest keeps its distance |
| `tests/session/frame` | turning there and back; the same bits in debug and release |

## 9. What I need from others

| From | What | Until then |
| --- | --- | --- |
| WS3 | `world::regions`/`write` with a region of level 127: everything that belongs to no region | toy does it this way |
| WS3 | a way to take a `detach` back; `add` with a known id returns to its old place (already in WS3's plan) | the piece goes back to its place and stays a piece |
| WS5 | `logic::place` with an id that exists changes the part and keeps its wires | toy does it this way |
| WS4 | `matter::late` answers "nothing" for ticks without a step (pause); a better undo of `Take` | opposite brush |
| WS2 | how several structs in one folder (`rules/`) are read with `data::table` | one flat struct, the row's name chooses the fields |
