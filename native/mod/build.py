#!/usr/bin/env python3
"""Builds the two libraries behind code mods (WS2): libagonc, the compiler of mods, and libagonmod, which runs what it made. docs/MODDING.md §22.

  build.py [linux] [windows] [android] [emulator]     default: linux. The results lie in build/mod/<system>/
  build.py library <system>                           only libagonmod, the one with TinyCC
  build.py source <file.zip>                          the source of libagonmod, as TinyCC's licence asks for (THIRD_PARTY.md §4)

For other scripts: agonc(system) and library(system) build what is missing and give back the file.
"""
import concurrent.futures
import os
import re
import subprocess
import sys
import zipfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent.parent / 'scripts'))
import fetch_toolchain
import steps

ROOT, OUT = steps.ROOT, steps.BUILD / 'mod'
# The source of the pinned Goose, with the TinyCC that belongs to it. To be moved into tools/pins.json (docs/status/ws2.md).
OWN = {'goose-source': {'version': 'v2026.6', 'group': 'build', 'strip': 1, 'only': ['LICENSE', 'src/*', 'stdlib/*', 'third_party/tinycc/*', 'third_party/cute_spirv/LICENSE*'],
                        'url': 'https://github.com/aardappel/goose/archive/refs/tags/v2026.6.tar.gz',
                        'sha256': '310b99af2f80c3ec87417c8e3141dd89735492a56730366a0dee119d2910f0e9'},
       # The front end that glslc uses, for the shader hooks of mods.
       'glslang-source': {'version': '16.7.0', 'group': 'build', 'strip': 1, 'only': ['LICENSE.txt', 'glslang/*', 'SPIRV/*'],
                          'url': 'https://github.com/KhronosGroup/glslang/archive/refs/tags/16.7.0.tar.gz',
                          'sha256': '68b6beb0d4575fdac61b0530a46a427993543124f751fd08954048b4bf6ec04e'}}
if fetch_toolchain.pins.__name__ != 'pins_and_own':
    _pins = fetch_toolchain.pins

    def pins_and_own():
        return {**OWN, **_pins()}
    fetch_toolchain.pins = pins_and_own

LIBRARY = ('std', 'math', 'vec', 'mat', 'quat', 'dictionary', 'slot_pool', 'slice_pool', 'slice_pool_internal', 'regex', 'base64', 'csv')    # as in agonc.goose
# What generated code may call of Goose's runtime. Not here: files, clock, threads, queues, other libraries, ending the program.
NEVER = re.compile(r'gs_(os_\w+|exit|raise_main_stack|stack_stats|dl_bind|hardware_threads|thread_\w+|free_msg|q\w+|trim_memory)')
# One thread at a time uses the compiler of mods. Without locks a job that is stopped in the middle leaves none closed behind it.
ONE = ['-DDISABLE_THREAD_SUPPORT', '-fno-threadsafe-statics']
SYSTEMS = {                                                        # name of the compiler, name of what runs its result, defines for TinyCC
    'linux': ('libagonc.so', 'libagonmod.so', '-DTCC_TARGET_X86_64'),
    'windows': ('agonc.dll', 'agonmod.dll', '-DTCC_TARGET_X86_64', '-DTCC_TARGET_PE'),
    'android': ('libagonc.so', 'libagonmod.so', '-DTCC_TARGET_ARM64'),
    'emulator': ('libagonc.so', 'libagonmod.so', '-DTCC_TARGET_X86_64'),
}


def source():
    return fetch_toolchain.path('goose-source')


def licences():
    """{name: text} of what lies inside agonc and libagonmod beside Goose, for the page Licences (scripts/program.py)."""
    return {'TinyCC': (source() / 'third_party/tinycc/COPYING').read_text(errors='replace'), 'glslang': (fetch_toolchain.path('glslang-source') / 'LICENSE.txt').read_text(errors='replace')}


def compilers(system):
    """The C compiler and the C++ compiler for one system."""
    if system in ('linux', 'windows'):
        target = {'linux': steps.LINUX, 'windows': steps.WINDOWS}[system]
        return tuple([*steps.zig(kind), '-target', target, '-fno-sanitize=undefined', '-w', *(['-fPIC'] if system == 'linux' else [])] for kind in ('cc', 'c++'))
    ndk = fetch_toolchain.path('ndk') / 'toolchains/llvm/prebuilt/linux-x86_64/bin'
    cpu = {'android': 'aarch64', 'emulator': 'x86_64'}[system]
    return tuple([ndk / name, f'--target={cpu}-linux-android29', '-fPIC', '-w'] for name in ('clang', 'clang++'))


