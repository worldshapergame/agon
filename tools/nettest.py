#!/usr/bin/env python3
"""Real processes play together over a bad line. Owner: WS8. What travels: docs/MULTIPLAYER.md §15, docs/plans/ws8-packets-and-joining.md.

  nettest.py            one host and seven guests for 45 seconds: they join in the middle, leave and come back; one line breaks for five
                        seconds and comes back from another address
  nettest.py --short    one host and three guests, 25 seconds
  nettest.py --spoil    the control: one guest changes its own world by hand. It must be noticed and repaired
  nettest.py --wild     with any of these: everybody does anything at random, many times more than a player can
  nettest.py --fast     with any of these: compiled like the game that is given to players; without it, with every check of the debug mode

Each guest reaches the host through a line of its own (a small program in here) that delays, loses, doubles and mixes up its packets. Every
process writes down the state of its world after every tick; at the end the guests' are compared with the host's, tick by tick. That is
independent of the check values that the game itself sends. Exit code 0: everything is equal.
World and circuits are the small stand-ins of tests/session/toy until the real packages are there; session, net and the sockets are the game's.
"""
import heapq
import json
import random
import selectors
import shutil
import socket
import struct
import subprocess
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'scripts'))
import contracts
import fetch_toolchain
import program
import steps
import test as runner

PEER = ROOT / 'tests/net/peer.goose'
#        ms each way, spread, lost, doubled
LINES = {'cable': (1, 1, 0.0, 0.0), 'Wi-Fi': (3, 8, 0.01, 0.0), 'mobile': (35, 25, 0.02, 0.01), 'far': (90, 20, 0.01, 0.0), 'bad': (60, 80, 0.10, 0.05)}
SHORT = [   # name, line, begins, seconds of its own time when it leaves and comes back, when its line breaks
    dict(name='Ana', line='Wi-Fi', begins=1),
    dict(name='Ben', line='mobile', begins=4, broken=(12, 17)),
    dict(name='Cleo', line='bad', begins=7, leave=6, back=9),
]
LONG = SHORT + [
    dict(name='Dan', line='cable', begins=9),
    dict(name='Eva', line='far', begins=12, leave=10, back=14),
    dict(name='Finn', line='Wi-Fi', begins=15),
    dict(name='Gil', line='mobile', begins=22),
]


class Line:
    """Between one guest and the host. The guest sends to `port`; the host sees another address."""

    def __init__(self, name, kind, host, broken, seed):
        self.name, (self.takes, self.spread, self.loses, self.doubles), self.host, self.broken = name, LINES[kind], host, broken
        self.random = random.Random(seed)
        self.front = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        self.front.bind(('127.0.0.1', 0))
        self.port = self.front.getsockname()[1]
        self.back = self.new_back()
        self.guest = None
        self.under = []                                      # (when, number, to the host?, bytes)
        self.count = 0
        self.bytes = [0, 0]                                  # to the guest, to the host: as sent by them, with the heads of UDP and IP
        self.lost = 0
        self.moved = False

    def new_back(self):
        back = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        back.bind(('127.0.0.1', 0))
        back.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4 << 20)
        return back

    def take(self, to_host, data, now, broken):
        self.bytes[to_host] += len(data) + 28
        if broken or self.random.random() < self.loses:
            self.lost += 1
            return
        for _ in range(2 if self.random.random() < self.doubles else 1):
            self.count += 1
            heapq.heappush(self.under, (now + (self.takes + self.random.random() * self.spread) / 1000, self.count, to_host, data))


