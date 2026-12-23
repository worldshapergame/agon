# WS3 plan: the exact world: terrain, edits, index (steps 1 and 2)

Owner: WS3. Written before the code, 2026-12-23. Design: `docs/ARCHITECTURE.md` §3, §10.1, §11. Assignment:
`docs/WORKSTREAMS.md` §6. The later steps get their own plan before their code: `ws3-pages.md` (step 3),
`ws3-pieces.md` (4), `ws3-storage.md` (5 and 6).

## 1. What it does

One function answers "how far is the next solid surface from here, and what is it made of?" for every place of an endless
world. It exists twice, in Goose for the processor and in GLSL for the graphics chip, and both give the same bits.
Everything else is built on it: pages for the picture, walls for matter, walking, tapping.

| Part | Result |
| --- | --- |
| Terrain | any landscape from a seed and a style; nothing is stored |
| Edits | balls, blocks, tubes, rings and strokes that add, remove, paint, flatten and grab, from 0.1 mm to a planet |
| Index | finds the few entries near a place among millions, in the same short time |
| Questions | `distance`, `raycast`, `ray_from`, `sdf`, `connected` on the processor, without waiting for the chip |

*Smooth* and *Sharpen* are accepted and kept, but have no effect before step 5: their results are bricks.

## 2. The main idea: exact corner, small decimals

A 32-bit decimal has 24 bits. A hill of 10 km calculated with it is right to about 1 mm, one of 1,000 km to 10 cm: close to
the eye that would be rough like sandpaper, and shaking far from the middle of the world. So no large number ever becomes a
decimal:

- A place is always asked inside a **frame**: a brick of 8³ cells of a **level** (cells of 1/16 m × 2^level). Frames lie on a
  fixed grid of the world, so every device uses the same one.
- Everything between the corner of the frame and a shape or a noise lattice is calculated **once per frame in whole
  numbers** (64-bit differences, products and squares). What is left for the decimals is the way from the corner to the
  place: at most 8 cells.
- So the error is about a millionth of a frame, whatever the size of the shape and wherever in the world. The same
  brush stroke is smooth at 1 cm and at 1,000 km.
- It is also cheap on the chip: the whole-number part is shared by the 512 or 729 places of a brick or a page.

Example, a ball: `|v|² − r²` at the corner is one exact 64-bit number `A`. At a place `δ` away the distance is
`(A + 2·v·δ + |δ|²) / (|v + δ| + r)`. No two large decimals are ever subtracted.

**Rules of the function** (part of its definition, the same in both halves):

1. The answer is right up to 4 cells of its level. Farther away it says 4. Who wants to know more asks on a coarser level.
2. Edits whose half size is below 1/4 cell of the asked level do not count, and neither do terrain layers lower than that.
   So a question never costs more because of dust.
3. The order of entries is the order in which edits were made. An edit that was removed and comes back (redo) returns to
   its old place in the order.

Levels go from −15 (cells of 2 µm) to 31 (134,000 km).

## 3. Terrain

A style is a list of layers, run by a small interpreter. Every layer uses noise on its own turned lattice, hashed from the
64-bit cell, so nothing repeats and no direction is special. Heights are added as whole numbers.

| `noise` | What it makes |
| --- | --- |
| `smooth` | hills |
| `ridge` | mountain ridges with sharp crests |
| `billow` | rounded heaps, dunes |
| `valley` | river valleys: lines cut into the land, `width` says how wide |
| `terrace` | steps and cliffs: the height so far is cut into layers |
| `warp` | bends all following layers, so that valleys wind and ridges fork |
| `rough` | 3D noise: overhangs, arches, broken rock |
| `stones` | single stones from pebble to boulder, half sunk into the ground, with flat faces |

Each layer has `size`, `height`, `width`, and may be limited: `patch` and `share` (only in patches of this size that cover
this share of the land), `where` (a formula of `slope` and `height`; it is read into a small table when the style is
loaded, so any formula costs the same on the chip).

`caves` are tunnels of nearly constant `radius` along the lines where two 3D noises are both zero. `covers` say what the
ground is made of: from top to bottom, the first line that fits wins. They ask for `depth`, `above`, `below`, `flatter`,
`steeper`, and `band` for layers of rock; their borders are ragged. `water_level` is the height of the endless sea.

The distance to a landscape is its height difference divided by the steepness at that place.

