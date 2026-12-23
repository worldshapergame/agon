# WS6 plan: spectral core and first light

Owner: WS6 (Prism). Written before the code, 2026-12-23. The design is `docs/ARCHITECTURE.md` §7; this file only says
how WS6 builds its part, in which order, and how each piece is checked. The yardstick is a second plan:
`ws6-truth-pictures.md`.

## 1. What this delivers

1. **Spectral core**: Specter's 8 wavelengths in Goose and GLSL, colours to spectra and back, the sun, measured metals
   and clear bodies.
2. **Sky and sun** from air, haze and ozone, made anew when the sun moves.
3. **First light**: the passes of §7.1 from eye ray to screen, with remembered light.
4. **First materials**: matt, polished, metal, glass, water, glow.
5. **First shadows**, soft as wide as the sun is, and **first caustics** through glass and water and off metal.
6. The kind `light`: every number above that a player could want to change.
7. **Measurements**: every pass through Arm's offline compiler for the Mali-G715, against `PLAN.md` §5.

Not in this step: moving pieces and awake matter, smoke and fog, mods' shader hooks compiled on the device, speed
control on a real phone. Their places are kept.

## 2. The door to the world

`shaders/world/trace.glsl` does not exist yet. So all passes reach the world through one file,
`shaders/render/world.glsl`, and nothing else. Today a small **stand-in** is behind it: bodies made of balls, half spaces
and bars, as distances, in one buffer (`src/render/stand_in.goose`). When WS3 lands, only this file changes and the
stand-in goes.

What the picture needs from `trace.glsl`:

| Function | Gives |
| --- | --- |
| `find(from, along, begin, end, wide, inside)` | how far to the next surface. `wide`: how wide the ray is at a metre; it may stop when the distance is smaller. `inside`: the clear recipe it goes through, or none |
| `normal_at(p, wide)` | from the distances, no finer than the ray is wide |
| `recipe_at(p)` | what is there |
| `open_to(from, along, end, disc)` | which share of a round light of this size is seen, **and** whether something clear stands in the way |

**One thing WS3 has to know now:** a ray that enters water must find the stone in it, and a ray inside glass the air
behind it. So inside clear matter the distance has to be that to the next *other* recipe, not only to the next air. One
field that is negative in water and stone alike cannot give that.

## 3. Light

**In 8 wavelengths until the end of a ray**, as shares of daylight (D65), as Specter has them. Then 3 values.

**Sun: one ray, no noise.** A ray to the middle of the sun keeps the smallest distance to anything on its way, compared
with how wide the sun's disc is there. That says which share of the disc is seen: exact behind a straight edge, close
elsewhere. Distances are kept inside matter too, so the dark half of the soft edge comes out as well. So the strongest light
in the game needs neither a filter nor luck.

**Bounce: one ray for 2 × 2 pixels, spread by a plan.** 4 × 4 neighbouring quads share out the half sphere above a surface:
each takes another sixteenth of it, and every frame they swap. The filter then averages exactly 4 × 4 quads on the same
surface. Wherever that window lies, it holds every sixteenth once. So what is left of the noise is small before the first
frame is added to the next. The ray ends by reading remembered light, or in the sky.

**Reflections.** Smooth surfaces take the quad's ray before rough ones. What is polished keeps its reflection apart
from its matt light; the filter leaves mirrors sharp and averages as wide as the gloss is.

**Glass and water.** The eye ray goes through, bends, and what is behind becomes the pixel's surface, with what the glass took
in its colour. The quad's ray goes the way the first face mirrors.

**Remembered light** (`memory.glsl`). A patch is a cube of space (0.25 m near the eye, doubling with distance) and one of 6
sides. It holds the light that arrives there in 8 wavelengths. Patches are made where a ray asks for one, look around with
one ray per turn (about 4,000 per frame, new ones first), and are forgotten when nobody asks. 131,072 places of 32
bytes, 4 MB. Until WS3's pages exist they lie in a hash table of their own; the 6 sides and 8 wavelengths are those of §7.1.

**Caustics** (`caustics.comp`). `ARCHITECTURE.md` §7.1 has no pass for them and §7.2 does not name Specter's files for
them; the job of WS6 does. It is one more row in the table of passes, built after Specter's way with less of
everything:

1. A plane that faces the sun is divided into tiles around the eye, small near it and twice as wide with each level. A few
   paths look into every tile in turn; where one meets something clear or mirroring, the tile is marked.
2. Marked tiles share a fixed number of paths. A path carries the sun's light on its share of the tile, and two neighbours
   that say how that share is stretched on the way. Where it lands, its light is spread over just that area. So few paths
   give a smooth picture, and a focus is as bright as it has to be.
3. Glass parts the wavelengths: a path that is bent by something that disperses goes on with one of four groups.
4. The light lands on patches of the surface about two pixels wide and is averaged over up to 32 frames, over few where
   something moves.
5. A matt surface that sees the sun only through something clear takes this light instead of the sun's.

