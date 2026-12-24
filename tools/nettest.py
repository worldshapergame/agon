#!/usr/bin/env python3
"""Real processes play together over a bad line. Owner: WS8. What travels: docs/MULTIPLAYER.md §15, docs/plans/ws8-packets-and-joining.md.

  nettest.py            one host and seven guests for 45 seconds: they join in the middle, leave and come back; one line breaks for five
                        seconds and comes back from another address
  nettest.py --short    one host and three guests, 25 seconds
  nettest.py --spoil    the control: one guest changes its own world by hand. It must be noticed and repaired
  nettest.py --away     the host's process is killed after twelve seconds (kill -9). One of the three guests must go on with the same world. Then
                        the host's device comes back, is player 0 again and takes its world back
  nettest.py --alone    twice one host and one guest without a line between them. One host is killed: its guest must go on after five seconds, and not after
                        a minute, because the host's device says that nobody listens there any more. The other host only stands still: its guest must wait
  nettest.py --pieces   everybody places a saved piece that only this device has, while they play; one line breaks in the middle of it
  nettest.py --wild     with any of these: everybody does anything at random, many times more than a player can
  nettest.py --fast     with any of these: compiled like the game that is given to players; without it, with every check of the debug mode

Each device has a line of its own to all the others (a small program in here) that delays, loses, doubles and mixes up its packets. Every
process writes down the state of its world after every tick; at the end the guests' are compared with the host's, tick by tick. That is
independent of the check values that the game itself sends. Exit code 0: everything is equal.
World and circuits are the small stand-ins of tests/session/toy until the real packages are there; session, net and the sockets are the game's.
"""
import heapq
import json
import random
import selectors
import shutil
import signal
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
PIECE = 100000                                               # bytes of a saved piece
#        ms each way, spread, lost, doubled
LINES = {'none': (0, 0, 0.0, 0.0), 'cable': (1, 1, 0.0, 0.0), 'Wi-Fi': (3, 8, 0.01, 0.0), 'mobile': (35, 25, 0.02, 0.01), 'far': (90, 20, 0.01, 0.0), 'bad': (60, 80, 0.10, 0.05)}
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
    """One device and its line to all others, like a router at home. Everybody sees the device at the address of `door`, and what they send there
    arrives here; the device itself only knows its own socket, `own`."""

    def __init__(self, name, kind, broken=None, seed=0, own=None):
        self.name, (self.takes, self.spread, self.loses, self.doubles), self.broken, self.own = name, LINES[kind], broken, own
        self.random = random.Random(seed)
        self.door = self.new_door()
        self.moved = False
        self.spoke = 0.0

    def new_door(self):
        door = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        door.bind(('127.0.0.1', 0))
        door.setblocking(False)
        door.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4 << 20)
        return door

    def port(self):
        return self.door.getsockname()[1]


def carry(lines, over, begun):
    """The world between the devices, in one thread. A new device's socket is not known before it speaks: it is the one that was started last. A
    device that left and comes back has a new socket, too: it is the one that has been silent longest."""
    chooser = selectors.DefaultSelector()
    known = set()
    under = []                                               # (when, number, from, to, bytes)
    count = 0
    while not over.is_set():
        for line in list(lines):
            if line not in known:
                known.add(line)
                chooser.register(line.door, selectors.EVENT_READ, line)
        now = time.monotonic()
        for key, _ in chooser.select(max(0.0, min(under[0][0] - now if under else 0.02, 0.02))):
            to = key.data
            for _ in range(200):
                try:
                    data, source = key.fileobj.recvfrom(2048)
                except (BlockingIOError, ConnectionError):
                    break
                now = time.monotonic()
                one = next((x for x in lines if x.own == source), None)
                if one is None:
                    one = next((x for x in reversed(lines) if x.own is None), None) or min(lines, key=lambda x: x.spoke)
                    one.own = source
                one.spoke = now
                way = [one, to]
                if any(x.broken and x.broken[0] <= now - begun < x.broken[1] or x.random.random() < x.loses for x in way):
                    continue
                for _ in range(2 if any(x.random.random() < x.doubles for x in way) else 1):
                    count += 1
                    heapq.heappush(under, (now + sum(x.takes + x.random.random() * x.spread for x in way) / 1000, count, one, to, data))
        now = time.monotonic()
        for line in list(lines):
            if line.broken and not line.moved and now - begun >= line.broken[1]:       # back from another address
                chooser.unregister(line.door)
                line.door.close()
                line.door = line.new_door()
                chooser.register(line.door, selectors.EVENT_READ, line)
                line.moved = True
        while under and under[0][0] <= now:
            _, _, one, to, data = heapq.heappop(under)
            if to.own:
                try:
                    one.door.sendto(data, to.own)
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


