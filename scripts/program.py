"""What the tests and the builds for phone and PC share: the game as one C file, the C of native/ for one platform, the
files that are packed. Owner: WS1. These are the steps 3 to 6 and 9 of docs/ARCHITECTURE.md §9.2."""
import concurrent.futures
import hashlib
import json
import os
import re
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_shaders
import contracts
import fetch_toolchain
import steps

ROOT, BUILD = steps.ROOT, steps.BUILD
MODS = ROOT / 'native/mod/build.py'      # of WS2. Everything for the code of mods is built as soon as this file is there
GAME = BUILD / 'gen/game.c'
SANDBOX = BUILD / 'gen/sandbox.c'      # the matter sandbox, a program of its own: src/main/sandbox.goose, docs/plans/matter-sandbox.md
SANDBOX_SHADERS = ('sandbox/', 'matter/', 'common/check/mark.')        # all that it draws and calculates with
MOST_LISTS = 512                       # every growable list reserves address space; a phone has 512 GB of it (§9.2 step 3)
RESERVE = ['--stack-reserve', '256M']
FOLDERS = ('platform', 'vk', 'audio', 'net', 'third', 'gen')
# What decides the simulation: phones and PCs with the same id calculate the same world (§9.2 step 5, §13.1 "world hash").
DECIDES = [f'src/{p}' for p in ('core', 'world', 'solid', 'matter', 'logic', 'session')] + ['native/exact'] + \
          [f'shaders/{p}' for p in ('common', 'world', 'solid', 'matter')] + \
          [f'mods/agon.base/{k}' for k in ('matter', 'parts', 'tools', 'builds', 'rules', 'worlds', 'terrain')]
# Error texts name source files: from the root folder on, never with the folders of the computer that built it.
OPTIMISE = ['-std=gnu11', '-O2', *(['-DAGON_MODS'] if MODS.exists() else []), '-ffp-contract=off', '-fvisibility=hidden', f'-ffile-prefix-map={ROOT}=.']
WARN = ['-Wall', '-Wextra', '-Wno-unused-parameter', '-Wno-missing-field-initializers']


def version():
    return (ROOT / 'version.txt').read_text().strip()


def files_in(folder):
    return sorted(f for f in folder.rglob('*') if f.is_file() and f.name != '.gitkeep' and '__pycache__' not in f.parts) if folder.exists() else []


def identity():
    """native/gen/version.c: the version, and the simulation id."""
    h = hashlib.blake2b(digest_size=32)
    h.update(json.loads((ROOT / 'tools/pins.json').read_text())['goose']['version'].encode())
    for top in DECIDES:
        for file in files_in(ROOT / top):
            h.update(b'\0' + file.relative_to(ROOT).as_posix().encode() + b'\0' + file.read_bytes().replace(b'\r\n', b'\n'))
    steps.write(ROOT / 'native/gen/version.c', '// Made by scripts/program.py: version.txt, and the simulation id (docs/ARCHITECTURE.md §9.2 step 5).\n'
                f'const char build_version[] = "{version()}";\n'
                f'const unsigned char build_simulation[32] = {{ {", ".join(str(b) for b in h.digest())} }};\n')
    return h.hexdigest()


def game(target=GAME):
    """build/gen/game.c and game.h: the whole Goose program with its runtime, without `main`. With SANDBOX: sandbox.c and sandbox.h."""
    contracts.tree()
    goose, root = fetch_toolchain.goose(), contracts.TREE / f'src/main/{target.stem}.goose'
    command = [goose, '--standalone', *RESERVE, '--color', 'never', '--header', target.with_suffix('.h'), '-o', target, root]
    inputs = [*sorted((contracts.TREE / 'src').rglob('*.goose')), goose]
    whole = [*command, 'file names from src/ on']
    if steps.fresh(target, inputs, whole) and target.with_suffix('.h').exists():
        return
    text = steps.run([goose, 'check', '--stacks', '--color', 'never', root], 'checking the game', cwd=contracts.TREE)
    lists = sum(int(n) for n in re.findall(r'^main program: (\d+) data stacks \+ (\d+) global', text, re.M)[0])
    if lists > MOST_LISTS:
        raise steps.Failed(f'the game has {lists} growable lists; a phone has room for {MOST_LISTS} (docs/ARCHITECTURE.md §9.2 step 3)')
    target.parent.mkdir(parents=True, exist_ok=True)
    steps.run(command, 'compiling the game with Goose', cwd=contracts.TREE)
    target.write_text(target.read_text(encoding='utf-8').replace(contracts.TREE.as_posix() + '/', ''), encoding='utf-8')
    steps.made(target, inputs, whole)


