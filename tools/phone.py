#!/usr/bin/env python3
"""A phone to try the APK on: the one on the cable, or a virtual one. Owner: WS1.

  phone.py on [android-16]       starts a virtual phone (from 40 s to many minutes, as the computer is), installs the newest build and starts it. android-11 is the
                                 one that also runs programs for phones: with it the real APK is tried, only much slower
  phone.py on android-16 empty   only starts it, and builds nothing. scripts/test.py does this for the tests that need a phone
  phone.py install               builds and installs again, and starts it
  phone.py do "tap 180 740; …"   what a player would do; the steps are below
  phone.py shot file.png         a picture of its screen
  phone.py off                   ends the virtual phone and deletes everything about it

The build is the matter sandbox; with --game at the end of `on` or `install` it is the whole game (scripts/build_android.py). Tests that use this file get the whole game.

Steps: tap X Y, swipe X Y X Y SECONDS, key NAME (BACK, HOME, ENTER, …), text WORDS, wait 'TEXT IN THE LOG' SECONDS, sleep SECONDS,
size W H (pixels), turn N (quarter turns), leave, enter. Places are in points, as in the UI.

A real phone comes first when one is on the cable and allows USB debugging. The virtual one draws in software, so its speed
says nothing about phones. It needs Linux with /dev/kvm, 3 GB of memory and 3 GB in the temporary folder. It ends by itself
20 minutes after it was last used. Every user of a machine has their own. As a test: scripts/test.py --device.
"""
import json
import os
import re
import shutil
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.path[:0] = [str(Path(__file__).resolve().parent.parent / 'scripts'), str(Path(__file__).resolve().parent)]
import fetch_toolchain
import screenshot
import steps

HOME = Path(tempfile.gettempdir()) / f'agon-phone-{os.getuid() if hasattr(os, "getuid") else "x"}'
STATE, USED, LOG = HOME / 'state.json', HOME / 'used', HOME.with_name(HOME.name + '.log')
APP = 'com.brainiac.agon'
ALONE = 20 * 60                        # seconds without use, then it ends
SYSTEMS = {'android-16': 'android-36', 'android-11': 'android-30'}
CONFIG = """AvdId=agon
PlayStore.enabled=false
abi.type=x86_64
avd.ini.encoding=UTF-8
fastboot.forceColdBoot=yes
hw.accelerometer=yes
hw.gyroscope=yes
hw.audioInput=no
hw.battery=yes
hw.camera.back=none
hw.camera.front=none
hw.cpu.arch=x86_64
hw.cpu.ncore=CORES
hw.gps=no
hw.gpu.enabled=yes
hw.gpu.mode=lavapipe
hw.keyboard=yes
hw.lcd.density=420
hw.lcd.height=2400
hw.lcd.width=1080
hw.mainKeys=no
hw.ramSize=2560
hw.sdCard=no
hw.sensors.orientation=yes
image.sysdir.1=system-images/image/default/x86_64/
tag.id=default
"""


def state():
    try:
        now = json.loads(STATE.read_text())
        os.kill(now['pid'], 0)
        return now
    except (OSError, ValueError):
        return None


def environment(port=None):
    env = dict(os.environ, HOME=str(HOME / 'home'), ANDROID_SDK_ROOT=str(HOME / 'sdk'), ANDROID_HOME=str(HOME / 'sdk'), ANDROID_AVD_HOME=str(HOME / 'avd'),
               ANDROID_USER_HOME=str(HOME / 'home/.android'), LD_LIBRARY_PATH=str(HOME / 'lib'))
    if port:
        env['ANDROID_ADB_SERVER_PORT'] = str(port)
    return env


# ── The virtual phone ───────────────────────────────────────────────────────────────────

def free_ports():
    """The number of the phone (even) and the port of our own adb."""
    def free(port):
        with socket.socket() as s:
            return s.connect_ex(('127.0.0.1', port)) != 0
    phone = next(p for p in range(5554, 5680, 2) if free(p) and free(p + 1))
    return phone, next(p for p in range(5137, 5400) if free(p))


