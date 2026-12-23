"""The real APK on the phone: a fresh start with no shader made yet, and left by Back in the first seconds. How does Android note each end?"""
import sys, time
R=__import__('pathlib').Path(__file__).resolve().parents[2]; sys.path[:0]=[str(R/'tools'),str(R/'scripts')]
import phone
p=phone.Phone(install=False,start=False)
for wait in (0.0,0.7,1.5):
    p.stop(); p.device.shell(f'pm clear {phone.APP}'); p.start(); p.find('Start',40); time.sleep(wait)
    p.key('BACK'); end=time.time()+25
    while p.running() and time.time()<end: time.sleep(0.3)
    time.sleep(1.5); print(f'left {wait} s after the first page: still running {p.running()}; Android notes: {p.ends()[:1]}', [l for l in p.lines if l.startswith("E")], flush=True)
