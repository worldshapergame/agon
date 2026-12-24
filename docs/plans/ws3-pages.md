# WS3 plan: pages, the world for the renderer

Owner: WS3 (Architect). Written before the code, 2026-12-23. The design is `docs/ARCHITECTURE.md` §6; this file says how it is
built. The exact world that pages are made from: `ws3-exact-edits-terrain-regions.md`.

## 1. What it does

Rays need the distance to matter hundreds of times per pixel. Working out terrain and edits that often is too slow. So the
chip keeps **pages**: cubes of 8³ cells with ready distances, fine near the eye, coarse far away. Rays ask for the pages they
need, the chip fills them, and nothing is ever loaded or waited for.

A page is exactly a **frame** of the exact world: page level L is frame level L − 4 (in the shaders levels count from 0, so 12 less). So a page holds the same numbers that
matter and tools see, at 9³ places.

**Levels go below 0 too.** §6.1 begins at level 0 (cells of 3.9 mm), which is as fine as a pixel from 4 m on. Nearer than 2 m
the picture would get blurred. So there are 32 levels, −8 (15 µm, sharp from 1.5 cm) to 23 (33,000 km). A level costs only where a
ray asks for it.

## 2. What lies in memory

One buffer (`AT_WORLD + 1`, `shaders/world/pages.glsl`) and one 3D texture `R16f` (`AT_WORLD + 2`).

| Part | Phone | What |
| --- | --- | --- |
| head | 1,024 words | sizes, frame number, the eye's free ball, queues with the numbers for indirect work, per level where its window lies |
| windows | 32 × 32³ words | for every level a cube of 32³ blocks (a block: 8³ pages) around the eye: one word per block |
| lists | 2,048 × 1,024 words | two words per page (its state; its plate or its dust), only for blocks with a surface that somebody looked at. At most 1,092 were seen lately in any test, also with 6,000 balls in the air |
| records | 32,768 × 64 words | per baked page: 4 recipes, 2 bits for each of 9³ places, who owns it, when it was last seen, bricks of clear matter, room for heat |
| clear | 2,048 words | one bit per recipe: light goes through it |
| pool | 288³ texels | 32,768 bricks of 9³ distances in cells, −4 to 4 |

A **word** of a block or a page says one of: *unknown* (nobody asked yet), *free*, *solid* (with its recipe), *list* / *baked* (with its
number); and two marks: *asked* (it waits for its turn), *stale* (an edit changed it: still good to look at until the new one is
there).

- A free block knows how far the next matter is from its middle, up to 4 blocks. So a ray leaps, and blocks in open air need no
  neighbours that are known.
- A free page knows the distance at its middle and which way it grows. Soft shadows read that like a distance.
- **The plate** (second word of a baked page): two parallel planes. All of the surface in the page lies between them, also what only finer
  levels show, and what lies up to 1.5 cells beside the page. So a ray knows after one look whether it can meet something here, and where.
- **Dust**: edits that are too small for a level lie in a block or page. The word says how many levels finer the largest of them is, so a ray
  that needs nothing so fine passes. A free one also says in which of its 8 parts the dust lies, a baked one how many cells it reaches out
  of the plate. `blocks.comp` and `bake.comp` find that in the grids of the index, without looking at every small edit
  (`w_find_dust`, `w_look_for_dust` in `edits.glsl`).

## 3. One frame (`world::prepare_frame`)

Everything runs on the chip. The processor gives the camera, and the boxes of new edits.

| Pass | Does |
| --- | --- |
| `plan.comp` | takes what the rays of the last frame asked for, sets how much work follows, up to the limit per frame |
| `windows.comp MODE=0` | windows moved with the eye: blocks that came in are unknown |
| `windows.comp MODE=1` | edits: blocks and pages in their boxes become stale, those that can be done at once go into the first queue; free blocks near them leap less far. Levels too coarse for the edit get dust, and are made again when a ray meets them |
| `near.comp` | the net: on every level the 4 × 4 × 4 pages around the eye are always there |
| `sweep.comp` | only when few bricks are left: those not seen for the longest time become free |
| `blocks.comp` | one group per block: 512 distances, one per page; free, solid, or a list |
| `bake.comp` | one group per page: 729 distances and recipes |

**Limits per frame** (data, phone): 256 blocks, 1,000 pages. What does not fit waits; the picture is coarser there meanwhile.

**Edits first.** A block or page in the box of an edit is done in the same frame, before the picture. So a stroke is visible in the next
frame, from close to the eye up to far away, on the ground and in open air (`world/building`). Three rules keep that cheap and right:

- Only the pages in the box are made at once (`P_AT_ONCE_IN` in `pages.glsl`, up to three boxes for a level and frame). The other pages of
  their blocks wait for a ray. Before that rule one small ball made thousands of pages at once, now 65 to 200.
