"""How the pool of a frame compares with its truth, in plain numbers: pool.py <truth.pfm>[,<second truth.pfm>] <frame.pfm> [<side by side.png>]
Places are given for 480 x 270 and grow with the picture. The lines of light: how bright, how strong beside their surroundings, and whether they lie in the right places.
--floor x,y,x2,y2: where to look for lines, instead of there. The grain of a truth looks like contrast. A second truth of other random numbers (its <seed>) takes that out: only what both have is counted."""
import sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'truth'))
import numpy as np, look, compare
from PIL import Image
truths = [look.read(p) for p in sys.argv[1].split(',')]
t, g = sum(truths) / len(truths), look.read(sys.argv[2]); assert t.shape == g.shape, (t.shape, g.shape)
k = t.shape[1] / 480
def cut(p, x, y, x2, y2): return p[int(y * k):int(y2 * k), int(x * k):int(x2 * k)]
rgb = lambda p: p.mean((0, 1)) @ look.TO_RGB.T
print('place                     light (cd/m2) truth  frame   share |  red green blue, frame beside truth')
for name, r in {'sunlit floor': (145, 120, 235, 170), 'floor in shadow': (305, 137, 338, 160), 'wall under water, left': (117, 150, 128, 185), 'ground before the pool': (100, 215, 400, 260), 'white wall': (90, 10, 280, 45), 'red ball, sunlit top': (268, 128, 284, 138)}.items():
    a, b = cut(t, *r), cut(g, *r); ca, cb = rgb(a), rgb(b)
    print(f'{name:26}{a[..., 1].mean():12.0f} {b[..., 1].mean():8.0f}   {b[..., 1].mean() / a[..., 1].mean():6.3f} |  ' + ' '.join(f'{v:5.2f}' for v in cb / ca))
r = (145, 120, 235, 170) if '--floor' not in sys.argv else tuple(map(int, sys.argv[sys.argv.index('--floor') + 1].split(',')))
for size in (1, 2, 4):
    s = max(1, int(round(size * k))); a, b = (compare.blocks(cut(p, *r), s)[..., 1] for p in (t, g))
    for q in (a, b): q /= q.mean()
    print(f'lines of light on the sunlit floor, means of {s} x {s} pixels: contrast (spread over mean) truth {a.std():.3f}, frame {b.std():.3f}; brightest twentieth {np.percentile(a, 95):.2f} and {np.percentile(b, 95):.2f} times the mean; pattern alike {np.corrcoef(a.ravel(), b.ravel())[0, 1]:.3f} (1 is the same)')
    if len(truths) == 2:
        a, c, b = (compare.blocks(cut(p, *r), s)[..., 1] for p in (*truths, g)); a, c, b = (q / q.mean() - 1 for q in (a, c, b))
        real, same = (a * c).mean(), ((a + c) / 2 * b).mean()
        print(f'    without the grain of the truth: its contrast {real ** .5:.3f}; of it the frame has {same / real:.3f} in the right places, and {max((b * b).mean() - same ** 2 / real, 0) ** .5:.3f} that does not belong there; pattern alike {same / (real * (b * b).mean()) ** .5:.3f}')
white = np.percentile(compare.blocks(t, 8)[..., 1], 90) * 1.35
for name, r in {'the whole picture': (0, 0, 480, 270), 'the pool': (120, 75, 330, 190), 'its sunlit floor': r}.items():
    for size in (4, 8):
        a, b = (compare.blocks(cut(p, *r) * np.minimum(1, 4 * white / np.maximum(cut(p, *r)[..., 1:2], 1e-9)), max(1, int(size * k))) for p in (t, g))
        off = compare.difference(compare.lab(a, white), compare.lab(b, white))
        print(f'colour difference, {name}, blocks of {int(size * k)}: half under {np.median(off):.2f}, 95 of 100 under {np.percentile(off, 95):.2f}')
if len(sys.argv) > 3 and not sys.argv[3].startswith('--'):
    w = np.percentile(t[..., 1], 90) * 1.2
    both = np.concatenate([look.shown(cut(p, 105, 60, 405, 205), w) for p in (t, g)], 1)
    im = Image.fromarray((both * 255 + .5).astype(np.uint8)); z = max(1, int(1800 / im.width)); im.resize((im.width * z, im.height * z), Image.NEAREST).save(sys.argv[3])
