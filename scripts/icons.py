"""The icon of Agon as PNG and ICO, drawn from the same two files that the phone uses: platform/android/res/drawable/icon_*.xml.
So there is one drawing for all systems. Owner: WS1."""
import re
import struct
import sys
import xml.etree.ElementTree as xml
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import steps

DRAWINGS = [steps.ROOT / f'platform/android/res/drawable/icon_{part}.xml' for part in ('back', 'front')]
WHOLE, SEEN, ROUND = 108, 72, 16       # Android shows the middle 72 of 108 units; corners like most systems draw them
FINE = 4                               # each pixel is looked at 4 x 4 times


def outline(path):
    """The corners of one path; curves as 12 short lines."""
    points, at, where = [], (0.0, 0.0), 0
    words = re.findall(r'[MLHVChvZ]|-?[\d.]+', path)
    while where < len(words):
        if words[where].isalpha():
            kind = words[where]
            where += 1
            if kind == 'Z':
                continue
        n = {'M': 2, 'L': 2, 'H': 1, 'V': 1, 'h': 1, 'v': 1, 'C': 6}[kind]
        v = [float(w) for w in words[where:where + n]]
        where += n
        if kind == 'C':
            a, b, c, d = at, v[0:2], v[2:4], v[4:6]
            for i in range(1, 12):
                t = i / 12
                points.append(tuple((1 - t) ** 3 * a[k] + 3 * (1 - t) ** 2 * t * b[k] + 3 * (1 - t) * t * t * c[k] + t ** 3 * d[k] for k in (0, 1)))
        at = {'M': lambda: (v[0], v[1]), 'L': lambda: (v[0], v[1]), 'C': lambda: (v[4], v[5]), 'H': lambda: (v[0], at[1]), 'V': lambda: (at[0], v[0]),
              'h': lambda: (at[0] + v[0], at[1]), 'v': lambda: (at[0], at[1] + v[0])}[kind]()
        points.append(at)
    return points


def shapes():
    for file in DRAWINGS:
        for path in xml.parse(file).getroot():
            name = '{http://schemas.android.com/apk/res/android}'
            color = path.get(name + 'fillColor').lstrip('#')
            yield tuple(int(color[i:i + 2], 16) for i in (0, 2, 4)), outline(path.get(name + 'pathData'))


def png(size):
    """The icon with this many pixels per side."""
    grid, edge = size * FINE, (WHOLE - SEEN) / 2
    step = SEEN / grid
    canvas = [[None] * grid for _ in range(grid)]
    for row in range(grid):                                       # the background with round corners
        for column in range(grid):
            x, y = (column + 0.5) * step, (row + 0.5) * step
            dx, dy = max(ROUND - x, x - SEEN + ROUND, 0), max(ROUND - y, y - SEEN + ROUND, 0)
            if dx * dx + dy * dy <= ROUND * ROUND:
                canvas[row][column] = (0, 0, 0)
    for color, points in shapes():
        sides = list(zip(points, points[1:] + points[:1]))
        for row in range(grid):
            y = (row + 0.5) * step + edge
            cuts = sorted(a[0] + (y - a[1]) * (b[0] - a[0]) / (b[1] - a[1]) for a, b in sides if (a[1] <= y) != (b[1] <= y))
            for left, right in zip(cuts[::2], cuts[1::2]):
                for column in range(max(int((left - edge) / step + 0.5), 0), min(int((right - edge) / step + 0.5), grid)):
                    if canvas[row][column]:
                        canvas[row][column] = color
    rows = bytearray()
    for y in range(size):
        rows.append(0)
        for x in range(size):
            seen = [c for line in canvas[y * FINE:(y + 1) * FINE] for c in line[x * FINE:(x + 1) * FINE] if c]
            rows += bytes(sum(c[k] for c in seen) // len(seen) for k in range(3)) if seen else b'\0\0\0'
            rows.append(len(seen) * 255 // (FINE * FINE))

    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
    return b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', size, size, 8, 6, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(bytes(rows), 9)) + chunk(b'IEND', b'')


def make():
    """build/gen/icon.ico and build/gen/icon.png."""
    ico, large = steps.BUILD / 'gen/icon.ico', steps.BUILD / 'gen/icon.png'
    inputs = [*DRAWINGS, Path(__file__)]
    if steps.fresh(ico, inputs, ['icons']) and large.exists():
        return ico, large
    sizes = (16, 24, 32, 48, 64, 128, 256)
    pictures = [png(s) for s in sizes]
    at, head = 6 + 16 * len(sizes), struct.pack('<HHH', 0, 1, len(sizes))
    for size, picture in zip(sizes, pictures):
        head += struct.pack('<BBBBHHII', size % 256, size % 256, 0, 0, 1, 32, len(picture), at)
        at += len(picture)
    steps.write(large, pictures[-1])
    steps.write(ico, head + b''.join(pictures))
    steps.made(ico, inputs, ['icons'])
    return ico, large


if __name__ == '__main__':
    print(*make(), sep='\n')
