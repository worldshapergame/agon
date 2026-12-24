# WS3: saving what was built

**Code:** `src/world/region.goose`. **Test:** `tests/world/regions_test.goose`. **Contract:** ARCHITECTURE §3.4, §10.1.
**Status, 2026-12-24:** edits are saved. Pieces, stored cells and "far regions leave the memory" are not there yet.

## 1. What is saved

The landscape is never saved. A seed and a style make it again. What is saved is the list of edits.

The list is cut into **regions**. A region is a cube of 256 cells of its level. Every edit belongs to exactly one region:

- the one in which the middle of the edit lies;
- of its own level, or of a coarser one if the edit is larger than 256 cells. So an edit never reaches farther than one region
  beyond its own, except strokes;
- edits on a piece belong to region 127. That region has no place. It is always loaded first.

The session looks for a place in the regions of the levels -15 to 31 (`region_at` in `src/session/far.goose`). Both sides must
calculate the same cube.

## 2. The order

Later edits lie on top of earlier ones. So the order is part of the world. Every new edit gets the next number (`World.orders`),
and the number is saved with it. It never changes, also not when an edit moves to another region.

A removed edit leaves a small mark: its name and its number. If somebody takes the removal back, the edit comes back to its old
place in the order, also after the world was closed and opened again.

`add` always begins with an empty stroke. The session sends the points again (undo, redo).

## 3. Has something changed?

Every region has a number that depends on everything in it (its *hash*). The number of the whole world is the sum of all of them.

- It is a sum over the edits, so an edit changes it at once, without looking at the others. A stroke adds something per point.
- The session asks for the number of the world every half second and compares it with the host's.
- A save writes only the regions whose number changed.

## 4. The bytes

One part per region, one after the other. `n` is a number with as many bytes as it needs (7 bits in each).

| What | Bytes |
| --- | --- |
| version (1; region 127: 2, since the pieces are in it; 1 is still read) | 1 |
| place of the region x, y, z | n, n, n |
| its level | 1 |
| length of the rest | 4 |
| only region 127: number of the newest edit; how many other regions there are; for each: place, level, number of its content | n; n; n n n 1 8 |
| only region 127, version 2: how many edits came with a copied piece (`ws3-pieces.md`, step 4) | n |
| only region 127, version 2: how many pieces there are; for each: name, minus the one before; place (cells, then 1/32768 cell); turn; size; 1: loose, 2: it moves; who; and if it moves: its way, its turning and its calm ticks | n; n; n n n, 2 2 2; 2 2 2 2; n; 1; 1; n n n, n n n, n |
| how many edits | n |
| per edit: name, minus the one before; order, minus the one before | n, n |
| per edit: what it does and its form (form 7: only the mark of a removed one) | 1 |
| per edit: which of these follow: turn, blend, strength, recipe, piece, who | 1 |
| per edit: level; place from the corner of the region (cells, then 1/32768 cell); sizes; what follows | 1; n n n, 2 2 2; n ... |
| per stroke: how many points; the points | n; 8 each |

## 5. Reading bytes that nobody can trust

A world can come from a stranger. So `read` first looks at everything and changes nothing. It says no if

- the version is another one, a length does not fit, or something is missing or left over;
- the order does not grow from edit to edit.

A single edit with an impossible level or place, or one that does not belong in this region, comes back as removed. The others
stay. Every size and every turn is allowed: the world can show them all.

Reading a region replaces it. If an edit already lies in another region that is in memory, the bytes win.

Not caught: two edits in different regions with the same order. No honest file has that.

## 6. Opening

1. `create` forgets everything of the world before.
2. `read` of region 127: now the world knows which regions there are, and the number of each.
3. `wanted` names the ones that are not in memory. `begin_tick` says "not yet" until they are all there.

A region that no file has any more is read as an empty one.

## 7. Next

- `let_go`: regions that nobody is near leave the memory. Needs the bodies of the players (pieces 1 to 16), and per region how far
  its edits reach, because a stroke can be long.
- Pieces and stored cells get their own part behind the edits, and the version becomes 2.
