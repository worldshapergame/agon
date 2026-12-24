#!/usr/bin/env python3
"""The whole game with real mods as an Android app (WS2): the APK on a virtual phone, used with a finger. Compiled there, run there.

Not one of the tests that always run: it needs the virtual phone of tools/phone.py (Linux with /dev/kvm), which takes minutes to start.
First: python3 tools/phone.py on android-16, a phone with a chip like a PC, or android-11, which runs the arm64 app of real phones through a
translator (slow: AGON_SLOW=3). Afterwards: python3 tools/phone.py off
A real phone is left alone: the test empties the folder of the game, and somebody's worlds would lie there.

  whole_phone_test.py --show      also prints the log of the game
  whole_phone_test.py --pictures  also saves what the screen shows, in build/mod/test/phone"""
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path[:0] = [str(ROOT / 'tools'), str(ROOT / 'scripts'), str(Path(__file__).resolve().parent)]
import steps

if not (ROOT / 'tools/phone.py').exists():
    print('not tested: tools/phone.py (WS1) is not on this branch, see "The joined copy" in docs/status/ws2.md')
    sys.exit(0)
import phone
import whole_test
from whole_test import SCREEN, WORLD, number, well

if not phone.state():
    print('not tested: no virtual phone is on. python3 tools/phone.py on android-16')
    sys.exit(0)

OUT = steps.BUILD / 'mod/test/phone'
FOLDER = f'/data/data/{phone.APP}/files'


KILLED = 'ended by Android'


class Finger(phone.Phone):
    """The phone with the names that the test of the window uses."""
    def key(self, name):
        super().key({'Escape': 'BACK'}.get(name, name))

    def close(self):
        """The player swipes the game away in the list of open apps. The answer: 0 when it ended by itself, KILLED when it took longer than
        the two seconds that Android gives it, as on a slow phone. Then nothing may be lost either."""
        task = re.search(rf'taskId=(\d+): {phone.APP}', self.device.shell('am stack list'))
        if task:
            self.device.shell(f'am stack remove {task[1]}')
        end = time.time() + 15
        while self.running() and time.time() < end:
            time.sleep(0.1)
        time.sleep(1)                                               # Android notes the reason a moment later
        last = (self.ends() or ['nothing'])[0]
        self.stop()
        if last.startswith('10 (USER REQUESTED)') and last.endswith('status=0'):
            print('  NOTE: Android ended the game, because it needed more than two seconds to close', flush=True)
            return KILLED
        return 0 if last.startswith('1 (EXIT_SELF)') and last.endswith('status=0') else last


class Play(whole_test.Play):
    def __init__(self, game):
        self.files, self.game, self.born, self.code = OUT, game, time.time(), None

    def picture(self, name):
        if '--pictures' in sys.argv or name.startswith('stopped'):
            w, h, rgb = self.game.shot()
            (OUT / f'{name}.png').write_bytes(phone.screenshot.png(w, h, rgb))

    def start(self):
        self.until(lambda: self.has('Start') or self.has('Continue'), 'the start page', 60)
        time.sleep(2)
        for again in range(4):                                      # on a slow computer a short tap can fall into a single picture, and is lost
            if again:
                print(f'  NOTE: tap {again} on the start page was lost', flush=True)
            begun = time.time()
            self.game.tap('Continue' if self.has('Continue') else 'Start')
            while (self.has('Start') or self.has('Continue')) and time.time() - begun < 15:
                time.sleep(0.05)
            if not (self.has('Start') or self.has('Continue')):
                break
        self.until(lambda: not (self.has('Start') or self.has('Continue')), 'the world without a page', 1)
        return begun

    def world(self):
        """The cross of the page, until only the world is there. (Back in the quick menu leads out of the game, to the home screen.)"""
        while self.has('Sort: ') or self.has('Settings'):
            seen, end = self.game.buttons(), time.time() + 3
            self.game.tap(*max((x, y) for name, x, y in self.marks() if name == 'x'))           # panels of mods have one too, further left
            while self.game.buttons() == seen and time.time() < end:
                time.sleep(0.1)
            time.sleep(0.5)

    def turn_on(self, title, word):
        self.page()
        self.game.tap('Search')
        time.sleep(1)                                               # Android's keyboard comes
        self.game.device.shell('input keyevent ' + 'DEL ' * 12)
        self.game.text(word)
        self.until(lambda: self.has(title), f'the mod "{title}"')
        self.picture(f'search-{word}')
        time.sleep(0.5)
        line, begun = len(self.game.lines), time.time()
        self.game.tap(title)
        return begun, line


