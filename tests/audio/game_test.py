"""tests/audio/game_test.py (WS1): what comes out of the loudspeaker while somebody plays. SDL writes it into a file instead: 48,000 pairs of
decimals a second. The file begins again whenever the loudspeaker is opened."""
import array
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / 'tools'), str(ROOT / 'scripts')]
import screenshot
import steps

if sys.platform != 'linux':
    print('not tested: needs Linux, the window is on an X server without a monitor')
    sys.exit(0)

HERE = Path.cwd()
SOUND = HERE / 'sound.raw'
PROGRAM = steps.BUILD / 'pc/linux/agon'
RATE = 48000


def heard():
    """[(second, length, loudest)] of everything that was played since the loudspeaker was opened, with 0.1 s of nothing between two."""
    data = SOUND.read_bytes() if SOUND.exists() else b''
    all = array.array('f', data[:len(data) // 8 * 8])
    found, last = [], -RATE
    step = 48
    for at in range(0, len(all), 2 * step):
        most = max(max(all[at:at + 2 * step]), -min(all[at:at + 2 * step]))
        assert most <= 1, most
        if most == 0:
            continue
        frame = at // 2
        if frame - last > RATE // 10:
            found.append([frame, 0, 0.0])
        found[-1][1], found[-1][2], last = frame + step - found[-1][0], max(found[-1][2], most), frame
    return [(round(a / RATE, 3), round(b / RATE, 3), round(c, 3)) for a, b, c in found]


def until(what, text, seconds=10):
    end = time.time() + seconds
    while not what():
        assert time.time() < end, f'{text}: {heard()}'
        time.sleep(0.05)


def well(game):
    output = '\n'.join(line for line in game.lines if 'disk i/o' not in line and 'Writing to file' not in line)         # SDL says so as an error
    assert game.process.returncode == 0 and 'ERROR: ' not in output, f'exit code {game.process.returncode}\n{output}'


with screenshot.Game((800, 600), 1.0, HERE / 'agon', program=PROGRAM, validate=True, more={'SDL_AUDIO_DRIVER': 'disk', 'SDL_AUDIO_DISK_OUTPUT_FILE': str(SOUND)}) as game:
    game.find('Start', 60)
    time.sleep(0.5)
    assert not SOUND.exists(), 'the loudspeaker is open although nothing was touched'
    game.tap('Start')
    until(lambda: len(heard()) == 1, 'one tap is one tick')
    game.key('Escape')
    game.tap('Settings')
    game.tap('Audio')
    until(lambda: len(heard()) == 3, 'three taps are three ticks')
    ticks = heard()
    print('ticks (second, length, loudest):', ticks)
    assert all(0.03 < length < 0.06 and 0.02 < loud < 0.3 for _, length, loud in ticks), ticks

    # Behind other windows nothing sounds, and the loudspeaker is closed. In front again it opens with the next tap.
    game.screen.hide(True)
    time.sleep(1)
    size = SOUND.stat().st_size
    time.sleep(0.5)
    assert SOUND.stat().st_size == size, 'the loudspeaker still runs although the window cannot be seen'
    game.screen.hide(False)
    time.sleep(0.5)
    assert SOUND.stat().st_size == size, 'the loudspeaker was opened again without a sound'
    game.tap('x')                                        # one page back; the keyboard belongs to nobody now
    game.tap('Audio')
    until(lambda: len(heard()) == 1 and SOUND.stat().st_size < size, 'the first tick after coming back')

    # "Everything" pulled to the left: no sound at all
    x, y = game.find('Everything')
    for part in range(0, 400, 40):
        if part == 0:
            game.press(x, y)
        else:
            game.move(x - part, y)
        time.sleep(0.05)
    game.release()
    time.sleep(0.3)
    before = heard()
    game.tap('x')
    game.tap('Audio')
    time.sleep(0.5)
    assert heard() == before, f'silent, but heard {heard()}'
well(game)

# A computer without any sound: the game does not mind.
with screenshot.Game((640, 480), 1.0, HERE / 'mute', program=PROGRAM, validate=True, more={'SDL_AUDIO_DRIVER': 'none of them'}) as game:
    game.tap('Worlds')
    game.find('New world')
well(game)
print([line for line in game.lines if 'sound' in line])
