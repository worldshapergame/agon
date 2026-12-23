#!/usr/bin/env python3
"""zoom.py out.png a.png [b.png ...] [x y w h] [times] (WS3): cuts the same part out of pictures and shows them larger, below each other, for
looking at details with one's own eyes. Needs nothing but Python: reads and writes the PNGs of host::png_write (8 bits, RGB or RGBA)."""
import struct
import sys
import zlib


def read(path):
    data, at, body = open(path, 'rb').read(), 8, b''
    while at < len(data):
        n, kind = struct.unpack('>I4s', data[at:at + 8])
        part = data[at + 8:at + 8 + n]
        if kind == b'IHDR':
            w, h, bits, color = struct.unpack('>IIBB', part[:10])
        elif kind == b'IDAT':
            body += part
        at += 12 + n
    size = {2: 3, 6: 4}[color]
    raw, rows, before = zlib.decompress(body), [], bytearray(w * size)
    for y in range(h):
        kind, line = raw[y * (w * size + 1)], bytearray(raw[y * (w * size + 1) + 1:(y + 1) * (w * size + 1)])
        for i in range(len(line)):
            a, b, c = line[i - size] if i >= size else 0, before[i], before[i - size] if i >= size else 0
            if kind == 1: line[i] = (line[i] + a) & 255
            elif kind == 2: line[i] = (line[i] + b) & 255
            elif kind == 3: line[i] = (line[i] + (a + b) // 2) & 255
            elif kind == 4:
                p = a + b - c
                da, db, dc = abs(p - a), abs(p - b), abs(p - c)
                line[i] = (line[i] + (a if da <= db and da <= dc else b if db <= dc else c)) & 255
        rows.append([tuple(line[x * size:x * size + 3]) for x in range(w)])
        before = line
    return rows


def write(path, rows):
    raw = b''.join(b'\0' + b''.join(bytes(p) for p in row) for row in rows)
    chunk = lambda k, d: struct.pack('>I', len(d)) + k + d + struct.pack('>I', zlib.crc32(k + d))
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', len(rows[0]), len(rows), 8, 2, 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw)) + chunk(b'IEND', b''))


def main():
    files = [a for a in sys.argv[2:] if a.endswith('.png')]
    numbers = [int(a) for a in sys.argv[2:] if not a.endswith('.png')]
    out = []
    for f in files:
        rows = read(f)
        x, y, w, h = numbers[:4] if len(numbers) >= 4 else (0, 0, len(rows[0]), len(rows))
        times = numbers[4] if len(numbers) > 4 else 4
        for row in rows[y:y + h]:
            out += [[p for p in row[x:x + w] for _ in range(times)]] * times
        out += [[(255, 0, 255)] * (w * times)] * 4
    write(sys.argv[1], out)


if __name__ == '__main__':
    main()