def switch_on(system):
    if state():
        return print('the virtual phone is on already')
    if sys.platform != 'linux' or not os.access('/dev/kvm', os.W_OK):
        sys.exit('The virtual phone needs Linux with /dev/kvm that you may use. Put a real phone on the cable instead.')
    shutil.rmtree(HOME, ignore_errors=True)
    emulator, image = fetch_toolchain.path('emulator'), fetch_toolchain.path(system)
    avd = HOME / 'avd/agon.avd'
    for folder in (avd, HOME / 'home/.android', HOME / 'lib', HOME / 'sdk/platforms', HOME / 'sdk/system-images/image/default'):
        folder.mkdir(parents=True)
    (HOME / 'sdk/system-images/image/default/x86_64').symlink_to(image)
    (HOME / 'sdk/emulator').symlink_to(emulator)
    (HOME / 'sdk/platform-tools').symlink_to(fetch_toolchain.path('adb'))
    x11 = fetch_toolchain.path('lavapipe') / 'usr/lib/x86_64-linux-gnu'
    for name in ('libX11.so.6', 'libX11-xcb.so.1', 'libxcb.so.1', 'libXau.so.6', 'libXdmcp.so.6', 'libbsd.so.0', 'libmd.so.0', 'libXext.so.6'):
        (HOME / 'lib' / name).symlink_to(x11 / name)
    (HOME / 'avd/agon.ini').write_text(f'avd.ini.encoding=UTF-8\npath={avd}\ntarget={SYSTEMS[system]}\n')
    (avd / 'config.ini').write_text(CONFIG.replace('CORES', os.environ.get('AGON_PHONE_CORES', '2')) + f'target={SYSTEMS[system]}\n')
    with open(avd / 'userdata-qemu.img', 'wb') as f:      # by itself the emulator insists on 7 GB of free space
        f.truncate(2500 << 20)
    subprocess.run(['mke2fs', '-q', '-t', 'ext4', '-F', '-L', 'data', avd / 'userdata-qemu.img'], check=True, env=dict(os.environ, PATH=os.environ['PATH'] + ':/usr/sbin:/sbin'))
    USED.touch()
    number, port = free_ports()
    command = [emulator / 'emulator', '-avd', 'agon', '-no-window', '-no-audio', '-no-boot-anim', '-no-snapshot', '-no-metrics', '-gpu', 'lavapipe', '-accel', 'on',
               '-port', str(number), '-camera-back', 'none', '-camera-front', 'none']
    guard = subprocess.Popen([sys.executable, __file__, '--guard', json.dumps([str(c) for c in command]), str(port)], start_new_session=True,
                             stdin=subprocess.DEVNULL, stdout=open(LOG, 'w'), stderr=subprocess.STDOUT, env=environment(port))
    STATE.write_text(json.dumps({'pid': guard.pid, 'serial': f'emulator-{number}', 'port': port, 'system': system}))
    phone = Device(f'emulator-{number}', port)
    print(f'starting {system} …', flush=True)
    begun = time.time()
    while time.time() - begun < 1200:                     # 40 s on a quick computer; where each step out of a virtual machine is dear, many minutes
        time.sleep(0.5)
        if guard.poll() is not None:
            sys.exit('the virtual phone does not start:\n' + LOG.read_text()[-3000:])
        if phone.shell('getprop sys.boot_completed', check=False).strip() == '1':
            print(f'started in {time.time() - begun:.0f} s', flush=True)
            break
    else:
        switch_off()
        sys.exit('the virtual phone did not start within 20 minutes')
    # Nothing that covers the game or slows it down. Bluetooth does not work in here, and Android would complain about it again and again.
    phone.shell('settings put global hide_error_dialogs 1; settings put secure immersive_mode_confirmations confirmed; settings put system accelerometer_rotation 0; '
                'settings put global window_animation_scale 0; settings put global transition_animation_scale 0; settings put global animator_duration_scale 0; '
                'cmd bluetooth_manager disable; cmd bluetooth_manager wait-for-state:STATE_OFF || true')         # a slow computer may take longer than Android waits


