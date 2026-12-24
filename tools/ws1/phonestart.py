"""phonestart.py file.apk [file.apk ...] [--starts 2] [--wait 200] [--pictures folder] [--cold] [--watch] (WS1): how long a player waits for the land after *Start*, on the running virtual phone.

Each file is installed new and started for the first time; then it is ended hard, as Android ends apps, and started again with everything it has kept. For each start: seconds from the tap to the
rough view (drawn by the processor), to the first real picture and to the second one (then the first stands on the screen), and the store of finished shaders in the app's folder.
--cold: before each start the driver's own store is emptied. It lies on this computer, outside the phone and the game, and makes every later start quick, whatever the game keeps.
--watch: who used the processors between the tap and the standing picture: this computer (busy; taken away by other machines on the same hardware), and each program inside the phone.
The game writes the times itself. The virtual phone draws in software: how quick a real chip makes and draws them, it cannot show."""
import re, shutil, sys, time
from pathlib import Path
R = Path(__file__).resolve().parents[2]; sys.path[:0] = [str(R / 'tools'), str(R / 'scripts')]
import phone


def option(name, usual):
    if name not in sys.argv: return usual
    i = sys.argv.index(name); value = sys.argv[i + 1]; del sys.argv[i:i + 2]; return value


def line_with(p, text, seconds):
    until = time.time() + seconds
    while time.time() < until:
        for l in list(p.lines):
            if text in l: return l
        if p.over(): raise SystemExit('the game ended: ' + str(p.over()))
        time.sleep(0.1)
    return ''


def forget():
    """Empties the store that the software driver of the virtual phone keeps on this computer. Whether the driver of a real phone keeps one, we do not know."""
    for f in (phone.HOME / 'home/.cache/mesa_shader_cache').glob('??'): shutil.rmtree(f, ignore_errors=True)


def processors(p):
    """What this computer has done until now, in seconds of one processor, and each program inside the phone."""
    v = [int(x) / 100 for x in open('/proc/stat').readline().split()[1:9]]             # user nice system idle iowait irq softirq steal
    inside = {}
    for l in p.device.shell('cat /proc/uptime; su 0 ps -A -o PID,TIME+,ARGS', check=False).splitlines()[2:]:
        try: pid, t, what = l.split(None, 2); m = [float(x) for x in t.split(':')]; inside[pid, what[:60]] = sum(x * 60 ** i for i, x in enumerate(reversed(m)))
        except ValueError: pass
    return time.time(), sum(v) - v[3] - v[4] - v[7], v[7], inside


def used(before, after):
    took = after[0] - before[0]; inside = {k: t - before[3].get(k, 0) for k, t in after[3].items()}
    most = sorted(((t, k[1].split()[0]) for k, t in inside.items() if t > 0.3), reverse=True)
    game = sum(t for t, k in most if phone.APP in k)
    return (f'processors for {took:.0f} s: this computer busy {(after[1] - before[1]) / took:.1f} of 4, taken away {(after[2] - before[2]) / took:.2f}; inside the phone (it has 2): the game {game / took:.2f}, '
            f'others {(sum(inside.values()) - game) / took:.2f}: ' + ', '.join(f'{k.rsplit("/", 1)[-1][:34]} {t:.1f} s' for t, k in most if phone.APP not in k)[:330])


def one(p, name, n, wait, folder):
    p.start(); place = None; began = time.time()
    while not place and time.time() - began < 90:
        for word in ('Start', 'Continue'):
            try: place = p.find(word, 1); break
            except Exception: pass
    page = time.time() - began; time.sleep(1); before = processors(p) if WATCH else None; up = p.device.shell('cat /proc/uptime', check=False).split()[0] if WATCH else ''; tap = time.time(); p.tap(*place); at = {}
    def seen(what, text, seconds):
        l = line_with(p, text, seconds); at[what] = time.time() - tap if l else None; return l
    rough = seen('rough', 'land: first drawn by the processor', wait)
    if folder and rough: picture(p, folder / f'{name}-start{n}-rough.png')
    first = seen('real', 'land: picture 1 ', wait); seen('stands', 'land: picture 2 ', wait)
    if WATCH: at['used'] = f'the phone was on for {up} s; ' + used(before, processors(p))
    if folder:                               # some, one after the other: is the land really on the screen?
        dark = []
        for k in range(6):
            now = time.time() - tap; dark.append(f'{now:.0f} s {picture(p, folder / f"{name}-start{n}-real{k}.png")} %'); time.sleep(1.5)
        at['dark'] = 'black on the screen: ' + ', '.join(dark)
    line_with(p, 'shaders made in', 25); time.sleep(2)
    store = p.device.shell(f'su 0 ls -l /data/data/{phone.APP}/files/cache/ 2>&1', check=False).strip().replace('\n', ' | ')
    t = lambda v: 'never' if v is None else f'{v:.1f} s'
    print(f'{name}, start {n}: page after {page:.1f} s; rough view {t(at["rough"])}, real picture begins {t(at["real"])}, stands {t(at["stands"])}; store: {store}', flush=True)
    if 'used' in at: print('     ', at['used'], flush=True)
    if 'dark' in at: print('     ', at['dark'], flush=True)
    for l in p.lines:
        if re.search(r'land: (first|picture [12] |the last)|shaders made|stored|store:|hands back|trial|waited \d{3,} ms|shader .*made in', l): print('     ', l[:190], flush=True)


def picture(p, file):
    file.parent.mkdir(parents=True, exist_ok=True); w, h, rgb = p.shot(); file.write_bytes(phone.screenshot.png(w, h, rgb))
    some = [max(rgb[i:i + 3]) for i in range(0, len(rgb) - 3, 3 * 997)]
    return sum(v < 8 for v in some) * 100 // len(some)               # per cent of the screen that is black


if __name__ == '__main__':
    starts, wait, folder = int(option('--starts', 2)), float(option('--wait', 200)), option('--pictures', '')
    WATCH = '--watch' in sys.argv
    if WATCH: sys.argv.remove('--watch')
    cold = '--cold' in sys.argv
    if cold: sys.argv.remove('--cold')
    if len(sys.argv) < 2: sys.exit(__doc__)
    p = phone.Phone(install=False, start=False)
    for apk in sys.argv[1:]:
        p.stop(); p.device.adb('uninstall', phone.APP, check=False); p.device.adb('install', str(Path(apk).resolve())); time.sleep(2)
        for n in range(1, starts + 1):
            if cold: forget()
            one(p, Path(apk).stem, n, wait, Path(folder) if folder else None); p.stop(); time.sleep(1)
