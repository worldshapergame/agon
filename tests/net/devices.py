#!/usr/bin/env python3
"""The game on other devices than this computer, by hand of a script, with seconds and pictures (WS8). No test of scripts/test.py: it needs a virtual phone or Wine.

  devices.py phone APK       installs exactly this APK fresh on the phone that is on (tools/phone.py on android-11), and starts it twice: seconds to the start page, to the
                             world and to the page Play together, by the clock of the phone
  devices.py pair            the phone joins a window on this computer, then the window joins the phone. Both must be the same version
  devices.py windows         two windows of the Windows program, in Wine (scripts/build_pc.py windows)

Pictures lie in build/devices. Times that begin with a tap on the phone begin before the finger goes down, so they are a little too long, never too short.
A virtual phone has two peculiarities. After its start it is in no network: this script connects it, and in the first minute after that Android updates itself, so wait. And
its router lets nothing in: for the second half of `pair` a helper (below) runs on the phone and keeps a way open from the inside."""
import atexit
import os
import re
import select
import shutil
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / 'tools'), str(ROOT / 'scripts')]
import fetch_toolchain
import screenshot

OUT = ROOT / 'build/devices'
PORT, BRIDGE = 41720, 41730
begun = time.time()


class Side:
    """One of the two games, by its buttons."""
    def __init__(self, name, game, phone=False):
        self.name, self.game, self.phone = name, game, phone

    def has(self, text):
        return any(b.startswith(text) for b in self.game.buttons())

    def wait(self, what, text, seconds=30):
        end = time.time() + seconds
        while not what():
            assert time.time() < end and not self.game.over(), f'{self.name} waited {seconds} s in vain for {text}; there are {list(self.game.buttons())} {self.game.over()}'
            time.sleep(0.02)

    def tap(self, text, seconds=60):
        self.wait(lambda: self.has(text), f'"{text}"', seconds)
        time.sleep(0.4)
        x, y = self.game.find(text)
        if self.phone:
            now = time.time()
            self.game.device.shell(f'input swipe {self.game.px(x, y, x, y)} 120')
            return now
        self.game.press(x, y)
        time.sleep(0.2)
        self.game.release()
        return time.time()

    def names(self):                                                 # what the others see it called
        return ('Google', 'sdk', 'Unknown') if self.phone else ('Linux PC',)

    def back(self):
        self.game.key('BACK' if self.phone else 'Escape')

    def world(self):                                                 # in the menu of the world Back leads out of the game on a phone: there the cross
        for _ in range(12):
            if not self.game.buttons():
                return
            self.tap('x') if self.phone else self.back()
            time.sleep(1)
        raise AssertionError(f'{self.name} does not get back to the world')

    def begin(self):
        self.wait(lambda: self.has('Start') or self.has('Continue'), 'the start page', 180)
        tap = self.tap('Continue' if self.has('Continue') else 'Start')
        self.wait(lambda: not self.game.buttons(), 'a world')
        print(f'{self.name}: in a world {time.time() - tap:.2f} s after the tap', flush=True)
        if self.phone:                                               # without a graphics chip the first picture of the land holds the phone up for up to a minute
            self.wait(lambda: any('the last shaders are made' in x or 'land: picture 8 begins' in x for x in self.game.lines), 'the light of the land', 180)
            time.sleep(8)
        time.sleep(2)

    def together(self):
        self.world()
        self.back()
        tap = self.tap('Play together')
        self.wait(lambda: self.has('Open this world') or self.has('Stop sharing'), 'the page Play together')
        print(f'{self.name}: the page Play together {time.time() - tap:.2f} s after the tap', flush=True)

    def types(self, field, text, again=True):
        self.tap(field)
        time.sleep(1.5)
        if self.phone:
            self.game.device.shell(f'input text {text}')             # the keyboard stays: the field and the button have to stand above it
        else:
            for _ in range(24):
                self.game.key('BackSpace')
            self.game.type(text)
        time.sleep(1.5)
        if not self.has('Join this address') and again:              # on a computer the page grows upwards when a world nearby shows up: a tap in that moment misses the field
            print(f'{self.name}: the tap missed the field, once more', flush=True)
            self.types(field, text, False)


