# WS3 plan 4 — Pieces: things that can move

What this is for: `docs/ARCHITECTURE.md` §3.2. Written on 2026-12-24 after reading both halves of the world. **Steps 1 and 2 are built** (see §5): a piece can be put down, turned, made larger,
moved, taken away and brought back; it is solid and seen. **The place of a piece is not saved yet** (step 3), and nothing falls or rolls yet (step 6).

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
   Two limits: `Flatten` with a block, tube or ring as brush, and any `Flatten` on a piece whose size is not a power of two, reaches a little more or less far than on the ground (its reach is a
   power of two, taken from a box along the axes of the world). And bodies 1 to 16 are not left out of `distance` yet: they have no edits, so there is nothing to leave out. It was planned as: `add_piece` without content, `set_piece`, `remove_piece`, `piece`; edits with `on`; rays say which piece they met; `distance` leaves out bodies 1 to 16. Test: a door made
   of a block with a hole, put down, turned, moved, removed; the picture against the exact rays; a body bumps into it and walks through the hole.
3. **Saving:** pieces in the regions and in the number of the world. Test: `world/regions` and `world/saved` with pieces.
4. **`.agonpiece`:** `piece_file` and `add_piece` with content.
5. **`detach`:** cut a selection out of the world. It needs the masks of ARCHITECTURE §3.2, and those need stored cells (`Brick`). The largest step.
6. **Moving pages** for what falls and rolls, together with WS4 and WS5.

Steps 1 and 2 are about one burst of 80 minutes, with the landing.

## 6. For the others

WS8: `world::piece` tells the truth since step 2; until step 3 you have to call `add_piece` again after a world was opened. WS5 and WS4: loose pieces rest until step 6.
