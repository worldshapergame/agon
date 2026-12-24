#!/usr/bin/env python3
"""Runs the tests. Owner: WS1. What is tested: docs/ARCHITECTURE.md §9.4.

  test.py                 everything
  test.py core world      only the tests of these packages
  test.py gfx/check       only this one
  test.py --show gfx      also print what passed tests say
  test.py --stop          no more tests after the first that fails: a landing (scripts/land.py) cannot succeed any more then
  test.py --list          the names of all tests
  test.py --device        the APK on a phone: one on the cable, or a virtual one (tools/phone.py); about two minutes

How to write a test: put a program into tests/<package>/, it is found by its name.
  <name>_test.goose   a root file with `fn ::main()`; `import core from "../../src/core";` and so on. `assert` what must be
                      true. It may call everything in src/: the C of native/ and all shaders are linked. `gfx::init(true)`
                      gives a graphics chip without a window. On Linux that is lavapipe, a driver that calculates in software.
                      A file <name>_test.c beside it is compiled with it, for C functions that only the test needs.
  <name>_test.py      a Python program. tests/app/check_test.py shows how one plays the whole game in a real window.
Tests that failed the last time run first. Passed means: exit code 0 within five minutes, and no complaint of the Vulkan checker (lines with "vulkan"). A good
test needs less than one minute alone; the end of the list names those that took more than two. Five minutes are there because two tests run at the same time, and
beside a heavy one the same test takes twice as long. First all tests are compiled, four at a time, then they run: nothing is compiled beside them. The current
folder of a test is empty and its own, so it may write files there; Agon's own folder (`host::storage_write`) is another.
"""
import concurrent.futures
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.path[:0] = [str(Path(__file__).resolve().parent), str(Path(__file__).resolve().parent.parent / 'tools')]
import build_pc
import contracts
import fetch_toolchain
import layout_check
import program
import steps

ROOT = steps.ROOT
OUT = steps.BUILD / 'test'
LIMIT = 300                      # seconds until a test is stopped. It is there for a test that hangs, not to measure: world/clear takes 84 s alone and more than 120 s beside another test
SLOW = 120                       # a test that took longer is named at the end


def find(wanted):
    """[(name, file)] of all tests, or those of some packages."""
    found = []
    for file in sorted((ROOT / 'tests').glob('*/*_test.*')):
        name = f'{file.parent.name}/{file.stem.removesuffix("_test")}'
        if file.suffix in ('.goose', '.py') and (not wanted or file.parent.name in wanted or name in wanted):
            found.append((name, file))
    return found


def environment(files):
    """For a program that uses the game's C code: the software driver on Linux, the checker on, no dialogs, own folder."""
    env = dict(os.environ, AGON_QUIET='1', AGON_VALIDATE='1', AGON_FILES=str(files), PYTHONPATH=str(ROOT / 'scripts'))
    if sys.platform == 'linux':
        driver = fetch_toolchain.path('lavapipe') / 'usr'
        env.update(LD_LIBRARY_PATH=f'{steps.BUILD / "linux-libraries"}:{driver}/lib/x86_64-linux-gnu', VK_DRIVER_FILES=f'{driver}/share/vulkan/icd.d/lvp_icd.json',
                   VK_LAYER_PATH=f'{driver}/share/vulkan/explicit_layer.d', XDG_RUNTIME_DIR=str(files), MESA_SHADER_CACHE_DIR=str(steps.BUILD / 'mesa-cache'))
        env.setdefault('LP_NUM_THREADS', '2')            # two tests at a time, four cores
        env.setdefault('SDL_VIDEODRIVER', 'offscreen')   # a window without a screen; tests that want a real one start Xvfb
        env.setdefault('SDL_AUDIO_DRIVER', 'dummy')      # a loudspeaker that nobody hears; tests/audio/game_test.py writes it into a file
    return env


def compile_goose(file, box, tools):
    """Compiles a test program with every check of the debug mode. Returns the program."""
    command, libraries, archive = tools
    source, target = box / 'test.c', box / 'test'
    steps.run([fetch_toolchain.goose(), '--standalone', '--debug', *program.RESERVE, '--color', 'never', '-o', source, contracts.TREE / file.relative_to(ROOT)],
              'goose', cwd=contracts.TREE)
    own = [f for f in [file.with_suffix('.c')] if f.exists()]
    whole = [*command, '-std=gnu11', '-O1', '-ffp-contract=off', '-w', '-o', target, source, *own, *(program.headers() if own else []), archive, libraries / 'libSDL3.so.0', libraries / 'libiconv.so.2',
             '-lm', '-lpthread', '-ldl', f'-Wl,-rpath,{libraries}']
    if not steps.fresh(target, [source, *own, archive], whole):
        steps.run(whole, 'compiling the C of the test')
        steps.made(target, [source, *own, archive], whole)
    return target


