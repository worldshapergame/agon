#!/usr/bin/env python3
"""Draws one scene with the game's own renderer, without a window, and makes a picture to look at. Owner: WS6.

    python3 tests/render/picture.py <scene> <width> <height> <frames> [--exposure <per cd/m2>] [--out <name>] [--program picture]

<scene> is a file of tests/render/golden/ without its ending. Writes build/pictures/<name>.pfm (the light, for
tests/render/truth/compare.py) and .png (the screen). Needs what scripts/test.py needs, and nothing else.
"""
import struct
import subprocess
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts'))
import contracts  # noqa: E402
import steps  # noqa: E402
import test  # noqa: E402


def png(path, width, height, rgba):
    def part(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
    rows = b''.join(b'\0' + bytes(b for i, b in enumerate(rgba[y * width * 4:(y + 1) * width * 4]) if i % 4 != 3) for y in range(height))
    path.write_bytes(b'\x89PNG\r\n\x1a\n' + part(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0)) + part(b'IDAT', zlib.compress(rows, 6)) + part(b'IEND', b''))


def option(name, otherwise):
    if name not in sys.argv:
        return otherwise
    i = sys.argv.index(name)
    value = sys.argv[i + 1]
    del sys.argv[i:i + 2]
    return value


def main():
    exposure, out, program = option('--exposure', '0'), option('--out', ''), option('--program', 'picture')
    scene, width, height, frames = sys.argv[1:5]
    out = out or f'{scene}-{width}x{height}'
    problems = contracts.check()
    if problems:
        sys.exit('\n'.join(problems))
    box = steps.BUILD / f'test/render-{program}'
    for part in ('files', 'run'):
        (box / part).mkdir(parents=True, exist_ok=True)
    tool = test.compile_goose(ROOT / f'tests/render/{program}.goose', box, test.prepare())
    if not (box / 'assets').exists():
        (box / 'assets').symlink_to(steps.BUILD / 'assets')
    folder = steps.BUILD / 'pictures'
    folder.mkdir(exist_ok=True)
    env = test.environment(box / 'files')
    env.update(LP_NUM_THREADS='4', AGON_VALIDATE='0' if '--fast' in sys.argv else '1')
    run = subprocess.run([str(tool), str(ROOT / f'tests/render/golden/{scene}.scene'), width, height, frames, exposure, str(folder / out)], env=env, cwd=box / 'run')
    if run.returncode:
        sys.exit(run.returncode)
    rgba = (folder / f'{out}.rgba').read_bytes()
    png(folder / f'{out}.png', int(width), int(height), rgba)
    print(folder / f'{out}.png')


if __name__ == '__main__':
    main()