def headers():
    """What the CMake files of Goose and TinyCC would write."""
    goose, gen = source(), OUT / 'gen'
    tcc = goose / 'third_party/tinycc'
    names = [m.group(1) for name in ('runtime.h', 'runtime_ext.h') for line in (goose / 'src/runtime' / name).read_text().splitlines()
             if line.startswith('GS_API ') and (m := re.search(r'(gs_\w+)\(', line))]
    steps.write(gen / 'jit_symbols.inc', ''.join(f'GS_JIT_SYMBOL({n})\n' for n in names if not NEVER.fullmatch(n)))
    steps.write(gen / 'config.h', f'#define TCC_VERSION "{(tcc / "VERSION").read_text().strip()}"\n#define CONFIG_TCC_PREDEFS 1\n#define CONFIG_TCC_BACKTRACE 0\n'
                '#define CONFIG_TCC_BCHECK 0\n#define CONFIG_TCC_SYSINCLUDEPATHS ""\n#define CONFIG_TCC_CRTPREFIX ""\n#define CONFIG_TCC_LIBPATHS ""\n')
    steps.write(gen / 'setjmp.h', '// The header of Windows defines longjmp anew each time it is included. Inside unit.c the way out is leave().\n'
                '#include_next <setjmp.h>\n#ifdef AGON_LEAVE\n#undef longjmp\n#define longjmp(buffer, value) leave()\n#endif\n')
    tool = OUT / 'tools/c2str'                                     # TinyCC's own: its first definitions as a text inside the library
    command = [*steps.zig(), '-w', '-DC2STR', tcc / 'conftest.c', '-o', tool]
    if not steps.fresh(tool, [], command):
        tool.parent.mkdir(parents=True, exist_ok=True)
        steps.run(command, 'building c2str')
        steps.made(tool, [], command)
    if not (gen / 'tccdefs_.h').exists():
        steps.run([tool, tcc / 'include/tccdefs.h', gen / 'tccdefs_.h'], 'c2str')
    return gen


def program():
    """build/mod/agonc.c: agonc.goose with everything it carries inside."""
    stage, target = OUT / 'stage', OUT / 'agonc.c'
    files = {'agonc.goose': HERE / 'agonc.goose', 'loader.goose': HERE / 'loader.goose', 'explain.goose': HERE / 'explain.goose', 'words.goose': ROOT / 'src/data/words.goose', 'fields.goose': ROOT / 'src/data/fields.goose',
             'agon.goose': ROOT / 'mods/sdk/agon.goose', **{f'lib/{n}.goose': source() / f'stdlib/{n}.goose' for n in LIBRARY}}
    for name, file in files.items():
        steps.write(stage / name, file.read_bytes())
    command = [fetch_toolchain.goose(), '--standalone', '--color', 'never', '--header', OUT / 'agonc_work.h', stage / 'agonc.goose', '-o']           # with a header: without a C main
    if not steps.fresh(target, [stage / n for n in files], command):
        part = target.with_name(f'agonc.{os.getpid()}.c')          # another build may be reading the old one
        steps.run([*command, part], 'compiling agonc.goose')
        part.replace(target)
        steps.made(target, [stage / n for n in files], command)
    return target


def engine_shaders():
    """build/mod/gen/engine_shaders.inc: all shaders of the engine as text, for the hooks of mods."""
    def quoted(text):                                              # Windows compilers want short texts, so one for each line
        return '\n'.join('"' + line.replace('\\', '\\\\').replace('"', '\\"').replace('??', '?\\?') + '\\n"' for line in text.split('\n'))
    folder = ROOT / 'shaders'
    files = sorted(f for f in folder.rglob('*') if f.suffix in ('.comp', '.vert', '.frag', '.glsl') and 'check' not in f.relative_to(folder).parts)
    rows = ''.join(f'{{"{f.relative_to(folder).as_posix()}",\n{quoted(f.read_text(encoding="utf-8"))}}},\n' for f in files)
    steps.write(OUT / 'gen/engine_shaders.inc', f'struct EngineShader {{ const char *name, *text; }};\nconst EngineShader ENGINE_SHADERS[] = {{\n{rows}}};\n')
    return OUT / 'gen'


