"""phonesound.py (WS1): the loudspeaker on the running virtual phone, as Android itself sees it (`dumpsys audio`): nothing before the first touch, open after it,
closed behind another app, open again after the next tap, closed after a quiet minute. Agon must be installed there already."""
import re, sys, time
from pathlib import Path
R = Path(__file__).resolve().parents[2]; sys.path[:0] = [str(R / 'tools'), str(R / 'scripts')]
import phone
T = time.time()
p = phone.Phone(install=False, start=False)


def players():
    pid = p.device.shell(f'pidof {phone.APP}', check=False).strip()
    return [m for m in re.findall(r'AudioPlaybackConfiguration (.*)', p.device.shell('dumpsys audio', check=False)) if pid and f'/{pid} ' in m]


def until(want, seconds, text):
    end = time.time() + seconds
    while bool(found := players()) != want:
        assert time.time() < end, f'{text}: {found}'
        time.sleep(0.3)
    print(f'{time.time() - T:6.1f} s  {text}: {found[:1] or "no player"}', flush=True)
    return time.time()


p.stop(); p.start(); time.sleep(9)
assert not players(), players()
print('nothing is open before the first touch', flush=True)
p.tap('Continue' if 'Continue' in p.buttons() else 'Start'); until(True, 5, 'after a tap')
p.leave(); until(False, 5, 'behind another app')
p.enter(); time.sleep(3)
assert not players(), 'opened again without a sound'
p.key('BACK'); p.tap('Settings'); begun = until(True, 5, 'in front again, after a tap')
end = until(False, 90, 'after a quiet minute')
assert 50 < end - begun < 80, end - begun
print('\n'.join(l for l in p.lines if 'loudspeaker' in l or 'sound' in l), flush=True)
p.stop()
