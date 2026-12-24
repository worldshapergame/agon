# WS3 plan 4 — Pieces: things that can move

What this is for: `docs/ARCHITECTURE.md` §3.2. Written on 2026-12-24 after reading both halves of the world. **Steps 1, 2, 3, 4 and 6a are built** (see §5): a piece can be put down, turned, made larger,
moved, taken away, brought back and copied; it is solid and seen; it is saved; a loose one falls, tips over, rolls, comes to rest, and can be carried.

## 1. What a piece is

A list of edits of its own, with a place, a turn and a scale. The ground is piece 0. A piece starts with empty air instead of the landscape. What is cut out of a piece is cut out
of that piece only: a hole in a door is no hole in the wall behind it. And a hole in the ground does not cut the door that stands in it.

## 2. One rule more in the sum of all edits

Now a place goes through all edits near it, in their order. With pieces there are groups:

    ground:   the landscape, then all edits of the ground, in their order  -> value g
    piece 1:  empty air, then all edits of piece 1, in their order         -> value a
    piece 2:  ...                                                          -> value b
    the world: the smallest of g, a, b, ...

- Groups never lie in each other, so one more number is enough on both halves: the smallest value of the groups that are done. Where the next item belongs to another piece, the group is
  closed and a new one begins with air. Where no piece is near, that costs one comparison per item and nothing else.
- The order of the pieces does not matter, only the order inside of each. So a piece that comes later than others gives the same on every device.
- Whose material counts is decided by the smallest value; when two are equal, the piece with the smaller number.
- `steep`, `free` and the values for clear matter (`w_apart`) are joined in the same way.

## 3. Entries

- An edit of a piece gets its entries in **world places**: place, turn and size of the edit and of the piece are put together once, in whole numbers, when the piece is put down. So the
  index, the search, `see`, `item_of`, `link_of` and all shapes stay as they are, on both halves, and a resting piece costs no more than the same edits on the ground.
- Points of a stroke are turned one by one from the place of the edit on, not step by step: then rounding does not add up.
- An entry has to say its piece. All 32 words are used, but the upper halves of a place need only 12 of their 32 bits (places go up to 2^43 cells). The other 20 bits of the first two
  hold the number of the slot of the piece: 40 bits, more than enough.
- The lists are sorted by piece first, then by order.

## 4. Moving

`set_piece` of a resting piece writes its entries again (100 edits: about 0.4 ms, by the 4.3 µs of one new edit). That is right for building: move, turn, put down. For things that fall or roll 60 times a second it is
too much, and it would make the pages around them anew in every tick. These get pages in their own frame (ARCHITECTURE §6.2). That is a step of its own, after this one.

## 5. Steps

Each one can be finished and tested on its own. **Solid and seen come together:** never a piece one can bump into and not see.

1. **Groups on both halves. Done 2026-12-24.** `halves_edits` with three pieces, up to 424 edits in a frame: 0 of 22,464 places differ between processor and chip. `world/pieces`: 20,400 places against
   worlds that hold only the ground or only one piece: 0 wrong. Found on the way: a flag that only one thread of a group knew.
2. **The table. Done 2026-12-24** (`src/world/piece.goose`, test `world/moved`). Turned, larger, smaller, up to 125 km away: 715 places near the surface of 12 things of 40 random edits, at most 1.2 mm beside
   what they are in their own frame. Moved 300 times: the same bits as put down once, not a word of memory more, 0.07 to 0.14 ms for a piece of 40 edits. A door with a cat flap: a body is stopped when it is
   shut or open by 30 degrees, and walks through when it is open by 90; `raycast` says piece, edit and the place in the piece's own frame. The picture is right to the pixel, as if the door were ground.
   `Flatten` reached a little more or less far on a turned or resized piece, because its reach came from a box along the axes of the world. Cured the same day: it comes from the brush itself and grows with
   the piece (`works_in` in `shape.goose`). On the ground nothing changed, except for turned blocks, tubes and rings. Bodies 1 to 16 are not left out of `distance` yet: they have no edits, so there is nothing to leave out. It was planned as: `add_piece` without content, `set_piece`, `remove_piece`, `piece`; edits with `on`; rays say which piece they met; `distance` leaves out bodies 1 to 16. Test: a door made
   of a block with a hole, put down, turned, moved, removed; the picture against the exact rays; a body bumps into it and walks through the hole.
