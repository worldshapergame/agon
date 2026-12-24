# WS6 plan: spectral core and first light

Owner: WS6 (Prism). Written before the code, 2026-12-23; brought up to date with it the same day: §3 to §8 say what is
there now. The design is `docs/ARCHITECTURE.md` §7; this file only says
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

All passes reach the world through one file, `shaders/render/world.glsl`, and nothing else. Two worlds are behind it, chosen
when shaders are built:

- `WORLD=1`, the game's: WS3's `shaders/world/trace.glsl`.
- `WORLD=0`, a small **stand-in**: bodies made of balls, half spaces and bars, as distances, in one buffer
  (`src/render/stand_in.goose`). The test scenes with an exact picture use it (`shows_stand_in: true`), because the exact
  renderer in `tests/render/truth/` knows the same bodies, and because it has what the landscape has not: metal, prisms, waves.

What the picture needs from `trace.glsl` (names as in `world.glsl`):

| Function | Gives |
| --- | --- |
| `find(from, along, begin, end, wide, inside, met)` | the next surface: how far, what, how much the place is off it. `wide`: how wide the ray is at a metre; it may stop when the distance is smaller. `inside`: the clear thing it goes through, or `NOTHING` |
| `normal_of(met, p)`, `look_at(met)`, `moves(met)` | the way out of the surface there; the recipe; whether it moved lately (caustics then keep few frames) |
| `open_to(from, along, begin, end, disc, through)` | which share of a round light of this size is seen; `through`: clear things count as open |
| `clear_way(from, along, begin, end, wide)` | how far a wide bundle of eye rays may jump (`start.comp`) |
| `open_from(from, round, along, begin, end, disc)` | from where on nothing is in the way of any ray to the sun that begins within `round` of here (`sun.comp`) |

**Clear matter:** a ray that enters water must find the stone in it, and a ray inside glass the air behind it. WS3's
`trace_find` does that: it is told what the ray is in. No picture of their water or glass was compared with an exact one yet.

**Three things to know about WS3's world** (each was a fault here first):

- How fine it is for a ray goes by the ray's width, and by how far from the eye the ray may get, counted from where it begins. So a ray must begin
  near the eye. Sunlight comes down from 200 m in four pieces (`find_down`).
- A ray that goes on from a mirror or a clear face has to go on as wide as it is by then, and half that width off the face. Else it asks for much
  finer pages than the picture needs, or meets the same face again.
- When its memory for pages runs short, all of it gets coarser with every frame (`pages.sharp`), far ridges too. A low sun shows that first.

**The tests** are `tests/render/land_test.goose`, their landscape beside a picture in which every path of light is followed by itself, and
`tests/render/door_test.goose`, the same bodies in both worlds.

## 3. Light

**In 8 wavelengths until the end of a ray**, as shares of daylight (D65), as Specter has them. Then 3 values.

**Sun: one ray, no noise.** A ray to the middle of the sun keeps the smallest distance to anything on its way, compared
with how wide the sun's disc is there. That says which share of the disc is seen: exact behind a straight edge, close
elsewhere. Distances are kept inside matter too, so the dark half of the soft edge comes out as well. So the strongest light
in the game needs neither a filter nor luck.

**Most pixels ask for no sun ray of their own** (`sun.comp`). One beam for 8 × 8 pixels and then one for 4 × 4 find out how far a ray to the
sun has to look at all: behind that nothing is in the way. Then one of each 2 × 2 pixels sends its ray. If the 16 of these around a
pixel say the same, all of the sun or nothing of it, the pixel takes that; else it sends its own. The four of a square of quads ask at four
different places, so no line of shadow, however thin, lies between them. With only the 4 nearest that happened: shadows
one or two pixels high under flat stones went missing. In WS3's landscape 12 of 100 pixels ask for themselves, and at most 2 of
100,000 pixels in six test pictures come out more than a tenth brighter or darker than if all had asked.

**Bounce: one ray for 2 × 2 pixels, spread by a plan.** 4 × 4 neighbouring quads share out the half sphere above a surface:
each takes another sixteenth of it, and every frame they swap. The filter then averages exactly 4 × 4 quads on the same
surface. Wherever that window lies, it holds every sixteenth once. So what is left of the noise is small before the first
frame is added to the next. The ray ends by reading remembered light, or in the sky.