The style is the data kind `terrain`: a struct with a `describe` function in `src/world/`, the base game's styles in
`mods/agon.base/terrain/`. WS2's data layer reads it. Until it exists, `data::table` returns nothing and the world is a flat
ground; my tests read the same files with a small reader of their own.

## 4. Entries and operations

`add` turns an edit into **entries**: flat records of 32 words, the same bytes on both sides. A shape is one entry, a stroke
one per 16 points. An entry has its exact place, half sizes, turn, blend, operation, material and order.

- A stroke is a chain of balls joined by round links, so a fast finger leaves no gaps. All its parts count as one shape:
  nothing bulges where two parts meet.
- `Add`, `Remove`: smooth minimum and maximum, sharp when `blend` is 0. `Paint`: material only. `Flatten`: towards the plane
  through `at` with the normal of `turn`; `blend` is the soft rim. `Grab`: entries before it are asked at a shifted place, one
  shift per point of the stroke, at most half the radius each.
- Local axes: the length of a tube and the axis of a ring are y. `Block.half` and `Tube.half_len` include the rounding.

## 5. Index

A set of grids, each with cells twice as large as the one before. An entry lies in the grid whose cells are at least as
large as its box, so in at most 8 cells. Every cell also knows which of its 8 parts hold something smaller. So a question
goes down only where something is, and an empty kilometre is passed in one step.

- One hash table (64-bit keys, in 64 separate parts, so that growing never means moving everything), lists of entries in
  their order, entries, stroke points. Flat arrays of 32-bit words, sent to the chip where they changed.
- A new edit costs the same with ten entries in the world as with a million.
- All of it lies in **one** storage buffer for the shaders (`AT_WORLD`), because a shader may only use 12.

## 6. Interfaces

`src/world/world.goose` keeps the contract of `ARCHITECTURE.md` §10.1 word for word. Additions:

```goose
fn material(w: World&, name: const u8[:], recipe: u32);            // which recipe number a material name of a style has
fn materials(w: const World&, out: u8[..48][>..]&);                // the names the styles use; who owns the recipes answers them
fn stroke(w: const World&, id: core::EditId, out: StrokePoint[>..]&) -> bool;
fn at_level(w: const World&, at: core::FinePos, level: i32) -> i32, u32;   // distance in cells of that level (16+16 bits), recipe
fn feed(w: const World&);                                          // sends what changed to the chip; before shaders ask
```

```glsl
// shaders/world/edits.glsl, for WS4 and WS5: at most one storage buffer, exact
WorldFrame world_frame(uvec3 cell_lo, ivec3 cell_hi, ivec3 sub, int level);   // the frame that holds this place
void world_find(WorldFrame f);                                     // collects its entries, once per frame
float world_distance(vec3 at, out uint recipe);                    // at: cells of the level from the corner, 0 to 8
```

Files: `src/world/{world,number,terrain,shape,index,ask}.goose`, `shaders/world/{layout,number,terrain,edits}.glsl`. Functions with
the same name do the same in both languages.

## 7. Verification

| Test | What it shows |
| --- | --- |
| `tests/world/halves` | 10,000 places and more, all operations and shapes, levels −8 to 20, up to 10¹⁵ cells from the middle, a scratch of 1 mm and a brush of 10 km: every bit of distance and recipe is equal on the chip and the processor |
| `tests/world/truth` | the same shapes against a slow reference with 64-bit decimals: error below 1/1,000 cell at every size; a ball of 1,000 km is smooth at 4 mm |
| `tests/world/index` | thousands of random edits, changes, removals: the index finds exactly what a search through all of them finds; undo and redo give the same bits; cost per question stays flat from 100 to 100,000 edits |
| `tests/world/ask` | rays and `distance` against brute force; no ray passes through a wall; `connected` against a plain fill |
| Pictures | drawn from the exact function by a test shader before pages exist: a landscape, stones, a cave, every shape and operation. I look at them |

What only the user's phone can show: speed, and that its chip gives the same bits. The page Check this phone gets the
halves test from me as a function (`world::check_halves`).

## 8. The steps after this one

- **Pages** (step 3): the same functions bake 9³ samples per page; rays ask for pages; previews.
- **Pieces** (step 4): every piece is a list of its own in the same index. Its frame is turned and scaled exactly like the
  shifted places of `Grab`.
- **Storage** (step 5): bricks are entries too. An edit belongs to one region by its place and size.
