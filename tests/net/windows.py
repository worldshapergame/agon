#!/usr/bin/env python3
"""Two real games side by side on this computer play together (WS8). Ana and Ben type their names, Ana opens her world, Ben finds it, everything on the page
Play together is used once, and every step leaves a picture. For looking at, so test.py does not run it by itself: about two minutes.

It needs the program with the page (docs/status/ws8-for-ws1.patch) and with the real data layer of WS2, else it says so.

  windows.py                 upright, like a phone; the pictures lie in build/windows/tall
  windows.py --wide          a wide window
  windows.py --memory        a mod of Ana counts; her game closes, and that of Ben goes on counting. Needs the world code of mods (WS2)
  windows.py --memory --kill the same with kill -9: Ben is alone then, so he waits a minute
  windows.py --lan           each game in a network of its own, with an address and a cable (tests/net/lan.py): Ben types the address, his cable is out for
                             20 s, his line becomes slow (256 kbit/s), he leaves and comes back. Pictures in build/windows/lan"""
import os
import re
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / 'tools'), str(ROOT / 'scripts')]
import screenshot

PROGRAM = ROOT / 'build/pc/linux/agon'
WIDE, MEMORY, KILL, LAN = ('--' + x in sys.argv for x in ('wide', 'memory', 'kill', 'lan'))
OUT = ROOT / 'build/windows' / ('lan' if LAN else 'memory' if MEMORY else 'wide' if WIDE else 'tall')
begun = time.time()


class Player:
    def __init__(self, name, again=False):
        self.name, self.files, self.program = name, OUT / f'files-{name}', PROGRAM
        if LAN:                                                      # the game in the network of this device; the window stays reachable, it needs none
            self.program = OUT / f'agon-{name}'
            self.program.write_text(f'#!/bin/sh\nexec ip netns exec {name} {PROGRAM} "$@"\n')
            self.program.chmod(0o755)
        if not again:
            shutil.rmtree(self.files, ignore_errors=True)
        self.start()

    def start(self):
        self.game = screenshot.Game((1280, 720) if WIDE else (390, 844), 1.0, self.files, program=self.program)

    def has(self, text):
        return any(x.startswith(text) for x in self.game.buttons())

    def wait(self, what, text, seconds=60):
        end = time.time() + seconds
        while not (got := what()):
            assert time.time() < end and not self.game.over(), f'{self.name} waited in vain for {text}; there are {list(self.game.buttons())}'
            time.sleep(0.05)
        return got

    def tap(self, text, seconds=60):
        self.wait(lambda: self.has(text), f'"{text}"', seconds)
        time.sleep(0.3)                                             # a page that has just opened takes no tap in its first picture
        self.game.tap(text)

    def calm(self):                                                  # no page for a second and a half: the world is there
        for _ in range(15):
            if self.game.buttons():
                return False
            time.sleep(0.1)
        return True

    def world(self):                                                 # from any page back to the world
        while self.game.buttons():
            self.game.key('Escape')
            time.sleep(0.6)

    def page(self, *path):                                           # from the world through these pages
        self.game.key('Escape')
        for text in path:
            self.tap(text)

    def types(self, field, text, old=24):
        self.tap(field)
        time.sleep(0.5)
        for _ in range(old):
            self.game.key('BackSpace')
        self.game.type(text)
        time.sleep(0.5)

    def picture(self, name):
        time.sleep(0.7)
        (OUT / f'{name}.png').write_bytes(screenshot.png(*self.game.shot()))
        print(f'{time.time() - begun:6.1f} s  {name}: {", ".join(self.game.buttons())}', flush=True)

    def close(self):
        code = self.game.close()
        (OUT / f'{self.name}.log').write_text('\n'.join(self.game.lines))
        assert code == 0, f'{self.name}: exit code {code}'
        assert not [x for x in self.game.lines if 'was another one here' in x], f'{self.name} calculated another world'


def named(name):
    """A game whose player has typed a name. It is started twice: the name must still be there."""
    p = Player(name)
    p.tap('Start', 120)
    p.wait(p.calm, 'the first world')
    p.page('Settings', 'Playing together')
    p.types('Your name', name)
    p.picture(f'settings-{name}')
    p.close()
    p.start()
    p.wait(lambda: p.has('Continue'), 'the second start', 120)
    return p


