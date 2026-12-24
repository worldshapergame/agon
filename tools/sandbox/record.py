#!/usr/bin/env python3
"""Makes mods/agon.base/sandbox/beginning.bin: the first five seconds of the sandbox, calculated by the real solver on this computer. Why: src/sandbox/record.goose.

  record.py           make it anew (about a minute)
  record.py --check   say whether the solver, the scene or the materials changed since it was made

Beside it lies beginning.txt: a sum over all sources that decide what is in it."""
import hashlib
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(ROOT / 'scripts'))
TARGET, NOTE = ROOT / 'mods/agon.base/sandbox/beginning.bin', ROOT / 'mods/agon.base/sandbox/beginning.txt'


def sources():
    files = [p for top in ('src/matter', 'shaders/matter', 'mods/agon.base/matter', 'mods/agon.base/rules') for p in (ROOT / top).rglob('*') if p.is_file()]
    return sorted([*files, ROOT / 'src/sandbox/scene.goose', ROOT / 'shaders/common/exact.glsl', ROOT / 'tools/sandbox/record.goose'])


def total():
    h = hashlib.sha256()
    for file in sources():
        h.update(file.relative_to(ROOT).as_posix().encode() + b'\0' + file.read_bytes().replace(b'\r\n', b'\n'))
    return h.hexdigest()


def main():
    if '--check' in sys.argv:
        fits = TARGET.exists() and NOTE.exists() and NOTE.read_text().split()[-1] == total()
        print('the recorded beginning fits the solver and the scene' if fits else 'NOT UP TO DATE: python3 tools/sandbox/record.py')
        sys.exit(0 if fits else 1)
    import contracts
    import steps
    import test
    contracts.tree()
    to = contracts.TREE / 'tools/sandbox/record.goose'
    to.parent.mkdir(parents=True, exist_ok=True)
    to.write_bytes((ROOT / 'tools/sandbox/record.goose').read_bytes())
    box = steps.BUILD / 'record'
    (box / 'files').mkdir(parents=True, exist_ok=True)
    program = test.compile_goose(ROOT / 'tools/sandbox/record.goose', box, test.prepare(game=False))
    if not (box / 'assets').exists():
        (box / 'assets').symlink_to(steps.BUILD / 'assets')
    env = dict(test.environment(box / 'files'), LP_NUM_THREADS='4', AGON_VALIDATE='0')
    subprocess.run([str(program)], cwd=box / 'files', env=env, check=True)
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    TARGET.write_bytes((box / 'files/beginning.bin').read_bytes())
    NOTE.write_text(f'made by tools/sandbox/record.py from {len(sources())} sources with the sum {total()}\n')


if __name__ == '__main__':
    main()
