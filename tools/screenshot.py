#!/usr/bin/env python3
"""Starts Agon, does what a player would do, and keeps a picture of the screen in images/. Owner: WS1.

  screenshot.py --name check-page-upright --text "What the picture shows"
  screenshot.py … --size 1080x2400 --scale 3        a window like a phone: pixels, and pixels per point
  screenshot.py … --do "tap 180 740; wait 'the check is done' 180; sleep 1"
  screenshot.py … --wine                            the Windows program instead of the Linux program
  screenshot.py … --phone                           the APK on a phone, a real one or a virtual one (tools/phone.py)
  screenshot.py --keep file.png --name … --text …   takes over a picture from elsewhere
  screenshot.py --index                             writes images/INDEX.md again from the pictures

Steps for --do: tap X Y, tap 'TEXT OF A BUTTON', right X Y, move X Y, press X Y, release, wheel N, key NAME, type TEXT,
wait 'TEXT IN THE LOG' SECONDS, sleep SECONDS, size W H. Places are in points, as in the UI. The program runs in a window of an X server without a monitor (Xvfb), and the
picture is taken from that server: it is what a monitor would show, not what the program says about itself.

Names: <minutes left until 2036-01-01, 7 digits>-<date>-<time>-<what it checks>.png, so that sorting by name puts the newest
first (docs/ARCHITECTURE.md §9.4). The sentence of --text lies inside the picture; INDEX.md is made of them.
"""
import argparse
import ctypes
import datetime
import os
import re
import shlex
import shutil
import struct
import subprocess
import sys
import tempfile
import threading
import time
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'scripts'))
import fetch_toolchain
import steps

IMAGES = ROOT / 'images'
HEAD = '\n## Pictures, newest first\n\n'


# ── PNG ─────────────────────────────────────────────────────────────────────────────────

def png(width, height, rgb, text=''):
    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data))
    rows = b''.join(b'\0' + rgb[y * width * 3:(y + 1) * width * 3] for y in range(height))
    about = chunk(b'iTXt', b'Description\0\0\0\0\0' + text.encode()) if text else b''
    return b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', width, height, 8, 2, 0, 0, 0)) + about + chunk(b'IDAT', zlib.compress(rows, 6)) + chunk(b'IEND', b'')


def chunks(data):
    at = 8
    while at + 8 <= len(data):
        size = struct.unpack('>I', data[at:at + 4])[0]
        yield data[at + 4:at + 8], data[at + 8:at + 8 + size], data[at:at + 12 + size]
        at += 12 + size


def with_text(data, text):
    """The same picture with this sentence inside."""
    out = b'\x89PNG\r\n\x1a\n'
    for kind, body, whole in chunks(data):
        if kind == b'iTXt' and body.startswith(b'Description\0'):
            continue
        out += whole
        if kind == b'IHDR':
            body = b'Description\0\0\0\0\0' + text.encode()
            out += struct.pack('>I', len(body)) + b'iTXt' + body + struct.pack('>I', zlib.crc32(b'iTXt' + body))
    return out


def text_of(file):
    with open(file, 'rb') as f:
        start = f.read(1 << 16)                          # the sentence comes before the picture
    for kind, body, _ in chunks(start):
        if kind == b'iTXt' and body.startswith(b'Description\0'):
            return body[16:].decode(errors='replace')
    return ''


def index():
    file = IMAGES / 'INDEX.md'
    head = file.read_text(encoding='utf-8').split(HEAD)[0].rstrip('\n')
    lines = [f'- [`{p.name}`]({p.name}): {text_of(p) or "no text"}' for p in sorted(IMAGES.glob('*.png'))]
    file.write_text(head + '\n' + (HEAD + '\n'.join(lines) + '\n' if lines else ''), encoding='utf-8')