- Something new can lie where no ray has needed fine pages. So its blocks are made even if nobody asked for them: from three levels finer
  than the coarsest one that shows it, up to the coarse ones where rays come from.
- What is too much for one frame waits, and its old surface is shown meanwhile, but only if somebody sees it just now. Never an old "all free"
  or "all matter": such a page is unknown until it is made, and rays take a coarser one, which is new already.

**The net.** Rays take coarse pages only far away. So close to the eye there were none, and an eye that turned to where nobody had looked saw
holes for a frame. `near.comp` keeps 64 pages on every level (one group of 64 for a level, some hundred bricks): every place within 390 km is in
one whose cells are at most about a tenth as wide as it is far away. That is coarse, but only for a frame or two, and never a hole.

**Never a wrong "free".** Whether a page is free is decided from one distance at its middle. The landscape is a formula, not a
true distance: between two places it can rise more than its slope says. `w_doubt` (terrain.glsl) gives an upper limit for that from the
layers of the style; Flatten says itself how far its answer holds (`watch` in `shape.goose`, now also on the chip). A page that is baked and turns
out to have no surface gives its brick back.

**After a jump** (start, teleport) all windows are empty. Then `ask.comp` sends one ray per 8 × 8 pixels through the picture and the
passes run, a few times over, before the first picture. So not even the first frame has holes.
This first look goes to the chip in small hand-overs (`look_around`), because the driver of a phone gives up on a piece of work of about two seconds. How much there is to do only the chip knows, so `plan.comp` counts it (a block is as much as
4 pages), stops when a hand-over has enough, and lets the rays ask again as soon as nothing is left. How much is enough, the processor says: what the chip can do in 250 ms, measured from the time for one page. In a game the hand-overs are spread over
frames while the coarse land is seen; in tests all of it is made at once. The look is as wide as the picture and a quarter more. Numbers: "The newest version of WS6 in four worlds" in [ws3.md](../status/ws3.md).

**After a crash of the graphics driver** Agon opens the chip again, and everything that shaders had calculated is gone. `make_pages` sees it by `gfx::renewals()` and begins anew, as after a jump (test `world/lost`).

**When bricks or lists run short**, all cells get a little larger in small steps (`P_SHARP`, `listen` in `pages.goose`): the whole picture gets a
little coarser instead of some places flickering. It goes back by itself. A ray takes cells of 0.5 to 1 times this number, in widths of a
pixel. It is at least 1.4; 2.0 looks nearly like the exact picture and needs 27,000 bricks from 1.7 m, 1.4 would need 43,700.

**What far cells look like.** Every cell takes the material that lies on the ground there, and the noise that makes borders uneven is never
switched off. So the share of grass, soil and rock stays right however large the cells are, and no line runs through the picture where a level ends.

**The first start waits for nothing.** A device that starts this version for the first time has to translate the shaders of the land, on this computer `blocks.comp` and `bake.comp` alone take
2.6 s each. Until 2026-12-24 the start page stood still meanwhile, and a tap in that time was lost: that stopped three landings (`app/shell`, `app/check`). Now `world::warm` begins them beside
the game and says when they are done, and the root program shows the land only then. Measured with an empty cache of the driver, a window of 450 x 900: the buttons are there after 2.3 to 3.0 s
(before 8.0), the first tap is answered after 0.2 to 0.7 s (before 19.7). As long as `LAND` in `src/main/game.goose` is false, nothing of the land is calculated at all: nobody would see it.
Whoever draws the land (`render`) has shaders of its own that can wait in the same way.

**Few places that call a costly function.** A compiler copies every function into every place that calls it, and its time grows faster than the code. Until 2026-12-24 the noise of the ground stood in `blocks.comp` and `bake.comp`
dozens of times, and Arm's compiler needed 19.4 and 16.2 s for them: on a real phone most of the wait before the first picture. Now each noise is called in one place, inside a loop, and it takes 8.2 and 6.0 s. How:

- the corners that the ground is smoothed from are shared by the invocations of a group (`w_column` in `terrain.glsl`): each one calculates some, all wait, all read. So `WORLD_GROUP` must say how many invocations a group has
- the fraying noise is one more layer of the ground, not a call of its own (`w_walk`)
- the edits are walked through once, for all grids (`w_gather` in `edits.glsl`), and applied in rounds of four
- hints for loops ("do not unroll") changed nothing

Whoever changes these files: measure the time of the compiler before and after (`malioc -c Mali-G715`), and run `halves` and `halves_edits`.

## 4. Rays: `shaders/world/trace.glsl`

Places are metres from the anchor of `core::View`, as everywhere in the picture. What the renderer calls (its wishes:
`ws6-spectral-core-and-first-light.md` §2):

