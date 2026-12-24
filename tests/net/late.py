#!/usr/bin/env python3
"""How far a phone is behind the computer whose world it plays in (WS8), and whether the player is told. The computer is the host, the virtual phone the guest, with the join of tests/mods/whole_phone_together_test.py.
A mod of the host counts its ticks, both screens write the number down twice a second, and this script notes when each line comes. The delay: how long ago the computer had the number that the phone shows now.

  1. the phone joins, 40 s pass                       the delay has to stay under 2 s (the first picture of the land may hold everything up; it is measured apart)
  2. the phone's game is stopped for 15 s and goes on the delay has to be under 2 s again soon, and the player has to read how far it is: pictures in build/mod/test/late
  3. ten balls of sand are poured, one after the other the phone has to keep pace with the computer

Not one of the tests that always run. First: python3 tools/phone.py on android-16. Afterwards: python3 tools/phone.py off
  late.py --pour      also part 3
  late.py --short     part 1 takes 8 s instead of 40
  late.py --again     not the first start on this phone: its driver keeps what it has made of the shaders
  late.py --at-once   joins while the first picture of the land is still being made. Without it the phone joins afterwards: with 0.0.29 this picture is one piece of work of up to 54 s on a phone without a graphics chip"""
import re
import shutil
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path[:0] = [str(ROOT / 'tests/mods')]
import whole_phone_test as on_phone
import whole_phone_together_test as phones
import whole_together_test as two
import whole_test as whole

OUT = whole.steps.BUILD / 'mod/test/late'
STOP = 15                                                           # seconds
WORLD = '''
struct State { n: i64 = 0, high: f64 = 0.0, sent: i64 = 0 }
struct Shared { n: i64 = 0 }
fn on_tick(s: State&, shared: Shared&, t: agon::Tick) { s.n += 1; shared.n = s.n; }
fn on_message(s: State&, m: agon::Message) {
    s.sent += 1;
    agon::pour(agon::pos(s.sent * 1.0, 3000.0, 0.0), 0.2, "sand", 290.0, agon::dir(0.0, 0.0, 0.0));
    agon::log("poured ball ", s.sent);
}
'''


class Clock:
    """When each number was seen, on both devices."""
    def __init__(self, ana, ben):
        self.seen, self.born, self.on = {'ana': [], 'ben': []}, time.time(), True
        for name, play in (('ana', ana), ('ben', ben)):
            threading.Thread(target=self.read, args=(name, play.game), daemon=True).start()

    def read(self, name, game):
        at = 0
        while self.on:
            lines = game.lines
            while at < len(lines):
                if m := re.search(r'me\.counter: sees (-?\d+) gravity', lines[at]):
                    self.seen[name].append((time.time(), int(m[1])))
                at += 1
            time.sleep(0.01)

    def delay(self):
        """Seconds; None as long as nobody knows. A phone that says nothing gets older all the time."""
        ana, ben = list(self.seen['ana']), list(self.seen['ben'])
        if not ben or len(ana) < 2:
            return None
        n = ben[-1][1]
        for (t0, a), (t1, b) in zip(ana, ana[1:]):
            if a <= n <= b and b > a:
                quiet = time.time() - ben[-1][0]
                return max(ben[-1][0] - (t0 + (t1 - t0) * (n - a) / (b - a)), 0.0) + (quiet if quiet > 1.0 else 0.0)
        return 0.0 if n > ana[-1][1] else None


def watch(clock, ben, seconds, name='', until=None):
    """The delay every second. Returns all of them; saves a picture in the moment in which the phone is told something."""
    out, begun, said, line = [], time.time(), 0, len(ben.game.lines)
    while time.time() < begun + seconds:
        time.sleep(0.1)
        new = [x for x in ben.game.lines[line:] if 'behind the others' in x or 'You have caught up' in x]
        if name and len(new) > said:
            said = len(new)
            print(f'    {time.time() - begun:5.1f} s, the phone says: {new[-1]}', flush=True)
            w, h, rgb = ben.game.shot()
            (OUT / f'{name}-{said}.png').write_bytes(on_phone.phone.screenshot.png(w, h, rgb))
        if time.time() - begun > len(out) + 1:
            out.append(clock.delay())
        if until and out and out[-1] is not None and until(out[-1]):
            break
    return out


def row(delays):
    return ' '.join('-' if x is None else f'{x:.1f}' for x in delays)


def pictures(ben):
    m = [x for x in ben.game.lines if 'land: picture' in x or 'longest piece' in x]
    return m[-2:]


