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
    print('needs Linux: the window is on an X server without a monitor')
    sys.exit(0)


def water(game):
    """How much of the picture is the blue water of the scene. Buttons are another blue, and stand below."""
    width, height, rgb = game.shot()
    step = 3 * 7
    upper = rgb[:width * (height * 6 // 10) * 3]
    return sum(1 for i in range(0, len(upper) - 2, step) if upper[i + 2] > 110 and upper[i + 2] > upper[i] + 50 and upper[i + 1] > upper[i] + 20) / (len(upper) / step)


with screenshot.Game((412, 800), 1.0, Path.cwd() / 'agon', program=steps.BUILD / 'pc/linux/agon', validate=True, more={'AGON_LOSE': '25'}) as game:
    game.find('Start', 60)
    end = time.time() + 5
    while (before := water(game)) < 0.05:                    # the first pictures are still on their way to the screen
        assert time.time() < end, f'water in {before:.1%} of the picture before the loss'
        time.sleep(0.05)
    for times in (1, 2):
        end = time.time() + 30
        while sum('the graphics chip works again' in line for line in game.lines) < times:
            assert time.time() < end and game.over() is None, '\n'.join(game.lines)
            time.sleep(0.02)
        time.sleep(0.4)
        now = water(game)
        print(f'loss {times}: water in {before:.1%} of the picture before, {now:.1%} after')
        assert now > 0.05, f'loss {times}: the world behind the pages is gone, water in {now:.1%} of the picture'
    assert any('gave up' in line and 'ERROR' not in line for line in game.lines), 'the player is not told'
    game.find('Start')
output = '\n'.join(game.lines)
assert game.process.returncode == 0, f'exit code {game.process.returncode}\n{output}'
assert not [line for line in game.lines if 'ERROR: ' in line and 'gave up' not in line], output
