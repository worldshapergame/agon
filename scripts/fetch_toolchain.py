#!/usr/bin/env python3
"""Downloads and checks everything the builds need, in the exact versions of tools/pins.json. Owner: WS1.

  fetch_toolchain.py [group ...]    default: build and test
  fetch_toolchain.py path <name>    prints the folder of one part and fetches it if needed
  fetch_toolchain.py third          brings native/third/ to the pinned versions

Groups: always (Goose), build (phone and PC), test (Vulkan and a screen in software), third (C sources that are part of
the game; they lie in native/third/), try (Wine and the Android emulator, to try finished builds).

One shared folder for all chats of a machine: <temp>/agon-toolchain/<hash of the pins>/<name>. The parts themselves lie
once in <temp>/agon-toolchain/parts/, so a changed pin downloads only what changed. `with heavy():` lets heavy steps of
several chats run one after the other.
"""
import concurrent.futures
import contextlib
import fnmatch
import hashlib
import json
import os
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.request
import zipfile
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PINS_FILE = ROOT / 'tools/pins.json'
BASE = Path(os.environ.get('AGON_TOOLCHAIN', Path(tempfile.gettempdir()) / 'agon-toolchain'))
GROUPS = ['always', 'build', 'test', 'third', 'try']


def pins():
    return json.loads(PINS_FILE.read_text(encoding='utf-8'))


def pin(name):
    """One pin with the values of this kind of computer filled in."""
    p = dict(pins()[name])
    p.update(p.pop(sys.platform, {}))
    return p


def shared(path):
    """A folder that every chat of this machine may use and add to."""
    path.mkdir(parents=True, exist_ok=True)
    with contextlib.suppress(PermissionError):
        path.chmod(0o2775)
    return path


@contextlib.contextmanager
def lock(name):
    shared(BASE)
    file = BASE / f'{name}.lock'
    handle = os.open(file, os.O_RDWR | os.O_CREAT, 0o666)
    with contextlib.suppress(PermissionError):
        os.chmod(file, 0o666)
    try:
        if os.name == 'nt':
            import msvcrt
            while True:
                try:
                    msvcrt.locking(handle, msvcrt.LK_LOCK, 1)
                    break
                except OSError:
                    time.sleep(1)
        else:
            import fcntl
            fcntl.flock(handle, fcntl.LOCK_EX)
        yield
    finally:
        os.close(handle)


_heavy = 0


@contextlib.contextmanager
def heavy():
    """Only one heavy step at a time on this machine. May be nested."""
    global _heavy
    if _heavy or os.environ.get('AGON_HEAVY'):
        yield
        return
    with lock('heavy'):
        _heavy += 1
        os.environ['AGON_HEAVY'] = '1'
        try:
            yield
        finally:
            _heavy -= 1
            os.environ.pop('AGON_HEAVY', None)


def download(url, sha256, to):
    for attempt in range(4):
        try:
            digest = hashlib.sha256()
            request = urllib.request.Request(url, headers={'User-Agent': 'agon-toolchain'})
            with urllib.request.urlopen(request, timeout=60) as source, open(to, 'wb') as out:
                while block := source.read(1 << 20):
                    digest.update(block)
                    out.write(block)
            break
        except OSError as error:
            if attempt == 3:
                raise SystemExit(f'cannot download {url}: {error}')
            time.sleep(3 * (attempt + 1))
    if digest.hexdigest() != sha256:
        to.unlink()
        sys.exit(f'{url}\n  has SHA-256 {digest.hexdigest()}\n  but tools/pins.json says {sha256}. Nothing was unpacked.')


def inside(name, strip, only, never):
    """The path an entry gets, or None. Never outside the target folder."""
    parts = [p for p in name.replace('\\', '/').split('/') if p not in ('', '.')]
    if '..' in parts or len(parts) <= strip:
        return None
    path = '/'.join(parts[strip:])
    if only and not any(fnmatch.fnmatch(path, o) for o in only):
        return None
    if any(fnmatch.fnmatch(path, n) for n in never):
        return None
    return path


