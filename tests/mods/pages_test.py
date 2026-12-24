#!/usr/bin/env python3
"""The pages of the mod manager (WS2): tests/mods/pages.goose with a double for ui that writes down what is drawn and presses things by their text.
Two devices: the first makes a mod, changes settings, solves a conflict and shares a pack as one file; the second gets this file and has to end up
with the same world. Run it alone or through scripts/test.py mods/pages.

  pages_test.py --show      also prints the pages as they were drawn"""
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path[:0] = [str(ROOT / 'scripts'), str(ROOT / 'tests/mods')]
import doubles
import steps
import test as runner

OUT = steps.BUILD / 'mod/test/pages'
# The C text of the whole game takes one to two minutes with -O1 on a busy computer, and a test has two. Nothing here needs speed.
run = steps.run
steps.run = lambda command, *more, **options: run(['-O0' if c == '-O1' else c for c in command], *more, **options)


def program():
    contracts = runner.contracts
    contracts.check()                                              # copies src/ and tests/ into build/tree
    tools = runner.prepare()
    tree = OUT / 'tree'
    for file in [*sorted((contracts.TREE / 'src').rglob('*.goose')), *sorted((contracts.TREE / 'tests/mods').glob('*.goose'))]:
        inside = file.relative_to(contracts.TREE)
        text = file.read_text()
        if inside.as_posix() == 'src/ui/ui.goose':
            text = doubles.with_doubles('ui', text, doubles=doubles.PAGES)
        steps.write(tree / inside, text)
    contracts.TREE = tree
    return runner.compile_goose(ROOT / 'tests/mods/pages.goose', OUT, tools)


def play(program, name, files=()):
    """One device: its own empty folder, with these files beside it."""
    box = OUT / name
    shutil.rmtree(box, ignore_errors=True)
    (box / 'run').mkdir(parents=True)
    (box / 'files').mkdir()
    for file in files:
        shutil.copy2(file, box / 'run' / file.name)
    done = subprocess.run([program, name], capture_output=True, text=True, errors='replace', timeout=100, cwd=box / 'run', env={**runner.environment(box / 'files'), 'PWD_OF_TEST': str(box / 'run')})
    (box / 'said.txt').write_text(done.stdout + '\n--- errors\n' + done.stderr)
    if '--show' in sys.argv:
        print(done.stdout)
    else:
        print('\n'.join(line for line in done.stdout.splitlines() if line.startswith(('ok', 'time'))))
    if done.returncode or not done.stdout.endswith('done\n'):
        sys.exit(f'FAILED: the {name} device ended with {done.returncode}\n{done.stdout[-3000:]}\n{done.stderr[-3000:]}')
    return re.search(r'^world (.*)$', done.stdout, re.M)[1], box / 'files'


def main():
    game = program()
    if not (OUT / 'assets').exists():
        (OUT / 'assets').symlink_to(steps.BUILD / 'assets')
    first, files = play(game, 'first')
    pack = files / 'shared/volcano-night-1.1.0.agonpack'
    assert pack.exists(), 'the pack was not shared'
    (OUT / 'broken.agonmod').write_bytes(pack.read_bytes()[:200])
    second, _ = play(game, 'second', [pack, OUT / 'broken.agonmod'])
    assert first == second, f'the two devices have different worlds: {first} and {second}'
    print('ok      a pack made with the pages of one device gives another device the same world')


if __name__ == '__main__':
    try:
        main()
    except steps.Failed as problem:
        sys.exit(f'FAILED\n{problem}')
    except AssertionError as problem:
        sys.exit(f'FAILED\n{problem}')
