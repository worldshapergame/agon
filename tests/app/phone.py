"""tests/app/phone.py (WS1): the APK on a phone, a real one or a virtual one, treated like phones are treated: turned, left,
returned to, resized, swiped away. Not one of the tests that always run: scripts/test.py --device."""
import re
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path[:0] = [str(ROOT / 'tools'), str(ROOT / 'scripts'), str(Path(__file__).resolve().parent)]
import phone
import report

OUT = ROOT / 'build/test/phone'
OUT.mkdir(parents=True, exist_ok=True)
START = time.time()


def step(text):
    print(f'{time.time() - START:5.1f} s  {text}', flush=True)


def until(what, seconds=15):
    end = time.time() + seconds
    while not what():
        assert time.time() < end, f'did not happen within {seconds} s'
        time.sleep(0.2)


def picture(name):
    """Keeps what the screen shows, and looks at its corners: the page is a dark blue that gets lighter from the top to the
    bottom. So no edge stays black or belongs to another app, and nothing lies on its side. While Android turns the screen it
    shows a frozen picture of the old one, up to two seconds long: that does not count."""
    end = time.time() + 6
    while True:
        width, height, rgb = p.shot()
        corners = [tuple(rgb[(y * width + x) * 3:(y * width + x) * 3 + 3]) for y in (2, height - 3) for x in (2, width - 3)]
        blue = all(r < g < b < 60 for r, g, b in corners)
        if blue and min(corners[2][1], corners[3][1]) > max(corners[0][1], corners[1][1]) + 5:
            break
        assert time.time() < end, f'{name}: the corners are {corners}'
        time.sleep(0.3)
    (OUT / f'{name}.png').write_bytes(phone.screenshot.png(width, height, rgb))
    return width, height


def action(line, do, *numbers, seconds=20):
    """Does something, and waits for what the game says about it from now on."""
    p.lines.clear()
    do(*numbers)
    p.wait(line, seconds)


def closed_well():
    until(lambda: not p.running())
    until(lambda: p.ends() and not p.ends()[0].startswith('0 '), 5)               # Android notes the reason a moment later
    last = p.ends()[0]
    assert last.startswith('1 (EXIT_SELF)') and last.endswith('status=0'), f'the game did not end by itself: {last}'


with phone.Phone() as p:
    # A first start needs an empty folder. Only a virtual phone is emptied: on a real one lie somebody's worlds.
    virtual = p.device.shell('getprop ro.hardware').strip() in ('ranchu', 'goldfish')
    if virtual:
        p.stop()
        p.device.shell(f'pm clear {phone.APP}')
        p.start()
    p.wait('screen: ', 30)
    if virtual:                                                                   # the first start tests the numbers: who plays alone is told so
        p.find('Start', 20)
        alone = any('not exact' in line for line in p.lines)
        assert alone == any('This device plays alone' in line for line in p.lines), p.lines
        step('this device plays alone' if alone else 'this device calculates exactly')
    step('started')
    w, h = p.device.shell('wm size').split()[-1].split('x')
    w, h = int(w), int(h)
    try:
        time.sleep(1)
        assert picture('start') == (w, h)
        for quarters in (1, 3, 0):
            action(f'turned {quarters * 90} degrees', p.turn, quarters)
            time.sleep(0.7)
            assert picture(f'turned-{quarters * 90}') == ((h, w) if quarters & 1 else (w, h))
        step('turned')
        for size in ((720, 1280), (1080, 1200), (1600, 2560)):
            action(f'screen: {size[0]} x {size[1]}', p.size, *size)
        p.size()
        p.wait(f'screen: {w} x {h}')
        time.sleep(2)                                                            # Android is still changing its screen, and takes no taps while it does
        step('other screen sizes')

        # Through the pages like a player: into the new world, back out of it, a second world, and the settings.
        p.tap('Start' if virtual else 'Continue' if 'Continue' in p.buttons() else 'Start')
        until(lambda: not p.buttons())
        p.key('BACK')                                                            # in the world: the quick menu
        p.tap('Worlds')
        p.find('New world')
        before = set(p.buttons())
        assert not virtual or 'World 1' in before
        picture('worlds')
        p.tap('New world')
        p.tap('Create')
        until(lambda: not p.buttons())
        p.key('BACK')
        p.tap('Worlds')
        until(lambda: 'New world' in p.buttons() and set(p.buttons()) - before)      # the list has one more
        p.key('BACK')
        p.tap('About')
        p.tap('Documents')
        p.tap('ARCHITECTURE')                                                    # it comes out of the APK
        time.sleep(1)
        picture('document')
        for _ in range(2):
            p.key('BACK')
            time.sleep(0.4)
        step('through the pages')

        action('the check begins', p.tap, *p.find('Check this phone'), seconds=5)
        p.wait('the check is done', 120)
        text = '\n'.join(line[2:] for line in p.lines)                           # the report is in the log too
        report.check(text)
        time.sleep(0.7)
        picture('done')
        step('checked: the world is the known one')

        p.tap(w / p.scale / 4, h / p.scale - 77)                               # Share: this page says no places, its buttons stand 77 points above the lower edge
        until(lambda: p.front() not in (phone.APP, ''))
        step(f'shared: {p.front()} is in front')
        p.key('BACK')
        p.enter()
        until(lambda: p.front() == phone.APP)
        action('screen: ', lambda: (p.leave(), until(lambda: p.front() != phone.APP), time.sleep(1.5), p.enter()))
        assert p.running()
        p.device.shell("am start -a android.intent.action.VIEW -d 'agon://join/TEST'")
        time.sleep(1)
        assert p.front() == phone.APP and p.running()
        picture('returned')
        step('left, returned, opened by a link')

        for _ in range(2):                                                       # from the check to About, and to the menu
            p.key('BACK')
            time.sleep(0.6)
        p.find('Reset view')
        p.key('BACK')                                                            # from the menu Back leads out of the game, which stays
        until(lambda: p.front() != phone.APP)
        assert p.running()
        p.enter()
        until(lambda: p.front() == phone.APP)
        step('Back in the menu leads to the home screen')

        p.stop()
        p.start()
        p.find('Continue')                                                       # the last world is there again
        time.sleep(0.7)
        picture('continue')
        p.key('BACK')
        closed_well()
        assert not [line for line in p.lines if line.startswith('E ')], p.output()
        step('a second start continues the last world; Back on the start screen closes the game')

        p.start()
        p.tap('Continue')
        until(lambda: not p.buttons())
        p.key('BACK')
        p.tap('About')
        action('the check begins', p.tap, *p.find('Check this phone'))
        time.sleep(1)
        task = re.search(rf'taskId=(\d+): {phone.APP}', p.device.shell('am stack list'))[1]
        p.device.shell(f'am stack remove {task}')
        closed_well()
        assert not [line for line in p.lines if line.startswith('E ')], p.output()
        step('swiped away in the middle of the work')
    except BaseException:
        print(p.output())
        raise
    finally:
        p.size()
        p.turn(0)
print(text)
print(f'passed; pictures in {OUT.relative_to(ROOT)}/')