def pictures(name, *sides):
    time.sleep(0.8)
    for s in sides:
        (OUT / f'{name}-{s.name}.png').write_bytes(screenshot.png(*s.game.shot()))
        print(f'{time.time() - begun:6.1f} s  {name}, {s.name}: {", ".join(s.game.buttons())}', flush=True)


def rejoin(host, guest, what):
    """After leaving: the guest is in its own world, and comes once more. Whoever was let in before is not asked for again."""
    guest.world()
    time.sleep(3)
    pictures(what + '-3-own-world', guest)
    first = {s.name: len(s.game.lines) for s in (host, guest)}
    guest.together()
    guest.wait(lambda: guest.has('Join World 1'), 'the world, played before')
    tap = guest.tap('Join World 1')
    guest.wait(lambda: not guest.game.buttons(), 'the world of the host once more', 60)
    took = time.time() - tap
    guest.back()
    guest.tap('Play together')
    guest.wait(lambda: guest.has('Leave'), 'the list once more')
    time.sleep(5)
    assert guest.has('Leave') and host.has('Stop sharing') and any(host.has(x) for x in guest.names()), 'they are not together again'
    assert not host.has('Let in'), 'the host is asked again for somebody it has let in'
    bad = [x for s in (host, guest) for x in s.game.lines[first[s.name]:] if re.search('No answer|another one here', x)]
    assert not bad, bad
    pictures(what + '-4-again', host, guest)
    print(f'{what}: left, and in the world again {took:.2f} s after the tap, without a question', flush=True)
    guest.tap('Leave')
    guest.wait(lambda: not guest.has('Leave'), 'the end of the second visit')


def visit(host, guest, address=None, stay=8, again=False):
    """The guest joins the host, by an address or by the button that appears by itself."""
    what = f'{guest.name}-joins-{host.name}'
    host.together()
    host.tap('Open this world')
    host.wait(lambda: host.has('Stop sharing'), 'an open world')
    guest.together()
    lines = {s.name: len(s.game.lines) for s in (host, guest)}
    if address:
        guest.types('Address', address)
        pictures(what + '-0-typed', guest)
    tap = guest.tap('Join this address' if address else 'Join World 1')
    host.wait(lambda: host.has('Let in'), 'the question at the door', 40)
    asked = time.time() - tap
    pictures(what + '-1-door', host, guest)
    tap = host.tap('Let in')
    guest.wait(lambda: not guest.game.buttons(), 'the world of the host', 60)
    print(f'{what}: the host is asked {asked:.2f} s after the tap, in the world {time.time() - tap:.2f} s after "Let in"', flush=True)
    guest.back()
    guest.tap('Play together')
    guest.wait(lambda: guest.has('Leave'), 'the list')
    time.sleep(stay)
    assert guest.has('Leave') and host.has('Stop sharing'), 'they are not together any more'
    pictures(what + '-2-lists', host, guest)
    bad = [x for s in (host, guest) for x in s.game.lines[lines[s.name]:] if re.search('No answer|connection|another one here', x)]
    assert not bad, bad
    guest.tap('Leave')
    guest.wait(lambda: not guest.has('Leave'), 'the end of the visit')
    host.wait(lambda: sum(host.has(x) for x in guest.names()) == 0, 'a list without the guest', 20)
    if again:
        rejoin(host, guest, what)
    host.tap('Stop sharing')
    time.sleep(2)


# ── The phone ───────────────────────────────────────────────────────────────────────────

def shell(device, line):
    out = device.adb('shell', line, check=False)
    return out.decode(errors='replace') if isinstance(out, bytes) else str(out)


