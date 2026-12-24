#!/usr/bin/env python3
"""Does scripts/test.py count right? A few small tests of its own instead of the real ones, played by the real program: what passes, what fails, what tests nothing and
says so, and whether the tests that use the phone run one after the other, beside nothing else. No phone is needed: a double stands for it."""
import contextlib
import io
import os
import re
import shutil
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'scripts'))
import test as runner

HERE = Path.cwd()
TIMES = HERE / 'times'                                              # every small test notes when it began and ended
START = f"""import time
from pathlib import Path
began = time.time()
time.sleep(0.4)
with open({str(TIMES)!r}, 'a') as f: f.write(f'{{Path(__file__).stem}} {{began}} {{time.time()}}\\n')
"""
GOOD, BAD = "print('fine')\n", "raise SystemExit('wrong')\n"
NOTHING = "print('not tested: no phone is on')\n"                   # exit code 0, as before 2026-12-24: that counted as passed
COMPLAINT = "print('E ERROR: vulkan check: something')\n"
seen = []


class Double:
    """In place of the virtual phone: notes when the program switches it on and off."""
    def __init__(self): seen.append(('on', time.time()))
    def off(self): seen.append(('off', time.time()))


def play(tests, *options):
    """Plays these tests with the real main(). Returns (exit code, what it printed, {name: (began, ended)})."""
    shutil.rmtree(HERE / 'toy', ignore_errors=True)
    TIMES.unlink(missing_ok=True)
    seen.clear()
    for name, code in tests.items():
        file = HERE / f'toy/tests/toy/{name}_test.py'
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(START + code)
    said, argv = io.StringIO(), sys.argv
    try:
        sys.argv = ['test.py', 'toy', *options]
        with contextlib.redirect_stdout(said):
            runner.main()
    except SystemExit as end:
        code = end.code
    finally:
        sys.argv = argv
    times = {line.split()[0].removesuffix('_test'): tuple(map(float, line.split()[1:])) for line in TIMES.read_text().splitlines()} if TIMES.exists() else {}
    return code, said.getvalue(), times


def expect(what, right, said=''):
    print(f'{"right" if right else "WRONG"}   {what}')
    if not right:
        sys.exit(said or 1)


os.environ['AGON_HEAVY'] = '1'                                      # the real program that plays this test holds the lock
runner.ROOT, runner.OUT, runner.VirtualPhone = HERE / 'toy', HERE / 'out', Double
runner.contracts.check, runner.prepare = lambda: [], lambda: None

code, said, _ = play({'a': GOOD, 'b': GOOD})
expect('all pass: exit code 0, and no phone is switched on', code == 0 and '2 tests, all passed' in said and not seen, said)

code, said, _ = play({'a': GOOD, 'b': BAD, 'c': COMPLAINT})
expect('two fail, one of them only by a complaint of the Vulkan checker: exit code 1', code == 1 and '3 tests, 2 failed (toy/b, toy/c)' in said, said)

code, said, _ = play({'a': GOOD, 'b': NOTHING})
expect('one tests nothing: exit code 3, named, not counted as passed',
       code == 3 and '2 tests, 1 NOT TESTED (toy/b)' in said and 'all passed' not in said and not re.search(r'^ok +toy/b', said, re.M) and 'no phone is on' in said, said)

code, said, _ = play({'a': BAD, 'b': NOTHING})
expect('one fails and one tests nothing: exit code 1, both named', code == 1 and '1 failed (toy/a), 1 NOT TESTED (toy/b)' in said, said)

code, said, times = play({'a_phone': GOOD, 'b': GOOD, 'c_phone_too': GOOD, 'd': GOOD, 'phone_e': GOOD})
phones = sorted(times[n] for n in ('a_phone', 'c_phone_too', 'phone_e'))
expect('three with the phone run one after the other, and after all others', code == 0 and all(x[1] <= y[0] for x, y in zip(phones, phones[1:]))
       and max(times[n][1] for n in 'bd') <= phones[0][0], f'{said}\n{times}')
expect('the others run two at a time', times['b'][0] < times['d'][1] and times['d'][0] < times['b'][1], str(times))
expect('the phone is switched on once, when all others are done, and off after its last test', [x for x, _ in seen] == ['on', 'off'] and max(times[n][1] for n in 'bd') <= seen[0][1] <= phones[0][0]
       and phones[-1][1] <= seen[1][1], f'{seen}\n{times}')

code, said, times = play({'a': NOTHING, 'b_phone': GOOD}, '--stop')
expect('--stop ends there too, before a phone is switched on', code == 3 and 'b_phone' not in times and '1 tests were not run' in said and not seen, f'{said}\n{seen}')

code, said, times = play({'a_phone': BAD, 'b_phone': GOOD}, '--stop')
expect('a phone goes off, too, when its first test fails', code == 1 and 'b_phone' not in times and [x for x, _ in seen] == ['on', 'off'], f'{said}\n{seen}')

code, said, _ = play({'other': "import sys, types\nsys.modules['phone'] = types.ModuleType('phone')\n" + 'import phone\n' + GOOD})
expect('a test that uses the phone without saying so in its name is wrong', code == 1 and 'toy/other: uses the phone' in said, said)