def prepare(sandbox=False):
    """Everything that is the same for every platform."""
    with concurrent.futures.ThreadPoolExecutor(3) as pool:
        for job in [pool.submit(game, SANDBOX if sandbox else GAME), pool.submit(build_shaders.build), pool.submit(identity)]:
            job.result()
    if sandbox:
        build_shaders.build(only=SANDBOX_SHADERS)


def headers():
    return ['-I', fetch_toolchain.path('vulkan-headers') / 'include', '-I', fetch_toolchain.path('sdl') / 'include']


def mod_programs(system):
    """The compiler for the code of mods and the library that runs what it made, for one system: linux, windows, android, emulator. None as long as WS2's files are not there."""
    if not MODS.exists():
        return []
    sys.path[:0] = [str(MODS.parent)] if str(MODS.parent) not in sys.path else []
    import build
    return build.build(system)


def mod_source(target):
    """The source of TinyCC and of the library around it, as one file. Its licence asks for it beside every published build."""
    sys.path[:0] = [str(MODS.parent)] if str(MODS.parent) not in sys.path else []
    import build
    return build.source_zip(target)


def native(folder, command, without=(), sandbox=False):
    """Compiles the C of native/ for one platform. Returns the object files. sandbox: the main loop calls the sandbox, without the code of mods, sound and network."""
    if sandbox:
        sources = [f for top in ('platform', 'vk', 'third') for f in sorted((ROOT / 'native' / top).rglob('*.c')) if f.name != 'stb_vorbis.c']
        sources += [ROOT / 'native/gen/version.c', BUILD / 'gen/shaders-sandbox.c']
        options = [o for o in OPTIMISE if o != '-DAGON_MODS'] + ['-DAGON_SANDBOX']
        return steps.compile_c(sources, folder, [*command, *options, *headers()], lambda f: ['-w'] if 'third' in f.parts or 'gen' in f.parts else WARN)
    sources = [f for top in FOLDERS for f in sorted((ROOT / 'native' / top).rglob('*.c')) if f.relative_to(ROOT / 'native').as_posix() not in without]
    if MODS.exists():
        sources.append(MODS.with_name('mod.c'))                     # the other files in that folder belong to agonc and libagonmod
    return steps.compile_c(sources, folder, [*command, *OPTIMISE, *headers()], lambda f: ['-w'] if 'third' in f.parts or 'gen' in f.parts else WARN)


def linux():
    """The compiler for Linux PCs, and the folder with SDL3 and what it needs."""
    command = [*steps.zig(), '-target', steps.LINUX, '-fno-sanitize=undefined', '-D_GNU_SOURCE']
    libraries = BUILD / 'linux-libraries'
    shim, source = libraries / 'libiconv.so.2', ROOT / 'platform/pc/linux/iconv.c'
    make = [*command, '-O2', '-s', '-shared', '-fPIC', '-Wl,-soname,libiconv.so.2', source, '-o', shim]
    libraries.mkdir(parents=True, exist_ok=True)
    if not steps.fresh(shim, [source], make):
        steps.run(make, 'building libiconv.so.2')
        steps.made(shim, [source], make)
    sdl = libraries / 'libSDL3.so.0'
    if not sdl.exists() or sdl.stat().st_size != (fetch_toolchain.path('sdl-linux') / 'lib/libSDL3.so.0').stat().st_size:
        shutil.copyfile(fetch_toolchain.path('sdl-linux') / 'lib/libSDL3.so.0', sdl)
    return command, libraries