def guard(command, port):
    """Runs beside the virtual phone and ends it when nobody uses it any more."""
    phone = subprocess.Popen(json.loads(command))
    signal.signal(signal.SIGTERM, lambda *_: phone.terminate())
    while phone.poll() is None:
        time.sleep(1)
        if time.time() - (USED.stat().st_mtime if USED.exists() else 0) > ALONE:
            phone.terminate()
    subprocess.run([fetch_toolchain.path('adb') / 'adb', 'kill-server'], env=environment(port))
    shutil.rmtree(HOME, ignore_errors=True)


def switch_off():
    now = state()
    if now:
        os.kill(now['pid'], signal.SIGTERM)
        for _ in range(150):
            if not HOME.exists():
                break
            time.sleep(0.1)


# ── Any phone ───────────────────────────────────────────────────────────────────────────

class Device:
    """A phone that adb knows."""

    def __init__(self, serial, port=None):
        self.serial, self.env = serial, environment(port) if port else dict(os.environ)
        self.command = [str(fetch_toolchain.path('adb') / 'adb'), '-s', serial]

    def adb(self, *args, check=True, raw=False):
        if HOME.exists():
            USED.touch()
        run = subprocess.run([*self.command, *map(str, args)], capture_output=True, env=self.env, stdin=subprocess.DEVNULL)
        if check and run.returncode:
            raise RuntimeError(f'adb {" ".join(map(str, args))[:200]}: {(run.stdout + run.stderr).decode(errors="replace")[:2000]}')
        return run.stdout if raw else run.stdout.decode(errors='replace').replace('\r\n', '\n')

    def shell(self, line, **options):
        return self.adb('shell', line, **options)


def find():
    """The phone on the cable, else the virtual one, which is started if needed."""
    if not state():
        env = dict(os.environ)
        listed = subprocess.run([fetch_toolchain.path('adb') / 'adb', 'devices'], capture_output=True, text=True, env=env).stdout if Path('/dev/bus/usb').exists() or os.name == 'nt' or sys.platform == 'darwin' else ''
        for line in listed.splitlines()[1:]:
            serial, _, kind = line.partition('\t')
            if kind == 'device' and not serial.startswith('emulator-'):
                return Device(serial)
        switch_on('android-16')
    now = state()
    return Device(now['serial'], now['port'])


