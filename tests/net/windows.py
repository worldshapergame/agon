#!/usr/bin/env python3
"""Two real games side by side on this computer play together (WS8). Ana and Ben type their names, Ana opens her world, Ben finds it, everything on the page
Play together is used once, and every step leaves a picture. For looking at, so test.py does not run it by itself: about two minutes.

It needs the program with the page and with the real data layer of WS2, else it says so.

  windows.py                 upright, like a phone; the pictures lie in build/windows/tall
  windows.py --wide          a wide window
  windows.py --memory        a mod of Ana counts; her game closes, and that of Ben goes on counting. Needs the world code of mods (WS2)
  windows.py --memory --kill the same with kill -9: Ben is alone then, so he waits a minute
  windows.py --lan           each game in a network of its own, with an address and a cable (tests/net/lan.py): Ben types the address, his cable is out for
                             20 s, he leaves and comes back over a slow line (256 kbit/s) and over lines like radio. Pictures in build/windows/lan
  windows.py --wifi [busy]   both games on a line like the Wi-Fi of a home (lan.py, LINES), or on a worse one. Ben joins Ana, then Ana joins Ben. In both worlds each of them
                             carves a hole of 2 m into the ground, by a mod: the game has no tool for it yet, and no materials with names to build from (WS4, step 5d). Ana saves; what she saved is opened again. Pictures in build/windows/wifi-…"""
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
WIDE, MEMORY, KILL, LAN, WIFI = ('--' + x in sys.argv for x in ('wide', 'memory', 'kill', 'lan', 'wifi'))
LINE = 'busy' if 'busy' in sys.argv else 'home'
OUT = ROOT / 'build/windows' / (f'wifi-{LINE}' if WIFI else 'lan' if LAN else 'memory' if MEMORY else 'wide' if WIDE else 'tall')
begun = time.time()


class Player:
    def __init__(self, name, again=False):
        self.name, self.files, self.program = name, OUT / f'files-{name}', PROGRAM
        if LAN or WIFI:                                              # the game in the network of this device; the window stays reachable, it needs none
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

    out = time.time()                                                # how fast the game says it is in the numbers of lan.py; a tool cannot read the small second line, so here are pictures
    cable.unplug()
    time.sleep(4.3)
    ben.picture('4-cable-out-guest')
    ana.picture('5-cable-out-host')
    time.sleep(max(0.0, out + 20 - time.time()))
    cable.plug()
    print(f'the cable of ben was out for {time.time() - out:.1f} s')
    time.sleep(1.3)
    ben.picture('6-back')
    assert ben.has('ana') and ana.has('ben'), 'both are still in the same world'

    for line in 'slow', 'wi-fi', 'sleepy', 'edge':                   # the last two are like radio: lan.py
        cable.becomes(line)
        ben.tap('Leave')
        ben.wait(lambda: ben.has('Join dunes'), 'the list')
        time.sleep(2)
        start = time.time()
        ben.tap('Join dunes')
        ben.wait(lambda: not ben.has('Join dunes'), 'an answer to the tap')
        ben.wait(lambda: not ben.game.buttons(), 'the world of ana once more', 120)
        print(f'left, and joined again on a line of the kind {line}: {time.time() - start:.1f} s, 0.7 of them the tap itself')
        ben.wait(ben.calm, 'the world without a page')
        assert not ana.has('Let in'), 'whoever was let in is not asked for again'
        ben.page('Play together')
        ben.wait(lambda: ben.has('ana') and ben.has('ben'), 'both names')
        time.sleep(3)                                                # the shown time of a packet settles
        ben.picture(f'7-in-{line}')
    time.sleep(3)                                                    # some more check values
    ben.close()
    time.sleep(1)
    ana.close()
    print(f'two games, each in its own network: right, no world was another one. Now look at the pictures in {OUT.relative_to(ROOT)}')