def carry(lines, over, begun):
    """All lines in one thread."""
    chooser = selectors.DefaultSelector()
    for line in lines:
        line.front.setblocking(False)
        line.back.setblocking(False)
        chooser.register(line.front, selectors.EVENT_READ, (line, True))
        chooser.register(line.back, selectors.EVENT_READ, (line, False))
    while not over.is_set():
        now = time.monotonic()
        next_one = min((line.under[0][0] for line in lines if line.under), default=now + 0.02)
        for key, _ in chooser.select(max(0.0, min(next_one - now, 0.02))):
            line, to_host = key.data
            for _ in range(200):
                try:
                    data, source = key.fileobj.recvfrom(2048)
                except (BlockingIOError, ConnectionError):
                    break
                now = time.monotonic()
                if to_host:
                    line.guest = source
                line.take(to_host, data, now, line.broken and line.broken[0] <= now - begun < line.broken[1])
        now = time.monotonic()
        for line in lines:
            if line.broken and not line.moved and now - begun >= line.broken[1]:       # back from another address
                chooser.unregister(line.back)
                line.back.close()
                line.back = line.new_back()
                line.back.setblocking(False)
                chooser.register(line.back, selectors.EVENT_READ, (line, False))
                line.moved = True
            while line.under and line.under[0][0] <= now:
                _, _, to_host, data = heapq.heappop(line.under)
                try:
                    if to_host:
                        line.back.sendto(data, ('127.0.0.1', line.host))
                    elif line.guest:
                        line.front.sendto(data, line.guest)
                except OSError:
                    pass


def build(fast):
    """The program of one device. Built again only when something changed."""
    box = runner.OUT / ('net-peer-fast' if fast else 'net-peer')
    box.mkdir(parents=True, exist_ok=True)
    with fetch_toolchain.heavy():
        contracts.tree()
        tools = runner.prepare()
        if not fast:
            return runner.compile_goose(PEER, box, tools), box
        command, libraries, archive = tools
        source, target = box / 'test.c', box / 'test'
        steps.run([fetch_toolchain.goose(), '--standalone', *program.RESERVE, '--color', 'never', '-o', source, contracts.TREE / PEER.relative_to(ROOT)], 'goose', cwd=contracts.TREE)
        steps.run([*command, *program.OPTIMISE, '-w', '-o', target, source, archive, libraries / 'libSDL3.so.0', libraries / 'libiconv.so.2', '-lm', '-lpthread', '-ldl', f'-Wl,-rpath,{libraries}'],
                  'compiling the C of the test')
        return target, box


def ticks(file):
    data = file.read_bytes() if file.exists() else b''
    return [struct.unpack_from('<IqQdI', data, at) for at in range(0, len(data) - 31, 32)]


def middle(values, part=0.5):
    values = sorted(values)
    return values[min(int(len(values) * part), len(values) - 1)] if values else 0.0


