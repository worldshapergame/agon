# Truth pictures

A slow, exact renderer by wavelength. It says what the light in a scene really is, so that the game's frames can be
measured against it. The plan is [ws6-truth-pictures.md](../../../docs/plans/ws6-truth-pictures.md). It is a test and
never part of the game.

```bash
goose build -o /tmp/truth tests/render/truth/truth.goose
/tmp/truth check                                           # 40 seconds: against numbers known without this renderer
/tmp/truth picture optics 960 540 60 /tmp/optics.pfm       # 60 seconds, every core
/tmp/truth picture tests/render/golden/pool.scene 480 270 80 /tmp/pool.pfm 1 0.4 only
                                                           # a scene file as the game reads it; random numbers no. 1; 0.4 s
                                                           # after the start, for waves; `only`: caustics by themselves
python3 tests/render/truth/look.py /tmp/optics.pfm         # /tmp/optics.png, to look at
python3 tests/render/truth/compare.py /tmp/optics.pfm frame.pfm
```

A `.pfm` holds XYZ in candela per square metre. The Python parts need numpy and pillow; `tables.py`, which works the
measured tables out again, also needs scipy and pyyaml.

| File | What |
| --- | --- |
| `truth.goose` | The program: one worker per core draws the whole picture again and again. |
| `light.goose` | Follows light: from the eye, and from the sun through all that is clear or shiny. |
| `air.goose` | Sun and sky by wavelength. |
| `ways.goose` | Directions, and ways about them. |
| `matter.goose` | Glass, metal and matt surfaces by wavelength. |
| `shapes.goose` | Bodies with exact hits. |
| `scenes.goose` | The scenes: `optics`, `noon`, `evening`. |
| `checks.goose` | What must come out where the answer is known. |
| `tables.goose` | Measured numbers, written by `tables.py`, which names each source and licence. |
| `look.py`, `compare.py` | A picture to look at; how far a frame is from the truth. |

**Water with waves** is a shape of `shapes.goose`; the waves are those of `shaders/render/world.glsl`, at the same moment.
What lies in water looks darker by the square of its index, as light spreads out where it leaves.

**Grain.** Caustics seen through water stay grainy for minutes. Grain looks like contrast, so never take the contrast of one
truth for the true one: draw two with different numbers (1 and 2, say), and `tests/render/study/pool.py a.pfm,b.pfm frame.pfm`
counts only what both have. Until 2026-12-23 this was impossible: all workers and all numbers gave the same light, only
shifted (Goose's random numbers count up by a fixed step, and the starts lay just such steps apart). Pictures from before are right on
average, and grainier than they had to be.