def keep(data, name, text):
    """Puts a picture into images/ under its name. Never overwrites one."""
    if not re.fullmatch(r'[a-z0-9]+(-[a-z0-9]+)*', name):
        sys.exit('--name: small letters, digits and "-"')
    now = datetime.datetime.now(datetime.timezone.utc)
    left = int((datetime.datetime(2036, 1, 1, tzinfo=datetime.timezone.utc) - now).total_seconds() // 60)
    file = IMAGES / f'{left:07d}-{now:%Y%m%d-%H%M}-{name}.png'
    if file.exists():
        sys.exit(f'{file.name} exists already')
    file.write_bytes(with_text(data, text))
    index()
    return file


# ── A screen without a monitor ──────────────────────────────────────────────────────────

class XImage(ctypes.Structure):
    _fields_ = [('width', ctypes.c_int), ('height', ctypes.c_int), ('xoffset', ctypes.c_int), ('format', ctypes.c_int), ('data', ctypes.POINTER(ctypes.c_char)),
                ('byte_order', ctypes.c_int), ('bitmap_unit', ctypes.c_int), ('bitmap_bit_order', ctypes.c_int), ('bitmap_pad', ctypes.c_int),
                ('depth', ctypes.c_int), ('bytes_per_line', ctypes.c_int), ('bits_per_pixel', ctypes.c_int)]


# The X server insists on /usr/bin/xkbcomp for its keyboard. Ours lies elsewhere, so the call is led there.
SHIM = r"""
#define _GNU_SOURCE
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
int execl(const char *path, const char *name, ...) {                  // always: "/bin/sh", "sh", "-c", command, NULL
    va_list more;
    va_start(more, name);
    const char *flag = va_arg(more, const char *), *command = flag ? va_arg(more, const char *) : NULL;
    va_end(more);
    const char *there = "/usr/bin/xkbcomp", *here = getenv("AGON_XKBCOMP"), *at = command ? strstr(command, there) : NULL;
    char whole[4096];
    if (at && here) { snprintf(whole, sizeof whole, "%.*s%s%s", (int)(at - command), command, here, at + strlen(there)); command = whole; }
    char *list[] = { (char *)name, (char *)flag, (char *)command, NULL };
    return execv(path, list);
}
"""


def shim():
    source, target = steps.BUILD / 'tools/xkb.c', steps.BUILD / 'tools/xkb.so'
    steps.write(source, SHIM)
    command = [*steps.zig(), '-O2', '-shared', '-fPIC', '-w', source, '-o', target]
    if not steps.fresh(target, [source], command):
        steps.run(command, 'building the helper for the X server')
        steps.made(target, [source], command)
    return target


class Screen:
    """An X server that draws into memory, and a hand that moves its mouse and keyboard."""

    def __init__(self, width, height):
        self.width, self.height = width, height
        root = fetch_toolchain.path('lavapipe') / 'usr'
        self.libraries = root / 'lib/x86_64-linux-gnu'
        read, write = os.pipe()
        env = dict(os.environ, LD_LIBRARY_PATH=str(self.libraries), LD_PRELOAD=str(shim()), AGON_XKBCOMP=str(root / 'bin/xkbcomp'))
        self.log = tempfile.TemporaryFile()
        command = [root / 'bin/Xvfb', '-displayfd', str(write), '-screen', '0', f'{width}x{height}x24', '-nolisten', 'tcp', '-noreset', '-xkbdir', root / 'share/X11/xkb']
        self.server = subprocess.Popen([str(c) for c in command], pass_fds=[write], env=env, stdout=self.log, stderr=self.log)
        os.close(write)
        with os.fdopen(read) as answer:
            number = answer.readline().strip()
        if not number:
            self.log.seek(0)
            raise RuntimeError('Xvfb does not start:\n' + self.log.read().decode(errors='replace'))
        self.name = f':{number}'
        for name in ('libXau.so.6', 'libbsd.so.0', 'libXdmcp.so.6', 'libxcb.so.1', 'libX11.so.6', 'libXext.so.6', 'libXi.so.6', 'libXtst.so.6'):
            try:
                library = ctypes.CDLL(str(self.libraries / name), ctypes.RTLD_GLOBAL)
            except OSError:
                continue                                 # comes from the system, or is not needed
            if name == 'libX11.so.6':
                self.x = library
            if name == 'libXtst.so.6':
                self.test = library
        x = self.x
        x.XOpenDisplay.restype = x.XDefaultRootWindow.restype = x.XStringToKeysym.restype = ctypes.c_void_p
        x.XGetImage.restype = ctypes.POINTER(XImage)
        x.XGetImage.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int, ctypes.c_int, ctypes.c_uint, ctypes.c_uint, ctypes.c_ulong, ctypes.c_int]
        x.XKeysymToKeycode.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
        x.XSync.argtypes = [ctypes.c_void_p, ctypes.c_int]
        x.XDefaultRootWindow.argtypes = x.XCloseDisplay.argtypes = [ctypes.c_void_p]
        x.XFree.argtypes = [ctypes.c_void_p]
        x.XQueryTree.argtypes = [ctypes.c_void_p, ctypes.c_void_p] + [ctypes.c_void_p] * 4
        x.XResizeWindow.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_uint, ctypes.c_uint]
        x.XGetGeometry.argtypes = [ctypes.c_void_p] * 9
        x.XMapWindow.argtypes = x.XUnmapWindow.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
        for f in ('XTestFakeMotionEvent', 'XTestFakeButtonEvent', 'XTestFakeKeyEvent'):
            getattr(self.test, f).argtypes = [ctypes.c_void_p, ctypes.c_int if 'Motion' in f else ctypes.c_uint, ctypes.c_int] + ([ctypes.c_int] if 'Motion' in f else []) + [ctypes.c_ulong]
        self.display = ctypes.c_void_p(x.XOpenDisplay(self.name.encode()))
        self.root = ctypes.c_void_p(x.XDefaultRootWindow(self.display))

    def move(self, x, y):
        self.test.XTestFakeMotionEvent(self.display, -1, int(x), int(y), 0)
        self.x.XSync(self.display, 0)

    def button(self, number, down):
        self.test.XTestFakeButtonEvent(self.display, number, int(down), 0)
        self.x.XSync(self.display, 0)

    def key(self, name):
        code = self.x.XKeysymToKeycode(self.display, ctypes.c_void_p(self.x.XStringToKeysym(name.encode()))) & 0xff
        if not code:
            raise RuntimeError(f'no key is called {name}')
        for down in (1, 0):
            self.test.XTestFakeKeyEvent(self.display, code, down, 0)
            self.x.XSync(self.display, 0)
            time.sleep(0.05)

    def window(self):
        """The largest window: that of the program."""
        root, parent, list_, count = ctypes.c_void_p(), ctypes.c_void_p(), ctypes.POINTER(ctypes.c_ulong)(), ctypes.c_uint()
        self.x.XQueryTree(self.display, self.root, *(ctypes.byref(v) for v in (root, parent, list_, count)))
        windows = [ctypes.c_void_p(list_[i]) for i in range(count.value)]
        return max(reversed(windows), key=lambda w: (lambda p: p[2] * p[3])(self.place_of(w)))

    def place_of(self, window):
        root, x, y, w, h, border, depth = ctypes.c_void_p(), *(ctypes.c_int() for _ in range(6))
        self.x.XGetGeometry(self.display, window, *(ctypes.byref(v) for v in (root, x, y, w, h, border, depth)))
        return x.value, y.value, w.value, h.value

    def place(self):
        """(x, y, width, height) of the window."""
        return self.place_of(self.window())

    def resize(self, width, height):
        self.x.XResizeWindow(self.display, self.window(), int(width), int(height))
        self.x.XSync(self.display, 0)

    def ask_to_close(self):
        """What the X of a window does."""
        self.x.XInternAtom.restype = ctypes.c_ulong
        self.x.XInternAtom.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]
        self.x.XSendEvent.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_int, ctypes.c_long, ctypes.c_void_p]
        window, event = self.window(), (ctypes.c_long * 24)()
        event[0], event[4] = 33, window.value                # ClientMessage
        event[5], event[6] = self.x.XInternAtom(self.display, b'WM_PROTOCOLS', 0), 32
        event[7] = self.x.XInternAtom(self.display, b'WM_DELETE_WINDOW', 0)
        self.x.XSendEvent(self.display, window, 0, 0, event)
        self.x.XSync(self.display, 0)

    def hide(self, away):
        """Takes the window from the screen, or puts it back."""
        self.hidden = getattr(self, 'hidden', None) or self.window()
        (self.x.XUnmapWindow if away else self.x.XMapWindow)(self.display, self.hidden)
        self.x.XSync(self.display, 0)

    def shot(self):
        """(width, height, rgb) of everything that a monitor would show now."""
        image = self.x.XGetImage(self.display, self.root, 0, 0, self.width, self.height, 0xffffffff, 2)
        i = image.contents
        width, height, step = i.width, i.height, i.bytes_per_line
        raw = ctypes.string_at(i.data, step * height)
        self.x.XFree(i.data)
        self.x.XFree(image)
        out = bytearray(width * height * 3)
        for y in range(height):
            line = raw[y * step:y * step + width * 4]
            for c in range(3):
                out[y * width * 3 + c:(y + 1) * width * 3:3] = line[2 - c::4]
        return width, height, bytes(out)

    def close(self):
        self.x.XCloseDisplay(self.display)
        self.server.terminate()
        try:
            self.server.wait(30)                         # 10 s were not enough on a busy computer, and then a test failed that was over already
        except subprocess.TimeoutExpired:
            self.server.kill()
            self.server.wait()


