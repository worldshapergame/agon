#!/usr/bin/env python3
"""Mods that arrive, change, break and are repaired while the game runs (WS2): tests/mods/live.goose with the real agonc beside it.
Run it alone or through scripts/test.py mods/live."""
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path[:0] = [str(ROOT / 'scripts'), str(ROOT / 'native/mod')]
import build
import steps
import test as runner

OUT = steps.BUILD / 'mod/test/live'
# The C text of the whole game takes one to two minutes with -O1 on a busy computer, and a test has two. Nothing here needs speed.
run = steps.run
steps.run = lambda command, *more, **options: run(['-O0' if c == '-O1' else c for c in command], *more, **options)


BROKEN = '''#include "mod/agonc.h"
static int32_t run(const char *job, const char *folder, void (*say)(void *, const char *, size_t), void *to) { return AGONC_FAILED; }
static void stop(void) { }
const CompilerLibrary *agonc(void) { static const CompilerLibrary library = { run, stop }; return &library; }
'''


def play(box, program, *args):
    for part in ('run', 'files'):
        shutil.rmtree(box / part, ignore_errors=True)
        (box / part).mkdir(parents=True)
    done = subprocess.run([program, *args], capture_output=True, text=True, errors='replace', timeout=100, cwd=box / 'run', env=runner.environment(box / 'files'))
    print(done.stdout + (done.stderr if done.returncode or '--show' in sys.argv else ''), end='')
    if done.returncode or not done.stdout.endswith('ok\n'):
        sys.exit(f'live {" ".join(args)}: ended with {done.returncode}')


def main():
    runner.contracts.check()                                       # copies src/ and tests/ into build/tree
    tools = runner.prepare()
    OUT.mkdir(parents=True, exist_ok=True)
    program = runner.compile_goose(ROOT / 'tests/mods/live.goose', OUT, tools)
    if not (OUT / 'assets').exists():
        (OUT / 'assets').symlink_to(steps.BUILD / 'assets')
    (OUT / 'libagonc.so').unlink(missing_ok=True)
    play(OUT, program, 'alone')
    (OUT / 'broken.c').write_text(BROKEN)                          # one that makes a mistake at once
    steps.run([*build.compilers('linux')[0], '-shared', '-I', ROOT / 'native', '-o', OUT / 'libagonc.so', OUT / 'broken.c'], 'building a broken compiler')
    play(OUT, program, 'crash')
    (OUT / 'libagonc.so').unlink()
    shutil.copy2(build.agonc('linux'), OUT / 'libagonc.so')
    play(OUT, program)


if __name__ == '__main__':
    try:
        main()
    except steps.Failed as problem:
        sys.exit(f'FAILED\n{problem}')
