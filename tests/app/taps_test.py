"""tests/app/taps_test.py (WS2, for WS1): two quick taps in a real window. The first opens the page Worlds, the second lands on its button "New world", when the
page is just being drawn for the first time or not even that. Both must count: a picture can take long, and then both come together."""
import collections
import re
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path[:0] = [str(ROOT / 'tools'), str(ROOT / 'scripts')]
import screenshot
import steps

if sys.platform != 'linux':
    print('not tested: needs Linux, the window is on an X server without a monitor')
    sys.exit(0)

FILES = Path.cwd() / 'agon'
PROGRAM = steps.BUILD / 'pc/linux/agon'
GAPS = [int(g) for g in sys.argv[1].split(',')] if len(sys.argv) > 1 else [0, 15, 40, 80]      # milliseconds between the taps
TIMES = 3


def until(what, seconds=10):
    end = time.time() + seconds
    while not (got := what()):
        assert time.time() < end and not game.over(), f'waited in vain; there are {list(game.buttons())}; {game.over()}'
        time.sleep(0.01)
    return got


def has(text):
    return any(name.startswith(text) for name in game.buttons())


def home():
    return 'Worlds' in game.buttons()


def play():
    return screenshot.Game((640, 600), 1.0, FILES, program=PROGRAM, validate=False)


def tap(at, held):
    game.move(*at)
    game.screen.button(1, True)
    time.sleep(held)
    game.screen.button(1, False)


# The first start says where the button is. The page Check this computer lies at the same place, so it counts as done.
with play() as game:
    game.find('Worlds', 60)
    time.sleep(1)
    game.tap('Worlds')
    until(lambda: not home())
    time.sleep(0.4)
    there = game.find('New world')
notes = FILES / 'device.txt'
notes.write_text(re.sub(r'^checked .*\n', '', notes.read_text(), flags=re.M) + f'checked {(ROOT / "version.txt").read_text().strip()}\n')

table = collections.defaultdict(collections.Counter)
with play() as game:                                                # so the first try meets a page that this start has never drawn
    game.find('Worlds', 60)
    time.sleep(1.5)
    assert not has('Check this')
    for gap in GAPS:
        for held in (0, 40):
            for _ in range(TIMES):
                time.sleep(0.3)
                at, mark = game.find('Worlds'), len(game.lines)
                game.move(*at)
                time.sleep(0.12)
                tap(at, 0.06)
                time.sleep(gap / 1000)
                tap(there, held / 1000)
                time.sleep(0.7)
                opened = any(re.search(r'World 1 \t', line) for line in game.lines[mark:])
                table[gap, held]['both count' if has('Create') else 'the second is lost' if has('World 1') else 'both are lost' if home() and not opened
                                 else 'the page is closed again' if home() else 'another page'] += 1
                while not home():                                   # one step back, and only one: on the start page Escape ends the game
                    seen = game.buttons()
                    game.key('Escape')
                    until(lambda: game.buttons() and game.buttons() != seen)
                    time.sleep(0.2)
for (gap, held), what in table.items():
    print(f'{gap:3} ms between them, the second held for {held:2} ms:', dict(what))
wrong = sum(n for what in table.values() for name, n in what.items() if name != 'both count')
assert wrong == 0, f'{wrong} of {sum(sum(what.values()) for what in table.values())} pairs of quick taps went wrong'
print('every pair of quick taps counts')
