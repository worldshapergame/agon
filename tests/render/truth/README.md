# Truth pictures

A slow, exact renderer by wavelength. It says what the light in a scene really is, so that the game's frames can be
measured against it. The plan is [ws6-truth-pictures.md](../../../docs/plans/ws6-truth-pictures.md). It is a test and
never part of the game.

```bash
goose build -o /tmp/truth tests/render/truth/truth.goose
/tmp/truth check                                           # 40 seconds: against numbers known without this renderer
/tmp/truth picture optics 960 540 60 /tmp/optics.pfm       # 60 seconds, every core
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

**How exact:** two truths of `optics` at 640 x 360, drawn for 24 seconds each from different random numbers, differ by
0.2 (median) and 1.6 (95 of 100 places) in CIEDE2000. Under 1 cannot be seen. The sun's smallest glints inside glass
take longest to come out even.
