"""Water in eight wavelengths. Finds the eight numbers of src/render/optics.goose (WATER) that give the colours the 71 numbers of the truth give (Pope and Fry, 1997), behind
up to 12 m of water and after surfaces of seven colours; then the table of caustic_bands() in shaders/render/caustics.glsl, which finds the wavelengths of light that came through
water or glass from its colour; then the colours of daylight behind some water, for spectral_test.goose. Needs numpy and scipy: 2 seconds."""
import re
from pathlib import Path
import numpy as np
from scipy.optimize import fsolve, least_squares
ROOT = Path(__file__).resolve().parents[3]
tables, spectral, optics = ((ROOT / p).read_text() for p in ('tests/render/truth/tables.goose', 'src/render/spectral.goose', 'src/render/optics.goose'))
numbers = lambda t: np.array([float(x) for x in re.findall(r'-?\d+\.?\d*(?:[eE]-?\d+)?', t)])
exact = lambda n: numbers(re.search(r'const %s: f64\[COUNT\] = \[(.*?)\]' % n, tables, re.S)[1])
ours = lambda n: numbers(re.search(r'let %s: Bands = \[(.*?)\]' % n, spectral)[1])
takes = lambda n: numbers(re.search(r'let %s = Clear \{.*?\[.*?\],\s*\[(.*?)\]' % n, optics, re.S)[1])
X, Y, Z, D65, WATER = map(exact, ('CIE_X', 'CIE_Y', 'CIE_Z', 'D65', 'WATER_TAKES'))
NM, BANDS, TO = 380 + 5.0 * np.arange(71), ours('WAVELENGTHS'), np.array([ours('TO_RED'), ours('TO_GREEN'), ours('TO_BLUE')])
TO_RGB = np.array([[3.2404542, -1.5371385, -0.4985314], [-0.9692660, 1.8760108, 0.0415560], [0.0556434, -0.2040259, 1.0572252]])
seen = lambda t: TO_RGB @ [(t * D65 * c).sum() for c in (X, Y, Z)] / (D65 * Y).sum()                       # red, green and blue of daylight changed so

# ── The eight numbers
def smooth(c, t): x = (c[0] * t + c[1]) * t + c[2]; return 0.5 + x / (2 * np.sqrt(1 + x * x))             # (Jakob and Hanika's surfaces, as both renderers have them)
def surface(rgb, look, t): return np.ones(len(t)) if min(rgb) == 1 else smooth(fsolve(lambda c: look(smooth(c, t)) - rgb, [0, 0, 0]), t)
COLORS, FAR = [(1, 1, 1), (.42, .62, .68), (.62, .56, .47), (.7, .09, .05), (.85, .62, .1), (.8, .8, .77), (.1, .3, .6)], [0.5, 1, 2, 3, 4, 6, 8, 12]
true = np.array([[seen(surface(c, seen, (NM - 555) / 175) * np.exp(-WATER * m)) for m in FAR] for c in COLORS])
mine = [surface(c, lambda b: TO @ b, (BANDS - 540) / 120) for c in COLORS]
off = lambda w: np.array([[(TO @ (b * np.exp(-w * m)) - true[i, j]) / true[i, j, 1] for j, m in enumerate(FAR)] for i, b in enumerate(mine)])
start = np.log(np.maximum(np.interp(BANDS, NM, WATER), 0.004))
best = np.round(np.exp(least_squares(lambda l: np.concatenate([off(np.exp(l)).ravel(), 0.002 * (l - start)]), start).x), 4)
print('best eight:', best.tolist())
for name, w in (('in optics.goose now', takes('WATER')), ('best', best)):
    print(f'  {name}: off by at most, as shares of green, behind {FAR} m: red, green, blue', *(np.round(v, 3).tolist() for v in np.abs(off(w)).max(0).T))

# ── From a colour back to wavelengths: three shares that add up to one for each of the eight, pulled a little towards a smooth guess
WIDE = np.array([[1.66049, -0.58764, -0.07285], [-0.12455, 1.13290, -0.00835], [-0.01815, -0.10058, 1.11873]])
C = (np.linalg.inv(WIDE) @ TO).T
SUNS = [np.full(8, 0.8), np.array([.45, .52, .6, .68, .74, .78, .84, .88]), np.array([.08, .12, .18, .28, .36, .42, .55, .66])]        # (white, by day, in the evening)
WAYS = [np.exp(-best * m) for m in np.linspace(0, 8, 17)] + [np.exp(-takes('WINDOW') * m) for m in np.linspace(0, .15, 6)] + [np.exp(-takes('CROWN') * m) for m in np.linspace(0, 1.5, 4)]
share = lambda s, t: (t * s) @ C / (s @ C)
A, B = np.array([share(s, t) for s in SUNS for t in WAYS]), np.array([t for s in SUNS for t in WAYS])
GUESS = np.array([[0, 0], [0, 0], [0, .05], [0, .5], [.02, .98], [.5, .5], [.98, .02], [1.15, -.15]])
side, back = A[:, :2] - A[:, 2:], np.zeros((8, 3))
for b in range(8):
    w = np.linalg.solve(side.T @ side + 0.02 * np.eye(2), side.T @ (B[:, b] - A[:, 2]) + 0.02 * GUESS[b])
    back[b] = [*w, 1 - w.sum()]
back = np.round(back, 3)
for name, rows in (('LOW', back[:4]), ('HIGH', back[4:])): print(f'const mat3x4 {name} = mat3x4(' + ',  '.join(', '.join(f'{v:.3f}' for v in c) for c in rows.T) + ');')
for deep, ways in ((4, WAYS[:9]), (8, WAYS[:17])):
    worst = np.zeros(3)
    for last in ((s * b * np.exp(-best * m), s, t) for s in SUNS for t in ways for b in mine[:4] for m in (0, 2)):
        worst = np.maximum(worst, np.abs((np.maximum(back @ share(*last[1:]), 0) * last[0]) @ C / ((last[2] * last[0]) @ C) - 1))
    print(f'  behind up to {deep} m, then a coloured surface and up to 2 m more: off by at most, red, green, blue', np.round(worst, 3).tolist())

print('red, green, blue of daylight behind so many metres:'); [print(f'    [{m}, ' + ', '.join(f'{v:.4f}' for v in seen(np.exp(-WATER * m))) + '],') for m in (1.0, 3.0, 8.0)]
