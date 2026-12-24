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
                             carves 25 holes of 2 m into the ground, 15 calmly and 10 as fast as a finger can, by a mod: the game has no tool for it yet, and no materials with names to build from (WS4, step 5d). Ana saves; what she saved is opened again. Pictures in build/windows/wifi-…"""
import os
import re
import shutil
import signal
import subprocess
import sys
import threading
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


# Everybody has this mod. A tap on its button carves a ball of 2 m out of the ground, 2 km deep: the host in one row, the guest in another one 20 m beside it, every hole 6 m behind the last
# one. What it says in the log is not what it remembers, it is asked from the world of this device: agon::surface, metres to the next surface, is more than nothing only inside of a hole. (Both files are one program, so place() stands in only one of them.)
BUILDS = '''
fn place(who: i32, n: i64) -> agon::Pos { return agon::pos(100.0 + 20.0 * who, -2000.0, 100.0 + 6.0 * n); }
struct State { holes: i64[2] = [0; 2] }
fn on_message(s: State&, m: agon::Message) {
    if m.name == "carve" && m.from < 2 { agon::carve(agon::Shape.Ball { radius: 2.0 }, place(m.from, s.holes[m.from]));  s.holes[m.from] += 1; }
}
'''
PANEL = '''
fn holes(who: i32) -> i64 { var many = 0;  for n in 0..40 { if agon::surface(place(who, n)) > 0.0 { many += 1; } }  return many; }
struct Local { told: f64 = 0.0, last: i64 = -1 }
fn on_ui(l: Local&, ui: agon::Ui&, f: agon::Frame) {
    let host = holes(0);  let guest = holes(1);
    ui.card("Diggers") {
        ui.label("Holes of the host: ", host);
        ui.label("Holes of the guest: ", guest);
        if ui.button("Carve a hole") { agon::send("carve"); }
    }
    if host * 100 + guest != l.last || f.seconds - l.told > 0.5 { l.told = f.seconds;  l.last = host * 100 + guest;  agon::log("sees ", str(host, " ", guest)); }
}
'''


def sees(p, after=0):
    """The holes in the world of this player's device, the newest: (of the host, of the guest)."""
    for line in reversed(p.game.lines[after:]):
        if m := re.search(r'me\.diggers: sees (\d+) (\d+)$', line):
            return int(m[1]), int(m[2])
    return None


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
    host.wait(lambda: host.has('Stop sharing'), 'an open world')
    into_world(host)                                                 # the question comes there, and the card of the mod makes room for it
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
    assert not host.has('Carve a hole'), 'the card of the mod lies over the question'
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
    host.wait(lambda: free(host), 'the card of the mod, back again after the answer', 5)
    before = sees(host)
    assert before == (0, 0), f'nothing is carved yet: {before}'
    since = {p.name: len(p.game.lines) for p in (host, guest)}

    # One after the other, 30 times: how long until an edit is in the own world, and in the world of the other one.
    own, other = [], []
    for n in range(30):
        who, friend = (host, guest) if n % 2 == 0 else (guest, host)
        begun, want, took = finger(who, 'Carve a hole'), (n // 2 + 1, (n + 1) // 2), {}
        while len(took) < 2:
            assert time.time() < begun + 30, f'edit {n + 1}, by {who.name}: {host.name} sees {sees(host)}, {guest.name} sees {sees(guest)}, it should be {want}'
            for p in host, guest:
                if p.name not in took and sees(p) == want:
                    took[p.name] = time.time() - begun
            time.sleep(0.005)
        own.append(took[who.name] * 1000)
        other.append(took[friend.name] * 1000)
        time.sleep(0.3)
    middle = lambda x: sorted(x)[len(x) // 2]
    print(f'30 edits one after the other: in the own world after {middle(own):.0f} ms (longest {max(own):.0f}), in the world of the other one after {middle(other):.0f} ms (longest {max(other):.0f})', flush=True)

    # Both at the same time, ten taps each, as fast as a finger can.
    def hurry(p):
        x, y = p.game.find('Carve a hole')
        p.game.move(x, y)
        for _ in range(10):
            p.game.screen.button(1, True)
            time.sleep(0.07)
            p.game.release()
            up[p.name] = time.time()
            time.sleep(0.07)
    up, start = {}, time.time()
    fingers = [threading.Thread(target=hurry, args=(p,)) for p in (host, guest)]
    for f in fingers:
        f.start()
    seen, changed, behind = {}, {}, 0
    while time.time() < start + 40:
        for p in host, guest:
            if (now := sees(p)) != seen.get(p.name):
                seen[p.name], changed[p.name] = now, time.time()
        behind = max(behind, abs(sum(seen[host.name]) - sum(seen[guest.name])))
        if not any(f.is_alive() for f in fingers) and seen[host.name] == seen[guest.name] and time.time() > max(changed.values()) + 2.0:
            break
        time.sleep(0.005)
    last = max(up.values())
    print(f'10 fast taps by both at the same time, {last - start:.1f} s: {host.name} sees {seen[host.name]}, {guest.name} sees {seen[guest.name]} holes; while tapping one was up to {behind} holes behind; '
          f'after the last tap everything had settled for {host.name} after {max(0, changed[host.name] - last) * 1000:.0f} ms, for {guest.name} after {max(0, changed[guest.name] - last) * 1000:.0f} ms', flush=True)
    assert seen[host.name] == seen[guest.name], f'the two worlds are not the same 40 s after the fast edits: {seen}'
    assert seen[host.name] == (25, 25), f'taps were lost, by the game or on the way: {seen}, it should be (25, 25)'
    said = {p.name: [x for x in p.game.lines[since[p.name]:] if not re.search('\t|buttons:|sees |speed of', x)] for p in (host, guest)}
    print(f'what the games said meanwhile: {said}', flush=True)
    assert not [x for all_ in said.values() for x in all_ if re.search('No answer|connection|another one here', x)], 'the connection was lost for a while, or the worlds differed'
    host.picture(f'{guest.name}-4-host-all-holes')
    guest.picture(f'{guest.name}-5-guest-all-holes')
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
    had = sees(ana)
    print(f'ana has saved: {kept.stat().st_size} bytes, with {had} holes')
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
    assert again == had, f'the saved world has all holes: {again}, it had {had}'
    ana.picture('9-saved-world-opened-again')
    ana.close()
    print(f'the saved world, opened again: all holes are there, {again}. Now look at the pictures in {OUT.relative_to(ROOT)}')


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
