# WS3 plan: the exact world: terrain, edits, index (steps 1 and 2)

Owner: WS3. Written before the code, 2026-12-23, and brought up to date with what was built the same day. Design: `docs/ARCHITECTURE.md` §3, §10.1, §11. Assignment:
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
   So a question never costs more because of dust. A wall counts by its second largest side, a wire by its thickness. What
   is added or painted and counts is at least half a cell thick, so it never falls through the grid.
3. The order of entries is the order in which edits were made. An edit that was removed and comes back (redo) returns to
   its old place in the order.
4. **Everything depends only on the place.** Never on what lies far away, on the level that is asked, or on how the world
   came to be. Two rules follow from that: a blend ends exactly at its radius, and where an `Add` is, its material wins
   ("whoever is deeper wins" would have made a far hole change the material here).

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

What building it taught:

- **Whole numbers for places in the noise.** A lattice cell is divided by 4,096; the place in it is counted from the next
  lower point of that grid. So neighbouring frames, and frames of other levels, calculate from the same point.
- Heights are whole numbers of 1/2^20 cell with a small decimal rest. `where` tables are evened out on fine levels, else
  their 17 steps would show as edges from close by.
- `rough` moves the ground up and down by 3D noise. A true 3D field would cost several times as much.
- **From far**: where a soft brush asks for the ground from more than 4 cells away, small layers fade out with the
  distance. Within 4 cells of the surface nothing changes.

The style is the data kind `terrain`: a struct with a `describe` function in `src/world/`, the base game's styles in
`mods/agon.base/terrain/`. WS2's data layer reads it. Until it exists, `data::table` returns nothing and the world is a flat
ground; my tests read the same files with a small reader of their own.

## 4. Entries and operations

`add` turns an edit into **entries**: flat records of 32 words, the same bytes on both sides. A shape is one entry, a stroke
one per 16 points. An entry has its exact place, half sizes, turn, blend, operation, material and order.

- A stroke is a chain of balls joined by cones that touch both, so a fast finger leaves no gaps. All its parts count as one
  shape: nothing bulges where two parts meet.
- `Add`, `Remove`: joined with a round fillet of radius `blend`, sharp when it is 0. The fillet ends exactly at that
  distance, so an entry can say how far around a frame older matter counts (`need_of`); the usual smooth minimum has no such
  end. `Paint`: material only. `Flatten`: towards the plane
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
- A cell knows for each of its 8 parts the coarsest level at which something in there still counts (4 bits), so a question
  never goes down into dust. A cell with one entry holds it itself; empty cells vanish.
- The memory is one array of words in pieces of 2^n; two free halves become one again. So it stays as large as what was
  needed at most, however often edits and regions come and go.
- **Any number of entries can touch a frame.** The chip works through them in parts, the oldest first (64 or 256 at a time).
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
void world_find(WorldFrame f);                                     // from now on it is about this frame
float world_distance(vec3 at, out uint recipe);                    // at: cells of the level from the corner, 0 to 8
void world_ready();  WMix world_start(vec3 at);  void world_apply(inout WMix m, vec3 at);  bool world_more();  float world_end(WMix m, out uint recipe);
                                                                   // the same for many places at once: see the top of the file
