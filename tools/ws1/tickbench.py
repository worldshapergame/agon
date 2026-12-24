"""tickbench.py rounds file.apk [file.apk ...] (WS1): the tick of several APKs on the running virtual phone, one after the other and again from the front (A B A B), so that a busy minute hits all of them.
Each round is a whole 'Check this phone'. Prints the numbers of every round, and at the end the middle one for each APK."""
import re, sys, time, statistics
from pathlib import Path
R = Path(__file__).resolve().parents[2] if 'tools' in __file__ else Path('/workspace/chats/90148461568de874739c2f9f'); sys.path[:0] = [str(R / 'tools'), str(R / 'scripts')]
import phone
p = phone.Phone(install=False, start=False); d = p.device; T = time.time(); seen = {}
for k in range(int(sys.argv[1])):
    for apk in sys.argv[2:]:
        p.stop(); d.adb('uninstall', phone.APP, check=False); d.adb('install', str(Path(apk).resolve())); p.start(); p.find('Start', 60); time.sleep(4)
        p.tap('Check this phone'); p.wait('the check is done', 150)
        text = '\n'.join(p.lines); name = Path(apk).stem
        time.sleep(0.7); w, h, rgb = p.shot(); Path(f'/tmp/ws1/new-check-{name}.png').write_bytes(phone.screenshot.png(w, h, rgb))
        seconds = [float(x) for x in re.findall(r'milliseconds per tick in each second: ([\d. ]+)', text)[-1].split()]
        ways = re.findall(r'Ways to calculate it, milliseconds per tick: ([^;]+)', text)[-1]
        picture = re.findall(r'shortest ([\d.]+), half ([\d.]+), 99 of 100 ([\d.]+), longest ([\d.]+)', text)[-1]
        sums = len(re.findall(r': [0-9a-f]{16} ok', text)); page = re.findall(r'The pages before this check: .*?half ([\d.]+)', text)
        parts = re.findall(r'Milliseconds of the chip in one picture: (.*)', text)[-1]; print('     ', parts, flush=True)
        seen.setdefault(name, []).append((statistics.median(seconds), float(picture[1]), min(seconds)))
        print(f'{time.time()-T:5.0f} s {name}: tick {seconds}, ways {ways}, picture half {picture[1]} longest {picture[3]}, start page half {page}, {sums} sums ok', flush=True)
p.stop()
for name, v in seen.items(): print(f'{name}: tick, middle {statistics.median(x[0] for x in v):.1f}, best second {min(x[2] for x in v):.1f}; picture, middle {statistics.median(x[1] for x in v):.1f} ms ({len(v)} rounds)')