**Reflections.** What is shiny sends the quad's ray where its tiny mirrors send light. What is coated (varnish, wet stone)
lets half of the quads look for its reflection and half for its matt light, like the squares of a chess board. The filter
leaves mirrors sharp and averages as wide as the gloss is. Metal smoother than 0.1 is a mirror: the eye ray goes on.

**Glass and water.** The eye ray goes through, bends, and what is behind becomes the pixel's surface, with what the glass took
in its colour. The quad's ray goes the way the first face mirrors, and then each pixel works out for itself what is mirrored
(`light.comp PASS=2`): it blends what the four nearest quads found. Where those do not agree, at the edge of a mirrored wall, it sends
a ray of its own. That is so for 1.4 of 100 pixels when the pool is seen from the side. Before, one ray stood for four pixels, and
what waves mirror had ragged edges.

**What water takes from the light** comes from Pope and Fry's measurements of pure water (1997), fitted to the 8 wavelengths so that the
colours behind up to 12 m of water are off by less than 1 % of green (`tests/render/study/water.py`). Specter's numbers take too
much blue: behind 12 m the blue was off by up to 63 % of what is there of green.

**What moves in mirrors and glass** moves in another way than the mirror. So the eye ray of such a pixel carries along how the
place it finds shifts for the next pixel and for the step the eye took since the last frame (ray differentials). From that
follows which pixel showed the same place before, for any number of curved or flat faces. The waves' own motion is not in
it yet.

**Remembered light** (`memory.glsl`). A patch is a cube of space (0.25 m near the eye, doubling with distance) and one of 6
sides. It holds the light that arrives there in 8 wavelengths, the sun's share by itself, so that a moving sun does not wait for
it. Patches are made where a ray asks for one, look around with one ray per turn (about 4,000 per frame, new ones
first), and are forgotten when nobody asks. 131,072 places of 36 bytes, 4.7 MB. Until WS3's pages exist they lie in a hash
table of their own.

**Under water** patches are kept apart from those in air at the same place. Such a patch looks for the sun itself: along the bent
way up to the surface, and from there on through the air. Its light holds the sun's, with what the water took on the way, wavelength by
wavelength. So a ray that lands under water needs no ray to the sun, and the floor in the shade gets its light in its true colour.

**Caustics** (`caustics.comp`). `ARCHITECTURE.md` §7.1 has no pass for them and §7.2 does not name Specter's files for
them; the job of WS6 does. It is one more row in the table of passes, built after Specter's way with less of
everything:

1. A plane that faces the sun is divided into squares: 6 sizes of 8 × 8 tiles around the eye, 1 m wide to 32 m, each of
   8 × 8 squares. 2,048 rays look into every square in turn (12 frames for all); where one meets something clear or smooth,
   the square and its neighbours are listed.
2. The listed squares share 8,192 paths. **They lie on one regular grid, the same for all squares**, that shifts a little in every
   frame. A path knows how far its neighbours are off and how they turn away (ray differentials), so where it lands, its light
   lies on just the area it stands for: a parallelogram that fits to those of its neighbours. How much of it falls on each
   cell is worked out, not drawn by lot. So a single frame is smooth and nearly complete, and a focus is as bright as it has to be.
   One path in eight follows what the first clear face mirrors, the others what it lets through.
3. Glass parts the wavelengths: the same differentials for the neighbour in wavelength say how far apart the colours land.
   The light lands in 4 groups of 2 wavelengths along that line. In the same way the width of the sun's disc says how soft it lands.
4. It lands in cells that lie on the surfaces, in the world and not in the picture: so caustics are seen through water and in
   mirrors too. A cell is a column along the axis the surface faces most. Three sizes (1, 2 and 4 times two to four inner pixels
   of a phone) for narrow and wide paths, and one of 16 times that which holds all light.
   **A cell keeps its light in the middle and how that rises from side to side.** A pixel reads one of the smallest cells and works out the
   light at its own place. Before, it read a cell at random near by; with one frame of moving water that was seen as dots.
   **Of the wider sizes it reads three cells each**, whose middles are the corners of a triangle around the pixel, and blends them. So the light has
   no step at the borders of a cell. With one cell, squares were seen from near by.
   **The light itself makes the small cells, and only where somebody looks:** a pixel that reads a large cell leaves a mark there.
   Where nobody has looked yet, the large cell's smooth light is shown for one frame.
   131,072 cells of 40 bytes, 5.2 MB. The pool uses 15 in 100 of them on a phone's whole screen, seen from the side or from near by
   (`tests/render/study/counts.py`). **If more than 45 in 100 are needed**, all cells get twice as wide until there is room again.
   Two different numbers out of its place say which cell is meant: 32 bits alone were wrong about once in every picture, seen as a bright dot.
   In still water a cell is the mean of 96 frames. **Where water moves, only this frame counts**: waves carry their lines on by
   2 cm in each frame, a cell or two, and a mean over frames wipes them out. For the same reason the finished picture keeps
   only one frame of what is seen through moving water (`waves_frames`); the eye's ray notes that in the last bit of the pixel's motion.