def alone(fast):
    peer, box = build(fast)
    box = box / 'run--alone'
    shutil.rmtree(box, ignore_errors=True)

    def start(pair, name, **options):
        run = box / pair / name
        run.mkdir(parents=True)
        return subprocess.Popen([str(peer), f'name={name}', 'play=player', f'file={run / "ticks"}', *(f'{k}={v}' for k, v in options.items())],
                                cwd=run, env=runner.environment(run), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    pairs = {}
    for pair in 'killed', 'stopped':
        host = start(pair, 'Host', host=1, seconds=32, seed=1, edits=100, goes_on=1)
        port = int(host.stdout.readline().split()[1])
        pairs[pair] = host, start(pair, 'Ana', to=f'127.0.0.1:{port}', seconds=30, seed=2)
    time.sleep(8)
    killed = time.time() * 1000
    pairs['killed'][0].kill()
    pairs['stopped'][0].send_signal(signal.SIGSTOP)              # its program is still there, it only does nothing: nobody may take its world
    time.sleep(12)
    pairs['stopped'][0].send_signal(signal.SIGCONT)
    good = True
    for pair, (host, guest) in pairs.items():
        text = guest.communicate(timeout=60)[0]
        host.communicate(timeout=60)
        rows = [json.loads(x) for x in text.splitlines() if x.startswith('{')]
        if not rows or guest.returncode != 0:
            print(f'FAILED: the guest of the {pair} host ended with {guest.returncode}: {text[-600:]}')
            return 1
        r = rows[-1]
        if pair == 'killed':
            after = (r['led_at'] - killed) / 1000 if r['led_at'] else -1.0
            print(f'the host was killed; its only guest led after {after:.1f} s, and had run {r["ticks"]} ticks when it ended')
            good = good and 4.5 < after < 8.0 and r['leads'] == 1
        else:
            right = {(age, tick): state for age, tick, state, _, _ in ticks(box / pair / 'Host/ticks')}
            own = [(right.get((age, tick)), state) for age, tick, state, _, _ in ticks(box / pair / 'Ana/ticks')]
            same = sum(a == b for a, b in own if a is not None)
            compared = sum(a is not None for a, _ in own)
            print(f'the host stood still for 12 s; its only guest {"took the world, which is wrong" if r["led_at"] else "waited"}, and then {same} of {compared} ticks were equal')
            good = good and not r['led_at'] and same == compared and compared > 900
    print('right' if good else 'FAILED')
    return 0 if good else 1


def main():
    args = sys.argv[1:]
    if any(a not in ('--short', '--spoil', '--away', '--alone', '--pieces', '--wild', '--fast') for a in args):
        sys.exit(__doc__)
    guests = [dict(g) for g in (SHORT if '--short' in args or '--spoil' in args else LONG)]
    seconds = 25 if '--short' in args or '--spoil' in args else 45
    if '--spoil' in args:
        guests = [dict(name='Ana', line='Wi-Fi', begins=1), dict(name='Ben', line='mobile', begins=3, spoil=6)]
        seconds = 20
    pieces = '--pieces' in args
    if pieces:                                               # Ben's line breaks a second after he has placed his
        guests = [dict(name='Ana', line='Wi-Fi', begins=1, piece_at=5), dict(name='Ben', line='mobile', begins=3, piece_at=8, broken=(12, 17)), dict(name='Cleo', line='bad', begins=5, piece_at=5)]
        seconds = 40
    away = '--away' in args
    if away:                                                 # the last one is the host's own device, when it comes back
        guests = [dict(name='Ana', line='Wi-Fi', begins=1), dict(name='Ben', line='mobile', begins=3), dict(name='Cleo', line='bad', begins=5), dict(name='Host', line='Wi-Fi', begins=24)]
        seconds = 36
    if '--alone' in args:
        sys.exit(alone('--fast' in args))
    how = 'wild' if '--wild' in args else 'player'
    try:
        peer, box = build('--fast' in args)
    except steps.Failed as problem:
        sys.exit(f'the test program could not be built\n{problem}')

    box = box / ('run' + ''.join(sorted(args)))              # a folder for each mode, so that several may run at the same time

    def start(name, options):
        run = box / name                                     # own files and an own key, like another device
        if not options.pop('again', 0):
            shutil.rmtree(run, ignore_errors=True)
            run.mkdir(parents=True)
        return subprocess.Popen([str(peer), f'name={name}', f'play={how}', f'file={run / "ticks"}', *(f'{k}={v}' for k, v in options.items())],
                                cwd=run, env=runner.environment(run), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    host = start('Host', dict(host=1, seconds=seconds + 1, seed=1, edits=600, **(dict(goes_on=1) if away else dict(piece=PIECE, piece_at=20) if pieces else {})))
    first = host.stdout.readline().split()
    if len(first) != 2 or first[0] != 'port':
        sys.exit('the host did not start: ' + ' '.join(first) + host.stdout.read())
    begun = time.monotonic()
    lines = [Line('Host', 'none', own=('127.0.0.1', int(first[1])))]
    over = threading.Event()
    carrier = threading.Thread(target=carry, args=(lines, over, begun))
    carrier.start()
    running = []
    killed = 0.0
    for i, guest in enumerate(guests):
        options = {k: guest[k] for k in ('leave', 'back', 'spoil', 'piece_at') if k in guest}
        if pieces:
            options['piece'] = PIECE
        if away:
            options['gives'] = 1
        if guest['name'] == 'Host':
            time.sleep(max(0.0, begun + 12 - time.monotonic()))
            host.kill()                                      # as if somebody had pulled the plug: no goodbye, nothing is written down
            killed = time.time() * 1000
            host.communicate()
            options['again'] = 1
        time.sleep(max(0.0, begun + guest['begins'] - time.monotonic()))
        to = lines[1 if guest['name'] == 'Host' else 0]      # the host's own device comes back to Ana, who should lead by then
        lines.append(Line(guest['name'], guest['line'], guest.get('broken'), i))
        running.append(start(guest['name'], dict(to=f'127.0.0.1:{to.port()}', seconds=seconds - guest['begins'], seed=i + 2, **options)))
    said = []
    for one in running if away else [*running, host]:
        try:
            said.append((one.communicate(timeout=seconds + 40)[0], one.returncode))
        except subprocess.TimeoutExpired:
            one.kill()
            said.append((one.communicate()[0] + '\nstopped: it did not end by itself', 1))
    over.set()
    carrier.join()

    failed = []
    results = []
    for guest, (text, code) in zip(guests if away else [*guests, dict(name='Host')], said):
        rows = [x for x in text.splitlines() if x.startswith('{')]
        results.append(json.loads(rows[-1]) if rows else {})
        if code != 0 or not rows:
            failed.append(f'{guest["name"]} ended with {code}: {text[-600:]}')
    (box / 'results.json').write_text(json.dumps(results, indent=1))         # everything each device said about itself, for looking closer
    right = {(age, tick): (state, ms) for age, tick, state, ms, _ in ticks(box / 'Host/ticks')}
    h = results[-1]
    if away:                                                 # the killed host has written nothing down: the guests are compared with each other
        for guest in guests:
            for age, tick, state, ms, _ in ticks(box / guest['name'] / 'ticks'):
                right.setdefault((age, tick), (state, ms))
    print(f'host: open after {h.get("start_ms", 0):.0f} ms, {h.get("ticks")} ticks in {seconds + 1} s, {h.get("late")} late frames; per frame: network {h.get("net_ms", 0):.3f} ms, worst {h.get("net_worst", 0):.2f}; ticks {h.get("run_ms", 0):.2f} ms, worst {h.get("run_worst", 0):.1f}')
    print(f'{"guest":6}{"line":8}{"joined":>9}{"ticks":>7}{"equal":>7}{"checks":>7}{"behind":>8}{"most":>7}{"own delay":>11}{"most":>7}{"stood":>7}{"down":>12}{"up":>8}{"network":>11}{"worst":>7}')
    down = 0
    for guest, r in zip(guests, results):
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
    if away:
        first = [(r['led_at'], g['name']) for g, r in zip(guests, results) if r.get('led_at') and g['name'] != 'Host']
        if len(first) != 1 or first[0][1] != 'Ana':
            failed.append(f'one guest should have led after the host, and it should be Ana: {first}')
        else:
            print(f'the host was killed; {(first[0][0] - killed) / 1000:.1f} s later {first[0][1]} led. The longest rest without a new tick: ' + ', '.join(f'{g["name"]} {r.get("longest", 0) / 60:.1f} s' for g, r in zip(guests[1:3], results[1:3])))
        for g, r in zip(guests, results):
            if r.get('worlds') != 1:
                failed.append(f'{g["name"]} needed {r.get("worlds")} states of the world, not 1')
            if r.get('leads') != (g['name'] == 'Host'):
                failed.append(f'{g["name"]} {"leads" if r.get("leads") else "does not lead"} at the end')
        if h.get('slot') != 0:
            failed.append(f'the host came back as player {h.get("slot")}, not 0')
    if pieces:
        print(f'pieces of {PIECE // 1000} KB, from the tap until it stands in the own world: ' + ', '.join(f'{r.get("name")} {r.get("piece_ms", -1) / 1000:.1f} s' for r in results))
        for r in results:
            if r.get('files') != len(results) or r.get('piece_ms', -1) < 0:
                failed.append(f'{r.get("name")} has {r.get("files")} of {len(results)} files, its own took {r.get("piece_ms")} ms')
    print('all equal' if not failed else 'FAILED\n  ' + '\n  '.join(failed))
    sys.exit(1 if failed else 0)


if __name__ == '__main__':
    main()
