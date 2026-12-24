#!/usr/bin/env python3
"""Two whole games play together with mods (WS2), in two real windows on this computer: Ana opens her world, Ben comes with no mods at all, gets
hers, sees what they do, and changes along when she saves a file. Real session, real net, real mods: no doubles.

It needs the program with mods (the normal build has them) and a page to open and join a world (WS8; the main program has to show it: HAS_NET). Without them
it says so and tests nothing.

  whole_together_test.py --show      also prints both logs
  whole_together_test.py --pictures  also saves what the windows showed, in build/mod/test/whole"""
import re
import shutil
import sys
import time

import whole_test as whole
from whole_test import ROOT, OUT, Play, well

if not any('Join this address' in file.read_text() for file in (ROOT / 'src/net').glob('*.goose')):
    print("not tested: nobody can open or join a world yet (it needs WS8's version 0.0.16)")
    sys.exit(0)

if 'let HAS_NET = false' in (ROOT / 'src/app/app.goose').read_text():
    print('not tested: the game does not show the page Play together yet (docs/status/ws8-for-ws1.patch is not in src/main/game.goose)')
    sys.exit(0)

# The world counts. Every screen shows the number on a button, says what it sees, and tells the world when somebody taps it.
WORLD = '''
struct State {{ n: i64 = 0 }}
struct Shared {{ n: i64 = 0 }}
fn on_tick(s: State&, shared: Shared&, t: agon::Tick) {{ s.n += {0}; shared.n = s.n; if t.number % 60 == 0 {{ agon::log("host counts ", s.n); }} }}
fn on_start(s: State&) {{ agon::log("host counts from ", s.n); }}
fn on_message(m: agon::Message) {{ agon::log("heard ", str(m.name, " from ", m.from)); }}
'''
SCREEN = '''
struct Local { told: f64 = 0.0 }
fn on_ui(l: Local&, ui: agon::Ui&, f: agon::Frame, shared: const Shared&) {
    ui.card("Counter") { if ui.button("Say hello") { agon::send("hello"); } }
    if f.seconds - l.told > 0.5 { l.told = f.seconds; agon::log("sees ", str(shared.n, " gravity ", agon::rule("gravity"))); }
}
'''
# Ben's own mod counts in his own world.
MINE = '''
struct State { n: i64 = 0 }
fn on_start(s: State&) { agon::log("mine from ", s.n); }
fn on_tick(s: State&) { s.n += 1; if s.n % 20 == 0 { agon::log("mine ", s.n); } }
'''


def sees(play, after=0):
    """The newest line of what a screen sees: (number, gravity)."""
    found = [re.search(r'me\.counter: sees (-?\d+) gravity ([\d.]+)', line) for line in play.game.lines[after:]]
    found = [m for m in found if m]
    return (int(found[-1][1]), float(found[-1][2])) if found else None


def shown(lines):
    """Every page that these lines of the log tell of, with its buttons."""
    pages = []
    for line in lines:
        if line.endswith('buttons:'):
            pages.append([])
        elif pages and (m := re.search(r'^(?:agon: |[DIWE] )(.*?) \t(-?\d+) (-?\d+)$', line)):
            pages[-1].append(m[1][:24])
    return pages


def together(play):
    """From wherever we are to the page Play together."""
    there = lambda: play.has('Open this world') or play.has('Stop sharing') or play.has('Leave')
    taps, first, born = 0, len(play.game.lines), time.time()
    begun = time.time()                                            # the world is still arriving: its page has only the button Cancel, and stays
    while play.has('Cancel') and not there() and time.time() < begun + 40:
        time.sleep(0.05)
    if time.time() - begun > 1:
        print(f'  NOTE: the world was still arriving for {time.time() - begun:.1f} s')
    for _ in range(12):
        if there():
            if taps > 1:
                print(f'  NOTE: the button "Play together" was tapped {taps} times until its page opened, {time.time() - born:.1f} s; the game showed:', shown(play.game.lines[first:]))
            return
        if play.has('Play together'):
            taps += 1
            play.game.tap('Play together')
        else:
            play.answer(lambda: play.game.key('Escape'))
        begun = time.time()                                        # a picture may take long when a world has just arrived
        while time.time() < begun + (2.5 if play.has('Play together') else 0.4) and not there():
            time.sleep(0.05)
    raise AssertionError(f'the page Play together does not open; there are {list(play.game.buttons())}')