# ── The program on it ───────────────────────────────────────────────────────────────────

class Player:
    """What a player can do, as text: do("tap 180 740; wait 'done' 60"). Every step is a method; `lines` is the log."""
    STEPS = ()

    def do(self, text):
        for step in [s.strip() for s in text.split(';') if s.strip()]:
            what, *a = shlex.split(step)
            if what not in self.STEPS:
                raise RuntimeError(f'unknown step: {step}. There are: {", ".join(self.STEPS)}')
            getattr(self, what)(*[float(v) if re.fullmatch(r'-?[\d.]+', v) else v for v in a])

    def sleep(self, seconds):
        time.sleep(seconds)

    def wait(self, text, seconds=60):
        """Waits for a line in the log. Returns it."""
        end, seen = time.time() + seconds, 0
        while True:
            over = self.over()                           # first this, then the log: the last lines count too
            while seen < len(self.lines):
                if text in self.lines[seen]:
                    return self.lines[seen]
                seen += 1
            if over:
                raise RuntimeError(f'the program ended ({over}) before it said "{text}":\n' + self.output())
            if time.time() > end:
                raise RuntimeError(f'the program did not say "{text}" within {seconds} s:\n' + self.output())
            time.sleep(0.05)

    def buttons(self):
        """{text: (x, y)} of everything that can be tapped now: `ui` says it with AGON_DETAILS=1 whenever it changes."""
        found = {}
        for line in reversed(self.lines[:]):
            if line.endswith('buttons:'):
                break
            if m := re.search(r'^(?:agon: |[DIWE] )(.*?) \t(-?\d+) (-?\d+)$', line):
                found[m[1]] = int(m[2]), int(m[3])
        return found

    def find(self, text, seconds=10):
        """The place of a button, by its text or how that begins. Waits until it is there."""
        end = time.time() + seconds
        while True:
            all_ = self.buttons()
            for name, place in all_.items():
                if name == text:
                    return place
            for name, place in all_.items():
                if name.startswith(text):
                    return place
            if time.time() > end or self.over():
                raise RuntimeError(f'there is no button "{text}", only {list(all_)}:\n' + self.output())
            time.sleep(0.05)

    def output(self):
        return '\n'.join(self.lines[-80:])