# Everybody has this mod. A tap on its button carves a ball of 2 m out of the ground, 2 km deep: the host at one place, the guest 20 m beside it. The card says what the world of this device
# has at both places (agon::surface: metres to the next surface, less than nothing inside the ground).
PLACE = 'fn place(who: i32) -> agon::Pos { return agon::pos(100.0 + 20.0 * who, -2000.0, 100.0); }\n'
BUILDS = PLACE + '''
struct State { edits: i64 = 0 }
struct Shared { edits: i64 = 0 }
fn on_tick(s: State&, shared: Shared&) { shared.edits = s.edits; }
fn on_message(s: State&, m: agon::Message) {
    if m.name == "carve" { agon::carve(agon::Shape.Ball { radius: 2.0 }, place(m.from));  s.edits += 1;  agon::log("a hole by player ", m.from); }
}
'''
PANEL = '''
struct Local { told: f64 = 0.0 }
fn on_ui(l: Local&, ui: agon::Ui&, f: agon::Frame, shared: const Shared&) {
    let host = agon::surface(place(0));  let guest = agon::surface(place(1));
    ui.card("Diggers") {
        ui.label("Hole of the host: ", if host > 0.0 { "is here" } else { "not yet" });
        ui.label("Hole of the guest: ", if guest > 0.0 { "is here" } else { "not yet" });
        if ui.button("Carve a hole") { agon::send("carve"); }
    }
    if f.seconds - l.told > 0.1 { l.told = f.seconds;  agon::log("sees ", str(shared.edits, " ", host, " ", guest)); }
}
'''


def sees(p, after=0):
    """What the panel of this player says, the newest: (how many holes, metres to the host's place, metres to the guest's)."""
    found = [m for m in (re.search(r'me\.diggers: sees (-?\d+) (-?[\d.]+) (-?[\d.]+)', x) for x in p.game.lines[after:]) if m]
    return (int(found[-1][1]), float(found[-1][2]), float(found[-1][3])) if found else None


def free(p):                                                         # the world is there, and no page: the card of the mod stays under every page
    return p.has('Carve a hole') and not [x for x in p.game.buttons() if x not in ('Carve a hole', 'x')]


def into_world(p):
    for _ in range(12):
        if free(p):
            return
        p.game.key('Escape')
        time.sleep(0.6)
    raise AssertionError(f'{p.name} does not get back to the world; there are {list(p.game.buttons())}')


def finger(p, text):
    """A tap. Gives back the moment in which the finger went up: that is when a button acts."""
    p.game.press(*p.game.find(text))
    time.sleep(0.2)
    p.game.release()
    return time.time()


def visit(host, guest):
    """The guest joins the host's world, both carve. Leaves both in it, on the page of the world."""
    into_world(host)
    host.page('Play together', 'Open this world')
    host.wait(lambda: host.has('Stop sharing'), 'an open world')     # stays on this page: in the world the card of the mod lies over the question
    into_world(guest)
    guest.page('Play together')
    begun = time.time()
    guest.wait(lambda: guest.has('Join World 1'), 'the world nearby')
    found = time.time() - begun
    time.sleep(0.5)
    guest.picture(f'{guest.name}-1-finds-it')
    begun = finger(guest, 'Join World 1')
    host.wait(lambda: host.has('Let in'), 'the question at the door', 30)
    asked = time.time() - begun
    host.picture(f'{guest.name}-2-door')
    begun = finger(host, 'Let in')
    question = 0.0
    while not free(guest):
        assert time.time() < begun + 40 and not guest.game.over(), f'{guest.name} does not get in; there are {list(guest.game.buttons())}'
        if guest.has('Not now') and not question:                    # about the mods of the host
            shown = time.time()
            guest.picture(f'{guest.name}-3-mods')
            guest.game.tap('Join')
            question = time.time() - shown
        time.sleep(0.02)
    print(f'{guest.name} joins {host.name}: finds the world after {found:.1f} s, the host is asked after {asked * 1000:.0f} ms, in the world {time.time() - begun - question:.2f} s after "Let in"'
          + (f' (without the {question:.1f} s in which the question about mods was answered)' if question else ', no question about mods'), flush=True)
    into_world(host)
    before = sees(host)
    assert before and before[1] < 0 and before[2] < 0, f'nothing is carved yet: {before}'
    for who, place in (host, 1), (guest, 2):
        lines = len(host.game.lines), len(guest.game.lines)
        begun, took = finger(who, 'Carve a hole'), {}
        while len(took) < 2:
            assert time.time() < begun + 30, f'the hole of {who.name}: host {sees(host)}, guest {sees(guest)}'
            for p, line in (host, lines[0]), (guest, lines[1]):
                if p.name not in took and (now := sees(p, line)) and now[place] > 0:
                    took[p.name] = time.time() - begun
            time.sleep(0.01)
        print(f'{who.name} carves a hole: in the world of {host.name} after {took[host.name] * 1000:.0f} ms, of {guest.name} after {took[guest.name] * 1000:.0f} ms', flush=True)
    time.sleep(0.5)
    a, b = sees(host), sees(guest)
    assert a == b and a[0] == 2 and abs(a[1] - 2) < 0.1 and abs(a[2] - 2) < 0.1, f'both worlds have both holes: {a} and {b}'
    host.picture(f'{guest.name}-4-host-both-holes')
    guest.picture(f'{guest.name}-5-guest-both-holes')
    host.page('Play together')
    guest.page('Play together')
    host.wait(lambda: host.has(guest.name), 'the guest in the list')
    guest.wait(lambda: guest.has('Leave') and guest.has(host.name), 'the host in the list')
    time.sleep(3)                                                    # the shown time of a packet settles
    host.picture(f'{guest.name}-6-host-list')
    guest.picture(f'{guest.name}-7-guest-list')


