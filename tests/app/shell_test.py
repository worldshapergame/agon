"""tests/app/shell_test.py (WS1): the start screen, worlds, trash, settings and About in a real window, used like a player would,
with Vulkan's own checker on. Buttons are found by their text."""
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

HERE = Path.cwd()
FILES = HERE / 'agon'
WORLDS = FILES / 'worlds'
PROGRAM = steps.BUILD / 'pc/linux/agon'


def until(what, text, seconds=10):
    end = time.time() + seconds
    while not what():
        assert time.time() < end, f'{text}: {sorted(p.name for p in WORLDS.rglob("*"))}'
        time.sleep(0.05)


def typed(game, field, text, old):
    game.tap(field)
    time.sleep(0.4)
    for _ in range(old):
        game.key('BackSpace')
    game.type(text)
    time.sleep(0.4)


def well(game):
    output = '\n'.join(game.lines)
    assert game.process.returncode == 0, f'exit code {game.process.returncode}\n{output}'
    assert 'ERROR: ' not in output, output


with screenshot.Game((800, 600), 1.0, FILES, program=PROGRAM, validate=True, screen=(1300, 900)) as game:
    # The first start: a world is there already, one tap leads into it.
    game.find('Start', 60)
    assert 'Continue' not in ' '.join(game.buttons())
    until(lambda: (WORLDS / 'World 1.agon').exists(), 'the first world')
    assert 'exact yes' in (FILES / 'device.txt').read_text()
    game.tap('Start')
    until(lambda: not game.buttons(), 'no page is open')
    game.key('Escape')
    game.find('Reset view')

    # A new world with a name of its own. What no file may be called becomes "-".
    game.tap('Worlds')
    game.tap('New world')
    game.find('Create')
    typed(game, 'Name', 'red/dunes', 7)
    game.tap('Create')
    until(lambda: (WORLDS / 'red-dunes.agon').exists(), 'the new world')

    # The other one: another name, into the trash, and back again. The open one offers neither.
    game.key('Escape')
    game.tap('Worlds')
    game.tap('red-dunes')
    game.find('Continue')
    assert not {'Rename', 'Delete'} & set(game.buttons())
    game.tap('Copy')
    until(lambda: (WORLDS / 'red-dunes copy.agon').exists(), 'the copy')
    assert (WORLDS / 'red-dunes copy.agon').read_bytes() == (WORLDS / 'red-dunes.agon').read_bytes()
    game.key('Escape')
    game.tap('World 1')
    game.tap('Rename')
    time.sleep(0.4)
    typed(game, 'Name', 'b', 0)
    game.tap('Rename')
    until(lambda: (WORLDS / 'World 1b.agon').exists() and not (WORLDS / 'World 1.agon').exists(), 'the other name')
    game.find('Delete')
    game.tap('Delete')
    game.find('Keep it')
    game.tap('Delete')
    until(lambda: [p.name for p in (WORLDS / 'trash').glob('* World 1b.agon')] and not (WORLDS / 'World 1b.agon').exists(), 'in the trash')
    game.tap('Trash')
    game.find('World 1b')
    (HERE / 'trash.png').write_bytes(screenshot.png(*game.shot()))
    game.tap('World 1b')
    until(lambda: (WORLDS / 'World 1b.agon').exists(), 'out of the trash')
    game.wait('World 1b is back', 5)
    game.key('Escape')
    time.sleep(0.3)
    game.key('Escape')

    # Settings keep what was chosen while the page is closed. A tap beside a page closes it.
    game.tap('Settings')
    game.tap('Graphics')
    x, y = game.find('Picture size')
    game.tap(x + 150, y + 11)
    x, y = game.find('Pictures in a second')
    game.tap(x - 145, y + 11)                                # thirty: from now on every picture stays for two of the display's own
    (HERE / 'graphics.png').write_bytes(screenshot.png(*game.shot()))
    seen = len(game.lines)
    until(lambda: any(31.0 < float(m[1]) < 50.0 for l in game.lines[seen:] if (m := re.search(r'speed of the pages: .* half ([\d.]+)', l))), 'thirty pictures in a second', 14)
    game.tap(100, 300)
    game.find('Controls')
    game.tap(100, 300)
    game.find('Reset view')

    # Documents and licences come out of the program.
    game.tap('About')
    game.tap('Licences')
    game.tap('Goose')
    time.sleep(0.5)
    game.wheel(-3)
    time.sleep(0.5)
    (HERE / 'licence.png').write_bytes(screenshot.png(*game.shot()))
    game.size(900, 700)
    game.wait('screen: 900 x 700', 10)
    time.sleep(0.5)
well(game)
notes = (FILES / 'device.txt').read_text()
assert 'world red-dunes\n' in notes and 'window 900 700\n' in notes, notes

# The second start: the same window, the last world. A world file that is opened with Agon becomes a world of its own.
(HERE / 'World 1b.agon').write_bytes((WORLDS / 'World 1b.agon').read_bytes())
with screenshot.Game((640, 480), 1.0, FILES, program=PROGRAM, validate=True, screen=(1300, 900), more={'AGON_WINDOW': ''}, arguments=[HERE / 'World 1b.agon']) as game:
    game.wait('screen: 900 x 700', 20)
    until(lambda: (WORLDS / 'World 1b 2.agon').exists(), 'the opened world')
    game.key('Escape')
    game.tap('Worlds')
    game.find('World 1b 2')
well(game)
assert 'world World 1b 2\n' in (FILES / 'device.txt').read_text()

# A damaged world is said, and is no reason to stop.
(WORLDS / 'World 1b 2.agon').write_bytes(b'\0' * 100)
with screenshot.Game((800, 600), 1.0, FILES, program=PROGRAM, validate=True) as game:
    game.wait('World 1b 2 cannot be opened', 20)
    game.press(*game.find('Worlds'))                         # the message goes away while the finger is down, and other cards come: the tap still counts
    until(lambda: 'x' not in game.buttons(), 'the message stays')
    time.sleep(0.2)
    game.release()
    game.tap('red-dunes')
    game.tap('Open')
    until(lambda: not game.buttons(), 'no page is open')
well(game)
assert 'world red-dunes\n' in (FILES / 'device.txt').read_text()
print('passed')