class Game(Player):
    """Agon in a window on such a screen. Use with `with`: at the end the window is closed as a player would do it."""
    STEPS = ('tap', 'right', 'move', 'press', 'release', 'wheel', 'key', 'type', 'wait', 'size', 'sleep')

    def __init__(self, size=(1280, 720), scale=1.0, files=None, program=None, validate=False, wine=False, more=None, screen=None, arguments=()):
        self.scale = scale
        self.screen = Screen(*(screen or size))          # larger than the window when it will grow
        self.own = tempfile.mkdtemp(prefix='agon-shot-') if files is None else None
        self.files = Path(files or self.own).resolve()
        self.files.mkdir(parents=True, exist_ok=True)
        env = steps_environment(self.files)
        env.update(DISPLAY=self.screen.name, SDL_VIDEODRIVER='x11', AGON_WINDOW=f'{size[0]}x{size[1]}', SDL_VIDEO_X11_SCALING_FACTOR=str(scale), LP_NUM_THREADS='3', AGON_QUIET='1', AGON_DETAILS='1')
        env.pop('AGON_VALIDATE', None)
        if validate:
            env['AGON_VALIDATE'] = '1'
        env.update(more or {})
        self.lines = []
        try:
            command = [str(program or steps.BUILD / 'pc/linux/agon')]
            if wine:
                command, env = wine_command(env, program)
            self.process = subprocess.Popen([*command, *(str(a) for a in arguments)], env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors='replace', cwd=self.files)
        except BaseException:
            self.screen.close()                          # else the X server would stay behind
            raise
        self.reader = threading.Thread(target=self._read, daemon=True)
        self.reader.start()

    def _read(self):
        for line in self.process.stdout:
            self.lines.append(line.rstrip('\n'))

    def over(self):
        if self.process.poll() is None:
            return None
        self.reader.join(2)
        return f'exit code {self.process.returncode}'

    def move(self, x, y):
        left, top, _, _ = self.screen.place()
        self.screen.move(left + x * self.scale, top + y * self.scale)

    def press(self, x, y, button=1):
        self.move(x, y)
        time.sleep(0.15)                                 # as long as a finger rests: at least one picture lies between
        self.screen.button(button, True)

    def release(self, button=1):
        self.screen.button(button, False)

    def tap(self, x, y=None, button=1):
        if y is None:
            x, y = self.find(x)
        self.press(x, y, button)
        time.sleep(0.25)
        self.release(button)
        time.sleep(0.15)

    def right(self, x, y):
        self.tap(x, y, button=3)

    def wheel(self, steps):
        for _ in range(abs(int(steps))):
            for down in (True, False):
                self.screen.button(4 if steps > 0 else 5, down)

    def key(self, name):
        self.screen.key(name)

    def type(self, text):
        for c in str(text):
            self.screen.key({' ': 'space', '-': 'minus', '.': 'period', '/': 'slash'}.get(c, c))

    def size(self, width, height):
        self.screen.resize(width, height)

    def shot(self):
        """(width, height, rgb) of the window, as far as it lies on the screen."""
        x, y, w, h = self.screen.place()
        width, height, rgb = self.screen.shot()
        x, y, w, h = max(x, 0), max(y, 0), min(w, width - max(x, 0)), min(h, height - max(y, 0))
        return w, h, b''.join(rgb[(row * width + x) * 3:(row * width + x + w) * 3] for row in range(y, y + h))

    def close(self):
        """Ends the program like the close button does. Returns its exit code."""
        try:
            if self.process.poll() is None:
                self.screen.ask_to_close()
                try:
                    self.process.wait(30)
                except subprocess.TimeoutExpired:
                    self.process.kill()
                    self.process.wait()
            self.reader.join(5)
        finally:
            self.screen.close()
            if self.own:
                shutil.rmtree(self.own, ignore_errors=True)
        return self.process.returncode

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.close()


