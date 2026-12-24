#!/usr/bin/env python3
"""Real processes play together over a real network (WS8), not over the loopback address. Every device gets a network of its own in the kernel of this
computer: its own address, its own cable, and a switch in the middle. A cable can be pulled out: then the system says so, addresses are gone, packets are
refused. A line can be slow: the kernel holds the packets back and drops what does not fit. Needs Linux with `ip`, `tc` and `unshare`, no rights of an
administrator. What it cannot show: radio, routers of other people, phones.

  lan.py            all of the five below, at the same time; 95 s
  lan.py guests     Ana: a good line. Ben: his cable is out for 5 s. Cleo: a slow line, 256 kbit/s. Dan leaves and comes back. Eva is killed (kill -9) and starts
                    again. Finn's cable is out for 5 s, and he comes back with another address
  lan.py gone       Gil's cable stays out: his game must say so after 3 s and give up after a minute. Then he plugs it in and joins anew
  lan.py host       the host's cable is out for 8 s, nobody may go on without the owner: everybody waits, and goes on in the same world
  lan.py heir       the host's cable stays out, others may go on: the next host leads, found at its real address
  lan.py radio      lines like radio, which this computer does not have: Ben's phone saves power, Cleo is far from the router, Dan's line is gone for 1.5 s every 8 s
  --built           takes the program of the last run as it is

Columns: rest, the longest time in which the world stood still; own deed, from a command to what it does in the own world, in the middle and for 19 of 20
(the preview hides it); lost, of the packets that this guest sent. Every process writes down the state of its world after every tick, and they are compared as in tools/nettest.py. Exit code 0: everything is right."""
import json
import os
import re
import shutil
import subprocess
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / 'tools'), str(ROOT / 'scripts')]
import nettest
import test as runner

SECONDS = {'guests': 50, 'host': 50, 'heir': 50, 'gone': 84, 'radio': 50}
#        what the kernel does with every packet that leaves the device, and with every one that comes to it
LINES = {'good': 'delay 2ms 1ms', 'wi-fi': 'delay 4ms 3ms loss 1%', 'slow': 'delay 40ms 10ms rate 256kbit limit 60', 'mobile': 'delay 35ms 12ms loss 2%',
         # What radio does to phones. The numbers are assumptions, nobody has measured them with Agon yet:
         'sleepy': 'delay 3ms 2ms slot 60ms 110ms',            # a phone that saves power listens only now and then, and gets everything in one go
         'edge': 'delay 6ms 5ms loss gemodel 3% 25% 70% 1%',    # far from the router: losses come in bursts, about one packet in twelve
         # The Wi-Fi of a home, for windows.py --wifi: `home` on a quiet evening, `busy` with somebody else's film on the same router. Assumed, too:
         'home': 'delay 5ms 4ms loss 0.5% rate 30mbit', 'busy': 'delay 20ms 15ms loss 2% rate 3mbit',
         'gap': 'loss 100%'}                                   # looks for another router, or somebody runs the microwave
RUNS = {
    'guests': [('Ana', 'good'), ('Ben', 'wi-fi'), ('Cleo', 'slow'), ('Dan', 'wi-fi'), ('Eva', 'good'), ('Finn', 'mobile')],
    'gone': [('Ana', 'good'), ('Gil', 'good')],
    'host': [('Ana', 'good'), ('Ben', 'mobile'), ('Cleo', 'slow')],
    'heir': [('Ana', 'good'), ('Ben', 'mobile'), ('Cleo', 'wi-fi')],
    'radio': [('Ana', 'wi-fi'), ('Ben', 'sleepy'), ('Cleo', 'edge'), ('Dan', 'wi-fi')],
}


def sh(command, good=True):
    run = subprocess.run(command.split(), capture_output=True, text=True)
    if good and run.returncode:
        raise SystemExit(f'{command}: {run.stdout}{run.stderr}')
    return run.stdout


def switch():
    """The place where all cables end. Only inside of `unshare -Urnm`, where the network is our own."""
    sh('mount -t tmpfs none /run')
    Path('/run/netns').mkdir()
    sh('ip link set lo up')
    sh('ip link add switch type bridge')
    sh('ip link set switch up')


