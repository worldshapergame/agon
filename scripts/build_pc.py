#!/usr/bin/env python3
"""Builds the PC version. Owner: WS1. Steps: docs/ARCHITECTURE.md §9.3.

  build_pc.py            the program for this kind of computer, ready to start in build/pc/<system>/
  build_pc.py linux      for Linux
  build_pc.py windows    for Windows, also on a Linux computer
  build_pc.py all        both, and packed: build/Agon-v<version>-linux.tar.gz and build/Agon-v<version>-windows.zip
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import fetch_toolchain
import program
import steps


def linux():
    command, libraries = program.linux()
    out = steps.BUILD / 'pc/linux'
    objects = program.native(steps.BUILD / 'obj/linux', command)
    objects += steps.compile_c([program.GAME], steps.BUILD / 'obj/linux', [*command, *program.OPTIMISE], lambda f: ['-w'])
    out.mkdir(parents=True, exist_ok=True)
    program.link_linux(out / 'agon', objects, libraries, command)
    for name in ('libSDL3.so.0', 'libiconv.so.2'):
        steps.write(out / name, (libraries / name).read_bytes())
    program.assets(out / 'assets')
    return out / 'agon'


def main():
    want = sys.argv[1:] or ['linux' if sys.platform == 'linux' else 'windows']
    try:
        with fetch_toolchain.heavy():
            program.prepare()
            for system in want:
                print({'linux': linux}[system]())
    except steps.Failed as problem:
        sys.exit(f'FAILED\n{problem}')


if __name__ == '__main__':
    main()
