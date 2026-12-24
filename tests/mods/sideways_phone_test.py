#!/usr/bin/env python3
"""The page Mods on a phone held sideways, and every page with Android's keyboard open (WS2). A mod is on and its code is loaded, else a picture
of the page means nothing. Needs the virtual phone, like whole_phone_test.py: python3 tools/phone.py on android-11 (the arm64 app of real phones)
or android-10, where the game has to ask for the height of the keyboard: there the test asks Android itself and holds the game against it

  sideways_phone_test.py --pictures   saves what the screen shows, in build/mod/test/phone"""
import re
import shutil
import sys
import time

import whole_phone_test as w
from whole_phone_test import OUT, Finger, Play, phone, root, well


class Held(Play):
    old = False                                                    # Android 10

    def edge(self):
        """The y (points) where the keyboard begins, or the lower edge of the screen. And whether the keyboard is there."""
        wide, high = (int(n) for n in re.findall(r'cur=(\d+)x(\d+)', self.game.device.shell('dumpsys window displays'))[0])
        if self.old:                                               # Android 10 tells the game no height, so the game cannot log it: Android itself is asked
            shown = 'mInputShown=true' in self.game.device.shell('dumpsys input_method')
            top = re.search(r'Window #\d+ Window\{\w+ u0 InputMethod\}.*?mGivenContentInsets=\[-?\d+,(-?\d+)\].*?mFrame=\[-?\d+,(-?\d+)\]', self.game.device.shell('dumpsys window windows'), re.S)
            begins = int(top[1]) + int(top[2]) if shown and top else high
            return begins / self.game.scale, wide / self.game.scale, begins < high
        covers = [int(m[1]) for m in (re.search(r"keyboard covers (\d+) pixels", line) for line in self.game.lines) if m]
        covered = covers[-1] if covers else 0
        return (high - covered) / self.game.scale, wide / self.game.scale, covered > 0

    def keyboard(self, wanted):
        self.until(lambda: self.edge()[2] == wanted, 'the keyboard' if wanted else 'no keyboard', 20)
        time.sleep(1.5)

    def above(self, what):
        """Every button of the page can be tapped: nothing of it lies under the keyboard."""
        edge, _, there = self.edge()
        lowest = max(self.marks(), key=lambda m: m[2])
        well(f'{what}: the keyboard begins at {edge:.0f} points, the lowest button "{lowest[0]}" is at', there and lowest[2] + 20 <= edge, lowest[2])

    def tapped(self, name, there, what):
        for again in range(3):
            self.game.tap(name)
            end = time.time() + 8
            while time.time() < end and not there():
                time.sleep(0.05)
            if there():
                return
            print(f'  NOTE: "{name}" did not hear a tap; tapped again', flush=True)
        self.until(there, what)

    def rows(self):
        return [m for m in self.marks() if m[0] not in ('x', 'Make a mod', 'Open a file') and not m[0].startswith('Pack: ')]


def main():
    shutil.rmtree(OUT, ignore_errors=True)
    OUT.mkdir(parents=True)
    game = Finger(start=False)
    device = game.device
    abi = device.shell(f'dumpsys package {phone.APP} | grep -m1 primaryCpuAbi').strip()
    print(f'  the app: {game.apk.name}, {abi}, Android {device.shell("getprop ro.build.version.release").strip()}', flush=True)
    root(device)
    game.stop()
    device.shell(f'pm clear {phone.APP}')
    device.shell('settings put secure show_ime_with_hard_keyboard 1')              # a virtual phone has a real keyboard, and newer Androids show none on the screen then
    game.turn(0)
    game.start()
    try:
        with Held(game) as p:
            p.old = int(device.shell('getprop ro.build.version.sdk')) < 30
            p.start()
            _, line = p.turn_on('fireworks', 'fireworks')
            said = p.says('philipi.fireworks: its code is loaded', 90, line)
            well('the code of a mod is loaded:', 'on_event' in said, said[2:])

            p.keyboard(True)                                       # it is still open from the search
            p.above('upright')
            p.picture('upright-keyboard')
            p.tapped('Make a mod', lambda: not p.has('Sort: '), 'the page "Make a mod"')
            well('upright: a lower button answers while the keyboard is open', True)
            p.keyboard(False)
            p.tapped('x', lambda: p.has('Sort: '), 'the page Mods')

            game.turn(1)
            time.sleep(4)
            p.until(lambda: p.has('Search'), 'the page Mods, sideways')
            p.tapped('Search', lambda: p.edge()[2], 'the keyboard')
            p.keyboard(True)
            p.above('sideways')
            p.picture('sideways-keyboard')
            search, found = p.has('Search'), p.until(lambda: p.has('fireworks'), 'what the search found')
            well('sideways: with the keyboard open the mod that was found stands right under the search, at', 0 < found[1] - search[1] < 70 and found[1] + 20 <= p.edge()[0], *found)
            p.tapped('Pack: ', lambda: not p.has('Sort: '), 'the page of the pack')
            well('sideways: a lower button answers while the keyboard is open', True)
            p.keyboard(False)
            p.tapped('x', lambda: p.has('Sort: '), 'the page Mods')
            p.tapped('Search', lambda: p.edge()[2], 'the keyboard')
            time.sleep(1)
            device.shell('input keyevent ' + 'DEL ' * 12)
            time.sleep(0.5)
            game.key('BACK')                                       # puts the keyboard away
            p.keyboard(False)
            edge, wide, _ = p.edge()
            rows = p.rows()
            p.picture('sideways-list')
            well(f'sideways, {wide:.0f} x {edge:.0f} points: the list shows more than one and a half rows:', len({m[2] for m in rows}) >= 3 and max(m[2] for m in rows) > edge - 110, len(rows), 'things to tap, the lowest at', max(m[2] for m in rows))
            before = [m[0] for m in rows]
            for part in range(1, 4):
                game.swipe(wide * 0.3, edge * 0.8, wide * 0.3, edge * 0.3, 0.6)
                time.sleep(2)
                p.picture(f'sideways-scrolled-{part}')
            after = [m[0] for m in p.rows()]
            well('sideways: the list scrolls under the finger; now it shows', after and after != before, *after)

            # Another page with two fields and a button below them, which has no list.
            p.world()
            for name in ('Worlds', 'New world'):
                p.until(lambda: p.has(name) or game.key('Escape') or time.sleep(1), f'the button "{name}"')
                p.tapped(name, lambda: not p.has(name) or p.has('Seed'), f'the page behind "{name}"')
            p.until(lambda: p.has('Name'), 'the page New world')
            p.tapped('Name', lambda: p.edge()[2], 'the keyboard')
            p.keyboard(True)
            p.above('sideways, New world')
            p.picture('sideways-new-world')
            edge, wide, _ = p.edge()
            x, _ = p.has('x')
            for _ in range(3):
                game.swipe(x - 150, edge - 25, x - 150, edge - 95, 0.5)
                time.sleep(1.2)
            p.picture('sideways-new-world-end')
            p.above('sideways, New world, at its end')
            well('sideways: "Create" can be reached while the keyboard is open', p.has('Create') and p.edge()[2])
            bad = [x for x in game.lines if x.startswith('E ')]
            well('the log has no error', not bad, *bad)
    finally:
        game.turn(0)
    print(f'the pages on a phone held sideways, {abi}: {w.whole_test.done} checks passed')


if __name__ == '__main__':
    main()