class Device:
    def __init__(self, name, number, line):
        self.name, self.line, self.address = name, line, f'10.7.0.{number}'
        sh(f'ip netns add {name}')
        sh(f'ip link add to{name} type veth peer name eth0 netns {name}')
        sh(f'ip link set to{name} master switch up')
        sh(f'ip -n {name} link set lo up')
        self.plug()
        self.becomes(line, True)

    def becomes(self, line, new=False):                      # another kind of line, at once. A new one: `change` would keep what is not named, for example the limit of a slow line
        self.line = line
        for before, port in (f'ip netns exec {self.name} ', 'eth0'), ('', f'to{self.name}'):
            if not new:
                sh(f'{before}tc qdisc del dev {port} root')
            sh(f'{before}tc qdisc add dev {port} root netem {LINES[line]}')

    def plug(self, address=None):
        self.address = address or self.address
        sh(f'ip link set to{self.name} up')
        sh(f'ip -n {self.name} link set eth0 up')
        sh(f'ip -n {self.name} addr add {self.address}/24 brd 10.7.0.255 dev eth0')

    def unplug(self):                                        # as with a real cable: no carrier, and the system takes the address away
        sh(f'ip link set to{self.name} down')
        sh(f'ip -n {self.name} addr flush dev eth0')

    def start(self, peer, box, part='', **options):
        run = box / self.name                                # own files and an own key, like another device
        run.mkdir(parents=True, exist_ok=True)
        settings = [f'name={self.name}', 'play=player', f'file={run / ("ticks" + part)}', *(f'{k}={v}' for k, v in options.items())]
        return subprocess.Popen(['ip', 'netns', 'exec', self.name, str(peer), *settings], cwd=run, env=runner.environment(run), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)


def said(process, seconds=60):
    """What a process wrote, its last line of numbers, and its exit code."""
    try:
        text = process.communicate(timeout=seconds)[0]
    except subprocess.TimeoutExpired:
        process.kill()
        text = process.communicate()[0] + '\nstopped: it did not end by itself'
    rows = [x for x in text.splitlines() if x.startswith('{')]
    return text, json.loads(rows[-1]) if rows else {}, process.returncode


def inside(which, peer, box):
    """In a network of our own, which is gone when this program ends."""
    seconds = SECONDS[which]
    switch()
    shutil.rmtree(box, ignore_errors=True)
    host = Device('Host', 1, 'good')
    guests = {name: Device(name, 11 + i, line) for i, (name, line) in enumerate(RUNS[which])}
    for x in guests.values():
        sh(f'ip netns exec {x.name} ping -c 1 -W 3 -q {host.address}', False)            # the first one waits until both know who has the address
    print('one packet to the host and back: ' + ', '.join(
        f'{x.name} {(re.search(r"= [\d.]+/([\d.]+)", sh(f"ip netns exec {x.name} ping -c 5 -i 0.1 -q {host.address}", False)) or [0, "?"])[1]} ms' for x in guests.values()), flush=True)
    first = host.start(peer, box, host=1, seconds=seconds + 1, seed=1, edits=600, **({'goes_on': 1} if which == 'heir' else {}))
    port = first.stdout.readline().split()
    if len(port) != 2 or port[0] != 'port':
        raise SystemExit('the host did not start: ' + ' '.join(port) + first.stdout.read())
    begun = time.monotonic()
    to = f'{host.address}:{port[1]}'
    wrong, done = [], {}

    def at(second):
        time.sleep(max(0.0, begun + second - time.monotonic()))

    def play(x, i, begins, part='', **options):
        at(begins)
        return x.start(peer, box, part, to=to, seconds=int(seconds - begins), seed=i + 2, **options)

    def life(x, i):                                          # what happens to this guest; each in a thread of its own
        name = x.name if which in ('guests', 'gone') else ''
        begins = 1 + i
        process = play(x, i, begins, **(dict(leave=12, back=17) if name == 'Dan' else {}))
        if name in ('Ben', 'Finn'):
            at(16)
            x.unplug()
            at(21)
            x.plug('10.7.0.77' if name == 'Finn' else None)
        if which == 'radio' and x.name == 'Dan':
            for k in range(5):
                at(10 + 8 * k)
                x.becomes('gap')
                at(11.5 + 8 * k)
                x.becomes('wi-fi')
        if name == 'Eva':
            at(18)
            process.kill()
            process.communicate()
            process = play(x, i + 20, 20, '-again')
        if name == 'Gil':
            at(8)
            x.unplug()
            out = time.time()
            text, r, code = said(process, seconds)
            after = time.time() - out
            news = [(int(line.split(' ')[1]) / 1000 - out, line.split(' ', 2)[2]) for line in text.splitlines() if line.startswith('news ')]
            print('Gil: his cable stays out. ' + ''.join(f'After {when:.1f} s he reads "{line}". ' for when, line in news if when > 0) + f'After {after:.1f} s it is over: "{r.get("problem", "")}"', flush=True)
            if code != 3 or not r.get('problem') or not 55 < after < 70:
                wrong.append(f'Gil was not told that it is over: code {code}, after {after:.1f} s, {text[-300:]}')
            if not any(2.5 < when < 5 and 'no network' in line for when, line in news):
                wrong.append(f'Gil did not hear that his line is silent: {news}')
            x.plug()
            process = play(x, i + 20, time.monotonic() - begun + 0.5, '-again')
        done[x.name] = said(process, seconds + 30)

    threads = [threading.Thread(target=life, args=(x, i)) for i, x in enumerate(guests.values())]
    for t in threads:
        t.start()
    if which in ('host', 'heir'):
        at(16)
        host.unplug()
        cut = time.time() * 1000
        if which == 'host':
            at(24)
            host.plug()
    for t in threads:
        t.join()
    host_text, h, code = said(first)
    if code != 0 and which != 'heir':
        wrong.append(f'the host ended with {code}: {host_text[-400:]}')

    right = {}
    if which != 'heir':
        right = {(age, tick): state for age, tick, state, _, _ in nettest.ticks(box / 'Host/ticks')}
    else:                                                    # until the cut the host counts, then whoever led
        for x in guests.values():
            for age, tick, state, _, _ in nettest.ticks(box / x.name / 'ticks'):
                right.setdefault((age, tick), state)
    last = max((tick for _, tick in right), default=0)
    print(f'{"guest":6}{"line":8}{"joined":>9}{"ticks":>7}{"equal":>7}{"checks":>7}{"rest":>8}{"own deed":>10}{"most":>6}{"lost":>6}{"worlds":>7}{"down":>12}{"up":>8}')
    for x in guests.values():
        text, r, code = done[x.name]
        mine = []
        for file in sorted((box / x.name).glob('ticks*')):
            mine += nettest.ticks(file)
        end = nettest.ticks(box / x.name / ('ticks-again' if (box / x.name / 'ticks-again').exists() else 'ticks'))
        equal = sum(right.get((age, tick)) == state for age, tick, state, _, _ in mine)
        alive = max(r.get('in_ms', 0) / 1000, 0.001)
        print(f'{x.name:6}{x.line:8}{r.get("join_ms", 0):6.0f} ms{len(mine):7}{equal:7}{r.get("compared", 0):7}{r.get("longest", 0) / 60:6.1f} s{r.get("delay", 0):7.0f} ms{r.get("delay95", 0):6.0f}{r.get("lost", 0) * 100 / max(r.get("sent", 0), 1):4.0f} %{r.get("worlds", 0):7}{r.get("down", 0) / alive / 1000:7.1f} KB/s{r.get("up", 0) / alive / 1000:8.1f}')
        if code != 0 or not r:
            wrong.append(f'{x.name} ended with {code}: {text[-400:]}')
        if equal != len(mine):
            wrong.append(f'{x.name}: {len(mine) - equal} of {len(mine)} ticks are not those of the host')
        if len(end) < 300 or last - end[-1][1] > 150:
            wrong.append(f'{x.name} did not follow to the end: {len(end)} ticks, the last is {end[-1][1] if end else 0} of {last}')
        if r.get('differed'):
            wrong.append(f'{x.name}: {r["differed"]} check values differ')
    if which == 'guests':
        if done['Dan'][1].get('joins') != 2:
            wrong.append(f'Dan joined {done["Dan"][1].get("joins")} times, not 2')
        for name in 'Ana', 'Ben', 'Dan', 'Eva':              # Dan comes while Cleo still reads the world over her slow line: that is no reason to wait
            if done[name][1].get('join_ms', 9999) > 1500:
                wrong.append(f'{name} has a good line and waited {done[name][1].get("join_ms")} ms at the door')
        for name in 'Ben', 'Finn':                           # a cable that was out for 5 s is no reason for the whole world again
            if done[name][1].get('worlds') != 1:
                wrong.append(f'{name} needed {done[name][1].get("worlds")} states of the world, not 1')
    if which == 'radio' and any(done[name][1].get('worlds') != 1 for name in done):
        wrong.append('somebody needed the world a second time')
    if which == 'heir':
        led = sorted((r['led_at'], name) for name, (_, r, _) in done.items() if r.get('led_at'))
        if len(led) != 1:
            wrong.append(f'one guest should have led: {led}')
        else:
            print(f'the cable of the host is out; {(led[0][0] - cut) / 1000:.1f} s later {led[0][1]} led at {guests[led[0][1]].address}')
    print('right' if not wrong else 'FAILED\n  ' + '\n  '.join(wrong))
    return 1 if wrong else 0