5. A matt surface that sees the sun only through something clear takes this light instead of the sun's. The cells hold three colours, not 8
   wavelengths. Light that still has to go through water on its way to the eye is therefore turned back into wavelengths first,
   by a table made for sunlight behind water.

**Sky.** For each way in the sky the table holds 8 values without the light that haze scattered once, and 8 of that
light before its direction counts, so that the glow around the sun stays sharp. The light scattered more than once is
**not** taken from Hillaire's shortcut: measured against exact light it is up to 28 % off for this air. It is worked out
by six orders of scattering for the plain layered air when the air changes; when only the sun moves, one short pass is enough.

**The eye.** Lux and candela as they are outside. A meter counts how bright the picture is and how brightly it is lit; a few frames
later the eye gets used to that: pupil and nerves, each at its own pace, and slowly the colour of the light. Then CAM16
(CIE 248:2022) with the rods of the night shift: what a viewer in the scene would see, shown to a viewer at the screen. That
is Specter's `appearance`; here it is worked out once for a cube of 32³ colours when the eye has changed, and
`final.frag` only looks up. So all of it costs 0.3 ms.

## 4. Passes and images

Inner size half the output on a phone. In this order; milliseconds are Arm's count for the Mali-G715 with 7 cores (the slowest
phone), if neighbours read the same memory … if each reads elsewhere (`python3 tests/render/budget.py`).

| Shader | Threads on the phone | Does | ms without rays | with rays |
| --- | --- | --- | --- | --- |
| `sky.comp PASS=0,1` | 32 × 16, only when the air changes | how light goes about in the air | – | |
| `sky.comp PASS=2` | 24 × 48, only when the sun moves | the sky's table | – | |
| `start.comp PASS=0` | 68 × 150 | how far the eye rays of 8 × 8 pixels may jump | 0.0 | 0.0 |
| `start.comp PASS=1` (closer) | 270 × 600 | from there on, how far those of 2 × 2 may | 0.0 | 0.3 |
| `primary.comp` | 540 × 1200 | eye rays, through glass and water | 0.4 | 2.1 … 2.3 |
| `light.comp PASS=0` (bounce) | 288 × 608 | bounce and reflection | 0.4 … 0.6 | 1.8 … 1.9 |
| `light.comp PASS=2` (mirror) | 540 × 1200 | what glass and water mirror, for each pixel | 0.2 | not counted |
| `learn.comp PASS=0,1` | 131,072 short, 4,096 long | remembered light | 0.0 … 0.1 | 0.1 |
| `filter.comp` | 270 × 600 | bounce light on one surface, and over time | 0.2 | |
| `sun.comp PASS=0,1` | 68 × 150, 135 × 300 | how far rays to the sun have to look | 0.0 | 0.1 |
| `sun.comp PASS=2` | 270 × 600 | what one of 2 × 2 pixels sees of the sun | 0.0 | 0.3 |
| `caustics.comp PASS=0,1,2` | 384; 10,240; 131,072 short | squares, paths, cells (PASS=3: as 1, and counts for the test) | 0.2 … 0.5 | 0.2 … 0.5 |
| `light.comp PASS=1` (light) | 540 × 1200 | sun on the pixel's surface, bounce, caustics, sky, glow, haze | 0.9 … 1.0 | 1.1 … 1.2 |
| `gather.comp` | 540 × 1200, each 2 × 2 | the last frames, at output size | 0.8 | |
| `tone.comp PASS=1` (meter) | 135 × 300 | how bright it is | 0.0 … 0.1 | |
| `tone.comp PASS=0` (tone) | 32³, only when the eye changes | the cube of colours | 0.0 | |
| `final.vert/.frag` | 1080 × 2400 | the colour from the cube, dither | 0.2 | |
| **together** | | | **3.3 … 4.0** | **7.5 … 8.1** |