def online(device):
    if 'none' in shell(device, 'dumpsys connectivity | grep "Active default"'):
        device.adb('root', check=False)
        time.sleep(3)
        shell(device, 'cmd wifi connect-network AndroidWifi open')
        print('the phone is in a network now; one minute for Android, which updates itself', flush=True)
        time.sleep(60)


def pages(device):
    """[(second on the phone, [buttons])] of this start."""
    out = []
    for line in device.shell('logcat -d -v epoch -s agon:V').splitlines():
        m = re.match(r'\s*(\d+\.\d+)\s+\d+\s+\d+ \w agon\s*: (.*)', line)
        if m and m[2].endswith('buttons:'):
            out.append((float(m[1]), []))
        elif m and out and (b := re.match(r'(.*?) ?\t(-?\d+) (-?\d+)$', m[2])):
            out[-1][1].append(b[1])
    return out


def first(device, after, wanted):
    for _ in range(100):
        for at, buttons in pages(device):
            if at >= after and wanted(buttons):
                return at - after
        time.sleep(0.2)
    raise AssertionError('no such page')


def on_phone(apk):
    import phone
    game = phone.Phone(install=False, start=False)
    device = game.device
    now = lambda: float(device.shell('date +%s.%N'))
    device.adb('uninstall', phone.APP, check=False)
    device.adb('install', apk)
    print(re.search(r'versionName=\S+', shell(device, f'dumpsys package {phone.APP}'))[0], 'installed fresh, sha256', shell(device, f'sha256sum $(pm path {phone.APP} | cut -d: -f2)')[:16], flush=True)
    for run in 'fresh', 'second':
        icon = now()
        game.start()
        me = Side('phone', game, True)
        me.wait(lambda: me.has('Start') or me.has('Continue'), 'the start page', 180)
        word = 'Continue' if me.has('Continue') else 'Start'
        page = first(device, icon, lambda b: any(x.startswith(word) for x in b))
        pictures(f'{run}-1-start', me)
        tap = now()
        me.tap(word)
        world = first(device, tap, lambda b: not any(x.startswith(word) for x in b)) - 0.4                     # Side.tap waits 0.4 s first
        time.sleep(3)
        pictures(f'{run}-2-world', me)
        me.back()
        me.wait(lambda: me.has('Play together'), 'the menu')
        tap = now()
        me.tap('Play together')
        together = first(device, tap, lambda b: any(x.startswith('Address') for x in b)) - 0.4
        pictures(f'{run}-3-together', me)
        print(f'{run}: icon to start page {page:.1f} s, tap to world {world:.2f} s, tap to Play together {together:.2f} s', flush=True)
        print('  ', [x for x in game.lines if 'speed of' in x][-1:], [x for x in game.lines if x[:2] in ('E ', 'W ')][:4], flush=True)


INSIDE = r"""// Runs on the virtual phone. Opens the way out to 10.0.2.2:41730 and hands every packet that comes back on it to the game at 127.0.0.1:41720, and its answers back.
#include <arpa/inet.h>
#include <poll.h>
#include <sys/socket.h>
int main(void) {
    struct sockaddr_in out = { .sin_family = AF_INET, .sin_port = htons(41730) }, game = { .sin_family = AF_INET, .sin_port = htons(41720) };
    inet_pton(AF_INET, "10.0.2.2", &out.sin_addr); inet_pton(AF_INET, "127.0.0.1", &game.sin_addr);
    int a = socket(AF_INET, SOCK_DGRAM, 0), b = socket(AF_INET, SOCK_DGRAM, 0); static char p[65536];
    if (connect(a, (void *)&out, sizeof out) || connect(b, (void *)&game, sizeof game)) return 1;
    for (;;) {
        send(a, "", 0, 0);                                  // keeps the way open
        struct pollfd f[2] = { { a, POLLIN }, { b, POLLIN } };
        for (int i = 0; i < 200 && poll(f, 2, 1000) > 0; i++) {
            long n;
            if (f[0].revents) { n = recv(a, p, sizeof p, 0); if (n > 0) send(b, p, n, 0); }
            if (f[1].revents) { n = recv(b, p, sizeof p, 0); if (n > 0) send(a, p, n, 0); }
        }
    }
}
"""


