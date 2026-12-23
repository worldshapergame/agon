"""phonecheck11.py: the real arm64 APK of this folder on the running virtual Android 11: which file it is, first start, speed of the start page, the check to its end, afterwards."""
import sys, time, hashlib, glob
from pathlib import Path
R = Path('/workspace/chats/a5ef43ab8d5a74a400a2e6cd'); sys.path[:0] = [str(R / 'tools'), str(R / 'scripts')]
import phone
T = time.time(); out = Path('/tmp/ws1/p11'); out.mkdir(exist_ok=True)
def shot(name):
    w, h, rgb = p.shot(); (out / f'{name}.png').write_bytes(phone.screenshot.png(w, h, rgb)); print(f'{time.time()-T:5.1f}', name, flush=True)
apk = Path(sys.argv[1])
p = phone.Phone(install=False, start=False)
p.stop()
print(apk.name, hashlib.sha256(apk.read_bytes()).hexdigest(), p.device.adb('install', '-r', str(apk)).split('\n')[-2:], flush=True)
p.device.shell(f'pm clear {phone.APP}'); p.start(); p.find('Start', 40)
print(p.device.shell('getprop ro.build.version.release; getprop ro.product.cpu.abilist').split(), flush=True)
time.sleep(11); shot('start')
p.tap('Check this phone'); p.wait('the check is done', 120); time.sleep(0.7); shot('done')
print('\n'.join(l for l in p.lines if '\t' not in l and 'buttons' not in l), flush=True)
p.key('BACK'); p.find('Start'); time.sleep(0.5); shot('after')
p.stop()