Counted again on 2026-12-24 with v0.0.18 and the door in the repository: rays 4.2 and 4.5 ms, without rays 3.3 … 4.1, together **7.6 … 8.2**; with the sun 8° high rays 6.6.

`PLAN.md` §5 gives the picture 5.8 ms by the count and 8.2 ms with cache misses. A pixel that is written is counted as lying beside its
neighbours', which it always does (Arm, "The Valhall shader core", Load/store unit). **This is with the sun 38° high. With the sun 8° high it is
8.5 … 9.2 ms, and 9.1 … 10.0 with far ridges as fine as they have to be:** rays to a low sun run farther. **What is not in the count:** waiting for memory
outside the chip, and what water or glass costs where it fills much of the picture. Reckoned from single counts, not run as a whole: rays of
single pixels for what waves mirror 0.25 ms, longer ways of eye rays 0.3 ms, from near by 0.3 ms more for cells. Such a view may
therefore go a little over 8.2 ms.

**What rays cost, really.** WS3's `trace.glsl` is not in `freebuff-base` yet, but it is on their branch. This renderer drew two views of their
landscape through it, at a phone's full size, and counted every step of every ray. Cycles for a step are those of WS3's own `cost.py`; 16 rays
that run together wait for the longest. **8.0 and 7.7 ms before, 4.2 and 4.4 ms now** (1.7 m and 60 m above the ground, 24th frame). What was wasteful:

| Repair | rays, ms (1.7 m / 60 m) |
| --- | --- |
| before | 8.0 / 7.7 |
| rays to the sun end where one beam for 8 × 8 pixels says that nothing comes any more | 6.2 / 6.5 |
| eye rays begin where a beam for 2 × 2 pixels ends; 16 bounce rays that run together look into the same part of the sky | 5.6 / 5.9 |
| remembered light: only 4,096 of 33,000 waiting patches ever got their look, the first in the table. So bounce rays asked for the sun themselves | 5.0 / 4.9 |
| bounce rays are as wide as what they stand for, also where they begin; beams for 4 × 4 | 4.4 / 4.7 |
| most pixels take the sun from the quads around them | 4.1 / 4.2 |
| bounce rays begin only as wide as they are off the surface, not three times that: hollows and steep slopes had lost up to 43 % of the light from around | 4.2 / 4.4 |

**What an operation costs** on this chip, in 128ths of a cycle for each thread: multiply and add 1; convert, compare, add whole numbers 2; 1/x, 1/√x, 2^x, log, multiply 32-bit
whole numbers 8; √x 16. So a fourth root is `inversesqrt(inversesqrt(x))`.

**For shaders:** never pick x, y or z of a vector by a number that is only known then (`p[axis]`). The chip then goes through memory: this
cost half of what giving light to a cell cost. Turn the vector so that the wanted one is always `z` (`turned()` in `caustics.glsl`).
A chip reads 16 bytes at once, so what every pixel needs of a table belongs together in few of them: a look is 64 bytes, of which most
surfaces need 32 (`looks.glsl`). With 128 bytes the high end was 1.7 ms higher.

A bounce ray is a thread of its own and not one pixel in four of `light.comp`: a chip works on 16 pixels at once and would
wait for the four that trace.

| Image | Format | Bytes per inner pixel |
| --- | --- | --- |
| `far`: distance along the middle of the view; below 0: seen through glass or in a mirror | `R32f` | 4 |
| `surface`: way out of the surface (20 bits), look (12) | `R32ui` | 4 |
| `tint`: surface colour with what glass took; roughness and kind | `Rgba8` | 4 |
| `motion` | `Rg16f` | 4 |
| `quads`: distance, way and kind in one word for each 2 × 2 | `R32ui` at half size | 1 |
| `closer`: first where eye rays begin; later what is seen of the sun, and how far rays to it look | `Rg16f` at half size | 1 |
| `start`, `sun_ends`: how far beams came | `R32f` for 8 × 8, for 8 × 8 and for 4 × 4 | 0.4 |
| `bounce`, before the filter | `Rg11b10f` at half size | 1 |
| `settled`, after it, with facts: this frame and the last | 2 × (`Rg11b10f` + `R32ui`) at half size | 4 |
| `joined` picture | `Rg11b10f` | 4 |
| `known`: how many frames are known here | 2 × `R16f` | 4 |