**Sky.** For each way in the sky the table holds 8 values without the light that haze scattered once, and 8 of that
light before its direction counts, so that the glow around the sun stays sharp. The light scattered more than once is
**not** taken from Hillaire's shortcut: measured against exact light it is up to 28 % off for this air. It is worked out
by orders of scattering for the plain layered air, in the background, when the air changes.

**The eye.** Lux and candela as they are outside, a meter, an eye that adapts, a tone curve, dither.

## 4. Passes and images

Inner size half the output on a phone. Every pass is a row of a table (name, shader, `after`).

| # | Shader | Threads on the phone | Does |
| --- | --- | --- | --- |
| 0 | `sky.comp` | 48 × 32, only when sun or air change | the sky's table |
| 1 | `start.comp` | 68 × 150 | how far eye rays may jump |
| 2 | `primary.comp` | 540 × 1200 | eye rays, through glass and water |
| 3 | `light.comp PASS=0` | 540 × 1200 | sun or lamp on the pixel's surface, sky, glow |
| 4 | `light.comp PASS=1` | 270 × 600 | bounce and reflection |
| 5 | `learn.comp PASS=0,1` | 131,072 short, 4,096 long | remembered light |
| 6 | `caustics.comp PASS=0…3` | 2,048 looks, 8,192 paths | caustics |
| 7 | `filter.comp` | 540 × 1200 | bounce light on one surface, joined with colour and haze |
| 8 | `gather.comp` | 1080 × 2400 | the last frames, at output size |
| 9 | `final.vert/.frag` | 1080 × 2400 | exposure, tone, dither |

A bounce ray is a thread of its own and not one pixel in four of `light.comp`: a chip works on 16 pixels at once and would
wait for the four that trace.

| Image | Format | Bytes per inner pixel |
| --- | --- | --- |
| distance along the eye ray | `R32f` | 4 |
| normal, gloss, kind | `R32ui` | 4 |
| surface colour (with what glass took) | `Rgba8` | 4 |
| motion | `Rg16f` | 4 |
| direct light, before the filter | `Rg11b10f` | 4 |
| bounce, matt and glossy | 2 × `Rg11b10f` at half size | 2 |
| joined picture | `Rg11b10f` | 4 |
| how many frames are known here | 2 × `R16f` | 4 |

30 bytes per inner pixel (limit 32) and 2 × 4 per output pixel for the history.

## 5. Files

| File | What |
| --- | --- |
| `src/render/render.goose` | The contract of §10.4: images, table of passes, one frame |
| `src/render/spectral.goose`, `shaders/render/spectral.glsl` | 8 wavelengths, colours and spectra |
| `src/render/sky.goose`, `shaders/render/sky.glsl`, `sky.comp` | air, sun, sky |
| `src/render/looks.goose`, `shaders/render/optics.glsl` | recipes as light sees them: metals, glass, water, gloss |
| `src/render/display.goose`, `shaders/render/final.*` | the eye |
| `src/render/light.goose`, `mods/agon.base/light/*.json` | the kind `light`: `sky`, `sun`, `eye`, `look`, `quality` |
| `src/render/stand_in.goose`, `shaders/render/world.glsl` | the stand-in and the door |
| `shaders/render/{memory,caustics,random,common}.glsl`, `hooks.glsl` | shared parts; the mods' hook points, empty |
| `tests/render/` | see §7 |

## 6. Order of work

1. The truth renderer's fault with rough metal (its plan, §4).
2. Spectral core, metals, clear bodies; tests against values computed by Specter itself.
3. Sky; test against the exact sky.
4. Eye rays, sun, final pass: the first picture.
5. Bounce, filter, gathering, remembered light. This is the riskiest part: noise is measured, still and walking.
6. Glass, water, reflections, caustics.
7. Measurements of every pass; what is too slow is made faster before anything is added.

## 7. How it is verified

| Test | Must be |
| --- | --- |
| `spectral` | equal to Specter's own numbers (its Rust code was run once, the numbers are kept): colours, spectra, metals, gloss |
| `sky` | the sky's light beside the exact sky, high and low sun: within 5 %. Sun and sky in lux beside the truth |
| `golden` | still scenes beside their truth pictures: colour difference CIEDE2000 with a median under 1.5; mean light within 3 %; the light in a caustic within 10 % |
| `calm` | noise in the finished picture, standing and walking: change from frame to frame against the picture that thousands of frames give |
| `budget` | every pass through Arm's offline compiler, if it is installed: cycles times threads against the table below |
| by eye | screenshots of every step at phone size, looked at closely, next to the truth |

**Budget on the slowest phone** (6.2 billion core cycles per second; `PLAN.md` §5). Caustics have no line there, so they
must fit into "shading and remembered light":

| Part | Limit, million core cycles |
| --- | --- |
| start, eye, sun and bounce rays | 21 |
| shading, remembered light, caustics, sky | 3.6 |
| filter, gathering | 9.7 |
| final picture | 2 |

Rays through the stand-in cost another amount than rays through WS3's pages. So for rays the *steps* are counted, and
one step is taken as the 0.93 cycles measured for pages.

**No phone is here.** Everything about speed in this plan is an estimate until someone runs it on one.
