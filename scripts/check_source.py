#!/usr/bin/env python3
"""Does this APK come with the source of TinyCC, as its licence (LGPL-2.1) asks? Owner: WS1. Rule: THIRD_PARTY.md §4.

  check_source.py                          the APK in the root, and agonmod-source-v<version>.zip beside it
  check_source.py file.apk [source.zip]    any other one. Without the second file: the source inside the APK

TinyCC lies only in libagonmod.so. So the proof is: from nothing but the source file, in an empty folder, that library is built again, and it is the same as the
one in the APK, bit for bit. build_android.py does this with every APK, and makes none without it. The file itself comes from: native/mod/build.py source <file.zip>
"""
import hashlib
import io
import re
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
INSIDE = 'assets/docs/licenses/agonmod-source.zip'
SYSTEM = {'arm64-v8a': 'android', 'x86_64': 'emulator'}


class Missing(Exception):
    pass


BUILD = """
import sys, pathlib
sys.path.insert(0, 'native/mod')
import build
here = pathlib.Path.cwd() / 'given'
(here / 'third_party').mkdir(parents=True)
pathlib.Path('goose/src').rename(here / 'src'); pathlib.Path('goose/LICENSE').rename(here / 'LICENSE'); pathlib.Path('tinycc').rename(here / 'third_party/tinycc')
usual, compilers = build.source(), build.compilers
build.source = lambda: here              # else it would take TinyCC from the download that tools/pins.json names, and a wrong one in the file would not be noticed
build.compilers = lambda system: tuple([*c, f'-ffile-prefix-map={here}={usual}'] for c in compilers(system))     # one message of TinyCC has the name of its folder in it
print(build.library(sys.argv[1]))
"""


def rebuilt(source, system):
    """The library, built from TinyCC and the rest as they lie in the source file. Only the compiler comes from outside (tools/pins.json)."""
    with tempfile.TemporaryDirectory(prefix='agon-source-') as folder:
        with zipfile.ZipFile(io.BytesIO(source)) as z:
            z.extractall(folder)
        run = subprocess.run([sys.executable, '-c', BUILD, system], cwd=folder, capture_output=True, text=True)
        if run.returncode:
            raise Missing(f'the library cannot be built from the source file:\n{run.stdout}{run.stderr}'[-1500:])
        return Path(folder, 'build/mod', system, 'libagonmod.so').read_bytes()


def check(apk, source=None):
    """Returns what was seen, or raises Missing."""
    with zipfile.ZipFile(apk) as z:
        names = set(z.namelist())
        lib = next((n for n in names if n.endswith('/libagonmod.so')), None)
        if not lib:
            return f'{Path(apk).name} has no libagonmod.so, so no TinyCC'
        there, version = z.read(lib), z.read('assets/docs/version.txt').decode().strip()
        inside = z.read(INSIDE) if INSIDE in names else None
        if not any(n.startswith('assets/docs/licenses/') and 'TinyCC' in n for n in names):
            raise Missing('the text of the licence of TinyCC is not in the APK')
    if source is None and inside is None:
        raise Missing(f'{INSIDE} is not in the APK')
    data = Path(source).read_bytes() if source else inside
    if source and inside is not None and inside != data:
        raise Missing(f'{Path(source).name} is not the file that lies inside the APK')
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        files, of = z.namelist(), z.read('version.txt').decode().strip()
        if not any(n.startswith('tinycc/') and n.endswith('COPYING') for n in files):
            raise Missing('the source file has no TinyCC in it')
    again = rebuilt(data, SYSTEM[lib.split('/')[1]])
    a, b = (hashlib.sha256(x).hexdigest() for x in (there, again))
    if a != b:
        raise Missing(f'the source file is not the source of the library in the APK: {a[:12]} in the APK, {b[:12]} from the source')
    return (f'{Path(apk).name} ({version}): the source of TinyCC is there ({Path(source).name + (", the same file inside the APK" if inside else "; not inside the APK") if source else "inside the APK"}, '
            f'made for {of}, {len(files)} files, {len(data) / 1e6:.2f} MB); libagonmod.so built from it is the same, bit for bit: {a[:12]}')


def main():
    args = [Path(a) for a in sys.argv[1:]]
    if len(args) > 2 or any(not a.exists() for a in args):
        sys.exit(__doc__)
    if not args:
        version = (ROOT / 'version.txt').read_text().strip()
        args = [ROOT / f'Agon-v{version}.apk', ROOT / f'agonmod-source-v{version}.zip']
        for file in args:
            if not file.exists():
                sys.exit(f'{file.name} is missing')
    try:
        print(check(*args))
    except Missing as problem:
        sys.exit(f'NOT RIGHT: {problem}')


if __name__ == '__main__':
    main()