def glslang(system, cxx):
    """The objects of glslang for one system: no HLSL, no optimizer."""
    root, gen = fetch_toolchain.path('glslang-source'), OUT / 'gen'
    major, minor, patch = OWN['glslang-source']['version'].split('.')
    steps.write(gen / 'glslang/build_info.h', f'#define GLSLANG_VERSION_MAJOR {major}\n#define GLSLANG_VERSION_MINOR {minor}\n#define GLSLANG_VERSION_PATCH {patch}\n#define GLSLANG_VERSION_FLAVOR ""\n')
    files = [*root.glob('glslang/GenericCodeGen/*.cpp'), *root.glob('glslang/MachineIndependent/**/*.cpp'), root / 'glslang/ResourceLimits/ResourceLimits.cpp',
             *(root / 'SPIRV' / f'{n}.cpp' for n in ('GlslangToSpv', 'InReadableOrder', 'Logger', 'SpvBuilder', 'SpvPostProcess', 'doc')),
             root / 'glslang/OSDependent' / ('Windows' if system == 'windows' else 'Unix') / 'ossource.cpp']
    return [(f, OUT / system / 'glslang' / f'{f.stem}.o', [*cxx, *ONE, '-std=c++17', '-Os', '-fno-rtti', '-fno-exceptions', f'-I{root}', f'-I{gen}']) for f in sorted(files)]


def link(target, objects, command):
    if not steps.fresh(target, objects, command):
        steps.run(command, f'linking {Path(target).name}')
        steps.made(target, objects, command)
    return target


def compiler(system):
    """The objects of the compiler of mods for one system, and what they need."""
    c, cxx = compilers(system)
    folder, goose = OUT / system, source()
    small = ['-ffunction-sections', '-fdata-sections', '-fvisibility=hidden']
    include = [f'-I{goose / "src"}', f'-I{ROOT / "native"}']
    glsl = fetch_toolchain.path('glslang-source')
    parts = [(f, o, [*command, *small]) for f, o, command in glslang(system, cxx)]
    parts += [(HERE / 'shaders.cpp', folder / 'shaders.o', [*cxx, *ONE, '-std=c++20', '-O1', *small, f'-I{engine_shaders()}', f'-I{glsl}']),
              *((ROOT / f'native/{f}.c', folder / f'{Path(f).name}.o', [*c, '-std=gnu11', '-O2', *small]) for f in ('exact/exact', 'vk/spirv'))]
    with concurrent.futures.ThreadPoolExecutor(os.cpu_count() or 2) as pool:         # the compiler of Goose is one large file: a minute
        jobs = [pool.submit(steps.compile_one, HERE / 'compiler.cpp', folder / 'compiler.o', [*cxx, *ONE, '-std=c++20', '-O1', '-mllvm', '-inline-threshold=30', *small, *include]),
                pool.submit(lambda: (program(), steps.compile_one(HERE / 'inside.c', folder / 'inside.o', [*c, '-std=gnu11', '-O1', '-D_GNU_SOURCE', *small])))]
        jobs += [pool.submit(steps.compile_one, *part) for part in parts]
        for job in jobs:
            job.result()
    return [folder / 'inside.o', folder / 'compiler.o', *(o for _, o, _ in parts)]


def agonc(system='linux'):
    """The compiler of mods for one system: a library that works inside the game."""
    _, cxx = compilers(system)
    objects, target, names = compiler(system), OUT / system / SYSTEMS[system][0], OUT / 'gen/agonc.map'
    steps.write(names, '{ global: agonc; local: *; };\n')         # its heap and its C++ library stay inside: a graphics driver has functions of the same names
    more = {'linux': ['-lpthread', '-ldl', '-lm', '-Wl,-soname,libagonc.so', '-Wl,-z,defs', f'-Wl,--version-script={names}'], 'windows': [],
            'android': ['-static-libstdc++', '-Wl,-z,max-page-size=16384', '-Wl,-soname,libagonc.so', '-Wl,--no-undefined', f'-Wl,--version-script={names}', '-lm', '-ldl']}[system.replace('emulator', 'android')]
    return link(target, objects, [*cxx, '-shared', '-s', '-Wl,--gc-sections', '-o', target, *objects, *more])


def alone(system='linux', folder=None, more=None):
    """The same as a program, agonc <job> <folder>: for the tests."""
    c, cxx = compilers(system)
    objects, folder = compiler(system), Path(folder or OUT / system)
    steps.compile_one(HERE / 'alone.c', OUT / system / 'alone.o', [*c, '-std=gnu11', '-O1'])
    more = more or {'linux': ['-lpthread', '-ldl', '-lm'], 'windows': ['-static'], 'android': ['-static-libstdc++', '-Wl,-z,max-page-size=16384', '-pie', '-lm', '-ldl']}[system.replace('emulator', 'android')]
    target = folder / ('agonc.exe' if system == 'windows' else 'agonc')
    objects = [OUT / system / 'alone.o', *objects]
    return link(target, objects, [*cxx, '-s', '-Wl,--gc-sections', '-o', target, *objects, *more])