31.4 bytes per inner pixel (limit 32) and 2 × 4 per output pixel for the history. **Besides:** 28 bytes per inner pixel for what is
seen through glass and in mirrors (`turned.glsl`, 18 MB on a phone, written only there). It can become a list with a
fixed length if memory gets short.

## 5. Files

| File | What |
| --- | --- |
| `src/render/render.goose` | The contract of §10.4: images, table of passes, one frame |
| `src/render/spectral.goose`, `shaders/render/spectral.glsl` | 8 wavelengths, colours and spectra |
| `src/render/sky.goose`, `shaders/render/sky.glsl`, `sky.comp` | air, sun, sky |
| `src/render/optics.goose`, `looks.goose`, `shaders/render/{looks,optics,surface,faces}.glsl` | recipes as light sees them: metals, glass, water, gloss |
| `src/render/display.goose`, `shaders/render/{appearance.glsl,tone.comp,final.*}` | the eye and the screen |
| `src/render/light.goose`, `mods/agon.base/light/*.json` | the kind `light`: `sky`, `sun`, `eye`, `look`, `quality`, with words for every field |
| `src/render/stand_in.goose`, `shaders/render/world.glsl` | the stand-in and the door |
| `shaders/render/{common,random,ray,quads,memory,caustics,turned}.glsl` | shared parts |
| `shaders/render/{start,primary,light,learn,filter,caustics,gather}.comp` | the passes |
| `tests/render/` | see §7; `picture.py` draws a scene, `budget.py` counts milliseconds |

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
| `spectral` | equal to Specter's own numbers (its Rust code was run once, the numbers are kept): colours, spectra, metals, gloss, the eye |
| `display` | what the screen shows of 165 lights, by day and by night, beside Specter's own answers: under 0.004 of the screen's white off |
| `light` | the files of the base game are read without a problem and say what the code says; every field has its words; a mod's change arrives; other numbers of `quality` still give a picture; passes of mods run after the pass they name |
| `optics` | Goose and the shaders agree on metals, glass and gloss |
| `sky` | the sky's light beside the exact sky, high and low sun: within 5 %. Sun and sky in lux beside the truth |
| `golden` | three still scenes beside their truth pictures, as means over squares, so that the noise of neither counts. Mean light within 3 % (`evening` 7 %). Colour difference CIEDE2000: half of the squares under 1 (`evening` 2.5) |
| `calm` | noise in the finished picture, in steps of lightness (1 can just be seen). Standing: 95 of 100 pixels go up and down by less than 0.5. After a second of walking: half are less than 0.5 off what the same view shows at rest, 95 of 100 less than 3.5 |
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

## 8. Where it stands

Measured on 2026-12-23 with the stand-in, on a processor that plays graphics chip (llvmpipe).

| Scene | Colour difference, median | Light beside the truth |
| --- | --- | --- |
| `noon`: pillars, a mirror ball, sun 38° high | 0.51 | 1.000 |
| `evening`: the same, sun 6° high | 1.71 | 0.951 |
| `optics`: gold, copper, glass ball, prism, gem | 0.44 | 0.990 |

Noise in steps of lightness (`calm`, 384 × 216; 1 can just be seen): standing, 95 of 100 pixels under 0.28; at the end of a second of
walking, half under 0.24 and 95 of 100 under 2.2 beside the same view at rest, in all three scenes.

**What is not right yet**

- The evening sky lacks 4 to 9 % of its red and green: eight wavelengths and flat layers of air are not enough so near the horizon.
- Glass as the eye sees it: no parted colours and no light that goes back and forth inside; prism and gem look too dark.
  The sparkle below the gem has 67 to 85 % of its light. An eye under water is not handled.
- What is seen through moving waves is only as fine as the inner size: the waves' own motion is not followed.
- Light from waves that moves over a dry wall is still a mean of 16 frames in the finished picture, so it is too soft there.
- Seen from near by (water all over a phone), the edge of the sunlit floor is soft and uneven where the truth has a clean line. Paths are as
  far apart as 4 cm there.
- The sunlit floor under moving water is 3 % too dark, its red 5 %.
- Shadows of things that nearly touch are too light within a few pixels of the contact.
- Beyond 256 m no sunlight comes by way of glass, water and mirrors.
- `lamp`, `hooks.glsl` and the speed control (inner size by the chip's time) are not built.
