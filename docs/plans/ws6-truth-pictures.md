# WS6 plan: truth pictures

Workstream WS6, Spectral core and first light. Written 2026-12-23. Version 0.0.3.

## 0. Read this first: written without the design docs

`freebuff-base` in this workspace held no files, and the GitHub repository was empty. So this plan covers only a part
that does not depend on them: the yardstick the game's light is measured with. It says nothing about how the game itself
carries light, which `docs/ARCHITECTURE.md` and `docs/plans/ws6-spectral-core-and-first-light.md` decide. **Where they
differ from this file, they win**, and this file is corrected.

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
| Sky | Air, haze and ozone by wavelength, all orders of scattering (Hillaire 2020), in fine steps. |
| Glass, water | Refraction by the measured index at each wavelength, Fresnel's equations unpolarized, light taken along the way inside. |
| Metals | Fresnel with the measured n and k, polished or rough (GGX with its visible normals). |
| Matt surfaces | Lambert, with a measured spectrum, or a smooth one that has the wanted colour (Jakob and Hanika 2019). |
| Caustics | Light is followed from the sun through every clear or shiny body, and gathered where it lands within a few millimetres. |
| Shapes | Bodies that are the common part of balls, half spaces and cylinders: balls, boxes, prisms, lenses, cut gems. Exact hits, no steps. |

## 3. Interface

```
tests/render/truth/run.py <scene> [--size 640x360] [--seconds 50] [--out <folder>]
```

It builds the Goose program, runs one worker per core and writes `<scene>.pfm` (XYZ in cd/m2, 32-bit float) and
`<scene>.png` to look at. `compare.py <truth.pfm> <frame.pfm>` gives the colour difference (CIEDE2000) and the light
difference per region.

The measured tables come from `tests/render/truth/tables.py`, which names each source and its licence. Only the numbers
it works out are kept, in `tables.goose`.

## 4. How it is verified

Against numbers that are known without any renderer:

| Check | Must be |
| --- | --- |
| White room: a white body in even light | cannot be seen, to 0.5 % |
| Sun on level ground | its strength outside, times the air, times the sine of its height, to 0.5 % |
| Sun outside the air | 128,000 to 135,000 lux |
| Clear noon sky and sun together | within what is measured outside |
| Prism of N-BK7, 60 degrees | turns 486, 588 and 656 nm by what the law of refraction says, to 0.02 degrees |
| Ball lens | focuses where n R / (2 (n - 1)) says, for rays near its middle |
| Shadow edge | as wide as the sun's disc makes it at that distance, to 3 % |
| Light through a glass ball | what lands is what went in, less what Fresnel's equations send back, to 1 % |

Then by eye: the picture has to look like a photograph of such a thing.

## 5. Not covered

Polarization, fluorescence and wave effects such as thin films. The sky's own check, light followed through the air step
by step instead of by table, comes when the game's sky is built.
