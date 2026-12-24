#!/usr/bin/env python3
"""Builds the PC version. Owner: WS1. Steps: docs/ARCHITECTURE.md §9.2.

  build_pc.py            the program for this kind of computer, ready to start in build/pc/<system>/
  build_pc.py linux      for Linux
  build_pc.py windows    for Windows, also on a Linux computer
  build_pc.py all        both, and packed into the root: Agon-v<version>-linux-x64.tar.gz and Agon-v<version>-windows-x64.zip
                         (only the newest pair stays; they are not in Git, because this makes them again)
"""
import gzip
import io
import sys
import tarfile
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import fetch_toolchain
import icons
import program
import steps

SYSTEMS = {'linux': 'linux-x64.tar.gz', 'windows': 'windows-x64.zip'}


def folder(system):
    return steps.BUILD / 'pc' / system


def beside(out, system):
    """The two programs for the code of mods: the compiler, and the library that runs what it made (native/mod/build.py)."""
    for made in program.mod_programs(system):
        steps.write(out / made.name, made.read_bytes())
        (out / made.name).chmod(0o755)


def linux():
    command, libraries = program.linux()
    out, objects = folder('linux'), steps.BUILD / 'obj/linux'
    made = program.native(objects, command)
    made += steps.compile_c([program.GAME], objects, [*command, *program.OPTIMISE], lambda f: ['-w'])
    out.mkdir(parents=True, exist_ok=True)
    program.link_linux(out / 'agon', made, libraries, [*command, '-s'])         # without names, a third smaller
    for name in ('libSDL3.so.0', 'libiconv.so.2'):
        steps.write(out / name, (libraries / name).read_bytes())
    beside(out, 'linux')
    steps.write(out / 'icon.png', icons.make()[1].read_bytes())
    program.assets(out / 'assets')
    return out / 'agon'


def windows():
    command, sdl = program.windows()
    out, objects = folder('windows'), steps.BUILD / 'obj/windows'
    made = program.native(objects, command)
    made += steps.compile_c([program.GAME], objects, [*command, *program.OPTIMISE], lambda f: ['-w'])
    made.append(resources(objects))
    out.mkdir(parents=True, exist_ok=True)
    program.link_windows(out / 'agon.exe', made, sdl, command)
    steps.write(out / 'SDL3.dll', (sdl / 'bin/SDL3.dll').read_bytes())
    beside(out, 'windows')
    program.assets(out / 'assets')
    return out / 'agon.exe'


def resources(objects):
    """Icon, version and settings of agon.exe."""
    source, box, version = steps.ROOT / 'platform/pc/windows', objects / 'resources', program.version()
    steps.write(box / 'agon.rc', (source / 'agon.rc').read_text().replace('VERSION_NUMBERS', version.replace('.', ',') + ',0').replace('VERSION_TEXT', version))
    steps.write(box / 'agon.manifest', (source / 'agon.manifest').read_bytes())
    steps.write(box / 'icon.ico', icons.make()[0].read_bytes())
    inputs, target = [box / 'agon.rc', box / 'agon.manifest', box / 'icon.ico'], box / 'agon.res'
    make = [*steps.zig('rc'), '/fo', target, box / 'agon.rc']
    if not steps.fresh(target, inputs, make):
        steps.run(make, 'packing the icon', cwd=box)
        steps.made(target, inputs, make)
    return target


def pack(system):
    """One file for players: a folder `Agon` with everything inside."""
    target = steps.ROOT / f'Agon-v{program.version()}-{SYSTEMS[system]}'
    program.mod_source(folder(system) / 'agonmod-source.zip')              # THIRD_PARTY.md §4: TinyCC is LGPL, its source goes along
    files = [f for f in program.files_in(folder(system)) if f.suffix not in ('.made', '.pdb')]
    # Fixed times, so that the same sources give the same file.
    if system == 'windows':
        with zipfile.ZipFile(target, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
            for f in files:
                entry = zipfile.ZipInfo(f'Agon/{f.relative_to(folder(system)).as_posix()}', (2026, 1, 1, 0, 0, 0))
                entry.compress_type, entry.external_attr = zipfile.ZIP_DEFLATED, 0o644 << 16
                z.writestr(entry, f.read_bytes())
    else:
        raw = io.BytesIO()
        with tarfile.open(fileobj=raw, mode='w') as t:
            for f in files:
                entry = tarfile.TarInfo(f'Agon/{f.relative_to(folder(system)).as_posix()}')
                data = f.read_bytes()
                entry.size, entry.mode, entry.mtime = len(data), 0o755 if f.name == 'agon' or '.so' in f.name else 0o644, 1767225600
                t.addfile(entry, io.BytesIO(data))
        target.write_bytes(gzip.compress(raw.getvalue(), 9, mtime=0))
    for old in steps.ROOT.glob(f'Agon-v*-{SYSTEMS[system]}'):
        if old != target:
            old.unlink()
    return target


def main():
    want = sys.argv[1:] or ['linux' if sys.platform == 'linux' else 'windows']
    if set(want) - {'linux', 'windows', 'all'}:
        sys.exit(__doc__)
    try:
        with fetch_toolchain.heavy():
            program.prepare()
            for system in SYSTEMS if 'all' in want else want:
                print({'linux': linux, 'windows': windows}[system]())
                if 'all' in want:
                    file = pack(system)
                    print(f'{file.name}: {file.stat().st_size / 1e6:.1f} MB')
    except steps.Failed as problem:
        sys.exit(f'FAILED\n{problem}')


if __name__ == '__main__':
    main()
