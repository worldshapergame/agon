"""phonebench.py file.apk [rounds] (WS1): what a player waits for on the running virtual phone: a first start (nothing kept from before) and a second one, each until the start page
stands and moves, the pictures of the start page and in the world, memory. Times come from the phone's own log."""
import re, sys, time
from pathlib import Path
R = Path(__file__).resolve().parents[2] if 'tools' in __file__ else Path('/workspace/chats/90148461568de874739c2f9f'); sys.path[:0] = [str(R / 'tools'), str(R / 'scripts')]
import phone
p = phone.Phone(install=False, start=False)
d = p.device
p.stop(); d.adb('uninstall', phone.APP, check=False); d.adb('install', str(Path(sys.argv[1]).resolve()))          # Android takes no older version over a newer one


def seconds(line):
    h, m, s = re.search(r' (\d\d):(\d\d):(\d\d\.\d+) ', line).groups()
    return int(h) * 3600 + int(m) * 60 + float(s)


def log():
    lines = [l for l in d.shell('logcat -d -v threadtime -s agon', check=False).splitlines() if ' agon' in l]
    return lines[max((k for k, l in enumerate(lines) if ' window ' in l), default=len(lines)):]              # only what the start from just now says


def begin(clear):
    p.stop()
    if clear: d.shell(f'pm clear {phone.APP}')
    d.shell('logcat -c', check=False)
    d.shell(f'am start -W -n {phone.APP}/.AgonActivity')


def speeds(lines):
    return [tuple(map(float, re.search(r'(\d+) pictures in ([\d.]+) s, half ([\d.]+), 99 of 100 ([\d.]+), longest ([\d.]+)', l).groups())) for l in lines if 'speed of the pages' in l]


for k in range(int(sys.argv[2]) if len(sys.argv) > 2 else 1):
    for clear in (True, False):
        begin(clear)
        end = time.time() + 90
        while time.time() < end and len(speeds(lines := log())) < 3: time.sleep(1)
        born = seconds(lines[0])
        page = next((seconds(l) - born for l in lines if 'buttons:' in l), -1)
        alive = next((seconds(l) - born - 5 for l in lines if 'speed of the pages' in l), -1)         # it is told after five seconds of pictures
        waits = [(int(a), b) for l in lines for a, b in re.findall(r'waited (\d+) ms for the shader (\S+)', l)]
        s = speeds(lines)
        memory = re.search(r'TOTAL(?: PSS)?:?\s+(\d+)', d.shell(f'dumpsys meminfo {phone.APP}', check=False))
        print(f'{"first" if clear else "second"} start: page after {page:.1f} s, moves after {alive:.1f} s, waited for shaders {sum(a for a, _ in waits)} ms {[w for w in waits if w[0] > 300]}; '
              f'half a picture {[x[2] for x in s]} longest {[x[4] for x in s]} ms; memory {int(memory[1]) // 1024 if memory else "?"} MB', flush=True)
p.stop()
