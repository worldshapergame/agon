"""tickbench.py rounds file.apk [file.apk ...] (WS1): the tick of several APKs on the running virtual phone, one after the other and again from the front (A B A B), so that
a busy computer meets all of them alike. Each round is a whole 'Check this phone'. The virtual phone draws in software, so the numbers are about this computer: before each
file a yardstick runs on it (a fixed calculation, half a second on every processor, millions of bytes in a second), and beside it stands how much of the processors other
machines took meanwhile ("stolen"). Two numbers can only be compared if both of these are alike."""
import hashlib, multiprocessing, re, statistics, sys, time
from pathlib import Path
R = Path('/workspace/chats/90148461568de874739c2f9f') if __file__.startswith('/tmp') else Path(__file__).resolve().parents[2]
sys.path[:0] = [str(R / 'tools'), str(R / 'scripts')]
import phone


def hashed(seconds):
    block, n, end = bytes(1 << 20), 0, time.perf_counter() + seconds
    while time.perf_counter() < end:
        hashlib.sha256(block).digest(); n += 1
    return n / seconds


def yardstick():
    with multiprocessing.Pool() as pool:
        return sum(pool.map(hashed, [0.5] * multiprocessing.cpu_count(), 1))


def processors():
    f = [int(x) for x in open('/proc/stat').readline().split()[1:]]
    return sum(f[:8]), f[7]


if __name__ == '__main__':
    if len(sys.argv) < 3:
        sys.exit(__doc__)                          # and starts no phone
    p = phone.Phone(install=False, start=False); d = p.device; seen = {}
    for k in range(int(sys.argv[1])):
        for apk in sys.argv[2:]:
            name = Path(apk).stem
            p.stop(); d.adb('uninstall', phone.APP, check=False); d.adb('install', str(Path(apk).resolve())); time.sleep(3)
            speed = yardstick(); p.start(); p.find('Start', 60); time.sleep(4); began = processors()
            p.tap('Check this phone'); p.wait('the check is done', 240); ended = processors()
            stolen = 100 * (ended[1] - began[1]) / (ended[0] - began[0]); text = '\n'.join(p.lines)
            time.sleep(0.7); w, h, rgb = p.shot(); Path(f'/tmp/ws1/new-check-{name}.png').write_bytes(phone.screenshot.png(w, h, rgb))
            seconds = [float(x) for x in re.findall(r'milliseconds per tick in each second: ([\d. ]+)', text)[-1].split()]
            ways = re.findall(r'Ways to calculate it, milliseconds per tick: ([^;]+)', text)[-1]
            picture = re.findall(r'shortest ([\d.]+), half ([\d.]+), 99 of 100 ([\d.]+), longest ([\d.]+)', text)[-1]
            sums = len(re.findall(r': [0-9a-f]{16} ok', text)); parts = re.findall(r'Milliseconds of the chip in one picture: (.*)', text)[-1]
            print(f'{time.strftime("%H:%M:%S", time.gmtime())} {name}: tick {seconds}, middle {statistics.median(seconds):.1f}, picture half {picture[1]}, {sums} sums ok; '
                  f'computer: yardstick {speed:.0f}, stolen {stolen:.0f} %\n      ways {ways}\n      {parts}', flush=True)
            seen.setdefault(name, []).append((statistics.median(seconds), min(seconds), float(picture[1]), speed, stolen))
    p.stop()
    for name, v in seen.items():
        a = [statistics.median(x) for x in zip(*v)]
        print(f'{name}: {len(v)} rounds: tick, middle {a[0]:.1f}, best second {min(x[1] for x in v):.1f}; picture {a[2]:.1f} ms; yardstick {a[3]:.0f}, stolen {a[4]:.0f} %')
