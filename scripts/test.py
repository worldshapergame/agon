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

Passed means: exit code 0 within five minutes, and no complaint of the Vulkan checker (lines with "vulkan"). A test that cannot test anything here prints a line that
begins with "not tested: " and says why. That never counts as passed: it is counted by itself and named at the end, and the exit code is 3 (1: something failed;
0: everything was tested, and all of it passed), so nothing lands (scripts/land.py).
A test that uses a phone has the word `phone` in its name. These run at the end, one after the other and beside nothing else, on the virtual phone (tools/phone.py).
When none is on, it is switched on at the beginning, while the other tests run, and off at the end.
All others run two at a time, first those that failed the last time. A good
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
import phone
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


def on_phone(test):
    return 'phone' in test[0]


def play(tests, one):
    """Runs the tests and hands back each result as it comes. Two at a time; those that use the phone at the end, one after the other: there is one phone, and one APK for it."""
    with concurrent.futures.ThreadPoolExecutor(2) as pool:
        yield from pool.map(one, [t for t in tests if not on_phone(t)])
    yield from map(one, [t for t in tests if on_phone(t)])


def verdict(code, output):
    """True: passed. False: failed. None: it tested nothing, and says so."""
    if code or re.search(r'vulkan check|ERROR: vulkan', output):
        return False
    return None if re.search(r'^\s*not tested\b', output, re.M) else True


def result(count, failed, untested, seconds):
    """The last line, and the exit code. `count` tests were wanted; `failed` and `untested` are names."""
    said = ', '.join([f'{len(failed)} failed ({", ".join(failed)})'] * bool(failed) + [f'{len(untested)} NOT TESTED ({", ".join(untested)})'] * bool(untested))
    return f'{count} tests, {said or "all passed"}, {seconds:.0f} s', 1 if failed else 3 if untested else 0


class VirtualPhone:
    """The phone for the tests that need one. It starts beside the other tests, because that takes minutes. One that is on already is used, and stays on."""
    def __init__(self):
        self.start, self.said, self.waited = time.time(), OUT / 'phone.txt', False
        OUT.mkdir(parents=True, exist_ok=True)
        self.process = None if phone.state() else subprocess.Popen([sys.executable, str(ROOT / 'tools/phone.py'), 'on', 'android-16', 'empty'], stdout=open(self.said, 'w'),
                                                                   stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)

    def wait(self):
        if self.process and not self.waited:
            fine, self.waited = self.process.wait() == 0, True
            print(f'ok      a virtual phone is on ({time.time() - self.start:.0f} s after the beginning)' if fine else f'NO PHONE  {self.said.read_text().strip()[-1500:]}', flush=True)

    def keep(self):
        """It ends by itself when nobody uses it for 20 minutes, and the other tests may take that long."""
        if phone.HOME.exists():
            phone.USED.touch()

    def off(self):
        if self.process:
            self.process.terminate()
            self.process.wait()
            phone.switch_off()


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
    """Runs one test. Returns (name, passed, seconds, output). `passed` as in `verdict`: None is not passed."""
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
        return name, verdict(run.returncode, output), time.time() - start, output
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
    if not args:                                         # some tests do less, or something else, when a variable says so (AGON_ONLY, AGON_LOOK, …). Not when everything is tested
        for name in [n for n in os.environ if n.startswith('AGON_') and n not in ('AGON_HEAVY', 'AGON_TOOLCHAIN', 'AGON_PHONE_CORES', 'AGON_SLOW')]:
            print(f'{name} is set: not looked at in a whole run', flush=True)
            del os.environ[name]
    failed, untested, slow, done, virtual = [], [], [], 0, None
    start = time.time()
    with fetch_toolchain.heavy():
        problems = contracts.check()
        print('\n'.join(problems) if problems else 'ok      contracts', flush=True)
        failed += ['contracts'] * bool(problems)
        if (ROOT / 'scripts/check_docs.py').exists() and not args:
            failed += ['documents'] * (subprocess.run([sys.executable, str(ROOT / 'scripts/check_docs.py')]).returncode != 0)
        try:
            tools = prepare()
        except steps.Failed as problem:
            sys.exit(f'FAILED  building\n{problem}')
        if not args:
            count, problems, _ = layout_check.check()    # the same bytes in Goose and in the shaders
            print('\n'.join(f'WRONG {p}' for p in problems) or f'ok      layouts ({count})', flush=True)
            failed += ['layouts'] * bool(problems)
        remember = OUT / 'failed.txt'
        late = set(remember.read_text().split() if remember.exists() else []) & {name for name, _ in find([])}
        tests = sorted(find(args), key=lambda t: t[0] not in late)
        strange = [name for name, file in tests if file.suffix == '.py' and not on_phone((name, file)) and re.search(r'^(import|from) (phone|whole_phone_test)\b', file.read_text(encoding='utf-8'), re.M)]
        if strange:
            print(f'WRONG   {", ".join(strange)}: uses the phone, so `phone` has to be in its name', flush=True)
            failed += strange
        if not (stop and failed):
            try:
                if any(map(on_phone, tests)):
                    virtual = VirtualPhone()
                with concurrent.futures.ThreadPoolExecutor(4) as pool:
                    list(pool.map(lambda t: ahead(t, tools), tests))
                print(f'ok      compiled ({time.time() - start:.0f} s)', flush=True)

                def run(test):
                    if virtual and on_phone(test):
                        virtual.wait()
                    return one(test, tools)
                for name, passed, seconds, output in play(tests, run):
                    done += 1
                    if virtual:
                        virtual.keep()
                    print(f'{"ok     " if passed else "FAILED " if passed is False else "NOT TESTED"} {name} ({seconds:.1f} s)', flush=True)
                    failed += [name] * (passed is False)
                    untested += [name] * (passed is None)
                    slow += [f'{name} {seconds:.0f} s'] * (seconds > SLOW)
                    late = late - {name} if passed else late | {name}
                    remember.write_text('\n'.join(sorted(late)))
                    if show or not passed:
                        print('    ' + '\n    '.join(output.strip().split('\n')[-60:]), flush=True)
                    if stop and (failed or untested):
                        break
            finally:
                if virtual:
                    virtual.off()
    if slow:
        print(f'slow    longer than {SLOW} s: {", ".join(slow)}')
    if done < len(tests):
        print(f'stopped {len(tests) - done} tests were not run')
    said, code = result(len(tests), failed, untested, time.time() - start)
    print(said)
    sys.exit(code)


if __name__ == '__main__':
    main()