def pages():
    ana, ben = named('ana'), named('ben')
    ana.tap('New world')
    ana.types('Name', 'dunes', 12)
    ana.tap('Create')
    ana.wait(ana.calm, 'her new world')
    ana.page('Play together', 'Open this world')
    ana.wait(lambda: ana.has('Stop sharing'), 'an open world')
    ana.picture('1-host')
    ana.world()
    ben.tap('Join')
    ben.wait(lambda: ben.has('Join dunes'), 'the world under Nearby')
    ben.picture('2-nearby')
    ben.tap('Join dunes')
    ana.wait(lambda: ana.has('Let in'), 'the question at the door')
    ana.picture('3-door')
    ana.tap('Let in')
    ben.wait(ben.calm, 'the world of ana', 120)
    ana.page('Play together')
    ana.wait(lambda: ana.has('ben'), 'ben in the list')
    ana.picture('4-host-sees-ben')
    ben.page('Play together')
    ben.wait(lambda: ben.has('ana') and ben.has('ben'), 'both names')
    ben.picture('5-guest-sees-both')
    ana.tap('Others may keep a copy')
    ben.tap('Keep a copy')
    ben.wait(lambda: (ben.files / 'worlds/dunes.agon').exists(), 'the copy')
    ben.picture('6-kept')
    ana.tap('ben')
    ana.wait(lambda: ana.has('Block for this world'), 'the page of ben')
    ana.picture('7-person')
    ana.tap('Block for this world')
    ben.wait(lambda: ben.has('Open this world'), 'the end of the visit')
    ben.wait(lambda: ben.has('Join dunes'), 'the list')
    time.sleep(2)                                                    # until dunes stands under Nearby again: a tap while the list changes gets lost
    line = len(ben.game.lines)
    ben.tap('Join dunes')
    ben.wait(lambda: any('Cancel' in x for x in ben.game.lines[line:]), 'the attempt to come back')
    time.sleep(3)
    assert not ana.has('Let in'), 'somebody who is blocked must not ask'
    ben.picture('8-blocked')
    ana.picture('9-host-was-not-asked')
    ana.tap('Stop sharing')
    ben.wait(lambda: any(True for _ in ben.game.buttons()), 'the page')
    time.sleep(4)                                                    # until the world is no longer nearby
    ben.picture('10-played-before')
    ana.close()
    ben.close()
    print(f'two windows: every page was there, both ended with exit code 0. Now look at the pictures in {OUT.relative_to(ROOT)}')


def lan():
    import lan as cables
    cables.switch()
    cables.Device('ana', 1, 'good')
    cable = cables.Device('ben', 11, 'wi-fi')
    ana, ben = named('ana'), named('ben')

    def read(p, text, seconds=30):                                   # until the page of p shows it; how long that took
        start = time.time()
        p.wait(lambda: any(text in x for x in p.game.buttons()), f'"{text}"', seconds)
        return time.time() - start
    ana.tap('New world')
    ana.types('Name', 'dunes', 12)
    ana.tap('Create')
    ana.wait(ana.calm, 'her new world')
    ana.page('Play together', 'Open this world')
    ana.wait(lambda: ana.has('Address 10.7.0.1'), 'her real address')
    ana.picture('1-host')
    ben.tap('Join')
    ben.wait(lambda: ben.has('Join dunes'), 'the world that calls through the switch')
    ben.picture('2-nearby')
    ben.types('Address', '1', 0)                                     # the field has the beginning already: 10.7.0.
    ben.picture('3-typed')
    ben.tap('Join this address')
    ana.tap('Let in')
    start = time.time()
    ben.wait(ben.calm, 'the world of ana', 120)
    print(f'by address, on Wi-Fi: in the world after {time.time() - start:.1f} s (the last 1.5 s of it only to be sure)')
    ben.page('Play together')
    ben.wait(lambda: ben.has('ana') and ben.has('ben'), 'both names')

    cable.unplug()
    out = time.time()
    print(f'the cable of ben is out: after {read(ben, "no answer for"):.1f} s his page says so, after {read(ana, "no answer for") + time.time() - out:.1f} s at most that of ana')
    ben.picture('4-cable-out-guest')
    ana.picture('5-cable-out-host')
    time.sleep(max(0.0, out + 20 - time.time()))
    cable.plug()
    back = time.time()
    ben.wait(lambda: not any('no answer for' in x for x in ben.game.buttons()), 'the connection', 60)
    print(f'the cable was out for {back - out:.1f} s. In again: {time.time() - back:.1f} s later the game hears the host')
    ben.picture('6-back')
    assert ben.has('ana') and ana.has('ben'), 'both are still in the same world'

    for line in 'slow', 'wi-fi':
        cable.becomes(line)
        ben.tap('Leave')
        ben.wait(lambda: ben.has('Join dunes'), 'the list')
        time.sleep(2)
        start = time.time()
        ben.tap('Join dunes')
        time.sleep(0.8)
        ben.picture(f'7-loading-{line}')
        ben.wait(ben.calm, 'the world of ana once more', 120)
        print(f'left, and joined again on a line of the kind {line}: {time.time() - start:.1f} s, at least 3 of them only this test')
        assert not ana.has('Let in'), 'whoever was let in is not asked for again'
        ben.page('Play together')
        ben.wait(lambda: ben.has('ana') and ben.has('ben'), 'both names')
        ben.picture(f'8-in-{line}')
    time.sleep(3)                                                    # some more check values
    ben.close()
    time.sleep(1)
    ana.close()
    print(f'two games, each in its own network: right, no world was another one. Now look at the pictures in {OUT.relative_to(ROOT)}')