class Phone(screenshot.Player):
    """Agon on a phone, used like tools/screenshot.py uses it in a window. Installs the newest build and starts it."""
    STEPS = ('tap', 'swipe', 'key', 'text', 'wait', 'sleep', 'size', 'turn', 'leave', 'enter')

    def __init__(self, install=True, start=True, game=True):
        self.game = game
        self.device, self.lines, self.reader, self.process = find(), [], None, None
        self.scale = int(self.device.shell('wm density').split(':')[-1]) / 160
        if install:
            self.install()
        if start:
            self.start()

    def install(self):
        """The real APK where it runs; on a virtual phone with a PC chip the same program for that chip."""
        arm = 'arm64-v8a' in self.device.shell('getprop ro.product.cpu.abilist')
        steps.run([sys.executable, steps.ROOT / 'scripts/build_android.py', '--try' if arm else '--emulator', *(['--game'] if self.game else [])], 'building the APK')
        self.apk = steps.BUILD / ('Agon-try.apk' if arm else 'Agon-emulator.apk')
        self.device.adb('install', '-r', self.apk)

    def start(self):
        """A fresh start. From now on `lines` holds what the game says, as `I text`, `W text` or `E text`."""
        self.stop()
        self.device.adb('logcat', '-c')
        self.lines = []
        self.process = subprocess.Popen([*self.device.command, 'logcat', '-v', 'tag', '-s', 'agon:V'], env=self.device.env, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                        stdin=subprocess.DEVNULL, text=True, errors='replace')
        self.reader = threading.Thread(target=self._read, args=[self.process, self.lines], daemon=True)
        self.reader.start()
        self.enter()

    @staticmethod
    def _read(process, lines):
        for line in process.stdout:
            if not line.startswith('---'):
                level, _, text = line.rstrip('\n').partition(': ')
                lines.append(f'{level.split("/")[0]} {text}')

    def running(self):
        return bool(self.device.shell(f'pidof {APP}', check=False).strip())

    def over(self):
        now = time.time()
        if now - getattr(self, 'looked', 0) < 1:
            return None
        self.looked = now
        return None if self.running() else 'it is not running any more; ' + (self.ends() or ['no reason known'])[0]

    def ends(self):
        """Why Android says the game ended, the newest first."""
        text = self.device.shell(f'dumpsys activity exit-info {APP}', check=False)
        return [f'{a} status={b}' for a, b in re.findall(r'\sreason=(\d+ \([^)]*\)).*?\sstatus=(-?\d+)', text, re.S)]      # Android 11: a line for each value

    def px(self, *points):
        return ' '.join(str(round(p * self.scale)) for p in points)

    def tap(self, x, y=None):
        if y is None:
            x, y = self.find(x)                          # the text of a button
        self.device.shell(f'input swipe {self.px(x, y, x, y)} 120')

    def swipe(self, x1, y1, x2, y2, seconds=0.3):
        self.device.shell(f'input swipe {self.px(x1, y1, x2, y2)} {int(seconds * 1000)}')

    def key(self, name):
        self.device.shell(f'input keyevent {name}')

    def text(self, words):
        self.device.shell("input text '" + str(words).replace("'", '').replace(' ', '%s') + "'")

    def size(self, width=None, height=None):
        """Another screen; without numbers the real one."""
        self.device.shell(f'wm size {int(width)}x{int(height)}' if width else 'wm size reset')

    def turn(self, quarters):
        self.device.shell(f'settings put system accelerometer_rotation 0; settings put system user_rotation {int(quarters)}')

    def leave(self):
        self.key('HOME')

    def enter(self):
        self.device.shell(f'am start -W -n {APP}/.AgonActivity')

    def front(self):
        """The app that is in front: its package."""
        for line in self.device.shell('dumpsys activity activities').splitlines():
            if re.search(r'\b(top|m)ResumedActivity\b', line):           # so called since Android 12, and before
                return line.split(' u0 ')[-1].split('/')[0]
        return ''

    def shot(self):
        """(width, height, rgb) of the whole screen."""
        data = self.device.adb('exec-out', 'screencap', raw=True)
        width, height, form = struct.unpack('<III', data[:12])
        pixels = data[len(data) - width * height * 4:]
        if form != 1:
            raise RuntimeError(f'the phone gives pictures in format {form}')
        rgb = bytearray(width * height * 3)
        for c in range(3):
            rgb[c::3] = pixels[c::4]
        return width, height, bytes(rgb)

    def stop(self):
        self.device.shell(f'am force-stop {APP}')
        if self.process:
            time.sleep(0.3)
            self.process.terminate()
            self.reader.join(5)
            self.process = None

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.stop()


def main():
    args = [a for a in sys.argv[1:] if a != '--game']
    game = args != sys.argv[1:]
    if args[:1] == ['--guard']:
        return guard(*args[1:])
    if args[:1] == ['off'] and len(args) == 1:
        return switch_off()
    if args[:1] == ['on'] and args[2:] == ['empty'] and args[1] in SYSTEMS:
        return switch_on(args[1])
    if args[:1] == ['on'] and len(args) <= 2 and (args + ['android-16'])[1] in SYSTEMS:
        switch_on((args + ['android-16'])[1])
        args = ['install']
    if args == ['install']:
        phone = Phone(game=game)
        phone.wait('screen: ', 30)
        return print(phone.output())
    if len(args) == 2 and args[0] in ('do', 'shot'):
        phone = Phone(install=False, start=False)
        return phone.do(args[1]) if args[0] == 'do' else print(Path(args[1]).write_bytes(screenshot.png(*phone.shot())), 'bytes')
    sys.exit(__doc__)


if __name__ == '__main__':
    main()