def library(system='linux'):
    """libagonmod for one system: TinyCC and a runtime of Goose for the mods."""
    c, _ = compilers(system)
    folder, goose, gen = OUT / system, source(), headers()
    tcc = goose / 'third_party/tinycc'
    hidden = ['-O2', '-fvisibility=hidden']
    steps.compile_one(tcc / 'libtcc.c', folder / 'libtcc.o', [*c, '-std=gnu99', *hidden, *SYSTEMS[system][2:], '-DONE_SOURCE=1', f'-I{gen}', f'-I{tcc}'])
    steps.compile_one(HERE / 'unit.c', folder / 'unit.o', [*c, '-std=gnu11', *hidden, '-fno-omit-frame-pointer', '-D_GNU_SOURCE', f'-I{gen}', f'-I{goose / "src"}', f'-I{tcc}'])
    objects = [folder / 'libtcc.o', folder / 'unit.o']
    if system == 'windows':
        steps.compile_one(tcc / 'win32/lib/chkstk.S', folder / 'chkstk.o', [*c, '-D__chkstk=agon_chkstk'])
        objects.append(folder / 'chkstk.o')
    more = {'linux': ['-lpthread', '-ldl', '-lm', '-Wl,-soname,libagonmod.so', '-Wl,-z,defs'], 'windows': [],        # with -static zig would make an archive
            'android': ['-Wl,-z,max-page-size=16384', '-Wl,-soname,libagonmod.so', '-Wl,--no-undefined', '-lm', '-ldl']}[system.replace('emulator', 'android')]
    target = folder / SYSTEMS[system][1]
    return link(target, objects, [*c, '-shared', '-s', '-o', target, *objects, *more])


def build(system):
    with concurrent.futures.ThreadPoolExecutor(2) as pool:
        return [job.result() for job in [pool.submit(agonc, system), pool.submit(library, system)]]


READ_ME = """The source of libagonmod, the part of Agon {version} that turns code mods into machine code.

It contains TinyCC (LGPL-2.1, folder tinycc/, unchanged from Goose {goose}). You may change it, build the library again and put it
into the game in place of the one that came with it:

  python3 native/mod/build.py library android        (or linux, windows; needs Python 3 on Linux and the internet)

It fetches the compilers named in tools/pins.json and builds build/mod/<system>/libagonmod.so (agonmod.dll). Without a change it is the same
file, bit for bit, as lib/arm64-v8a/libagonmod.so in the APK of this version.
To build with your own TinyCC, change the files in the folder that `python3 scripts/fetch_toolchain.py path zig` stands beside, named
goose-source-..., in third_party/tinycc.
"""


def source_zip(target):
    """THIRD_PARTY.md §4: TinyCC as used, all of native/mod/, the pins, and what builds the library."""
    goose, version = source(), (ROOT / 'version.txt').read_text().strip()
    files = {f'tinycc/{f.relative_to(goose / "third_party/tinycc").as_posix()}': f for f in sorted((goose / 'third_party/tinycc').rglob('*')) if f.is_file()}
    files.update({f'goose/{n}': goose / n for n in ('LICENSE', 'src/jit_runtime.c', 'src/jit_runtime.h')})
    files.update({f'goose/src/runtime/{f.name}': f for f in sorted((goose / 'src/runtime').iterdir())})
    for f in [*sorted(HERE.glob('*')), ROOT / 'native/abi.h', ROOT / 'src/data/words.goose', ROOT / 'src/data/fields.goose', ROOT / 'mods/sdk/agon.goose', ROOT / 'tools/pins.json',
              ROOT / 'scripts/steps.py', ROOT / 'scripts/fetch_toolchain.py', ROOT / 'THIRD_PARTY.md', ROOT / 'version.txt']:
        if f.is_file() and f.name != '.gitkeep':
            files[f.relative_to(ROOT).as_posix()] = f
    Path(target).parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(target, 'w') as z:
        def add(name, data):
            entry = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
            entry.compress_type, entry.external_attr = zipfile.ZIP_DEFLATED, 0o644 << 16
            z.writestr(entry, data)
        add('README.txt', READ_ME.format(version=version, goose=OWN['goose-source']['version']))
        for name, file in sorted(files.items()):
            add(name, file.read_bytes())
    return target


def main():
    args = sys.argv[1:] or ['linux']
    if args[0] == 'source' and len(args) == 2:
        print(source_zip(args[1]))
        return
    if args[0] == 'library' and len(args) == 2 and args[1] in SYSTEMS:                      # only the one with TinyCC
        print(library(args[1]))
        return
    if any(a not in SYSTEMS for a in args):
        sys.exit(__doc__)
    try:
        for system in args:
            for file in build(system):
                print(f'{file} ({file.stat().st_size / 1e6:.1f} MB)')
    except steps.Failed as problem:
        sys.exit(f'FAILED\n{problem}')


if __name__ == '__main__':
    main()
