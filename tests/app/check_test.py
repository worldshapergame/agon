"""tests/app/check_test.py (WS1): the whole game in a real window, used like a player would, with Vulkan's own checker on.
The page Check this phone: tapped, watched, its report compared. The window: made wide while it runs, hidden, shown again,
photographed with F12, closed."""
import re
import shutil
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


with screenshot.Game((450, 900), 1.25, FILES, program=steps.BUILD / 'pc/linux/agon', validate=True, screen=(960, 900)) as game:
    game.wait('screen: 450 x 900', 15)
    time.sleep(1.5)
    (HERE / 'start.png').write_bytes(screenshot.png(*game.shot()))
    game.tap(180, 675)                                   # the large button
    game.wait('the check begins', 5)
    game.wait('the check is done', 90)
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
    left = [b''.join(p[y * 700 * 3:y * 700 * 3 + 200 * 3] for y in range(60)) for p in (own, wide[2])]   # title: it does not move
    print('screenshot of the program against the screen:', differs(*left), 'of', len(left[0]), 'numbers differ')
    assert differs(*left) < 300

    # Out of sight nothing is drawn, and the program goes on afterwards.
    game.screen.hide(True)
    time.sleep(1)
    game.screen.hide(False)
    time.sleep(1.5)
    again = game.shot()
    assert again[:2] == (700, 400) and differs(again[2][:700 * 3 * 30], wide[2][:700 * 3 * 30]) < 300, 'the window stays empty after it was hidden'

output = game.output()                                   # with what it says while it closes
print(output)
assert game.process.returncode == 0, f'exit code {game.process.returncode}'
assert 'ERROR: ' not in output and 'warning: ' not in output, 'the program complains'
report = (FILES / 'check.txt').read_text()
print(report)
for name in ('Exact numbers', 'Order of work', 'Image formats', 'Files'):
    assert f'{name}: ok\n' in report, name
assert 'Same world: ok, 180 ticks' in report and len(re.findall(r'^Tick \d+: [0-9a-f]{16} ok$', report, re.M)) == 6 and 'WRONG' not in report
assert not (FILES / 'check').exists(), 'the file test leaves something behind'
assert (FILES / 'cache/pipelines.bin').stat().st_size >= 32 and 'window 450 x 900' in (FILES / 'log.txt').read_text()
