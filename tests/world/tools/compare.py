#!/usr/bin/env python3
"""compare.py exact.png pages.png [size] (WS3): how much two pictures of the same view differ: every pixel, and averages of `size` x `size`
pixels (8), where tiny stones that lie one pixel beside each other do not count. Prints the worst places."""
import sys
import zoom

a, b = zoom.read(sys.argv[1]), zoom.read(sys.argv[2])
size = int(sys.argv[3]) if len(sys.argv) > 3 else 8
h, w = len(a), len(a[0])
one = sum(abs(a[y][x][k] - b[y][x][k]) for y in range(h) for x in range(w) for k in range(3)) / (3 * w * h)
tiles = []
for y in range(0, h - size + 1, size):
    for x in range(0, w - size + 1, size):
        d = [sum(b[y + j][x + i][k] - a[y + j][x + i][k] for j in range(size) for i in range(size)) / size ** 2 for k in range(3)]
        tiles.append((sum(abs(v) for v in d) / 3, x, y, [round(v) for v in d]))
tiles.sort(reverse=True)
mean = [sum(t[3][k] for t in tiles) / len(tiles) for k in range(3)]
print(f'of 255: every pixel {one:.2f}; averages of {size} x {size}: {sum(t[0] for t in tiles) / len(tiles):.2f}, a tenth of them above {tiles[len(tiles) // 10][0]:.1f}, most {tiles[0][0]:.1f}; '
      f'red, green, blue on the whole {mean[0]:+.1f} {mean[1]:+.1f} {mean[2]:+.1f}')
print('worst:', '; '.join(f'at {x} {y}: {d}' for _, x, y, d in tiles[:5]))
