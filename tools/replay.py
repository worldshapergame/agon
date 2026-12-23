#!/usr/bin/env python3
"""Runs recordings again, without a window, and compares every check value. Owner: WS8. What a recording is: docs/ARCHITECTURE.md §12.5.

  replay.py FILE...              these recordings (.agonplay)
  replay.py --all                all recordings in tests/session/files/
  replay.py --make FILE [TICKS]  plays by itself (600 ticks) and makes a recording with the packages of the game as they are now
  replay.py --change TICK FILE   the same as with FILE, but one bit of the orders is changed: it must say that something differs

It says from which tick on something differs, and what: edits and bricks, matter, solids or circuits. Exit code 0: everything is equal.
A recording holds a state of the world and all orders since then. The game gives the newest five to ten minutes (`session::recording`).
"""
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'scripts'))
import contracts
import fetch_toolchain
import steps
import test as runner

PLAYER = ROOT / 'tests/session/replay_run.goose'


def build():
    """The player. Built again only when something changed."""
    box = runner.OUT / 'session-replay_run'
    for part in ('run', 'files'):
        shutil.rmtree(box / part, ignore_errors=True)
        (box / part).mkdir(parents=True)
    with fetch_toolchain.heavy():
        contracts.tree()
        program = runner.compile_goose(PLAYER, box, runner.prepare())
    if not (box / 'assets').exists():
        (box / 'assets').symlink_to(steps.BUILD / 'assets')
    return program, box


def main():
    args = sys.argv[1:]
    if not args or args[0] in ('-h', '--help'):
        sys.exit(__doc__)
    if args[0] == '--all':
        files = sorted((ROOT / 'tests/session/files').glob('*.agonplay'))
        if not files:
            print('no recordings in tests/session/files yet')
            return
        runs = [[str(f)] for f in files]
    elif args[0] == '--make':
        runs = [['--make', str(Path(args[1]).resolve()), args[2] if len(args) > 2 else '600']]
    elif args[0] == '--change':
        runs = [[str(Path(f).resolve()), '--change', args[1]] for f in args[2:]]
    else:
        runs = [[str(Path(f).resolve())] for f in args]
    try:
        program, box = build()
    except steps.Failed as problem:
        sys.exit(f'the player could not be built\n{problem}')
    wrong = 0
    for run in runs:
        wrong += subprocess.run([str(program), *run], cwd=box / 'run', env=runner.environment(box / 'files')).returncode != 0
    sys.exit(1 if wrong else 0)


if __name__ == '__main__':
    main()