| Function | Gives |
| --- | --- |
| `trace_find(from, along, begin, end, wide, inside, met)` | the next surface. `wide`: width of the ray at a metre. `inside`: the clear recipe it goes through, 0: air |
| `trace_clear_way(from, along, begin, end, wide)` | how far a whole beam goes before anything can be in it |
| `trace_normal(from, along, met, wide, inside)` | of what `trace_find` met: away from the surface, to the side the ray comes from, no finer than the ray is wide |
| `trace_normal(p, width, inside)` | the same at any place |
| `trace_recipe(p, width)` | what lies there, 0: air. For the eye: is it in water? |
| `trace_open_from(from, round, along, begin, end, disc)` | from where on the way to a light is free for a whole ball of places: one ray for 8 × 8 pixels, the ray of each pixel then ends there |
| `trace_open(from, along, begin, end, disc, through)` | share of a round light that is seen; `through`: clear matter does not stand in the way |

**From coarse to fine.** The finest level a ray needs follows from its width and from the windows. It begins two levels coarser (a ray to the
sun, which begins at a surface, does not). One look tells it what lies there:

- free, or it passes beside the plate: it leaves the whole page behind, and tries a coarser level next;
- it meets the plate: it goes to that place at once and looks one level finer. On the finest level it needs, or where finer ones would
  change the surface by less than 0.3 of its width, it asks for distances between the two planes;
- dust that it would see: it looks finer, but only in the parts of the page where the dust lies.

If a page is missing the ray asks for it and takes the next coarser one, level by level. What no level knows is empty for this one frame.
Above the highest place of the world (`P_TOP`) nothing is looked for. A ray that skims over the ground for long takes coarser and
coarser pages from its 25th look on, so it always arrives and never leaves a hole.

**Clear matter.** One field that is negative in water and stone alike cannot tell a ray in the water where the stone begins. So a
page with clear matter has one more brick for each clear recipe in it: the distance of that body alone (`WORLD_CLEAR` in `edits.glsl`,
`R_MORE` in `pages.glsl`). The first brick then holds only what light does not go through. In air a ray takes the smallest of them, in
water the way to the end of the water. Which recipes are clear, `world::clear_recipes` is told by whoever loads the recipes.

How a ray goes on: `trace_find` again with `inside = met.clear` and `begin = met.next`, until `met.recipe` is not 0 and `met.clear` is.
`shaders/world/check/clear.comp` does it, in 40 lines, with a simple picture. Four things to know:

- Beside clear matter only a real way through it counts. A ray that nearly touches ice does not see a thin sheet of ice there.
- The normal of a stone in water is that of the stone, not that of the hole in the water: where stone, water and glass meet, the water has a
  corner and the stone has none. With the wrong one, dark lines ran along the bottom of a glass tank.
- At most three clear recipes in one page. A fourth one counts as not clear there. Fillets (`blend`) are made only between matter of the same
  sort: not between water and stone. What the landscape itself is made of counts as not clear.
- A page and its clear bricks live and go together. If one is taken away because bricks run short, all go.

## 5. Interfaces that are added

- `world::clear_recipes(w, list)`; `world::Limits` with the sizes and limits above (phone and PC differ only in these numbers).
- `shaders/world/pages.glsl`: how to find and fill a page, also for `shaders/matter/skin.comp` (WS4).
- Nothing in the contract of §10.1 changes.

## 6. How it is checked

All on lavapipe with the validation layer on.

| Test | Proves |
| --- | --- |
| `world/pages`, `world/pages_edits` | **done**, 12 views. Places in ready pages have the distance of the exact world (to what 9³ samples can show) and its recipe; no page or block that is called free has matter in it, for all kinds of layers and random edits, on all levels |
| `world/rays`, `world/rays_edits` | **done.** Every pixel of 14 small pictures (landscape from 5 cm to 5 km, thin poles, random edits of 1 cm to 1.9 km) is also asked with `world::ray_from`: no ray goes through matter, ends too early or finds nothing where something is; the sun is seen where it should be; no picture costs more than a limit |
| `world/live`, `world/building` | **done.** An eye that runs, turns, flies at 320 m/s, rises to 200 km in 25 frames and jumps up to 1,000,000 km: some rays of every frame are compared with the exact world: never sky where matter is. Balls 0.4 to 900 m away are there in the next frame after they are added, and gone in the next one after they are removed. Hardly anything is made when nothing moves |
| `world/lost` | **done.** The driver gives up (pretended) while a land is on the screen: no hole in the very next frame, when the same world goes on and when it is opened again |
| `world/clear` | **done.** Rays that go on through water, glass and ice: a glass tank with a stone, a bubble and ice in it, from outside and from in the water, and four heaps of 36 balls and blocks of 2 cm to 2 km. The ray of one pixel in nine is compared with what the shapes themselves say, all along its way. Then with a pool 21 times smaller than on a phone, on a flight: no brick may belong to two pages |
| `world/sharp` | **done.** At the size and with the limits of the phone: the last picture on the way is compared with the same one after standing still. Turning 120° a second: up to 0.7 of 255 apart, up to 7 % of the pixels had to do with cells two or more levels coarser (at the side where new land comes in). 320 m/s at 90 m: 1.2 to 1.4, and 0.2 %. At 2 km: 0.04, and 0.1 %. Running among 6,000 balls: 0.3 to 0.6, and 1.3 %. Cells stay about two pixels wide (at most 2.25) |
| `world/empty` | **done.** A world that nobody opened (its file is damaged): every function answers, the picture shows flat ground, and opening it afterwards works |
| pictures | the same views through pages and straight from the exact world, looked at side by side |

