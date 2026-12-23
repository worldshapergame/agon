#!/usr/bin/env python3
"""Numbers from a real device: how fast, and what is left of it when the device is warm. Owner: WS1. docs/WORKSTREAMS.md §4 step 10.

  bench.py                  ten minutes on the phone on the cable (tools/phone.py)
  bench.py --minutes 3      shorter
  bench.py --pc             this computer instead, in a window without a monitor (Linux: software graphics)

It opens the page "Check this phone" and lets it run again and again. Each round gives one line: milliseconds for one tick of the
solver scene, gigabytes per second of memory, milliseconds for a picture, milliseconds of the graphics chip in each pass, and
the temperature of the battery. At the end it says what the last minutes were like against the first ones, and what the goal is.
All lines are kept in build/bench/<date>.csv, the last report as it is beside it.

Hold the phone upright. On the cable it is being charged and gets warm by that alone. For honest numbers: full battery, no case,
screen at half brightness, room temperature. Numbers of a virtual phone or of software graphics say nothing about real devices.
"""
import argparse
import datetime
import re
import statistics
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path[:0] = [str(ROOT / 'tools'), str(ROOT / 'scripts')]

GOALS = {'tick ms': (3.8, 'at most'), 'memory GB/s': (13.0, 'at least'), 'picture ms': (16.7, 'at most')}       # src/main/check.goose, docs/PLAN.md §5


def read(report):
    """The numbers of one report, as {name: number}."""
    found = {}
    for name, line in (('tick ms', r'^Full speed: ([\d.]+) ms'), ('memory GB/s', r'^Memory: ([\d.]+) GB'), ('picture ms', r'^Pictures: ([\d.]+) ms')):
        m = re.search(line, report, re.M)
        if m:
            found[name] = float(m[1])
    seconds = re.search(r'^Full speed, milliseconds per tick in each second:((?: [\d.]+)+)$', report, re.M)
    if seconds:
        found['tick ms, first second'] = float(seconds[1].split()[0])
    passes = re.search(r'^Milliseconds of the chip in one picture:((?: \w+ [\d.]+)+)$', report, re.M)
    if passes:
        words = passes[1].split()
        found |= {f'pass {name} ms': float(ms) for name, ms in zip(words[::2], words[1::2])}
    return found


def summary(rounds):
    """The first rounds against the last ones, as lines."""
    part = max(len(rounds) // 5, 1)
    out = []
    for name, (goal, how) in GOALS.items():
        first, last = ([r[name] for r in some if name in r] for some in (rounds[:part], rounds[-part:]))
        if not first or not last:
            continue
        cold, warm = statistics.median(first), statistics.median(last)
        fine = warm <= goal * 1.05 if how == 'at most' else warm >= goal * 0.95
        slower = (warm / cold - 1) * (1 if how == 'at most' else -1) if cold else 0
        out.append(f'{name:12} at first {cold:7.1f}   in the end {warm:7.1f}   {abs(slower):4.0%} {"slower" if slower > 0.005 else "faster" if slower < -0.005 else "the same"}   goal {how} {goal}: {"reached" if fine else "NOT reached"}')
    warmth = [r['battery °C'] for r in rounds if 'battery °C' in r]
    if warmth:
        out.append(f'battery      at first {warmth[0]:7.1f}   in the end {warmth[-1]:7.1f}   °C')
    return out


def play(player, seconds, warmth):
    """Runs the page until the time is over. Returns the rounds and the last report."""
    rounds, begun, text = [], time.time(), ''
    title = 'Check this computer' if warmth is None else 'Check this phone'
    if title not in player.buttons():                    # it stands on the start screen only until it was done once
        player.find('Worlds', 30)
        for name in ('Continue', 'Start'):
            if name in player.buttons():
                player.tap(name)
                break
        time.sleep(1)
        player.key('Escape' if warmth is None else 'BACK')
        player.tap('About')
    place = player.find(title)                           # the log says where; then only what the check says counts
    player.lines.clear()
    player.tap(*place)
    while True:
        player.wait('the check is done', 200)
        text = re.sub(r'^(?:[IWE] |agon: )', '', '\n'.join(player.lines), flags=re.M)
        row = {'minute': round((time.time() - begun) / 60, 2)} | read(text)
        if warmth:
            row['battery °C'] = warmth()
        rounds.append(row)
        print('  '.join(f'{name} {value:g}' for name, value in row.items()), flush=True)
        if time.time() - begun > seconds:
            return rounds, text
        time.sleep(0.7)
        player.lines.clear()
        again(player)


def again(player):
    """The page says no places. "Again" is the right one of the two buttons at the bottom, whatever the system keeps free there."""
    width, height, _ = player.shot()
    player.tap(width / player.scale * 0.75, height / player.scale - 62)
    player.wait('the check begins', 10)


def main():
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument('--minutes', type=float, default=10)
    options.add_argument('--pc', action='store_true')
    asked = options.parse_args()
    if asked.pc:
        import screenshot
        with screenshot.Game((450, 900), 1.0) as game:
            game.find('Start', 30)
            rounds, report = play(game, asked.minutes * 60, None)
    else:
        import phone
        with phone.Phone() as device:
            device.find('Worlds', 40)
            rounds, report = play(device, asked.minutes * 60, lambda: int(re.search(r'temperature: (\d+)', device.device.shell('dumpsys battery'))[1]) / 10)
    folder = ROOT / 'build/bench'
    folder.mkdir(parents=True, exist_ok=True)
    name = datetime.datetime.now().strftime('%Y-%m-%d-%H%M')
    columns = list(dict.fromkeys(key for r in rounds for key in r))
    (folder / f'{name}.csv').write_text('\n'.join([','.join(f'"{c}"' if ',' in c else c for c in columns), *(','.join(str(r.get(c, '')) for c in columns) for r in rounds)]) + '\n', encoding='utf-8')
    (folder / f'{name}.txt').write_text(report, encoding='utf-8')
    print(f'\n{len(rounds)} rounds, kept in {(folder / name).relative_to(ROOT)}.csv')
    print('\n'.join(summary(rounds)))


if __name__ == '__main__':
    main()
