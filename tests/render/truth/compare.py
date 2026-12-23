#!/usr/bin/env python3
"""How far a frame's light is from the truth. Both are .pfm files of one size: XYZ in candela per square metre.

    python3 tests/render/truth/compare.py <truth.pfm> <frame.pfm> [--white <cd/m2>] [--block 8] [--map <difference.png>]
    python3 tests/render/truth/compare.py --check

Compares means over blocks of pixels, because both pictures have noise, and takes light over 4 times white for 4 times
white: no screen shows more, and the sun's smallest glints take very long to come out even. Prints how much light there is beside the truth,
and the colour difference CIEDE2000 as an eye that is used to `--white` sees it: under 1 cannot be seen, 2 to 3 just can.
"""
import sys

import numpy as np

import look

D65 = np.array([0.95047, 1.0, 1.08883])


def lab(xyz, white):
    t = np.maximum(xyz, 0) / (white * D65)
    f = np.where(t > 216 / 24389, np.cbrt(t), (24389 / 27 * t + 16) / 116)
    return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], -1)


def difference(p, q):
    """CIEDE2000 (Sharma, Wu and Dalal 2005)."""
    (l1, a1, b1), (l2, a2, b2) = np.moveaxis(p, -1, 0), np.moveaxis(q, -1, 0)
    mean_c = (np.hypot(a1, b1) + np.hypot(a2, b2)) / 2
    g = 1.5 - 0.5 * np.sqrt(mean_c**7 / (mean_c**7 + 25.0**7))
    a1, a2 = a1 * g, a2 * g
    c1, c2 = np.hypot(a1, b1), np.hypot(a2, b2)
    h1, h2 = np.degrees(np.arctan2(b1, a1)) % 360, np.degrees(np.arctan2(b2, a2)) % 360
    colourless = c1 * c2 == 0
    dh = np.where(colourless, 0, (h2 - h1 + 180) % 360 - 180)
    dh = np.where((dh == -180) & ~colourless, 180, dh)
    dl, dc, dbig = l2 - l1, c2 - c1, 2 * np.sqrt(c1 * c2) * np.sin(np.radians(dh) / 2)
    l, c = (l1 + l2) / 2, (c1 + c2) / 2
    h = np.where(colourless, h1 + h2, np.where(np.abs(h1 - h2) <= 180, (h1 + h2) / 2, np.where(h1 + h2 < 360, (h1 + h2 + 360) / 2, (h1 + h2 - 360) / 2)))
    t = (1 - 0.17 * np.cos(np.radians(h - 30)) + 0.24 * np.cos(np.radians(2 * h)) + 0.32 * np.cos(np.radians(3 * h + 6))
         - 0.20 * np.cos(np.radians(4 * h - 63)))
    sl = 1 + 0.015 * (l - 50) ** 2 / np.sqrt(20 + (l - 50) ** 2)
    sc, sh = 1 + 0.045 * c, 1 + 0.015 * c * t
    rt = -2 * np.sqrt(c**7 / (c**7 + 25.0**7)) * np.sin(np.radians(60 * np.exp(-(((h - 275) / 25) ** 2))))
    return np.sqrt((dl / sl) ** 2 + (dc / sc) ** 2 + (dbig / sh) ** 2 + rt * dc / sc * dbig / sh)


# Pairs Sharma published with what must come out
KNOWN = [((50, 2.6772, -79.7751), (50, 0, -82.7485), 2.0425), ((50, 3.1571, -77.2803), (50, 0, -82.7485), 2.8615),
         ((50, -1.3802, -84.2814), (50, 0, -82.7485), 1.0000), ((50, 0, 0), (50, -1, 2), 2.3669), ((50, 2.49, -0.001), (50, -2.49, 0.0009), 7.1792),
         ((50, 2.49, -0.001), (50, -2.49, 0.0011), 7.2195), ((50, 2.5, 0), (50, 0, -2.5), 4.3065), ((50, 2.5, 0), (73, 25, -18), 27.1492),
         ((50, 2.5, 0), (61, -5, 29), 22.8977), ((50, 2.5, 0), (56, -27, -3), 31.9030), ((60.2574, -34.0099, 36.2677), (60.4626, -34.1751, 39.4387), 1.2644),
         ((22.7233, 20.0904, -46.6940), (23.0331, 14.9730, -42.5619), 2.0373), ((90.8027, -2.0831, 1.4410), (91.1528, -1.6435, 0.0447), 1.4441),
         ((2.0776, 0.0795, -1.1350), (0.9033, -0.0636, -0.5514), 0.9082)]


def check():
    worst = max(abs(difference(np.array(p, float), np.array(q, float)) - d) for p, q, d in KNOWN)
    print(f"{'ok  ' if worst < 1e-4 else 'BAD '} CIEDE2000 beside {len(KNOWN)} published pairs: off by {worst:.5f} at most")
    return worst < 1e-4


def blocks(xyz, size):
    h, w = xyz.shape[0] // size * size, xyz.shape[1] // size * size
    return xyz[:h, :w].reshape(h // size, size, w // size, size, 3).mean((1, 3))


def option(name, otherwise):
    return sys.argv[sys.argv.index(name) + 1] if name in sys.argv else otherwise


def main():
    if "--check" in sys.argv:
        sys.exit(0 if check() else 1)
    truth, frame = look.read(sys.argv[1]), look.read(sys.argv[2])
    assert truth.shape == frame.shape, f"sizes differ: {truth.shape[1::-1]} and {frame.shape[1::-1]}"
    size = int(option("--block", 8))
    white = float(option("--white", np.percentile(blocks(truth, size)[..., 1], 90) * 1.35))
    a, b = (blocks(p * np.minimum(1, 4 * white / np.maximum(p[..., 1:2], 1e-9)), size) for p in (truth, frame))
    off = difference(lab(a, white), lab(b, white))
    print(f"light beside the truth: {b[..., 1].sum() / a[..., 1].sum():.4f}")
    print(f"colour difference: mean {off.mean():.2f}, median {np.median(off):.2f}, 95 of 100 under {np.percentile(off, 95):.2f}, worst {off.max():.2f}")
    worst = np.argsort(off, axis=None)[-5:][::-1]
    for i in worst:
        y, x = np.unravel_index(i, off.shape)
        print(f"  at {x * size + size // 2},{y * size + size // 2}: {off[y, x]:.1f}, light {b[y, x, 1]:.0f} where the truth has {a[y, x, 1]:.0f} cd/m2")
    if "--map" in sys.argv:
        from PIL import Image
        grey = np.clip(off / 10, 0, 1)
        Image.fromarray((np.kron(np.stack([grey, grey**2, grey**4], -1), np.ones((size, size, 1))) * 255).astype(np.uint8)).save(option("--map", ""))


if __name__ == "__main__":
    main()