def join(ben):
    together(ben)
    begun = time.time()                                            # the world of Ana shows up by itself a moment later, and moves the whole page up: a tap in that moment goes beside the field
    while not ben.has('Join World') and time.time() < begun + 4:
        time.sleep(0.05)
    time.sleep(0.3)
    x, y = ben.has('Address')
    ben.game.tap(x, y + 12)
    time.sleep(0.3)
    for _ in range(24):                                            # what stands there from the last time
        ben.game.key('BackSpace')
    ben.game.type('127.0.0.1')
    time.sleep(0.3)
    ben.game.tap('Join this address')


def main():
    whole.build_pc.linux()
    ana_files, ben_files = OUT / 'ana', OUT / 'ben'
    for files in (ana_files, ben_files):
        shutil.rmtree(files, ignore_errors=True)
    counter = ana_files / 'mods/me.counter'
    counter.mkdir(parents=True)
    (counter / 'mod.json').write_text('{ "name": "Counter", "author": "Ana", "version": "1.0.0" }')
    (counter / 'world.goose').write_text(WORLD.format(1))
    (counter / 'screen.goose').write_text(SCREEN)
    mine = ben_files / 'mods/ben.mine'
    mine.mkdir(parents=True)
    (mine / 'world.goose').write_text(MINE)
    shutil.copytree(ROOT / 'mods/sdk/templates/world_rules', ana_files / 'mods/me.world-rules')
    with Play(ana_files, (640, 600)) as ana, Play(ben_files, (640, 600)) as ben:
        ana.start()
        ben.start()
        ana.turn_on('Counter', 'counter')
        ana.until(lambda: sees(ana), 'the first number')
        ana.turn_on('World rules', 'rules')
        ana.until(lambda: sees(ana)[1] == 3.7, 'the gravity of the mod')
        together(ana)
        ana.game.tap('Open this world')
        ana.until(lambda: ana.has('Stop sharing'), 'an open world')
        well('Ana plays with two mods and opens her world', True, sees(ana))

        ben.turn_on('mine', 'mine')
        ben.says('ben.mine: mine 100')
        join(ben)
        ana.until(lambda: ana.has('Let in'), 'the question of the game whether somebody may come in')
        ana.game.tap('Let in')
        begun = time.time()
        ben.until(lambda: ben.has('Not now'), 'the question about the mods of Ana')
        ben.picture('question')
        own = max(int(line.split()[-1]) for line in ben.game.lines if 'ben.mine: mine ' in line)
        well('Ben is asked first, after', not sees(ben), f'{(time.time() - begun) * 1000:.0f} ms')
        ben.game.tap('Always trust mods from')
        time.sleep(0.5)
        ben.picture('trust')
        begun = time.time()
        ben.game.tap('Join')
        ben.until(lambda: sees(ben), 'the counter of Ana on the screen of Ben', 30)
        got = sorted(f.name for f in (ben_files / 'cache/guest').iterdir())
        well('Ben gets the files, compiles them himself and sees the counter after', len(got) == 2, f'{(time.time() - begun) * 1000:.0f} ms,', len(got), 'mods')
        before = sees(ana)[0]
        ben.until(lambda: sees(ben)[1] == 3.7 and sees(ben)[0] >= before, 'the gravity of Ana, and her number')
        well('no world code of Ana ran in the own world of Ben', not [line for line in ben.game.lines if 'host counts' in line])
        time.sleep(1.2)
        # Without a graphics chip Ben's window stands still once, for some seconds, before his first real picture of the land. Then he catches up. Compared is the moment in which he
        # says something new: what he saw last is as old as his last picture.
        begun = time.time()
        while True:
            old = len([line for line in ben.game.lines if 'me.counter: sees' in line])
            ben.until(lambda: len([line for line in ben.game.lines if 'me.counter: sees' in line]) > old, 'the next line of Ben')
            a, b = sees(ana)[0], sees(ben)[0]
            if abs(a - b) <= 60 or time.time() > begun + 30 * whole.SLOW:
                break
        well('both see the same number, half a second apart at most:', abs(a - b) <= 60, a, b, f'after {(time.time() - begun) * 1000:.0f} ms')
        ben.picture('guest')

        well('Ben has arrived: the page is gone, and the panel of the mod is there', not ben.has('Leave') and ben.has('Say hello'))
        together(ben)
        time.sleep(0.3)
        well('while a page is open no panel of a mod lies over it', ben.has('Leave') and not ben.has('Say hello'))
        while ben.has('Leave') or ben.has('Mods'):                 # back to the world: the page Play together, then the menu
            ben.answer(lambda: ben.game.key('Escape'))
        at = ben.until(lambda: ben.has('Say hello'), 'the button of the mod')
        line = len(ana.game.lines)
        ben.game.tap(*at)
        said = ana.says('me.counter: heard hello', after=line)
        well('Ben taps a button of the mod, and the world of Ana hears it:', said.endswith('from 1'), said.split('agon: ')[-1])

        # Ana saves her file: from now on it counts by a thousand, on both devices.
        lines = len(ana.game.lines), len(ben.game.lines)
        begun = time.time()
        (counter / 'world.goose').write_text(WORLD.format(1000))
        ana.until(lambda: sees(ana, lines[0]) and sees(ana, lines[0])[0] > 20000, 'the new code of Ana', 20)
        ben.until(lambda: sees(ben, lines[1]) and sees(ben, lines[1])[0] > 20000, 'the same at Ben', 20)
        well('Ana saves a changed file, and both play with it after', True, f'{(time.time() - begun) * 1000:.0f} ms')
        time.sleep(2)
        other = [line for line in ben.game.lines if 'was another one here' in line]
        well('no tick was another one on the two devices', not other, *other[:3])

        together(ben)
        line = len(ben.game.lines)
        ben.game.tap('Leave')
        home = int(ben.says('ben.mine: mine from', after=line).split()[-1])
        well('Ben leaves, and his own world is there again at once, at', own - 60 <= home < own + 400, home, f'(he left it at about {own})')
        time.sleep(1.5)
        line = len(ben.game.lines)
        time.sleep(1.2)
        well('Ben leaves, and has only his own mod again', not sees(ben, line) and not list((ben_files / 'mods').glob('me.*')) and any('ben.mine: mine' in x for x in ben.game.lines[line:]))

        # A new mod of Ana, and Ben comes again. He trusts her now: no question.
        extra = ana_files / 'mods/me.extra'
        extra.mkdir()
        (extra / 'world.goose').write_text(MINE.replace('mine', 'extra'))
        time.sleep(1)
        ana.turn_on('extra', 'extra')
        ana.says('me.extra: extra 20')
        line = len(ben.game.lines)
        begun = time.time()
        join(ben)
        asked = []
        while not sees(ben, line):
            if 'Join' in ben.game.buttons() and not asked:         # its page while files arrive has only the button Cancel
                asked = list(ben.game.buttons())
                ben.picture('stopped-asked')
            if ana.has('Let in'):
                ana.game.tap('Let in')
                begun = time.time()
            assert time.time() - begun < 30, f'Ben does not come in again; there are {list(ben.game.buttons())}'
            time.sleep(0.1)
        got = list((ben_files / 'cache/guest').iterdir())
        well('Ben comes again and trusts Ana now: he gets her new mod without a question, after', not asked and len(got) > 2 and '"name": "' in (ben_files / 'mods.json').read_text().split('"trusted"')[1], f'{(time.time() - begun) * 1000:.0f} ms', *asked)
        together(ben)
        ben.game.tap('Leave')
        time.sleep(1)
        line = len(ana.game.lines)
        ana.until(lambda: sees(ana, line), 'the counter of Ana, who plays on')
        codes = ana.close(), ben.close()
        well('both close with exit code', codes == (0, 0), *codes)
        own = max(int(line.split()[-1]) for line in ben.game.lines if 'ben.mine: mine ' in line and 'from' not in line)          # he played on at home between his visits
    with Play(ben_files, (640, 600)) as ben:
        ben.start()
        again = int(ben.says('ben.mine: mine from', 30).split()[-1])
        well('Ben starts again: his own world stands where he left it, at', own <= again < own + 100, again, f'(he left at about {own})')
    print(f'two whole games together: {whole.done} checks passed')


if __name__ == '__main__':
    main()
