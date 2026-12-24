#!/usr/bin/env python3
"""The checker of moddability (WS2), scripts/check_moddable.py: it has to find nothing wrong here, and it has to notice each kind of mistake. The mistakes are
made in a copy of the files, never in the real ones. Run it alone or through scripts/test.py mods/moddable."""
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path.insert(0, str(ROOT / 'scripts'))
import check_moddable as checker
import steps

COPY = steps.BUILD / 'moddable/copy'
FILES = ('mods/sdk', 'mods/examples', 'mods/agon.base', 'src/mods', 'docs/MODDING.md', 'docs/plans/contract-mod-api-v1.md', 'native/mod/api.inc')
checker.ROOT, checker.SDK, checker.HANDBOOK = COPY, COPY / 'mods/sdk', COPY / 'docs/MODDING.md'


def finds(file, old, new, *sentences):
    """Changes one place in the copy, runs the checks that need no compiler, and expects these sentences and no others."""
    shutil.rmtree(COPY, ignore_errors=True)
    for name in FILES:
        (COPY / name).parent.mkdir(parents=True, exist_ok=True)
        (shutil.copytree if (ROOT / name).is_dir() else shutil.copy2)(ROOT / name, COPY / name)
    if file:
        text = (COPY / file).read_text()
        assert old in text, f'{old} is not in {file}'
        (COPY / file).write_text(text.replace(old, new, 1))
    checker.wrong.clear()
    checker.the_contract()
    checker.the_examples()
    checker.texts()
    folders = [COPY / 'mods/agon.base', *sorted((COPY / 'mods/examples').iterdir()), *sorted((COPY / 'mods/sdk/templates').iterdir())]
    checker.the_files(folders)
    assert len(checker.wrong) == len(sentences) and all(s in w for s, w in zip(sentences, checker.wrong)), f'{file}: {old} → {new}\nwanted {sentences}\ngot    {checker.wrong}'


def mistakes():
    finds(None, '', '')
    finds('native/mod/api.inc', 'API(mx_pour)', '', 'mx_pour stands only in mods/sdk/agon.goose, compared with native/mod/api.inc', 'has 51 functions, not 52')
    finds('src/mods/bridge.goose', 'export "mx_heat"', 'export "mx_warm"', 'mx_heat stands only in', 'mx_warm stands not in')
    finds('mods/sdk/agon.goose', 'struct Pos { x: f64', 'struct Pos { x: f32', 'agon.goose and docs/plans/contract-mod-api-v1.md differ', 'Pos in src/mods/shapes.goose')
    finds('src/mods/shapes.goose', 'Broke { at: Pos, material: Material, size: f32 }', 'Broke { at: Pos, size: f32, material: Material }', 'Event in src/mods/shapes.goose')
    finds('docs/MODDING.md', 'fn save_point(name)', 'fn save_place(name)', 'the function save_place stands only in docs/MODDING.md', 'the function save_point stands not in docs/MODDING.md')
    finds('mods/examples/philipi.geyser/world.goose', '368.0', '300.0', 'philipi.geyser/world.goose is not what docs/MODDING.md prints')
    finds('mods/examples/philipi.moon/rules/moon.json', '"gravity"', '"gravitee"', 'rules/moon.json is not what', 'there is no field gravitee')
    finds('mods/sdk/templates/landscape/terrain/islands.json', '"size": "900 m"', '"size": [900]', 'islands.json.add.islands')
    finds('mods/sdk/templates/world_code/mod.json', '"for": "everyone"', '"for": "all"', '"all" is none of everyone, me')
    finds('mods/sdk/templates/world_rules/rules/world.json', '"change": {', '"change": ', 'world_rules/rules/world.json: ')
    finds('src/mods/pages.goose', 't(all, "ok", "OK")', 't(all, "ok", "Fine")', 'the text ok is "OK" here and "Fine"')
    return '11 kinds of mistakes are found, each with its file'


def relaxed():
    value = checker.relaxed('{ // a remark with "quotes"\n "a": "http://x", /* two\n lines */ "b": [1, 2, ], "c": "\\"//no remark\\"", }')
    assert value == {'a': 'http://x', 'b': [1, 2], 'c': '"//no remark"'}, value
    return 'remarks and commas at the end are read as the game reads them'


if __name__ == '__main__':
    done = subprocess.run([sys.executable, str(ROOT / 'scripts/check_moddable.py')], capture_output=True, text=True)
    print(done.stdout, done.stderr)
    if done.returncode:
        sys.exit('FAILED: something is wrong with the moddability of the game, see the lines with WRONG')
    try:
        print('ok     ', mistakes())
        print('ok     ', relaxed())
    except AssertionError as problem:
        sys.exit(f'FAILED\n{problem}')