```

A chip copies a function to every place that calls it. The exact function is large: with one call per shader, compiling took
2 s instead of 100 s. So every shader calls it in one place.

Files: `src/world/{world,number,memory,terrain,shape,index,ask,question}.goose`, `shaders/world/{layout,number,terrain,edits}.glsl`.
Functions with the same name do the same in both languages.

## 7. Verification

| Test | What it shows |
| --- | --- |
| `tests/world/halves`, `halves_edits` | landscape, all operations and shapes, levels −14 to 26, up to 10¹⁵ cells from the middle, 0.5 mm to 1,000 km, up to 660 edits in one frame: every bit of distance and material is equal on the chip and the processor |
| `tests/world/truth` | the same shapes against a slow reference with 64-bit decimals: a surface is less than 1/1,000 cell off at every size, the material is right everywhere but on borders |
| `tests/world/smooth` | no steps and no grain in the ground: the slope changes evenly over the borders of frames, down to cells of 15 µm |
| `tests/world/index`, `memory` | thousands of random edits, changes, removals: the index finds exactly what a search through all of them finds; undo, redo and "all edits in one go" give the same bits; a question stays short from 100 to 100,000 edits; no memory is lost |
| `tests/world/ask` | rays and `distance` against brute force; no ray passes through a wall; `connected` against a plain fill |
| `tests/world/look` | a picture drawn from the exact function by a test shader. I look at them |

When two halves differ, `shaders/world/check/steps.comp` shows at which edit it begins.

What only the user's phone can show: speed, and that its chip gives the same bits. The page Check this phone gets the
halves test from me as a function (`world::check_halves`).

## 8. The steps after this one

- **Pages** (step 3): the same functions bake 9³ samples per page; rays ask for pages; previews.
- **Pieces** (step 4): every piece is a list of its own in the same index. Its frame is turned and scaled exactly like the
  shifted places of `Grab`.
- **Storage** (step 5): bricks are entries too. An edit belongs to one region by its place and size.

## 9. Questions on the processor (`question.goose`)

- `distance`: the frame around the place on level 0; when nothing is within 4 cells, on level 2, 4, … with finer detail kept: what
  is thinner than 1/64 of the distance may be missing far away.
- `raycast`, `ray_from`: a ray steps by 0.7 of the free distance. Its frame grows where much is free and shrinks near matter. It sees
  what is as large as a pixel at that distance from its start (cells of 1/1024 of the way). `Flatten` can lift the ground
  suddenly at its rim, so near a rim the ray goes slowly (`watch`). The hit names place, slope, material and the edit that made it.
- `connected`: fills a cube of 64³ cells whose level fits the reach. Cells with a surface in them belong to it as well.

**Solid or liquid.** `liquid_recipes` says which recipes flow (the same list on every device; whoever loads the recipes tells it). `distance` then goes through
them to what is solid. `liquid(w, at)` says which liquid is at a place, 0 for none: ask at the feet and at the eyes. How: beside "everything together" a
second value goes through the same list of edits, only for what is solid. A liquid takes the place of what was there, so there it counts like Remove.
Only where a liquid is nearby; everywhere else nothing changes, not one bit. Rays still stop at the surface of water. Test: `world/liquid`.

## 10. Known limits, and what is planned against them

| Limit | Plan |
| --- | --- |
| Where a soft brush joins two surfaces that are both far away, 7 digits are left: 1/2,000,000 of the brush. A brush of over 1 km looks grainy from less than a metre | with step 5: such a value comes from the corners of a wide cell, so it is smooth |
| A soft brush asks for everything before it within its blend radius, also for the smallest things. A brush of 200 m over a finished town would be slow | with step 5: a fillet sees older matter only down to 1/64 of its radius |
| Thousands of edits in one place make each question there slow | an `Add` or `Remove` that covers a frame completely makes everything before it unimportant; and values at the corners of cells can be kept, as they are exact. Neither changes a bit, so no device has to wait for another |
| `Grab`, `Smooth`, `Sharpen` do nothing yet | `Grab` next, the other two with step 5 |

## 11. Cuts that end exactly at a surface, and the room in openings (solved 2026-12-24)

A wall of 25 cm, and a door cut out of it with a block. `tests/world/flush_test.goose` measures it:

| How far the cut sticks out of the wall | Rays stopped in the open doorway, before and now | Distance to something solid in the doorway (really 50 cm), before and now |
| --- | --- | --- |
| not at all | 235 of 400; **0** | 0 to 12.5 cm; **50 cm** |
| 5 cm on both sides | 0; **0** | 5 to 17.5 cm; **50 cm** |
| 50 cm on both sides | 0; **0** | 42.5 to 50 cm; **50 cm** |

Why it was wrong: matter after a cut is `max(what was there, -cut)`. That never says "free" where there is matter, and it is never larger than the
real distance. But in and before an opening it can be much smaller. Where the wall and the cut end at the same place both are 0, in the open air.

The cure changes **no value of the exact world**, so it cannot make another place wrong. Only the questions got better:

- **Rays** (`march` on the processor, `trace_find` on the chip): almost 0 is not enough any more. The chip looks once just behind the surface
  (`t_behind`): is there matter? On the processor a ray has to be 0.02 cells deep. Just waiting until the ray is inside was tried on the chip: rays that skim over
  ground then ended up to a pixel too late (11 of 7,344). So a ray still stops as early as before, if there is matter.
- **Shadows** (`trace_open`): what comes near a ray of light counts only if there is matter (`t_shades`). Before, the sides of a flush door were speckled.
- **Distance** (`src/world/room.goose`, only within 1 m, only near a cut): is there matter where the value says? Nearly always yes, then it is right. If not:
  1. Every side of every shape near by that has matter behind it gives a distance. The smallest one is the best guess.
  2. The guess is proven. Boxes around the place are looked at, the nearest one first. A box is empty when every shape that adds matter lies beside
     it or was cut away in it. Most boxes are cut through by a side only; what lies behind that side is farther away than the guess, so they are empty at once.
  3. A small box that is not empty holds an edge or a corner that is nearer. Its exact place comes from the two or three sides that meet there.
  A box only looks at the shapes that touched the larger box around it. After 12,000 looks at shapes (about 0.3 ms) the search gives up, and the answer is the smaller one that is certain.
  The first version had no such limit and needed over 2.5 ms for one question between 300 soft edits: `world/liquid` found it.

`tests/world/room_test.goose` compares it with a slow search that knows nothing of edits, in 9 kinds of openings. `tests/world/doors_test.goose` lets the real body
of the player walk through them. In a wide opening more than 1 m from everything the old, smaller value is given, but never less than 1 m.

Tried and thrown away: a small rounding of all cuts (0.6 cells of the frame). The door was clean and no ray stopped, but where several cuts meet the
errors add up to one cell (`truth`), and 17 of 14,688 rays far away were wrongly dark (`rays_edits`).

## 12. How near something can be (`steep` and `free` of `Mix`, found and solved 2026-12-24)

Rays and pages do not only ask for the value. They leap, so they need to know how far a place is **at least** from every surface: the smaller one of `d / steep` and `free`.
Two cases were missing on both halves:

- **Fillets** (`round_off`, `w_round_off`). A fillet of radius r begins where both surfaces are nearer than r. Its own surface lies where `(r - a)² + (r - b)² = r²`. If the two surfaces run
  the same way, it is 0.29 r before both of them. So the value can be larger than the real distance there, up to 1.41 times. The limit is the way after which that sum can reach r².
- **Flatten** (`watch`, `w_watch`): where it lowers the ground, the old ground beside the brush is still there. Only well inside of a brush of full strength the plane is all that is left.

`tests/world/sure_test.goose` takes random places in 36 worlds of soft edits, asks how far it is at least, and looks at places in that ball. Before: 113 of 380,000 times there was matter. Now: 0 of 420,000.