# The mod of Ana. Its number lies in State, so only a device that runs the world code can go on with it.
COUNTS = '''
struct State { n: i64 = 0 }
fn on_start(s: State&) { agon::log("counts from ", s.n); }
fn on_tick(s: State&) { s.n += 1; if s.n % 20 == 0 { agon::log("counts ", s.n); } }
'''


def memory():
    def number(p, text, after=0):
        found = [re.search(text + r' (\d+)', x) for x in p.game.lines[after:]]
        return next((int(m[1]) for m in reversed(found) if m), None)
    ana, ben = Player('ana'), Player('ben')
    mod = ana.files / 'mods/me.counter'
    mod.mkdir(parents=True)
    (mod / 'mod.json').write_text('{ "name": "Counter", "author": "Ana", "version": "1.0.0" }')
    (mod / 'world.goose').write_text(COUNTS)
    for p in ana, ben:
        p.tap('Start', 120)
        p.wait(p.calm, 'the first world')
    ana.page('Mods')
    x, y = ana.wait(lambda: next((at for name, at in ana.game.buttons().items() if name.startswith('Counter')), None), 'the mod in the list')
    ana.game.press(x + 120, y)
    time.sleep(0.2)
    ana.game.release()
    ana.wait(lambda: number(ana, 'me.counter: counts'), 'the first number')
    ana.world()
    ana.page('Play together', 'Open this world', 'Others may continue without me')
    ben.page('Play together')
    ben.wait(lambda: ben.has('Join World 1'), 'the world under Nearby')
    ben.tap('Join World 1')
    ana.tap('Let in')
    ben.wait(lambda: ben.has('Not now'), 'the question about the mods')
    ben.tap('Join')
    ben.wait(ben.calm, 'the world of ana')
    time.sleep(13)                                                   # longer than one round of what mods remember
    was, line, gone = number(ana, 'me.counter: counts'), len(ben.game.lines), time.time()
    if KILL:
        os.kill(ana.game.process.pid, signal.SIGKILL)
    else:
        ana.close()
        was = number(ana, 'me.counter: counts')
    start = ben.wait(lambda: number(ben, 'me.counter: counts from', line), 'the world code in the game of ben', 100)
    print(f'ana counted to {was} or a little more, then her game was {"killed" if KILL else "closed"}. {time.time() - gone:.1f} s later that of ben goes on from {start}')
    assert was - 700 < start < was + 60 if KILL else was - 5 <= start < was + 60
    ben.wait(lambda: (number(ben, 'me.counter: counts', line) or 0) > start + 100, 'more numbers')
    ben.close()


if __name__ == '__main__':
    if 'let HAS_NET = true' not in (ROOT / 'src/app/app.goose').read_text() or not (ROOT / 'src/data').is_dir():
        sys.exit('nothing to look at: the game has no page Play together yet (docs/status/ws8-for-ws1.patch), or no real data layer (WS2)')
    if not PROGRAM.exists():
        sys.exit('first: python3 scripts/build_pc.py linux')
    OUT.mkdir(parents=True, exist_ok=True)
    if LAN and '--inside' not in sys.argv:                           # once more, in a network of our own, which is gone at the end
        sys.exit(subprocess.run(['unshare', '-Urnm', '--propagation', 'private', sys.executable, *sys.argv, '--inside']).returncode)
    lan() if LAN else memory() if MEMORY else pages()
