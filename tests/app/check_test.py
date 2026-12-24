"""tests/app/check_test.py (WS1): the whole game in a real window, used like a player would, with Vulkan's own checker on.
The page Check this phone: tapped, watched, its report compared. The window: made wide while it runs, hidden, shown again,
photographed with F12, closed."""
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path[:0] = [str(ROOT / 'tools'), str(ROOT / 'scripts'), str(Path(__file__).resolve().parent)]
import report
import screenshot
import steps

if sys.platform != 'linux':
    print('not tested: needs Linux, the window is on an X server without a monitor')
    sys.exit(0)

HERE = Path.cwd()
FILES = HERE / 'agon'
FILES.mkdir()


def differs(a, b):
    """How many of the colour numbers of two pictures of the same size differ by more than a little."""
    return sum(abs(x - y) > 8 for x, y in zip(a[::7], b[::7])) * 7


def read_png(path):
    """(width, height, rgb) through the program's own files: only what `png_write` makes (8 bits, RGBA)."""
    import zlib
    data, idat, size = path.read_bytes(), b'', None
    for kind, body, _ in screenshot.chunks(data):
        if kind == b'IHDR':
            size = int.from_bytes(body[:4], 'big'), int.from_bytes(body[4:8], 'big')
        if kind == b'IDAT':
            idat += body
    (w, h), raw, rows, last = size, zlib.decompress(idat), [], bytearray(size[0] * 4)
    for y in range(h):
        kind, line = raw[y * (w * 4 + 1)], bytearray(raw[y * (w * 4 + 1) + 1:(y + 1) * (w * 4 + 1)])
        for i in range(w * 4):
            a, b, c = line[i - 4] if i > 3 else 0, last[i], last[i - 4] if i > 3 else 0
            if kind == 1:
                line[i] = (line[i] + a) & 255
            elif kind == 2:
                line[i] = (line[i] + b) & 255
            elif kind == 3:
                line[i] = (line[i] + (a + b) // 2) & 255
            elif kind == 4:
                p = a + b - c
                near = min((abs(p - a), 0, a), (abs(p - b), 1, b), (abs(p - c), 2, c))[2]
                line[i] = (line[i] + near) & 255
        rows.append(line)
        last = line
    rgb = bytearray(w * h * 3)
    whole = b''.join(rows)
    for c in range(3):
        rgb[c::3] = whole[c::4]
    return w, h, bytes(rgb)


def title(rgb):
    """The upper left corner of a picture 700 x 400: only the title stands there, and it does not move as the water does."""
    return b''.join(rgb[y * 700 * 3:y * 700 * 3 + 200 * 3] for y in range(60))


with screenshot.Game((450, 900), 1.25, FILES, program=steps.BUILD / 'pc/linux/agon', validate=True, screen=(960, 900)) as game:
    game.wait('screen: 450 x 900', 15)
    time.sleep(1.5)
    (HERE / 'start.png').write_bytes(screenshot.png(*game.shot()))
    game.tap('Check this computer')                      # on the start screen
    game.wait('the check begins', 5)
    game.wait('the check is done', 200)                  # 55 s when nothing else runs
    time.sleep(0.5)
    (HERE / 'done.png').write_bytes(screenshot.png(*game.shot()))

    # The window changes its shape while the program runs.
    game.screen.resize(700, 400)
    game.wait('screen: 700 x 400', 15)
    time.sleep(1)
    wide = game.shot()
    (HERE / 'wide.png').write_bytes(screenshot.png(*wide))

    # What the program photographs is what the screen shows.
    game.screen.key('F12')
    line = game.wait('screenshots/', 15)
    w, h, own = read_png(FILES / line.split('agon: ')[1])
    assert (w, h) == (700, 400) == wide[:2], (w, h, wide[:2])
    print('screenshot of the program against the screen:', differs(title(own), title(wide[2])), 'of', len(title(own)), 'numbers differ')
    assert differs(title(own), title(wide[2])) < 300

    # Out of sight nothing is drawn, and the program goes on afterwards.
    game.screen.hide(True)
    time.sleep(1)
    game.screen.hide(False)
    back = time.time()
    while True:
        again = game.shot()
        now = differs(title(again[2]), title(wide[2])) if again[:2] == (700, 400) else -1
        if 0 <= now < 300:
            break
        (HERE / 'again.png').write_bytes(screenshot.png(*again))
        assert time.time() < back + 5, f'the window stays empty after it was hidden: {now} numbers of the title differ, see again.png'
        time.sleep(0.05)
    upper = differs(again[2][:700 * 3 * 30], wide[2][:700 * 3 * 30])
    print(f'after it was hidden the window is back within {time.time() - back:.2f} s; of the upper 30 lines {upper} numbers differ')

output = game.output()                                   # with what it says while it closes
print(output)
assert game.process.returncode == 0, f'exit code {game.process.returncode}'
assert 'ERROR: ' not in output and 'warning: ' not in output, 'the program complains'
text = (FILES / 'check.txt').read_text()
print(text)
report.check(text)
assert not (FILES / 'check').exists(), 'the file test leaves something behind'
log, store = (FILES / 'log.txt').read_text(), FILES / 'cache/pipelines.bin'
assert 'window 450 x 900' in log
none = 'the driver hands back none to store' in log         # the software driver of the tests: then there is no file. A driver with a chip: all it has made is in there
print('finished shaders:', 'the driver hands back none, no file' if none else f'{store.stat().st_size} bytes are stored')
assert not store.exists() if none else store.stat().st_size > 56 + 64, 'the store of finished shaders'
