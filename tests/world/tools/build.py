#!/usr/bin/env python3
"""build.py view look ... (WS3): makes test programs of this folder ready for look.sh: the shaders, the Goose code, the program. Quicker than
scripts/test.py, because it leaves out the game and all other tests. It runs nothing."""
import concurrent.futures
import pathlib
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'scripts'))
import fetch_toolchain                          # noqa: E402
import program                                  # noqa: E402
import steps                                    # noqa: E402
import test                                     # noqa: E402

start = time.time()
program.prepare()
command, libraries = program.linux()
objects = program.native(steps.BUILD / 'obj/linux', command, without=('platform/main.c', 'platform/entry.c'))
archive = steps.BUILD / 'obj/linux/libagon.a'
make = [*steps.zig('ar'), 'rcs', archive, *objects]
if not steps.fresh(archive, objects, make):
    archive.unlink(missing_ok=True)
    steps.run(make, 'collecting native/')
    steps.made(archive, objects, make)
middle = time.time()


def make_one(name):
    box = steps.BUILD / 'test' / f'world-{name}'
    box.mkdir(parents=True, exist_ok=True)
    try:
        test.compile_goose(ROOT / f'tests/world/{name}_test.goose', box, (command, libraries, archive))
    except steps.Failed as problem:
        return str(problem)[:3000]
    (box / 'built').touch()                     # look.sh asks whether something is newer


with concurrent.futures.ThreadPoolExecutor(2) as two:      # each of them runs the compilers as programs of their own
    wrong = [said for said in two.map(make_one, sys.argv[1:]) if said]
if wrong:
    sys.exit('\n'.join(wrong))
print(f'built {" ".join(sys.argv[1:])}: shaders and native {middle - start:.1f} s, tests {time.time() - middle:.1f} s')
