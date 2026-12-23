"""Does the eye see through waves what it sees through flat water? Even light on the floor of the pool, then the caustics themselves.
Both have to be about as bright under waves as under flat water (2026-12-23: 0.997 and 0.995;
before the ray was put exactly onto the waves, even light gave 0.887). Half a minute. Draw any picture with tests/render/picture.py once before."""
import sys
from pathlib import Path
import variants
sys.path.insert(0, str(variants.R / 'tests/render/truth'))
import look
even = [(f, a, b.replace(variants.CAUSTIC, 'vec3(s.inside != NOTHING && s.n.y > 0.9 ? 100.0 : 0.0) * (frame.down.w / PI)')) for f, a, b in variants.ONLY]
got = {}
for name, scene in {'waves': variants.R / 'tests/render/golden/pool.scene', 'flat': Path(__file__).with_name('flat.scene')}.items():
    for n, d in variants.draw(scene, {'even light': even, 'caustics': variants.ONLY}, out=variants.R / 'build/study' / name).items(): got[n, name] = look.read(d / 'pic.pfm')[120:170, 145:235, 1]
for n in ('even light', 'caustics'): print(f"{n}: waves over flat, sunlit floor {got[n, 'waves'].mean() / got[n, 'flat'].mean():.3f}; spread over mean {got[n, 'waves'].std() / got[n, 'waves'].mean():.3f}")
