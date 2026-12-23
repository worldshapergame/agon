"""pages16b.py file.apk seconds picture: this APK on the running virtual phone: the start page, how long its pictures took, and what it told the display."""
import sys, time
sys.path[:0] = [str(__import__('pathlib').Path(__file__).resolve().parents[2] / d) for d in ('tools', 'scripts')]
import phone, screenshot
p = phone.Phone(install=False, start=False)
p.stop()
print(p.device.adb('install', '-r', sys.argv[1]))
p.start(); time.sleep(float(sys.argv[2]))
print('\n'.join(l for l in p.lines if 'speed of' in l or l.startswith('E ') or 'told' in l or 'window' in l))
open(sys.argv[3], 'wb').write(screenshot.png(*p.shot()))
p.stop()
