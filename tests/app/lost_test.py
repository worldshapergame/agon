"""tests/app/lost_test.py (WS1): the graphics driver gives up while the start screen is open (AGON_LOSE, a pretended loss). The
player reads it, the world behind the pages is there again, and Agon goes on until it is closed."""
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


def water(shot):
    """How much of the picture is the blue water of the scene. Buttons are another blue, and stand below."""
    width, height, rgb = shot
    step = 3 * 7
    upper = rgb[:width * (height * 6 // 10) * 3]
    return sum(1 for i in range(0, len(upper) - 2, step) if upper[i + 2] > 110 and upper[i + 2] > upper[i] + 50 and upper[i + 1] > upper[i] + 20) / (len(upper) / step)


def water_comes(game, when, old=None):
    """Waits for the scene: its shaders are compiled beside the pages, which do not wait for them. `old` does not count."""
    begun = time.time()
    while (shot := game.shot()) == old or water(shot) < 0.05:
        assert time.time() < begun + 30 and game.over() is None, f'{when}: water in {water(shot):.1%} of the picture\n' + '\n'.join(game.lines)
        time.sleep(0.02)
    print(f'{when}: water in {water(shot):.1%} of the picture after {time.time() - begun:.2f} s')


LOSE = Path.cwd() / 'lose'                                   # when this file appears the driver gives up; not after some pictures: a fast page draws hundreds in a second
with screenshot.Game((412, 800), 1.0, Path.cwd() / 'agon', program=steps.BUILD / 'pc/linux/agon', validate=True, more={'AGON_LOSE': str(LOSE)}) as game:
    game.find('Start', 60)
    water_comes(game, 'before the loss')
    for times in (1, 2):
        LOSE.touch()
        end = time.time() + 30
        while sum('the graphics chip works again' in line for line in game.lines) < times:
            assert time.time() < end and game.over() is None, '\n'.join(game.lines)
            time.sleep(0.02)
        water_comes(game, f'after loss {times}', game.shot())    # a new picture: the window shows the one from before the loss until then
    assert any('gave up' in line and 'ERROR' not in line for line in game.lines), 'the player is not told'
    game.find('Start')
output = '\n'.join(game.lines)
assert game.process.returncode == 0, f'exit code {game.process.returncode}\n{output}'
assert not [line for line in game.lines if 'ERROR: ' in line and 'gave up' not in line], output