def wifi():
    import lan as cables
    cables.switch()
    cables.Device('ana', 1, LINE)
    cables.Device('ben', 11, LINE)
    cables.sh('ip netns exec ben ping -c 1 -W 3 -q 10.7.0.1', False)
    measured = cables.sh('ip netns exec ben ping -c 200 -i 0.02 -q 10.7.0.1', False).strip().splitlines()[-2:]
    print(f'the line, for each packet at the sender and once more at the receiver: {cables.LINES[LINE]}\nmeasured there and back: ' + ' | '.join(measured), flush=True)
    for name in 'ana', 'ben':
        mod = OUT / f'files-{name}/mods/me.diggers'
        shutil.rmtree(OUT / f'files-{name}', ignore_errors=True)
        mod.mkdir(parents=True)
        (mod / 'mod.json').write_text('{ "name": "Diggers", "author": "Ana", "version": "1.0.0" }')
        (mod / 'world.goose').write_text(BUILDS)
        (mod / 'screen.goose').write_text(PANEL)
    both = []
    for name in 'ana', 'ben':
        p = Player(name, True)
        both.append(p)
        p.tap('Start', 120)
        p.wait(p.calm, 'the first world')
        p.page('Settings', 'Playing together')
        p.types('Your name', name)
        for _ in range(8):
            if not p.game.buttons():
                break
            p.game.key('Escape')
            time.sleep(0.6)
        p.page('Mods')
        p.types('Search', 'diggers', 12)
        p.tap('Diggers')
        p.wait(lambda: sees(p), 'the mod', 60)
        into_world(p)
    ana, ben = both
    visit(ana, ben)

    # Ana saves. What lies in her file at this moment is what she gets back at the end.
    file = next((ana.files / 'worlds').glob('*.agon'))
    old = file.stat().st_mtime_ns
    into_world(ana)
    ana.page('Save now')
    ana.wait(lambda: file.stat().st_mtime_ns != old, 'the saved file', 30)
    time.sleep(1)
    kept = OUT / 'saved.agon'
    shutil.copy(file, kept)
    print(f'ana has saved: {kept.stat().st_size} bytes')
    into_world(ana)
    ben.tap('Leave')
    ben.wait(lambda: not ben.has('Leave'), 'the end of the visit')
    into_world(ben)
    ana.page('Play together', 'Stop sharing')
    into_world(ana)
    time.sleep(3)
    visit(ben, ana)
    ana.tap('Leave')
    ana.wait(lambda: not ana.has('Leave'), 'the end of the visit')
    time.sleep(2)
    ana.close()
    ben.close()
    print('both games ended with exit code 0, no world was another one', flush=True)
    shutil.copy(kept, file)
    ana.start()
    ana.tap('Continue', 120)
    ana.wait(lambda: free(ana) and sees(ana), 'her world', 60)
    time.sleep(1)
    again = sees(ana)
    assert again[0] == 2 and again[1] > 0 and again[2] > 0, f'the saved world has both holes: {again}'
    ana.picture('9-saved-world-opened-again')
    ana.close()
    print(f'the saved world, opened again: both holes are there, {again}. Now look at the pictures in {OUT.relative_to(ROOT)}')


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
    if 'let HAS_NET = false' in (ROOT / 'src/app/app.goose').read_text() or not (ROOT / 'src/data').is_dir():
        sys.exit('nothing to look at: the game does not show the page Play together (HAS_NET in src/app/app.goose), or no real data layer (WS2)')
    if not PROGRAM.exists():
        sys.exit('first: python3 scripts/build_pc.py linux')
    OUT.mkdir(parents=True, exist_ok=True)
    if (LAN or WIFI) and '--inside' not in sys.argv:                           # once more, in a network of our own, which is gone at the end
        sys.exit(subprocess.run(['unshare', '-Urnm', '--propagation', 'private', sys.executable, *sys.argv, '--inside']).returncode)
    wifi() if WIFI else lan() if LAN else memory() if MEMORY else pages()
