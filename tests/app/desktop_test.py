"""tests/app/desktop_test.py (WS1): a PC around the window (native/platform/desktop.c). A second start on the same folder hands
over what it was opened with and ends, another folder has an Agon of its own, and the file types are written for this user."""
import subprocess
import sys
import time
import xml.etree.ElementTree
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path[:0] = [str(ROOT / 'tools'), str(ROOT / 'scripts')]
import screenshot
import steps

if sys.platform != 'linux':
    print('not tested: needs Linux, the window is on an X server without a monitor')
    sys.exit(0)

HERE = Path.cwd()
FILES, HOME = HERE / 'agon', HERE / 'home of "me" 100%'
PROGRAM = steps.BUILD / 'pc/linux/agon'


def until(what, text, seconds=10):
    end = time.time() + seconds
    while not what():
        assert time.time() < end, text
        time.sleep(0.05)


def saved(world):
    """A save is whole once its last 16 bytes say so (src/session/store.goose, LAST). Before that the file is only a head: the
    world is saved after its first tick, and a computer with much to do takes a while to get there."""
    return world.exists() and world.read_bytes()[-16:-8] == b'AGONLAST'


def again(game, *opened):
    """Starts Agon a second time on the same folder: it has to end by itself, without a window."""
    env = screenshot.steps_environment(FILES)
    env.update(DISPLAY=game.screen.name, SDL_VIDEODRIVER='x11', AGON_QUIET='1')
    begun = time.time()
    run = subprocess.run([str(PROGRAM), *opened], cwd=HERE, env=env, capture_output=True, text=True, timeout=20)
    said = run.stdout + run.stderr
    assert run.returncode == 0 and not said, f'exit code {run.returncode}: {said}'
    print(f'the second start with {opened} ended after {time.time() - begun:.2f} s')


def well(game):
    output = '\n'.join(game.lines)
    assert game.process.returncode == 0 and 'ERROR: ' not in output, f'exit code {game.process.returncode}\n{output}'


with screenshot.Game((640, 480), 1.0, FILES, program=PROGRAM, validate=True) as game:
    game.find('Start', 60)
    until(lambda: saved(FILES / 'worlds/World 1.agon'), 'the first world was not saved')
    (HERE / 'gift of a friend.agon').write_bytes((FILES / 'worlds/World 1.agon').read_bytes())
    again(game, 'gift of a friend.agon')                 # a name without its folder: another program has another current folder
    until((FILES / 'worlds/gift of a friend.agon').exists, 'the world of the second start was not opened')
    again(game)                                          # only a click on the icon
    again(game, 'agon://join/TEST', '--some-option')
    assert not list((FILES / 'open').iterdir()), 'something is left behind'
    game.key('Escape')
    game.find('Reset view')                              # it still listens
well(game)
assert 'world gift of a friend\n' in (FILES / 'device.txt').read_text()

# Agon was ended before a new world had its first tick: the file is only a head. The world begins again, and nothing is reported as broken.
never = FILES / 'worlds/Never saved.agon'
never.write_bytes((FILES / 'worlds/World 1.agon').read_bytes()[:16])
(FILES / 'device.txt').write_text((FILES / 'device.txt').read_text().replace('world gift of a friend\n', 'world Never saved\n'))
with screenshot.Game((640, 480), 1.0, FILES, program=PROGRAM, validate=True) as game:
    game.find('Continue', 60)
    until(lambda: saved(never), 'the world that was never saved did not begin again')
well(game)
assert not any('cannot be opened' in line for line in game.lines), game.lines

# Without a folder of its own the program belongs to the user, and the desktop learns what it opens.
HOME.mkdir()
with screenshot.Game((640, 480), 1.0, HERE / 'other', program=PROGRAM, more={'AGON_FILES': '', 'HOME': str(HOME), 'XDG_DATA_HOME': str(HOME / '.local/share'), 'XDG_CONFIG_HOME': str(HOME / '.config')}) as game:
    game.find('Start', 60)
    entry, types = HOME / '.local/share/applications/com.brainiac.agon.desktop', HOME / '.local/share/mime/packages/com.brainiac.agon.xml'
    until(lambda: entry.exists() and types.exists(), f'no file types in {sorted(HOME.rglob("*"))}')
well(game)
lines = entry.read_text().split('\n')
assert lines[0] == '[Desktop Entry]' and f'Exec="{PROGRAM}" %u' in lines and 'x-scheme-handler/agon;' in entry.read_text(), lines
globs = {one.get('pattern') for one in xml.etree.ElementTree.parse(types).iter() if one.tag.endswith('glob')}
assert globs == {'*.agon', '*.agonmod', '*.agonpack'}, globs
