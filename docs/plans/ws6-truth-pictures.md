# WS6 plan: truth pictures

Workstream WS6, Spectral core and first light. Written 2026-12-23, brought up to date the same day. Version 0.0.3.
How the game itself carries light is another plan: `ws6-spectral-core-and-first-light.md`.

## 1. What it does

A small Goose program that draws a scene slowly and exactly, on the processor. Its pictures say what the light in a
scene really is, in candela per square meter. A frame of the game is then compared with it, pixel by pixel.

Without it, a wrong shadow edge, a caustic that is too bright or a sky of the wrong blue can only be guessed at by eye.

It is a test. It is never part of the game or the APK.

## 2. What is in it

| Part | How |
| --- | --- |
| Colour | Continuous wavelengths, 380 to 730 nm. Every path carries four of them, spread evenly from a random one (Wilkie et al. 2014). What the eye makes of them: CIE 1931. |
| Sun | A disc of 0.533 degrees that is darker at its edge, with the measured spectrum outside the air (TSIS-1), then dimmed by the air it crosses. |
| Sky | Air, haze and ozone by wavelength. Light scattered once is added up in fine steps, all that is scattered more often is found by light that wanders from one scattering to the next. |
| Glass, water | Refraction by the measured index at each wavelength, Fresnel's equations unpolarized, light taken along the way inside. |
| Metals | Fresnel with the measured n and k, polished or rough (GGX with its visible normals). |
| Matt surfaces | Lambert, with a measured spectrum, or a smooth one that has the wanted colour (Jakob and Hanika 2019). |
| Caustics | Light is followed from the sun through every clear or mirroring body, and gathered where it lands on something matt or on rough metal, within a few millimetres. `only` leaves out all other light. |
| Water with waves | The same waves as `shaders/render/world.glsl`, at any moment. What lies in water looks darker by the square of its index, as light spreads out where it leaves. |
| Scenes | Three of its own, or a file as the game reads it (`tests/render/golden/*.scene`). |
| Shapes | Bodies that are the common part of balls, half spaces and cylinders: balls, boxes, prisms, lenses, cut gems. Exact hits, no steps. |

## 3. Interface

`tests/render/truth/README.md` shows the commands. `truth picture` draws a scene for so many seconds on every core and
writes `.pfm` (XYZ in cd/m2, 32-bit float); `look.py` makes a picture to look at; `compare.py` gives the colour
difference (CIEDE2000) and the light difference between two of them.

The measured tables come from `tests/render/truth/tables.py`, which names each source and its licence. Only the numbers
it works out are kept, in `tables.goose`.

## 4. How it is verified

`truth check`, 40 to 100 seconds (100 on two cores), against numbers that are known without this renderer:

| Check | Must be |
| --- | --- |
| Suns from everywhere in the sky, one after the other | the light of an even sky, at six places of the scene `optics`: nothing is counted twice or never |
| Sky beside light that wanders, one wavelength at a time, high and low sun | within 2 % and the doubt of the random numbers |
| White room: a white and a clear body in even light | cannot be seen, to 0.5 % |
| Sun outside the air | 134,000 lux, to 1,500 |
| Clear day at 60 degrees, sun and sky | the engineers' figures (IES), to 12 and 25 % |
| Paths from the eye on white ground | sun and sky added up directly, to 0.5 % |
| Prism of N-BK7, 60 degrees | turns 486, 588 and 656 nm by what the law of refraction says, to 0.002 degrees |
| Ball lens | focuses where n R / (2 (n - 1)) says, to 0.3 mm |
| Shadow edge | begins, is half and ends where the sun's disc says |
| Water with waves | no ray gets past them; what lands below is what Fresnel's equations let in, to 0.1 % |
| A floor under water, suns everywhere | looks as under an even sky, to 3 %: light is dimmed rightly on its way out |
| Light through a pane | what lands is what went in, less what Fresnel's equations send back, to 1 % |

The first check was written because of a fault: sunlight thrown by rough metal was counted twice on the ground beside it
(4 % too bright), and sunlight that came to rough metal by a mirror never. It failed before the repair and passes since.

**Two truths of other random numbers show the grain.** It looks like contrast: until 2026-12-23 the lines of light in the pool were aimed at
0.372, and clean ones have 0.55 at a phone's size. The random numbers had a fault too (every worker drew the same light, only
shifted), which made grain look real. `tests/render/study/pool.py a.pfm,b.pfm frame.pfm` counts only what both truths have.

Then by eye: the picture has to look like a photograph of such a thing.

## 5. Not covered

Polarization, fluorescence, and wave effects such as thin films.