def main():
    args = sys.argv[1:]
    if any(a not in ('--short', '--spoil', '--wild', '--fast') for a in args):
        sys.exit(__doc__)
    guests = [dict(g) for g in (SHORT if '--short' in args or '--spoil' in args else LONG)]
    seconds = 25 if '--short' in args or '--spoil' in args else 45
    if '--spoil' in args:
        guests = [dict(name='Ana', line='Wi-Fi', begins=1), dict(name='Ben', line='mobile', begins=3, spoil=6)]
        seconds = 20
    how = 'wild' if '--wild' in args else 'player'
    try:
        peer, box = build('--fast' in args)
    except steps.Failed as problem:
        sys.exit(f'the test program could not be built\n{problem}')

    def start(name, options):
        run = box / name                                     # own files and an own key, like another device
        shutil.rmtree(run, ignore_errors=True)
        run.mkdir(parents=True)
        return subprocess.Popen([str(peer), f'name={name}', f'play={how}', f'file={run / "ticks"}', *(f'{k}={v}' for k, v in options.items())],
                                cwd=run, env=runner.environment(run), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    host = start('Host', dict(host=1, seconds=seconds + 1, seed=1, edits=600))
    first = host.stdout.readline().split()
    if len(first) != 2 or first[0] != 'port':
        sys.exit('the host did not start: ' + ' '.join(first) + host.stdout.read())
    begun = time.monotonic()
    lines = [Line(g['name'], g['line'], int(first[1]), g.get('broken'), i) for i, g in enumerate(guests)]
    over = threading.Event()
    carrier = threading.Thread(target=carry, args=(lines, over, begun))
    carrier.start()
    running = []
    for i, (guest, line) in enumerate(zip(guests, lines)):
        time.sleep(max(0.0, begun + guest['begins'] - time.monotonic()))
        options = {k: guest[k] for k in ('leave', 'back', 'spoil') if k in guest}
        running.append(start(guest['name'], dict(to=f'127.0.0.1:{line.port}', seconds=seconds - guest['begins'], seed=i + 2, **options)))
    said = []
    for one in [*running, host]:
        try:
            said.append((one.communicate(timeout=seconds + 40)[0], one.returncode))
        except subprocess.TimeoutExpired:
            one.kill()
            said.append((one.communicate()[0] + '\nstopped: it did not end by itself', 1))
    over.set()
    carrier.join()

    failed = []
    results = []
    for guest, (text, code) in zip([*guests, dict(name='Host')], said):
        rows = [x for x in text.splitlines() if x.startswith('{')]
        results.append(json.loads(rows[-1]) if rows else {})
        if code != 0 or not rows:
            failed.append(f'{guest["name"]} ended with {code}: {text[-600:]}')
    right = {(age, tick): (state, ms) for age, tick, state, ms, _ in ticks(box / 'Host/ticks')}
    h = results[-1]
    print(f'host: {h.get("ticks")} ticks in {seconds + 1} s, {h.get("late")} late frames; per frame: network {h.get("net_ms", 0):.3f} ms, worst {h.get("net_worst", 0):.2f}; ticks {h.get("run_ms", 0):.2f} ms, worst {h.get("run_worst", 0):.1f}')
    print(f'{"guest":6}{"line":8}{"joined":>9}{"ticks":>7}{"equal":>7}{"checks":>7}{"behind":>8}{"most":>7}{"own delay":>11}{"most":>7}{"stood":>7}{"down":>12}{"up":>8}{"network":>11}{"worst":>7}')
    down = 0
    for guest, line, r in zip(guests, lines, results):
        mine = ticks(box / guest['name'] / 'ticks')
        known = [(right.get((age, tick)), state, ms) for age, tick, state, ms, _ in mine]
        equal = sum(1 for k, state, _ in known if k and k[0] == state)
        unknown = sum(1 for k, _, _ in known if not k)
        wrong = [tick for (age, tick, state, _, _) in mine if (age, tick) in right and right[age, tick][0] != state]
        behind = [ms - k[1] for k, _, ms in known if k]
        alive = max(r.get('in_ms', 0) / 1000, 0.001)
        down += r.get('down', 0) / alive
        print(f'{guest["name"]:6}{guest["line"]:8}{r.get("join_ms", 0):6.0f} ms{len(mine):7}{equal:7}{r.get("compared", 0):7}{middle(behind):5.0f} ms{middle(behind, 0.95):7.0f}{r.get("delay", 0):8.0f} ms{r.get("delay95", 0):7.0f}{r.get("stood", 0):7}'
              f'{r.get("down", 0) / alive / 1000:7.1f} KB/s{r.get("up", 0) / alive / 1000:8.1f}{r.get("net_ms", 0):8.3f} ms{r.get("net_worst", 0):7.2f}')
        if unknown:
            failed.append(f'{guest["name"]} ran {unknown} ticks that the host does not have')
        if 'spoil' in guest:
            if not wrong or r.get('differed') != 1 or r.get('worlds', 0) < 2 or mine[-1][2] != right[mine[-1][0], mine[-1][1]][0]:
                failed.append(f'{guest["name"]} was spoiled: {len(wrong)} wrong ticks, noticed {r.get("differed")} times, {r.get("worlds")} worlds')
            else:
                print(f'      {guest["name"]} was spoiled by hand: {len(wrong)} wrong ticks from {wrong[0]} to {wrong[-1]}, then it had noticed and got the right state')
        else:
            if wrong:
                failed.append(f'{guest["name"]} differs in {len(wrong)} ticks, the first is {wrong[0]}')
            if r.get('differed'):
                failed.append(f'{guest["name"]}: {r["differed"]} check values differ')
        if len(mine) < 60 or h.get('last', 0) - (mine[-1][1] if mine else 0) > 150:
            failed.append(f'{guest["name"]} did not follow to the end: {len(mine)} ticks, the last is {mine[-1][1] if mine else 0} of {h.get("last")}')
    print('all equal' if not failed else 'FAILED\n  ' + '\n  '.join(failed))
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