**Cost.** `world/view` counts looks and samples at the size of the phone (1200 × 540), also how long 16 rays that run together wait for the
longest. `tests/world/tools/cost.py` asks Arm's compiler (2026.7, Mali-G715) for the cycles and counts with 7 cores at 890 MHz:

| Eye above the ground | Looks: eye, sun | Samples of the eye | Eye and sun together |
| --- | --- | --- | --- |
| 1.7 m | 7.3, 4.9 (before plates: 43.9, 86.8) | 7.8 (38.6) | 2.8 ms |
| 60 m | 9.1, 6.1 | 10.3 | 3.3 ms |
| 300 m | 7.6, 6.7 | 10.0 | 3.1 ms |
| 2 km | 8.8, 4.3 | 15.2 | 3.1 ms |
| 20 km | 5.1, 2.3 | 14.6 | 2.1 ms |

Where no clear matter is, it costs nothing extra (counted again after it came). A ray through a tank of water looks for up to eight surfaces
instead of one, and costs as much more; what the renderer allows of that is its decision.

Not in it: one beam for 8 × 8 pixels (about half a look per pixel), normals (2.65 cycles each), bounce rays. docs/PLAN.md §5.1 counts 2.3 to 3.4 ms for all
rays, 4.5 ms with cache misses. **These are counts, not measurements: no phone has been tried.** `bake.comp` got slower with plates and dust; how
much on the phone is not known.

## 7. Not in this step

Pages of moving pieces and of awake matter, the endless sea, heat. Their room is kept.

## 8. What a finger draws is seen at once

A stroke becomes a real edit only when the session says so: at once on the own device, some ticks later when somebody else is the host. Until then it is a **preview**
(`src/world/preview.goose`).

- It lies in the shared memory like an edit, above all others in the order. So the chip draws it with the same code, and it looks as the real one will.
- Everything that is asked on the processor leaves it out, in one place (`take_from` in `index.goose`). So no body stands on it, no ray meets it, and it is in no file and
  in no number of the world. It may differ from device to device.
- `preview(w, number, edit)` begins or changes it, `preview_point(w, number, point)` lets a stroke grow, `preview_end(w, number)` takes it away. The caller chooses the number, one for
  every finger. Call `preview_end` in the same frame in which the real edit has arrived: then nothing blinks.
- The same values again cost nothing: nothing is made anew.

`tests/world/preview_test.goose`: a hole and a stroke that grows by a point in every frame. 24 frames: at most 6 of 57,600 pixels differ from the real edits, from the first frame on; 5 when the real
ones arrive and the previews end; about 11 µs a frame. 2,000 strokes that were given up leave no word of memory and no pixel behind.

Smooth, Sharpen and Grab have no preview yet, because they do nothing yet.

**Who calls it** (2026-12-24). `src/session/shown.goose`: once in a picture `session::show_own` goes through the own commands that have no answer yet and shows strokes and shapes (not
yet: matter, pieces, changes of old edits). So whoever draws only calls `session::submit`. Three things that had to be right:

- **One half real, the other half not.** While one draws, the host answers the beginning of the stroke. A second stroke on top would be one soft edge on another. So the preview moves to
  the place of the real stroke in the order: both are parts of one stroke, on both halves, and where they lie on each other nothing changes. Its parts have numbers from 2^20 on.
- **It keeps its first points** until the whole stroke is answered. Making the rest anew in every tick was more than one picture can hold: up to 1,600 of 57,600 pixels were one tick late.
- **The newest change first.** Three changed boxes per level are made in the same picture. The real end of a stroke shows nothing new, the preview does; it is told last and made first.

`world/strokes`: a guest draws three strokes at once and a ball, the host answers after 170 ms. Compared with drawing without a way: on average 14 of 57,600 pixels differ, 216 at worst (a tip that
comes one picture later); without previews 5,756 and 8,935. It costs 8 µs in a picture. A shape that the host refuses is gone with the answer.
