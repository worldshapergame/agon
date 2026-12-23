"""update11.py file.apk: this APK as an update over the version before it on the running virtual Android 11: the start page offers the check again, the check runs to its end, and then the offer is gone."""
import sys, time, hashlib
from pathlib import Path
R = Path('/workspace/chats/a5ef43ab8d5a74a400a2e6cd'); sys.path[:0] = [str(R / 'tools'), str(R / 'scripts')]
import phone
T = time.time(); apk = Path(sys.argv[1])
p = phone.Phone(install=False, start=False); p.stop()
print(apk.name, hashlib.sha256(apk.read_bytes()).hexdigest(), p.device.adb('install', '-r', str(apk)).split('\n')[-2:], flush=True)
p.start(); p.find('Worlds', 40); time.sleep(4)
print(f'{time.time()-T:5.1f} buttons after the update:', list(p.buttons()), flush=True)
p.tap('Check this phone'); p.wait('the check is done', 120); time.sleep(0.6)
print('\n'.join(l for l in p.lines if any(w in l for w in ('Agon 0', 'Tick', 'Same world', 'Full speed', 'Pictures', 'told', 'speed of', 'E '))), flush=True)
p.key('BACK'); p.find('Worlds'); time.sleep(0.5); print(f'{time.time()-T:5.1f} buttons after the check:', list(p.buttons()), flush=True)
p.stop()