def qcow2(source, size, out):
    """Writes a disk image as QEMU's compressed kind (qcow2), while it is being read: half the space, and it starts as fast."""
    cluster, entries = 1 << 16, 1 << 13
    count = (size + cluster - 1) // cluster
    tables = [[0] * entries for _ in range((count + entries - 1) // entries)]
    at = cluster * (2 + len(tables))                         # head, list of tables, tables; then the pieces, one after the other
    uses = {}

    def squeeze(block):
        if block.count(0) == len(block):
            return b''
        press = zlib.compressobj(6, zlib.DEFLATED, -12)
        return press.compress(block.ljust(cluster, b'\0')) + press.flush()

    out.seek(at)
    with concurrent.futures.ThreadPoolExecutor(os.cpu_count() or 2) as pool:
        number = 0
        while blocks := [b for b in (source.read(cluster) for _ in range(256)) if b]:
            for data in pool.map(squeeze, blocks):
                if data:
                    sectors = (at + len(data) - 1) // 512 - at // 512
                    tables[number // entries][number % entries] = 1 << 62 | sectors << 54 | at
                    for c in range((at & ~511) // cluster, ((at & ~511) + (sectors + 1) * 512 - 1) // cluster + 1):
                        uses[c] = uses.get(c, 0) + 1
                    out.write(data)
                    at += len(data)
                number += 1
    counts = (at + cluster - 1) // cluster * cluster         # how often each part of the file is used
    parts = counts // cluster + 1
    lists = (parts + 1 + cluster // 2 - 1) // (cluster // 2)
    for c in [*range(2 + len(tables)), *range(counts // cluster, counts // cluster + 1 + lists)]:
        uses[c] = 1
    out.seek(counts)
    out.write(b''.join((counts + cluster * (1 + i)).to_bytes(8, 'big') for i in range(lists)).ljust(cluster, b'\0'))
    out.write(b''.join(uses.get(c, 0).to_bytes(2, 'big') for c in range(lists * cluster // 2)))
    out.seek(0)
    out.write(struct.pack('>4sIQIIQIIQQIIQ', b'QFI\xfb', 2, 0, 0, 16, size, 0, len(tables), cluster, counts, 1, 0, 0))
    out.seek(cluster)
    out.write(b''.join((1 << 63 | cluster * (2 + i)).to_bytes(8, 'big') for i in range(len(tables))))
    for i, table in enumerate(tables):
        out.seek(cluster * (2 + i))
        out.write(b''.join(e.to_bytes(8, 'big') for e in table))


def unpack(archive, name, target, p):
    strip, only, never = p.get('strip', 0), p.get('only', []), p.get('never', [])
    if name.endswith(('.zip', '.whl', '.aar')):
        with zipfile.ZipFile(archive) as z:
            for entry in z.infolist():
                path = inside(entry.filename, strip, only, never)
                if not path or entry.is_dir():
                    continue
                to, mode = target / path, entry.external_attr >> 16
                to.parent.mkdir(parents=True, exist_ok=True)
                if (mode & 0o170000) == 0o120000:
                    os.symlink(z.read(entry).decode(), to)
                    continue
                with z.open(entry) as source, open(to, 'wb') as out:
                    if path in p.get('disks', []):
                        qcow2(source, entry.file_size, out)
                        continue
                    while block := source.read(1 << 16):
                        if block.count(0) == len(block):       # disk images are half empty: leave holes
                            out.seek(len(block), 1)
                        else:
                            out.write(block)
                    out.truncate(entry.file_size)
                to.chmod(0o755 if mode & 0o111 or '/bin/' in f'/{path}' or name.endswith('.whl') else 0o644)
    elif name.endswith('.conda'):                              # a zip with zstd tars inside
        with tempfile.TemporaryDirectory(dir=target.parent) as box, zipfile.ZipFile(archive) as z:
            for inner in z.namelist():
                if inner.endswith('.tar.zst'):
                    tar = Path(box) / 'inner.tar'
                    with open(tar, 'wb') as out:
                        subprocess.run(['zstd', '-dqc'], input=z.read(inner), stdout=out, check=True)
                    unpack(tar, 'inner.tar', target, p)
    elif name.endswith('.deb'):
        with tempfile.TemporaryDirectory(dir=target.parent) as box:
            subprocess.run(['dpkg-deb', '-x', str(archive), box], check=True)
            for pattern in never:
                for old in Path(box).glob(pattern):
                    shutil.rmtree(old) if old.is_dir() and not old.is_symlink() else old.unlink()
            shutil.copytree(box, target, symlinks=True, dirs_exist_ok=True)
    elif '.tar' in name or name.endswith('.tgz'):
        with tarfile.open(archive) as t:
            for entry in t:
                path = inside(entry.name, strip, only, never)
                if not path or entry.isdir():
                    continue
                entry.name = path
                if entry.islnk():
                    entry.linkname = inside(entry.linkname, strip, [], []) or path
                t.extract(entry, target, filter='tar')
    else:
        shutil.copy(archive, target / name)


def path(name):
    """The folder of a part; fetches it on first use."""
    p = pin(name)
    files = p.get('files') or [p]
    key = hashlib.sha256(json.dumps([name, files, p.get('strip'), p.get('only'), p.get('never'), *([p['disks']] if 'disks' in p else [])], sort_keys=True).encode()).hexdigest()[:8]
    part = BASE / 'parts' / f'{name}-{p["version"]}-{key}'
    if not part.exists():
        umask = os.umask(0o022)
        try:
            with lock(f'fetch-{name}'):
                if not part.exists():
                    print(f'fetching {name} {p["version"]}', file=sys.stderr, flush=True)
                    shared(BASE / 'parts')
                    box = Path(tempfile.mkdtemp(prefix=f'.{name}-', dir=BASE / 'parts'))
                    (box / 'part').mkdir()
                    with concurrent.futures.ThreadPoolExecutor(8) as pool:
                        list(pool.map(lambda i: download(files[i]['url'], files[i]['sha256'], box / f'download-{i}'), range(len(files))))
                    for i, file in enumerate(files):
                        unpack(box / f'download-{i}', file['url'].split('/')[-1], box / 'part', p)
                        (box / f'download-{i}').unlink()
                    (box / 'part').rename(part)
                    box.rmdir()
        finally:
            os.umask(umask)
    link = shared(BASE / hashlib.sha256(PINS_FILE.read_bytes()).hexdigest()[:16]) / name
    if os.name != 'nt' and not link.exists():
        with contextlib.suppress(FileExistsError):
            link.symlink_to(part)
    return part


def goose():
    os.environ.setdefault('GOOSE_HOME', str(ROOT / 'build/goose-home'))
    return path('goose') / ('goose.exe' if os.name == 'nt' else 'goose')


def third():
    """Copies the pinned C sources into native/third/, unchanged, with their licences."""
    for name, p in pins().items():
        if p['group'] != 'third':
            continue
        for file in sorted(path(name).rglob('*')):
            if file.is_file():
                leaf = f'{name}-LICENSE.txt' if file.name.startswith('LICEN') else file.name
                shutil.copyfile(file, ROOT / 'native/third' / leaf)
                print('native/third/' + leaf)


def main():
    args = sys.argv[1:]
    if args[:1] == ['path'] and len(args) == 2:
        print(path(args[1]))
        return
    if args == ['third']:
        third()
        return
    wanted = args or ['build', 'test']
    if bad := [a for a in wanted if a not in GROUPS]:
        sys.exit(f'unknown group {bad[0]}; groups are {", ".join(GROUPS)}')
    names = [name for name, p in pins().items() if p['group'] == 'always' or p['group'] in wanted]
    os.umask(0o022)
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        for name, folder in zip(names, pool.map(path, names)):
            print(f'{name:20} {pin(name)["version"]:14} {folder}')


if __name__ == '__main__':
    main()
