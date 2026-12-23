# WS3 plan: pages, the world for the renderer

Owner: WS3 (Architect). Written before the code, 2026-12-23. The design is `docs/ARCHITECTURE.md` §6; this file says how it is
built. The exact world that pages are made from: `ws3-exact-edits-terrain-regions.md`.

## 1. What it does

Rays need the distance to matter hundreds of times per pixel. Working out terrain and edits that often is too slow. So the
chip keeps **pages**: cubes of 8³ cells with ready distances, fine near the eye, coarse far away. Rays ask for the pages they
need, the chip fills them, and nothing is ever loaded or waited for.

A page is exactly a **frame** of the exact world: page level L is frame level L − 4. So a page holds the same numbers that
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
| lists | 4,096 × 512 words | one word per page, only for blocks with a surface that somebody looked at |
| records | 32,768 × 64 words | per baked page: 4 recipes, 2 bits for each of 9³ places, who owns it, when it was last seen, bricks of clear matter, room for heat |
| clear | 2,048 words | one bit per recipe: light goes through it |
| pool | 288³ texels | 32,768 bricks of 9³ distances in cells, −4 to 4 |

A **word** of a block or a page says one of: *unknown* (nobody asked yet), *free*, *solid* (with its recipe), *list* / *baked* (with its
number); and two marks: *asked* (it waits for its turn), *stale* (an edit changed it: still good to look at until the new one is
there).

- A free block knows how far the next matter is from its middle, up to 4 blocks. So a ray leaps, and blocks in open air need no
  neighbours that are known.
- A free page knows the distance at its middle and which way it grows. Soft shadows read that like a distance.

## 3. One frame (`world::prepare_frame`)

Everything runs on the chip. The processor gives the camera, and the boxes of new edits.

| Pass | Does |
| --- | --- |
| `plan.comp` | takes what the rays of the last frame asked for, sets how much work follows, up to the limit per frame |
| `windows.comp MODE=0` | windows moved with the eye: blocks that came in are unknown |
| `windows.comp MODE=1` | edits: blocks and pages in their boxes become stale, those that can be done at once go into the first queue; free blocks near them leap less far |
| `sweep.comp` | only when few bricks are left: those not seen for the longest time become free |
| `blocks.comp` | one group per block: 512 distances, one per page; free, solid, or a list |
| `bake.comp` | one group per page: 729 distances and recipes |

**Limits per frame** (data, phone): 256 blocks, 1,000 pages. What does not fit waits; the picture is coarser there meanwhile.

**Edits first.** A block or page in the box of an edit that was seen lately is done in the same frame, before the picture. So a
stroke is visible in the next frame. What is too much for one frame stays stale: the old shape is shown until its turn comes, never
a hole.

**Never a wrong "free".** Whether a page is free is decided from one distance at its middle. The landscape is a formula, not a
true distance: between two places it can rise more than its slope says. `w_bulge` gives an upper limit for that from the layers of
the style; Flatten says itself how far its answer holds (`watch` in `shape.goose`, now also on the chip). A page that is baked and turns
out to have no surface gives its brick back.

**After a jump** (start, teleport) all windows are empty. Then `ask.comp` sends one ray per 8 × 8 pixels through the picture and the
passes run, a few times over, before the first picture. So not even the first frame has holes.

**When the pool gets full**, the windows reach less far (`P_REACH`), in small steps: the whole picture gets a little coarser
instead of some places flickering. It goes back by itself.

## 4. Rays: `shaders/world/trace.glsl`

Places are metres from the anchor of `core::View`, as everywhere in the picture. What the renderer calls (its wishes:
`ws6-spectral-core-and-first-light.md` §2):

| Function | Gives |
| --- | --- |
| `trace_find(from, along, begin, end, wide, inside, met)` | the next surface. `wide`: width of the ray at a metre. `inside`: the clear recipe it goes through, 0: air |
| `trace_clear_way(from, along, begin, end, wide)` | how far a whole beam goes before anything can be in it |
| `trace_normal(p, wide)` | out of the matter, no finer than the ray is wide |
| `trace_recipe(p)` | what is there |
| `trace_open(from, along, begin, end, disc, through)` | share of a round light that is seen; `through`: clear matter does not stand in the way, `trace_met_clear` says if there was any |

**Which level.** The finest window that holds the place, or a coarser one if the ray is wide. If a page is missing the ray asks for it
and takes the next coarser one, level by level. What no level knows is empty for this one frame.

**Clear matter.** One field that is negative in water and stone alike cannot tell a ray in the water where the stone begins. So a
page with clear matter has one more brick for each clear recipe in it: the distance of that body alone. The first brick then holds
only what light does not go through. In air a ray takes the smallest of them, in water the way to the end of the water. Which recipes
are clear, `world::clear_recipes` is told by whoever loads the recipes.

## 5. Interfaces that are added

- `world::clear_recipes(w, list)`; `world::Limits` with the sizes and limits above (phone and PC differ only in these numbers).
- `shaders/world/pages.glsl`: how to find and fill a page, also for `shaders/matter/skin.comp` (WS4).
- Nothing in the contract of §10.1 changes.

## 6. How it is checked

All on lavapipe with the validation layer on.

| Test | Proves |
| --- | --- |
| `world/pages` | places in ready pages have the distance of the exact world (to what 9³ samples can show) and its recipe; no page or block that is called free has matter in it, for all kinds of layers and random edits, on all levels |
| `world/rays` | rays through pages end where the exact rays of `world::raycast` end, to a fraction of a pixel, from 1 cm to 1,000 km; none goes through matter |
| `world/live` | a camera that walks, flies and jumps: never a pixel of sky where matter is; a stroke is in the next frame; the pool never runs out; what is not seen is reused; nothing is asked when nothing moves |
| pictures | the same views through pages and straight from the exact world, looked at side by side |

Cost: passes and pages per frame are counted; cycles by Arm's compiler if it can be had. A real phone has not been tried.

## 7. Not in this step

Pages of moving pieces and of awake matter, previews of strokes, the endless sea, heat. Their room is kept.