def link_linux(target, objects, libraries, command):
    whole = [*command, '-o', target, *objects, libraries / 'libSDL3.so.0', libraries / 'libiconv.so.2', '-lm', '-lpthread', '-ldl', '-Wl,-rpath,$ORIGIN']
    if not steps.fresh(target, objects, whole):
        steps.run(whole, f'linking {Path(target).name}')
        steps.made(target, objects, whole)


def windows():
    """The compiler for Windows PCs, and the folder with SDL3."""
    return [*steps.zig(), '-target', steps.WINDOWS, '-fno-sanitize=undefined'], fetch_toolchain.path('sdl-windows') / 'x86_64-w64-mingw32'


def link_windows(target, objects, sdl, command, window=True):
    whole = [*command, '-s', '-o', target, *objects, sdl / 'lib/libSDL3.dll.a', '-liphlpapi', '-lws2_32', '-lole32', *(['-Wl,--subsystem,windows'] if window else [])]
    if not steps.fresh(target, objects, whole):
        steps.run(whole, f'linking {Path(target).name}')
        steps.made(target, objects, whole)


# ── The files that come with the game: assets/ ──────────────────────────────────────────

def packed(sandbox=False):
    """{'docs/ARCHITECTURE.md': path, ...}: everything below assets/ in the APK and beside the PC program."""
    files = {}
    if sandbox:                                                                      # the documents, and of the base game what its matter needs
        for file in files_in(ROOT / 'docs'):
            files[f'docs/{file.relative_to(ROOT / "docs").as_posix()}'] = file
        for kind in ('matter', 'rules', 'sandbox'):
            for file in files_in(ROOT / 'mods/agon.base' / kind):
                files[f'base/{kind}/{file.name}'] = file
        for name in ('README.md', 'THIRD_PARTY.md', 'version.txt'):
            files[f'docs/{name}'] = ROOT / name
        for file in licences():
            if file.stem in ('Goose', 'SDL3', 'Monocypher', 'miniz', 'stb'):
                files[f'docs/licenses/{file.name}'] = file
        return files
    for inside, folder in (('docs', 'docs'), ('base', 'mods/agon.base'), ('sdk', 'mods/sdk'), ('examples', 'mods/examples'),
                           ('engine/src', 'src'), ('engine/shaders', 'shaders')):
        for file in files_in(ROOT / folder):
            files[f'{inside}/{file.relative_to(ROOT / folder).as_posix()}'] = file
    for name in ('README.md', 'THIRD_PARTY.md', 'version.txt'):
        files[f'docs/{name}'] = ROOT / name
    for file in licences():
        files[f'docs/licenses/{file.name}'] = file
    return files


def licences():
    """The licence text of everything that ships (THIRD_PARTY.md §1), one file each. The About page shows them."""
    third, toolchain = ROOT / 'native/third', fetch_toolchain.path
    sys.path.insert(0, str(ROOT / 'native/mod'))
    import build                                                                     # native/mod/build.py (WS2)
    texts = {
        'Goose': (toolchain('goose') / 'LICENSE').read_text(),
        'SDL3': (toolchain('sdl') / 'LICENSE.txt').read_text(),
        'Monocypher': (third / 'monocypher-LICENSE.txt').read_text(),
        'miniz': (third / 'miniz-LICENSE.txt').read_text(),
        'stb': (third / 'stb_image.h').read_text().rpartition('/*')[2].replace('*/', ''),       # the same in all three files
        'mingw-w64': (toolchain('zig') / 'lib/libc/mingw/COPYING').read_text(errors='replace'),  # start-up code in the Windows program
        **build.licences(),                                                          # TinyCC, glslang: inside agonc and libagonmod
    }
    for name, text in texts.items():
        if len(text) < 400:
            raise steps.Failed(f'the licence text of {name} is missing')
        steps.write(BUILD / f'gen/licenses/{name}.txt', text.strip() + '\n')
    return [BUILD / f'gen/licenses/{name}.txt' for name in texts]


def assets(folder=BUILD / 'assets'):
    """Makes the folder exactly equal to packed()."""
    wanted = packed()
    for file in files_in(folder):
        if file.relative_to(folder).as_posix() not in wanted:
            file.unlink()
    for name, file in wanted.items():
        steps.write(folder / name, file.read_bytes())
    return folder
