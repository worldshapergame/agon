#!/usr/bin/env python3
"""Turns a truth picture (.pfm, XYZ in candela per square metre) into a .png to look at. Needs numpy and pillow.

    python3 tests/render/truth/look.py <picture.pfm> [<picture.png>] [--white <cd/m2>]

`--white` is how bright a matt white is that shall come out nearly white. Without it, the brightest tenth of the picture
decides. Only for looking: comparing is done on the numbers (compare.py).
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

TO_RGB = np.array([[3.2404542, -1.5371385, -0.4985314], [-0.9692660, 1.8760108, 0.0415560], [0.0556434, -0.2040259, 1.0572252]])


def read(path):
    data = Path(path).read_bytes()
    kind, size, scale, rest = data.split(b"\n", 3)
    assert kind == b"PF" and float(scale) < 0, "not a little-endian colour .pfm"
    width, height = map(int, size.split())
    return np.frombuffer(rest, "<f4", width * height * 3).reshape(height, width, 3)[::-1].astype(float)


def shown(xyz, white):
    """sRGB from 0 to 1: a curve on the brightness that bends only near white, colours outside the screen's pulled in."""
    y = np.maximum(xyz[..., 1:2], 1e-9)
    x = y / white
    knee, top = 0.6, 8.0
    # (straight up to the knee, then a curve that reaches 1 where the light is `top` times white)
    over = np.maximum(x - knee, 0) / (top - knee)
    curve = np.where(x < knee, x, knee + (1 - knee) * (1 - np.exp(-over * (top - knee) / (1 - knee))) / (1 - np.exp(-(top - knee) / (1 - knee))))
    curve = np.minimum(curve, 1)
    rgb = xyz @ TO_RGB.T * (curve / y)
    grey = curve
    low, high = rgb.min(-1, keepdims=True), rgb.max(-1, keepdims=True)
    keep = np.minimum(1, np.minimum(np.where(low < 0, grey / np.maximum(grey - low, 1e-9), 1), np.where(high > 1, (1 - grey) / np.maximum(high - grey, 1e-9), 1)))
    rgb = np.clip(grey + (rgb - grey) * keep, 0, 1)
    return np.where(rgb <= 0.0031308, 12.92 * rgb, 1.055 * rgb ** (1 / 2.4) - 0.055)


def main():
    words = [a for a in sys.argv[1:] if not a.startswith("--")]
    white = None
    if "--white" in sys.argv:
        white = float(sys.argv[sys.argv.index("--white") + 1])
        words.remove(sys.argv[sys.argv.index("--white") + 1])
    xyz = read(words[0])
    white = white or np.percentile(xyz[..., 1], 90) * 1.35
    out = Path(words[1]) if len(words) > 1 else Path(words[0]).with_suffix(".png")
    Image.fromarray((shown(xyz, white) * 255 + 0.5).astype(np.uint8)).save(out)
    print(f"{out}: white {white:.0f} cd/m2, brightest {xyz[..., 1].max():.0f}, median {np.median(xyz[..., 1]):.0f}")


if __name__ == "__main__":
    main()