def bridge(device):
    """What comes to 127.0.0.1:41720 on this computer goes to the phone, and its answers back."""
    (OUT / 'inside.c').write_text(INSIDE)
    subprocess.run([fetch_toolchain.path('zig') / 'zig', 'cc', '-target', 'x86_64-linux-musl', '-static', '-O2', OUT / 'inside.c', '-o', OUT / 'inside'], check=True)
    out, here = (socket.socket(socket.AF_INET, socket.SOCK_DGRAM) for _ in range(2))
    out.bind(('0.0.0.0', BRIDGE))
    here.bind(('127.0.0.1', PORT))
    ends = {}

    def carry():
        while True:
            for s in select.select([out, here], [], [])[0]:
                try:
                    data, who = s.recvfrom(65536)
                except ConnectionError:
                    continue
                ends[s] = who
                other = here if s is out else out
                if data and other in ends:
                    other.sendto(data, ends[other])
    threading.Thread(target=carry, daemon=True).start()
    device.adb('push', str(OUT / 'inside'), '/data/local/tmp/inside')
    device.shell('chmod 755 /data/local/tmp/inside; (nohup /data/local/tmp/inside > /dev/null 2>&1 &) ; sleep 1')


def pair():
    import phone
    game = phone.Phone(install=False, start=False)
    online(game.device)
    here = screenshot.Game((390, 844), 1.0, OUT / 'files-computer', program=ROOT / 'build/pc/linux/agon')
    atexit.register(lambda: here.over() or here.close())
    game.start()
    a, b = Side('computer', here), Side('phone', game, True)
    a.begin()
    b.begin()
    visit(a, b, '10.0.2.2', again=True)
    a.world()
    bridge(game.device)
    visit(b, a, '127.0.0.1')
    print(f'the computer closes with exit code {here.close()}, the phone still runs: {not game.over()}')


# ── Windows ─────────────────────────────────────────────────────────────────────────────

def windows():
    """Each window gets a Windows of its own: in a common one, on two screens, the first window hears no taps."""
    usual, own = screenshot.wine_command, {}

    def player(name):
        def command(env, program):
            line, env = usual(env, program)
            own[name] = f'{env["WINEPREFIX"]}-{name}'
            shutil.rmtree(own[name], ignore_errors=True)
            subprocess.run(['cp', '-r', env['WINEPREFIX'], own[name]], check=True)
            return line, dict(env, WINEPREFIX=own[name])
        screenshot.wine_command = command
        game = screenshot.Game((390, 844), 1.0, OUT / f'files-{name}', program=ROOT / 'build/pc/windows/agon.exe', wine=True)
        atexit.register(lambda: (game.over() or game.close(), shutil.rmtree(own[name], ignore_errors=True)))
        return Side(name, game)
    ana = player('ana')
    ana.wait(lambda: ana.has('Start'), 'the start page', 180)
    ben = player('ben')
    for p in ana, ben:
        p.begin()
        p.back()
        p.tap('Settings')
        p.tap('Playing together')
        p.types('Your name', p.name)
    visit(ana, ben)
    codes = ana.game.close(), ben.game.close()
    assert codes == (0, 0), codes
    print('two windows of the Windows program: exit code 0 twice')


if __name__ == '__main__':
    what = sys.argv[1] if len(sys.argv) > 1 else ''
    if what not in ('phone', 'pair', 'windows') or (what == 'phone' and len(sys.argv) != 3):
        sys.exit(__doc__)
    OUT.mkdir(parents=True, exist_ok=True)
    for old in OUT.glob('files-*'):
        shutil.rmtree(old)
    on_phone(sys.argv[2]) if what == 'phone' else pair() if what == 'pair' else windows()
    print(f'{time.time() - begun:.0f} s. Now look at the pictures in {OUT.relative_to(ROOT)}')