def main():
    args = [a for a in sys.argv[1:] if a != '--built']
    if any(a not in RUNS for a in args):
        sys.exit(__doc__)
    if sys.platform != 'linux' or subprocess.run(['unshare', '-Urnm', 'true'], capture_output=True).returncode or not shutil.which('tc'):
        print('needs Linux with networks of its own (unshare, ip, tc)')
        return
    peer, box = (runner.OUT / 'net-peer/test', runner.OUT / 'net-peer') if '--built' in sys.argv else nettest.build(False)
    begun = time.time()
    runs = {}
    for which in args or RUNS:
        inner = [sys.executable, str(Path(__file__).resolve()), '--inside', which, str(peer), str(box / f'lan-{which}')]
        runs[which] = subprocess.Popen(['unshare', '-Urnm', '--propagation', 'private', *inner], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    bad = 0
    for which, run in runs.items():
        text = run.communicate()[0]
        print(f'── {which}\n{text}', end='')
        bad += run.returncode != 0
    print(f'{len(runs) - bad} of {len(runs)} right, {time.time() - begun:.0f} s')
    sys.exit(1 if bad else 0)


if __name__ == '__main__':
    if len(sys.argv) == 5 and sys.argv[1] == '--inside':
        sys.exit(inside(sys.argv[2], Path(sys.argv[3]), Path(sys.argv[4])))
    main()
