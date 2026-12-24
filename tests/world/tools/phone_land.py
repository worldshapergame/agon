#!/usr/bin/env python3
"""tests/world/tools/phone_land.py (WS3): how long does a player on a phone wait for the land after "Start"?

  phone_land.py FILE.apk FOLDER [--tries 3] [--wait 180] [--stand 0] [--keep] [--empty]

Installs the APK on the phone of tools/phone.py (it has to be on already) and then does the same thing a few times: a first start
with nothing saved (--keep: the game keeps its files; --empty: the virtual phone's graphics driver
forgets its shaders as well), a tap on "Start" after the page stood for some seconds (--stand), and then
pictures of the screen, one after the other, until --wait seconds are over or the land has been there for a while. Each line of the log carries the time of the phone, so
the seconds are the phone's own. FOLDER gets the whole log of each try and the pictures. Look at the pictures yourself: the script only
says how many colours one has, and how much of it is black."""
import argparse
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path[:0] = [str(ROOT / 'tools'), str(ROOT / 'scripts')]
import phone
import screenshot

a = argparse.ArgumentParser()
a.add_argument('apk'), a.add_argument('folder', type=Path)
a.add_argument('--tries', type=int, default=3), a.add_argument('--wait', type=float, default=180), a.add_argument('--stand', type=float, default=0)
a.add_argument('--keep', action='store_true'), a.add_argument('--first', type=int, default=1), a.add_argument('--empty', action='store_true')
a = a.parse_args()
a.folder.mkdir(parents=True, exist_ok=True)
p = phone.Phone(install=False, start=False)
print('installed:', p.device.adb('install', '-r', a.apk).strip().split('\n')[-1], '| Android', p.device.shell('getprop ro.build.version.release').strip(),
      p.device.shell('getprop ro.product.cpu.abilist').strip(), flush=True)


def clock():
    return float(p.device.shell('date +%s.%N').strip())


def look(file):
    w, h, rgb = p.shot()
    file.write_bytes(screenshot.png(w, h, rgb))
    seen = [rgb[i:i + 3] for y in range(h // 5, h * 4 // 5, 16) for i in range((y * w + 8) * 3, (y * w + w) * 3, 48)]     # the middle, without the bars at the edges
    return f'{len(set(seen)):5d} colours, {sum(max(s) < 6 for s in seen) * 100 // len(seen):3d} % black'


for n in range(a.first, a.first + a.tries):
    p.stop()
    if not a.keep:
        p.device.shell(f'pm clear {phone.APP}')
    if a.empty and phone.state():
        for old in (phone.HOME / 'home/.cache/mesa_shader_cache').glob('??'):
            shutil.rmtree(old, ignore_errors=True)
    p.device.adb('logcat', '-b', 'all', '-c', check=False)
    log = a.folder / f'try{n}.log'
    whole = subprocess.Popen([*p.device.command, 'logcat', '-b', 'main,system,crash', '-v', 'epoch'], env=p.device.env, stdout=open(log, 'w'), stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL)
    began = clock()
    p.start()
    place = p.find('Start', 240)
    page = clock()
    time.sleep(a.stand)
    tap = clock()
    p.tap(*place)
    print(f'try {n}: buttons after {page - began:.1f} s; tapped "Start" {tap - page:.1f} s later', flush=True)
    land, k = None, 0
    while clock() - tap < a.wait:
        before = clock() - tap
        file = a.folder / f'try{n}-{k:02d}.png'
        try:
            said = look(file)
        except Exception as e:                     # the phone does not answer: that is a finding, too
            said = f'no picture of the screen: {str(e)[:120]}'
        print(f'   {before:6.1f} to {clock() - tap:6.1f} s after the tap: {said}  {file.name}{"" if p.running() else "   THE GAME IS NOT RUNNING"}', flush=True)
        k += 1
        if land is None and any('land: picture 2 ' in line for line in p.lines):       # the first one is done when the second begins
            land = time.time()
        if land and time.time() - land > 15 or not p.running():
            break
        time.sleep(1)
    whole.terminate()
    whole.wait()
    for line in log.read_text(errors='replace').split('\n'):
        m = re.match(r'\s*(\d+\.\d+)\s+\d+\s+\d+ ([VDIWEF]) (\S+?)\s*: (.*)', line)
        if m and (m[3] == 'agon' and '\t' not in m[4] and not m[4].endswith('buttons:') or m[2] in 'EF' and re.search('agon|vulkan|DEBUG|AndroidRuntime|lowmemory', m[3] + m[4])) :
            print(f'   {float(m[1]) - tap:7.1f} s {m[2]} {m[3]}: {m[4][:200]}', flush=True)
    print(f'try {n}: still running: {p.running()}; how it ended before: {p.ends()[:1]}', flush=True)
p.stop()