def root(device):
    device.adb('root', check=False)
    subprocess.run([*device.command, 'wait-for-device'], env=device.env, check=True, timeout=60)
    assert device.shell('id -u').strip() == '0', 'the test needs a phone that lets it write into the folder of the game'


def put(device, name, text):
    """One file into the folder of the game, saved over the old one like an editor does it."""
    local = OUT / 'file'
    local.write_text(text)
    device.adb('push', local, '/data/local/tmp/agon-file')
    device.shell(f'mkdir -p {FOLDER}/{Path(name).parent} && cat /data/local/tmp/agon-file > {FOLDER}/{name}')


def files(device, where):
    """The names below a folder of the game, with the time when each was written."""
    return device.shell(f'cd {FOLDER} && find {where} -type f -exec stat -c "%n %Y" {{}} +', check=False)


def main():
    shutil.rmtree(OUT, ignore_errors=True)
    OUT.mkdir(parents=True)
    game = Finger(start=False)                                      # builds what is not fresh, and installs it
    device = game.device
    root(device)
    game.stop()
    device.shell(f'pm clear {phone.APP}')
    device.shell(f'mkdir -p {FOLDER}')
    put(device, 'mods/me.probe/world.goose', WORLD.format('ticks'))
    put(device, 'mods/me.probe/screen.goose', SCREEN)
    for name, folder in (('me.small-game', 'small_game'), ('me.world-rules', 'world_rules')):
        from_ = ROOT / 'mods/sdk/templates' / folder
        for file in sorted(f for f in from_.rglob('*') if f.is_file()):
            put(device, f'mods/{name}/{file.relative_to(from_).as_posix()}', file.read_text())
    device.shell(f'chown -R $(stat -c %u:%g {FOLDER}/..) {FOLDER} && restorecon -R {FOLDER}')
    game.start()

    with Play(game) as p:
        p.start()
        p.page()
        well('the page Mods opens in the app, and lists no mistake of the game itself', not p.has('Conflicts'))
        p.picture('page')

        begun, line = p.turn_on('probe', 'probe')
        p.says('me.probe: starts with 0', 60, line)
        well('a mod turned on for the first time runs after', True, f'{(time.time() - begun) * 1000:.0f} ms (compiled on the phone, the tap by adb included)')
        well('it reads the gravity of the world:', number(p.says('me.probe: gravity')) == 9.81, 9.81)
        boils = number(p.says('me.probe: water boils at'))
        if boils == 0:                                              # as in whole_test.py
            print('  NOTE: materials have no names yet, so a mod cannot build with them (WS4 is not in the base)', flush=True)
        else:
            well('it reads a value of a material: water boils at', abs(boils - 373.15) < 0.001, f'{boils:.2f} K')
            before, ball, after = (number(p.says(f'me.probe: {word}', 40)) for word in ('before', 'with a ball', 'without it'))
            well('it builds a ball of 2 m, and takes it away: distance to the surface', abs(ball + 2.0) < 0.1 and before == after and before > 0.0, before, ball, after)

        begun, line = p.turn_on('World rules', 'rules')
        rule = p.says('me.probe: gravity', 40, line)
        well('a mod with rules changes the running world after', number(rule) == 3.7, f'{(time.time() - begun) * 1000:.0f} ms: gravity', number(rule))
        begun, line = p.turn_on('fireworks', 'fireworks')            # the example that comes with the game
        said = p.says('philipi.fireworks: its code is loaded', 60, line)
        well('the example fireworks runs after', 'on_event' in said, f'{(time.time() - begun) * 1000:.0f} ms:', said[2:])
        time.sleep(1.5)
        well('its row says nothing about code that does not run', not any('does not run' in name for name, _, _ in p.marks()))
        p.picture('fireworks')
        p.turn_on('Small game', 'small')
        time.sleep(1)
        well('no panel of a mod covers the page', p.has('Sort: ') and not p.has('Tell the world'))
        if 'mInputShown=true' in device.shell('dumpsys input_method'):          # Android's keyboard lies over the lower rows: put it away, as a player does
            game.key('BACK')
            time.sleep(1.5)
        opened = lambda: p.has('Back') and not p.has('Sort: ')
        for again in range(3):
            shown = [s.strip()[:80] for s in device.shell('dumpsys input_method').splitlines() if 'InputShown' in s]
            p.game.tap('More about Small game')
            end = time.time() + 6
            while time.time() < end and not opened():
                time.sleep(0.05)
            if opened():
                break
            print('  NOTE: the button "More about" did not hear a tap; tapped again. The keyboard:', *shown, flush=True)
        p.until(opened, 'the page of one mod')
        backs = 0
        while not p.has('Sort: ') and backs < 2:                   # the first one may only close Android's keyboard
            game.key('BACK')
            time.sleep(1.5)
            backs += 1
        well('Back leads from the page of one mod to the list', p.has('Sort: ') and game.front() == phone.APP)
        p.world()
        at = p.until(lambda: p.has('Tell the world'), 'the button of a mod', 60)
        time.sleep(1)
        p.picture('panels')
        below = [y for name, _, y in p.marks() if name == 'x' and y > at[1]]
        well('two panels of mods do not cover each other: button until, next panel from', below and min(below) - 28 > at[1] + 24, at[1] + 24, min(below) - 28)
        line = len(game.lines)
        game.tap(*at)
        well('a finger on the button of a mod tells the world:', p.says('me.probe: heard', after=line).endswith('heard hello 42.0'), 'hello 42.0')

        # A file of a running mod is saved, and then one with a mistake.
        line, begun = len(game.lines), time.time()
        put(device, 'mods/me.probe/world.goose', WORLD.format('changed'))
        now = number(p.says('me.probe: changed', 60, line))
        well('a saved file takes effect after', now > 60, f'{(time.time() - begun) * 1000:.0f} ms, and it remembers: tick {now:.0f}')
        line = len(game.lines)
        put(device, 'mods/me.probe/world.goose', WORLD.format('broken') + 'fn oops() { let x: i32 = "text"; }\n')
        said = p.says('world.goose line', 60, line)
        well('a mistake is named:', 'probe' in said, said[2:])
        line = len(game.lines)
        p.says('me.probe: changed', 30, line)
        well('the old code goes on', True)
        put(device, 'mods/me.probe/world.goose', WORLD.format('repaired'))
        p.says('me.probe: repaired', 60, line)

        # The player looks at another app for a while.
        game.leave()
        p.until(lambda: game.front() != phone.APP, 'another app in front')
        time.sleep(2)
        line = len(game.lines)
        game.enter()
        p.says('me.probe: repaired', 30, line)
        well('back from another app: the mod goes on', True)
        line = len(game.lines)
        here = number(p.says('me.probe: repaired', 30, line))
        code = p.close()
        told = [number(x) for x in game.lines[line:] if 'me.probe: stops at' in x]
        latest = max(number(x) for x in game.lines[line:] if 'me.probe: repaired' in x)
        well('swiped away: the game ends, and the mod heard of it: tick', (code == 0 and told) or code == KILLED, code, *told)
        least, most = (told[0] - 2, told[0]) if told else (here, latest + 60)

    kept = files(device, 'cache/code')
    assert 'unit.c' in kept, kept
    game.start()
    with Play(game) as p:
        begun = p.start()
        again = number(p.says('me.probe: starts with', 60))
        well('started again: the mods are on, and the world remembers: tick', least <= again <= most, f'{again:.0f}')
        well('nothing was compiled again', files(device, 'cache/code') == kept)
        bad = [x for x in game.lines if x.startswith('E ')]
        well('the log has no error', not bad, *bad)
        code = p.close()
        well('and it closes again', code in (0, KILLED), code)
        well('a start that was closed so soon does not count as a crash', 'starting' not in files(device, 'cache'))
    system = device.shell('getprop ro.build.version.release').strip()
    print(f'the whole game with mods on a virtual phone, Android {system}, {device.shell("getprop ro.product.cpu.abilist").strip()}: {whole_test.done} checks passed')


if __name__ == '__main__':
    main()