def steps_environment(files):
    import test
    return test.environment(files)


def wine_command(env, program):
    """Windows programs on Linux: Wine, with its own Windows folder in the temporary files."""
    wine, prefix = fetch_toolchain.path('wine') / 'bin/wine', Path(tempfile.gettempdir()) / f'agon-wine-{os.getuid()}'
    env = dict(env, WINEPREFIX=str(prefix), WINEDEBUG='-all', WINEDLLOVERRIDES='mscoree=;mshtml=;winemenubuilder.exe=', XDG_RUNTIME_DIR=tempfile.gettempdir())
    env['AGON_FILES'] = 'Z:' + env['AGON_FILES']         # Wine's name for the folders of Linux
    env['LD_LIBRARY_PATH'] = str(fetch_toolchain.path('lavapipe') / 'usr/lib/x86_64-linux-gnu')
    env.pop('SDL_VIDEODRIVER', None)
    if not (prefix / 'system.reg').exists():
        prefix.mkdir(mode=0o700, exist_ok=True)          # Wine itself does not want to make it in a folder of somebody else
        subprocess.run([wine, 'wineboot', '-i'], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=180)
    return [str(wine), str(program or steps.BUILD / 'pc/windows/agon.exe')], env


def main():
    o = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    o.add_argument('--name')
    o.add_argument('--text')
    o.add_argument('--size', default='1280x720')
    o.add_argument('--scale', type=float, default=1.0)
    o.add_argument('--do', default='sleep 3')
    o.add_argument('--files', help="Agon's folder; without it an empty one that is thrown away")
    o.add_argument('--wine', action='store_true')
    o.add_argument('--phone', action='store_true')
    o.add_argument('--keep')
    o.add_argument('--to', help='writes the picture to this file instead of images/')
    o.add_argument('--index', action='store_true')
    a = o.parse_args()
    if a.index:
        return index()
    if not a.to and not (a.name and a.text):
        sys.exit(__doc__)
    if a.keep:
        return print(keep(Path(a.keep).read_bytes(), a.name, a.text))
    if a.phone:
        import phone
    with phone.Phone() if a.phone else Game(tuple(int(n) for n in a.size.split('x')), a.scale, a.files, wine=a.wine) as game:
        game.do(a.do)
        data = png(*game.shot(), a.text or '')
        lines = game.output()
    print(lines)
    if a.to:
        Path(a.to).write_bytes(data)
    print(a.to or keep(data, a.name, a.text))


if __name__ == '__main__':
    main()