def ahead(test, tools):
    """Compiles one test, so that no compiler takes the processor from a test that runs. A mistake in it is told when it is its turn."""
    try:
        if test[1].suffix == '.goose':
            (OUT / test[0].replace('/', '-')).mkdir(parents=True, exist_ok=True)
            compile_goose(test[1], OUT / test[0].replace('/', '-'), tools)
    except steps.Failed:
        pass


def one(test, tools):
    """Runs one test. Returns (name, passed, seconds, output)."""
    name, file = test
    start = time.time()
    box = OUT / name.replace('/', '-')
    for part in ('run', 'files'):
        shutil.rmtree(box / part, ignore_errors=True)
        (box / part).mkdir(parents=True)
    try:
        command = [sys.executable, str(file)] if file.suffix == '.py' else [str(compile_goose(file, box, tools))]
    except steps.Failed as problem:
        return name, False, time.time() - start, str(problem)
    if not (box / 'assets').exists():
        (box / 'assets').symlink_to(steps.BUILD / 'assets')
    try:
        run = subprocess.run(command, capture_output=True, text=True, errors='replace', timeout=LIMIT, cwd=box / 'run', env=environment(box / 'files'))
        output = run.stdout + run.stderr
        return name, run.returncode == 0 and not re.search(r'vulkan check|ERROR: vulkan', output), time.time() - start, output
    except subprocess.TimeoutExpired as late:
        text = late.stdout or b''
        return name, False, time.time() - start, (text.decode(errors='replace') if isinstance(text, bytes) else text) + f'\nstopped after {LIMIT} s'


def prepare():
    """The C of native/ and the shaders as one library that every test links."""
    program.prepare()
    program.assets()
    command, libraries = program.linux()
    objects = program.native(steps.BUILD / 'obj/linux', command, without=('platform/main.c', 'platform/entry.c'))
    archive = steps.BUILD / 'obj/linux/libagon.a'
    make = [*steps.zig('ar'), 'rcs', archive, *objects]
    if not steps.fresh(archive, objects, make):
        archive.unlink(missing_ok=True)
        steps.run(make, 'collecting native/')
        steps.made(archive, objects, make)
    if sys.platform == 'linux':
        build_pc.linux()                                 # the whole game, for tests/app
    return command, libraries, archive


def main():
    args = sys.argv[1:]
    if args == ['--list']:
        print('\n'.join(name for name, _ in find([])))
        return
    if args == ['--device']:
        sys.exit(subprocess.run([sys.executable, str(ROOT / 'tests/app/phone.py')]).returncode)
    show, stop = '--show' in args, '--stop' in args
    args = [a for a in args if a not in ('--show', '--stop')]
    if any(a.startswith('-') for a in args):
        sys.exit(__doc__)
    failed = 0
    start = time.time()
    with fetch_toolchain.heavy():
        problems = contracts.check()
        print('\n'.join(problems) if problems else 'ok      contracts', flush=True)
        failed += bool(problems)
        if (ROOT / 'scripts/check_docs.py').exists() and not args:
            failed += subprocess.run([sys.executable, str(ROOT / 'scripts/check_docs.py')]).returncode != 0
        try:
            tools = prepare()
        except steps.Failed as problem:
            sys.exit(f'FAILED  building\n{problem}')
        if not args:
            count, problems, _ = layout_check.check()    # the same bytes in Goose and in the shaders
            print('\n'.join(f'WRONG {p}' for p in problems) or f'ok      layouts ({count})', flush=True)
            failed += bool(problems)
        remember = OUT / 'failed.txt'
        late = set(remember.read_text().split() if remember.exists() else []) & {name for name, _ in find([])}
        tests, done = sorted(find(args), key=lambda t: t[0] not in late), 0
        slow = []
        if not (stop and failed):
            with concurrent.futures.ThreadPoolExecutor(4) as pool:
                list(pool.map(lambda t: ahead(t, tools), tests))
            print(f'ok      compiled ({time.time() - start:.0f} s)', flush=True)
        with concurrent.futures.ThreadPoolExecutor(2) as pool:
            for name, passed, seconds, output in pool.map(lambda t: one(t, tools), tests if not (stop and failed) else []):
                print(f'{"ok     " if passed else "FAILED "} {name} ({seconds:.1f} s)', flush=True)
                done, failed = done + 1, failed + (not passed)
                slow += [f'{name} {seconds:.0f} s'] if seconds > SLOW else []
                late = late - {name} if passed else late | {name}
                remember.write_text('\n'.join(sorted(late)))
                if show or not passed:
                    print('    ' + '\n    '.join(output.strip().split('\n')[-60:]), flush=True)
                if stop and failed:
                    pool.shutdown(wait=False, cancel_futures=True)
                    break
    if slow:
        print(f'slow    longer than {SLOW} s: {", ".join(slow)}')
    print(f'{len(tests)} tests, {f"{failed} failed" if failed else "all passed"}{f", {len(tests) - done} not run" if done < len(tests) else ""}, {time.time() - start:.0f} s')
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