def main():
    shutil.rmtree(OUT, ignore_errors=True)
    counter = OUT / 'ana/mods/me.counter'
    counter.mkdir(parents=True)
    (counter / 'mod.json').write_text('{ "name": "Counter", "author": "Ana", "version": "1.0.0" }')
    (counter / 'world.goose').write_text(WORLD)
    (counter / 'screen.goose').write_text(two.SCREEN)
    game = on_phone.Finger(start=False)
    on_phone.root(game.device)
    game.stop()
    if '--again' in sys.argv:                                       # the shaders of the start before stay
        game.device.shell(f'rm -rf {on_phone.FOLDER}/worlds {on_phone.FOLDER}/net {on_phone.FOLDER}/mods')
    else:
        game.device.shell(f'pm clear {on_phone.phone.APP}')
    game.start()
    with whole.Play(OUT / 'ana', (640, 600)) as ana, on_phone.Play(game) as ben:
        ana.start()
        ben.start()
        ana.turn_on('Counter', 'counter')
        ana.until(lambda: two.sees(ana), 'the first number', 40)
        two.together(ana)
        ana.game.tap('Open this world')
        ana.until(lambda: ana.has('Stop sharing'), 'an open world', 30)
        if '--at-once' not in sys.argv:
            ben.until(lambda: any('land: picture 8 begins' in x for x in ben.game.lines), 'the light of the land', 180)
            time.sleep(3)
        phones.page(ben, 'Address')
        x, y = ben.has('Address')
        ben.game.tap(x, y + 12)
        time.sleep(1)
        ben.game.text(phones.HOST)
        ben.until(lambda: ben.has('Join this address'), 'the button for this address', 30)
        time.sleep(0.5)
        ben.game.tap('Join this address')
        ana.until(lambda: ana.has('Let in'), 'the question', 30)
        ana.game.tap('Let in')
        ben.until(lambda: ben.has('Not now'), 'the question about the mods of Ana', 60)
        clock = Clock(ana, ben)
        ben.game.tap('Join')
        ben.until(lambda: clock.seen['ben'], 'the counter of Ana on the phone', 60)
        print('  the phone is in. 1. The delay every second:', flush=True)
        first = watch(clock, ben, 8 if '--short' in sys.argv else 40, 'joined')
        print('    ' + row(first), flush=True)
        a, b = clock.seen['ana'], clock.seen['ben']
        for who, x in (('computer', a), ('phone', b)):
            x = [y for y in x if y[0] > b[0][0]]
            if len(x) < 2 or x[-1][0] < time.time() - 5:
                sys.exit(f'FAILED: the {who} says nothing any more')
            print(f'    {who}: {(x[-1][1] - x[0][1]) / (x[-1][0] - x[0][0]):.1f} ticks a second', flush=True)
        for x in pictures(ben):
            print('    log of the phone:', x[:150])
        pid = game.device.shell(f'pidof {on_phone.phone.APP}').split()[0]
        game.device.shell(f'kill -STOP {pid}; sleep {STOP}; kill -CONT {pid}')
        begun = time.time()
        print(f'  2. stopped for {STOP} s. The delay every second afterwards:', flush=True)
        print('    ' + row(watch(clock, ben, 12, 'stopped')), flush=True)
        late = [x for x in first[-20:] if x is not None and x >= 2.0]
        if '--pour' in sys.argv:
            print('  3. balls of sand, one more every 5 s:', flush=True)
            while not ana.has('Say hello'):                         # the page Play together covers the button of the mod
                ana.game.key('Escape')
                time.sleep(0.7)
            ana.game.tap('Say hello')                               # the first ball: both devices make the shaders of matter now, which holds a driver without a chip up for up to a minute
            begun = time.time()
            time.sleep(3)
            fresh = lambda name: clock.seen[name][-1][0] > time.time() - 1.0
            while not (fresh('ana') and fresh('ben')) and time.time() < begun + 150:
                time.sleep(0.2)
            told = [x for x in ben.game.lines if 'behind the others' in x]
            print(f'    the first ball: both draw again after {time.time() - begun:.0f} s, the phone is {row([clock.delay()])} s behind and has said: {told[-1:]}', flush=True)
            for k in range(10):
                got = watch(clock, ben, 8, f'pour{k + 1}')
                x = [y for y in clock.seen['ana'] if y[0] > time.time() - 8]
                z = [y for y in clock.seen['ben'] if y[0] > time.time() - 8]
                speed = [f'{(y[-1][1] - y[0][1]) / (y[-1][0] - y[0][0]):.0f}' if len(y) > 1 else '?' for y in (x, z)]
                print(f'    {k + 1} balls: the delay {row(got)}; ticks a second: computer {speed[0]}, phone {speed[1]}', flush=True)
                if any('too slow for this world' in line for line in ben.game.lines):
                    break
                ana.game.tap('Say hello')
        clock.on = False
        for x in ben.game.lines:
            if 'longest piece' in x or 'behind the others' in x or 'You have caught up' in x:
                print('    log of the phone:', x[:150])
    print('ok' if not late else f'FAILED: {len(late)} of the last 20 seconds were 2 s behind or more')
    return 1 if late else 0


if __name__ == '__main__':
    sys.exit(main())