3. **Saving. Done 2026-12-24** (`region.goose`, test `world/again`). All pieces stand in region 127, before the edits, and count in the number of the world. The real session, the real world, a real file: a door with
   a cat flap, a knob and a painted line, standing ajar; closed and opened again: the same number, the same matter at 20,000 places, a body stops at the same 1/1000 mm, the picture is the same. After that both go on: open,
   take away, take back, let it fall: 0 of 675 ticks differ, though the game was closed while the door fell. 557 bytes, each damaged three ways: refused, or read as something else; never half. Files from before are read.
4. **`.agonpiece`: copying a piece. Done 2026-12-24** (`src/world/copy.goose`, tests `world/copies` and `world/again`). `piece_file` writes all edits of a piece in its own frame, `add_piece` puts them down again: turned, larger, elsewhere, in another world.
   `session` wraps the bytes into a file, with the parts and wires on the piece. Nine things of 40 edits: at 36,000 places the copy has the same bits as the thing, beside it and alone in a world. A door with a cat flap, a knob and a painted line: a file of
   142 bytes. Through the real session, on host and guest: the same thing, 0 ticks differ. 731 damaged ones: refused, or read as something else, nothing in the world changed.
   - **Numbers of the edits.** The session gives out one number for the whole piece. The edits in it get numbers from 3 x 2^30 on, counted in the world (`World.copied`). The count is saved and is part of the number of the world, so host, guests and an opened file agree.
   - **Undo** calls `add_piece` with the content for a piece that still has its edits. Then the content is not used, or everything would be there twice.
   - **Materials** stand in front as a list of numbers, 4 bytes each, and the edits point into it. In a game with other mods the numbers mean other materials. So whoever gives a piece to another game has to write the names beside it and exchange the numbers. **Nobody does that yet** (WS8, `piece_wrap`).
5. **`detach`:** cut a selection out of the world. It needs the masks of ARCHITECTURE §3.2, and those need stored cells (`Brick`). The largest step.
6. **Moving.**
   a. **Falling, tipping, rolling, resting. Done 2026-12-24** (`src/world/fall.goose`, test `world/falls`). See §7.
   b. **Moving pages** for what falls and rolls: now the pages around it are made new in every tick in which it moves.
   c. With WS4 and WS5: pieces push each other and matter, joints hold them, water carries them.

Steps 1 and 2 are about one burst of 80 minutes, with the landing.

## 6. For the others

WS8: `world::piece` tells the truth, also after a world was opened. **Asked for, not there yet:** `run_tick` calls `world::fall` once per tick, after `matter::step`, only while time goes on (the exact lines: `docs/status/ws3.md`, "Request to WS8"). WS5: `src/solid` is empty, so falling lives in `src/world/fall.goose`
for now. When yours works, take the call out of `run_tick`; the way, the turning and the calm ticks of a piece are already in the file and in the number of the world (`Lying.go`, `spin`, `calm`).

## 7. How a loose piece falls

- **What it is like** (`weigh`): found once, when its form changes, always in its own frame and never where it happens to lie. So a guest who joins later finds the same bits. Its middle and how heavy it is to turn come from
  12 x 12 x 12 places. It touches with marks: balls with a radius of their own (corners, ends of tubes, the ball of a ball, points of strokes), and up to 150 points on its faces.
- **One tick** (`fall_one`): if nothing is near, one step. Else as many steps as it needs to go not more than 0.4 cells in each, 24 at most. Every mark near something gives a contact; 16 rounds of small pushes stop the way into it, with
  friction 0.6. What comes out is rounded to whole numbers: place 1/32768 cell, turn 1/16384, speed 1/65536 cell per tick. Only + - x / and roots.
- **Sleep:** after 30 calm ticks. It wakes when an edit changes something in the box around it, when a piece beside it moves, or when somebody moves it.
- **In a hand** (`Hand`, test `world/hands`, pictures opened): a hand pulls one point of the piece to a place, in the same 16 rounds as the touches, with eleven times the force of gravity and at 7.5 m/s at most. So it hangs from the hand, swings out, and walls stop it, also when the hand is behind the
  wall. A crate: 0.13 mm from a hand that stands still, 6.5 cm behind one that walks at 1.4 m/s. A board of 2 m hangs down from one hand and lies level in two. Let go, it falls. 1,350 ticks in three worlds: the same bits, at most 0.16 mm deep in something.
- **Limits:** what is hit stands like a wall, also another loose piece. Every material weighs and grips the same. Nothing floats. Thin things faster than about 30 m/s are not met, because nothing gets faster.
