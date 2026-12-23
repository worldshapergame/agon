#!/usr/bin/env python3
"""Makes the small truth that golden_test.goose compares with, from a truth picture of 960 x 540. Owner: WS6. Needs numpy.

    python3 tests/render/golden/shrink.py <truth.pfm> <white, cd/m2> > tests/render/golden/<scene>.truth

The means of 15 x 15 pixels, light over 4 times white taken for 4 times white: brightness in cd/m2, then X and Z in thousandths of it.
How the truth pictures are made: tests/render/truth/README.md.
"""
import sys

import numpy as np

with open(sys.argv[1], 'rb') as f:
    assert f.readline().strip() == b'PF'
    w, h = map(int, f.readline().split())
    f.readline()
    xyz = np.frombuffer(f.read(), '<f4').reshape(h, w, 3)[::-1].astype(float)
assert (w, h) == (960, 540)
white = float(sys.argv[2])
xyz = xyz * np.minimum(1, 4 * white / np.maximum(xyz[..., 1:2], 1e-9))
b = xyz.reshape(36, 15, 64, 15, 3).mean((1, 3))
print(f'{white:.0f}')
for row in b:
    print(' '.join(f'{y:.0f} {1000 * x / y:.0f} {1000 * z / y:.0f}' for x, y, z in row))
