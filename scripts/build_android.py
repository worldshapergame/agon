#!/usr/bin/env python3
"""Builds the APK. Owner: WS1. The steps are numbered as in docs/ARCHITECTURE.md §9.2.

  build_android.py             the next version, if the root already has an APK of the one in version.txt
  build_android.py --next      always the next version, also when no APK lies in the root: landing (land.py)
  build_android.py --no-bump   the version stays: test runs, and as long as the version is held
  build_android.py --try       only build/Agon-try.apk: what lies in the root was tested and landed, and stays as it is
  build_android.py --emulator  for the emulator on a PC (x86-64): build/Agon-emulator.apk; the root stays as it is
  build_android.py --all       both, from one run

Which program: the matter sandbox (src/main/sandbox.goose, docs/plans/matter-sandbox.md): a tray with real matter and nothing else of the game.
With --game it is the whole game (src/main/game.goose), as up to version 0.0.30. Both have the same app id, so one replaces the other on a phone.

Key: without anything else a debug key that every computer makes in the same way, so that each build installs over the last
one. It is no secret: anyone can make it. For a release set AGON_KEYSTORE, AGON_KEYSTORE_PASS and AGON_KEY_ALIAS.
"""
import concurrent.futures
import datetime
import hashlib
import os
import re
import shutil
import subprocess
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_source
import fetch_toolchain
import program
import steps

ROOT, OUT = steps.ROOT, steps.BUILD / 'android'
PACKAGE, LEAST, TARGET = 'com.brainiac.agon', 29, 36
PHONE, EMULATOR = 'arm64-v8a', 'x86_64'
CPU = {PHONE: 'aarch64', EMULATOR: 'x86_64'}
SDL_WITHOUT = ('GPU', 'RENDER', 'CAMERA', 'OPENGL', 'OPENGLES', 'DISKAUDIO', 'VIRTUAL_JOYSTICK', 'STATIC', 'TESTS', 'TEST_LIBRARY', 'EXAMPLES', 'ANDROID_JAR', 'INSTALL')
READ_FIRST = """# Agon {version}

This file package is an Android app: Agon, a sandbox game in which everything is matter that can be shaped, broken, melted
and wired up. It is made of Goose, C and shaders. Whoever reads this to understand or change the game, person or AI:

1. `assets/docs/READ_FIRST.md` says how the documents hang together. Start there.
2. `assets/docs/ARCHITECTURE.md` is the design, `assets/docs/MODDING.md` says how to change anything with a mod.
3. `assets/engine/` is the source of the engine (Goose and GLSL), `assets/base/` the data of the game, `assets/examples/`
   finished mods, `assets/sdk/` what mods are written against.

Simulation id: {simulation}. Two devices with the same id calculate the same world and can play together.
"""
READ_FIRST_SANDBOX = """# Agon {version}: the matter sandbox

This file package is an Android app: one tray in which water, sand, rubber, wood, fire and all the other matter of Agon can be poured, thrown, heated and cut.
Nothing else of the game is in it. It is made of Goose, C and shaders. Whoever reads this to understand or change it, person or AI:

1. `assets/docs/plans/matter-sandbox.md` says what this program is, how it is built, what was measured and what was not.
2. `assets/docs/READ_FIRST.md` says how the documents hang together; `assets/docs/ARCHITECTURE.md` is the design of the whole game.
3. `assets/base/matter/` holds the materials as text. The source is in the repository of Agon: `src/main/sandbox.goose`, `src/sandbox`, `src/matter`, `shaders/matter`, `shaders/sandbox`.

Simulation id: {simulation}. Two devices with the same id calculate the same matter.
"""


def tool(name):
    return fetch_toolchain.path('android-build-tools') / name


def java_env():
    java = fetch_toolchain.path('java')
    return dict(os.environ, JAVA_HOME=str(java), PATH=f'{java / "bin"}{os.pathsep}{os.environ["PATH"]}')


# ── 7. The libraries ────────────────────────────────────────────────────────────────────

def sdl(abi):
    """libSDL3.so from the pinned source, without the parts that Agon never uses."""
    folder, source, ndk = OUT / f'sdl-{abi}', fetch_toolchain.path('sdl'), fetch_toolchain.path('ndk')
    cmake = fetch_toolchain.path('cmake') / 'cmake/data/bin/cmake'
    ninja = next(f for f in fetch_toolchain.path('ninja').rglob('ninja*') if f.is_file() and f.stem == 'ninja' and os.access(f, os.X_OK))
    target = folder / 'libSDL3.so'
    configure = [cmake, '-G', 'Ninja', f'-DCMAKE_MAKE_PROGRAM={ninja}', f'-DCMAKE_TOOLCHAIN_FILE={ndk}/build/cmake/android.toolchain.cmake', f'-DANDROID_ABI={abi}',
                 f'-DANDROID_PLATFORM=android-{LEAST}', '-DCMAKE_BUILD_TYPE=Release', '-DSDL_SHARED=ON', *(f'-DSDL_{part}=OFF' for part in SDL_WITHOUT),
                 f'-DCMAKE_C_FLAGS=-ffile-prefix-map={source}=SDL3 -ffile-prefix-map={folder}=.', '-DCMAKE_SHARED_LINKER_FLAGS=-Wl,--build-id=none', '-B', folder, source]
    if not steps.fresh(target, [], configure):
        shutil.rmtree(folder, ignore_errors=True)
        steps.run(configure, 'preparing SDL3 for Android')
        steps.run([cmake, '--build', folder, '-j', '3'], 'building SDL3 for Android')
        steps.made(target, [], configure)
    return target


def libraries(abi, sandbox):
    """Everything below lib/<abi>/ in the APK: {'libagon.so': path, ...}."""
    ndk = fetch_toolchain.path('ndk') / 'toolchains/llvm/prebuilt/linux-x86_64/bin'
    clang = [ndk / 'clang', f'--target={CPU[abi]}-linux-android{LEAST}', '-fPIC']
    objects = OUT / (f'obj-sandbox-{abi}' if sandbox else f'obj-{abi}')
    with concurrent.futures.ThreadPoolExecutor(2) as pool:
        ready = pool.submit(sdl, abi)
        list_ = program.native(objects, clang, sandbox=sandbox)
        list_ += steps.compile_c([program.SANDBOX if sandbox else program.GAME], objects, [*clang, *program.OPTIMISE], lambda f: ['-w'])
        ready = ready.result()
    whole = OUT / (f'whole-sandbox-{abi}' if sandbox else f'whole-{abi}') / 'libagon.so'                  # with names: to read crash reports (llvm-symbolizer)
    whole.parent.mkdir(parents=True, exist_ok=True)
    link = [*clang, '-shared', '-o', whole, *list_, ready, '-lvulkan', '-landroid', '-llog', '-lm', '-ldl', '-Wl,-z,max-page-size=16384', '-Wl,-soname,libagon.so',
            '-Wl,--no-undefined', '-Wl,--gc-sections', '-Wl,--build-id']
    if not steps.fresh(whole, [*list_, ready], link):
        steps.run(link, 'linking libagon.so')
        steps.made(whole, [*list_, ready], link)
    out = {}
    for name, file in (('libagon.so', whole), ('libSDL3.so', ready)):
        small = OUT / (f'lib-sandbox-{abi}' if sandbox else f'lib-{abi}') / name
        strip = [ndk / 'llvm-strip', '--strip-unneeded', '-o', small, file]
        if not steps.fresh(small, [file], strip):
            small.parent.mkdir(parents=True, exist_ok=True)
            steps.run(strip, f'making {name} smaller')
            steps.made(small, [file], strip)
        out[name] = small
    if sandbox:                                              # it runs no code of mods
        return out
    for made in program.mod_programs('android' if abi == PHONE else 'emulator'):       # libagonc.so and libagonmod.so, already small
        out[made.name] = made
    return out


# ── 8. and 9. Java, resources, manifest ─────────────────────────────────────────────────

def shell(version):
    """The APK without libraries, documents and signature. Returns (resources, classes.dex)."""
    android = fetch_toolchain.path('android-platform') / 'android.jar'
    platform, folder = ROOT / 'platform/android', OUT / 'shell'
    resources, packed, classes, dex = folder / 'res.zip', folder / 'base.apk', folder / 'classes', folder / 'dex'
    java = sorted(platform.glob('java/*.java')) + sorted((fetch_toolchain.path('sdl') / 'android-project/app/src/main/java').rglob('*.java'))
    major, minor, build = (int(n) for n in version.split('.'))
    inputs = [*program.files_in(platform), *java]
    command = ['aapt2', 'javac', 'd8', version, LEAST, TARGET, android, steps.sha(Path(__file__).read_bytes())]
    if steps.fresh(packed, inputs, command) and (dex / 'classes.dex').exists():
        return packed, dex / 'classes.dex'
    shutil.rmtree(folder, ignore_errors=True)
    for f in (classes, dex, folder / 'gen'):
        f.mkdir(parents=True)
    steps.run([tool('aapt2'), 'compile', '--dir', platform / 'res', '-o', resources], 'aapt2 compile')
    steps.run([tool('aapt2'), 'link', '-I', android, '--manifest', platform / 'AndroidManifest.xml', '--java', folder / 'gen', '--min-sdk-version', LEAST, '--target-sdk-version', TARGET,
               '--version-code', major * 1000000 + minor * 1000 + build, '--version-name', version, '-o', packed, resources], 'aapt2 link')
    java += sorted((folder / 'gen').rglob('*.java'))
    env = java_env()
    steps.run([fetch_toolchain.path('java') / 'bin/javac', '-nowarn', '-Xlint:-options', '--release', '8', '-classpath', android, '-d', classes, *java], 'javac', env=env)
    steps.run([tool('d8'), '--release', '--min-api', LEAST, '--lib', android, '--output', dex, *sorted(classes.rglob('*.class'))], 'd8', env=env)
    steps.made(packed, inputs, command)
    return packed, dex / 'classes.dex'


# ── 10. and 11. One file, aligned and signed ────────────────────────────────────────────

def pack(target, abi, version, simulation, sandbox):
    base, dex = shell(version)
    libs = libraries(abi, sandbox)
    loose = OUT / f'loose-{abi}.apk'
    then = (2026, 1, 1, 0, 0, 0)                             # the same time for every file: the same sources give the same APK
    with zipfile.ZipFile(base) as old, zipfile.ZipFile(loose, 'w') as new:
        def add(name, data, how=zipfile.ZIP_DEFLATED):
            entry = zipfile.ZipInfo(name, then)
            entry.compress_type, entry.external_attr = how, 0o644 << 16
            new.writestr(entry, data, compresslevel=9)
        for entry in old.infolist():
            add(entry.filename, old.read(entry), entry.compress_type)
        add('classes.dex', dex.read_bytes())
        for name, file in libs.items():
            add(f'lib/{abi}/{name}', file.read_bytes())
        for name, file in sorted(program.packed(sandbox).items()):
            add(f'assets/{name}', file.read_bytes())
        if not sandbox:
            add(check_source.INSIDE, program.mod_source(OUT / 'agonmod-source.zip').read_bytes(), zipfile.ZIP_STORED)      # THIRD_PARTY.md §4: whoever passes on this APK passes on the source, too
        add('AI_READ_FIRST.md', (READ_FIRST_SANDBOX if sandbox else READ_FIRST).format(version=version, simulation=simulation).encode())
    aligned = OUT / f'aligned-{abi}.apk'
    steps.run([tool('zipalign'), '-f', '-P', '16', '4', loose, aligned], 'zipalign')
    if os.environ.get('AGON_KEYSTORE'):
        key = ['--ks', os.environ['AGON_KEYSTORE'], '--ks-pass', 'env:AGON_KEYSTORE_PASS', '--ks-key-alias', os.environ['AGON_KEY_ALIAS']]
    else:
        key = debug_key()
    steps.run([tool('apksigner'), 'sign', *key, '--min-sdk-version', LEAST, '--v4-signing-enabled', 'false', '--out', target, aligned], 'apksigner', env=java_env())
    check(target, abi, version, sandbox)
    return target


def check(apk, abi, version, sandbox):
    """What must be true of an APK before it may replace the last one."""
    said = steps.run([tool('apksigner'), 'verify', '--verbose', '--print-certs', '--min-sdk-version', LEAST, apk], 'checking the signature', env=java_env())
    if 'Verified using v3 scheme (APK Signature Scheme v3): true' not in said:     # what Android 9 and later read
        raise steps.Failed(f'the signature is not right:\n{said}')
    steps.run([tool('zipalign'), '-c', '-P', '16', '4', apk], 'checking the alignment')
    about = steps.run([tool('aapt2'), 'dump', 'badging', apk], 'reading the manifest')
    for want in (f"name='{PACKAGE}'", f"versionName='{version}'", f"minSdkVersion:'{LEAST}'", f"targetSdkVersion:'{TARGET}'", f"launchable-activity: name='{PACKAGE}.AgonActivity'", f"native-code: '{abi}'"):
        if want not in about:
            raise steps.Failed(f'the manifest lacks {want}:\n{about}')
    with zipfile.ZipFile(apk) as z:
        inside = set(z.namelist())
        for file in program.files_in(ROOT / 'docs'):
            name = f'assets/docs/{file.relative_to(ROOT / "docs").as_posix()}'
            if name not in inside or z.read(name) != file.read_bytes():
                raise steps.Failed(f'{name} is missing in the APK, or differs')
        for name in ('assets/docs/README.md', 'assets/docs/THIRD_PARTY.md', 'assets/docs/version.txt', 'AI_READ_FIRST.md', f'lib/{abi}/libagon.so', f'lib/{abi}/libSDL3.so', 'classes.dex',
                     *(('assets/base/sandbox/beginning.bin', 'assets/base/matter/liquids-and-gases.json') if sandbox else ())):
            if name not in inside:
                raise steps.Failed(f'{name} is missing in the APK')
        read = fetch_toolchain.path('ndk') / 'toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-readelf'
        for name in (n for n in inside if n.startswith('lib/')):
            file = OUT / 'check.so'
            file.write_bytes(z.read(name))
            said = steps.run([read, '-lW', file], 'reading a library')
            if any(int(a, 16) < 16384 for a in re.findall(r'^\s*LOAD\s.*?(0x[0-9a-f]+)$', said, re.M)):
                raise steps.Failed(f'{name} does not fit phones with pages of 16 KB:\n{said}')
    if sandbox:                                              # without TinyCC there is nothing of it to pass on
        return
    try:
        print(check_source.check(apk))
    except check_source.Missing as problem:
        raise steps.Failed(f'TinyCC: {problem}')


# ── The debug key ───────────────────────────────────────────────────────────────────────
# Android only installs an APK over another one when both have the same key. So all chats and computers must have the same
# one. It is calculated from a fixed sentence instead of lying in the repository as a file.

def debug_key():
    key, certificate = OUT / 'debug.pk8', OUT / 'debug.x509.der'
    if not key.exists() or not certificate.exists():
        key.parent.mkdir(parents=True, exist_ok=True)
        a, b = make_debug_key()
        key.write_bytes(a)
        certificate.write_bytes(b)
    return ['--key', key, '--cert', certificate]


def make_debug_key():
    state, sentence = [0], b'Agon debug key, known to everyone'

    def number(bits):
        out = b''
        while len(out) * 8 < bits:
            out += hashlib.sha256(sentence + state[0].to_bytes(8, 'big')).digest()
            state[0] += 1
        return int.from_bytes(out[:bits // 8], 'big')

    def prime():
        small = [n for n in range(3, 2000, 2) if all(n % k for k in range(3, int(n ** 0.5) + 1, 2))]
        while True:
            n = number(1024) | 3 << 1022 | 1
            if any(n % s == 0 for s in small) or (n - 1) % 65537 == 0:
                continue
            d, r = n - 1, 0
            while d % 2 == 0:
                d, r = d // 2, r + 1
            for _ in range(24):                              # Miller-Rabin
                x = pow(number(1016) + 2, d, n)
                if x in (1, n - 1):
                    continue
                for _ in range(r - 1):
                    x = x * x % n
                    if x == n - 1:
                        break
                else:
                    break
            else:
                return n

    def der(tag, *parts):
        data = b''.join(parts)
        size = len(data)
        head = bytes([size]) if size < 128 else bytes([128 + (size.bit_length() + 7) // 8]) + size.to_bytes((size.bit_length() + 7) // 8, 'big')
        return bytes([tag]) + head + data

    def whole(n):
        return der(2, n.to_bytes(n.bit_length() // 8 + 1, 'big'))

    p, q = prime(), prime()
    n, e = p * q, 65537
    d = pow(e, -1, (p - 1) * (q - 1))
    rsa = der(0x30, bytes.fromhex('06092a864886f70d010101'), b'\x05\x00')
    sha = der(0x30, bytes.fromhex('06092a864886f70d01010b'), b'\x05\x00')
    private = der(0x30, whole(0), rsa, der(4, der(0x30, *(whole(v) for v in (0, n, e, d, p, q, d % (p - 1), d % (q - 1), pow(q, -1, p))))))
    name = der(0x30, der(0x31, der(0x30, bytes.fromhex('0603550403'), der(0x0c, b'Agon debug'))))
    public = der(0x30, rsa, der(3, b'\0', der(0x30, whole(n), whole(e))))
    body = der(0x30, der(0xa0, whole(2)), whole(1), sha, name, der(0x30, der(0x17, b'260101000000Z'), der(0x18, b'20760101000000Z')), name, public)
    digest = bytes.fromhex('3031300d060960864801650304020105000420') + hashlib.sha256(body).digest()
    size = (n.bit_length() + 7) // 8
    signed = pow(int.from_bytes(b'\0\1' + b'\xff' * (size - len(digest) - 3) + b'\0' + digest, 'big'), d, n).to_bytes(size, 'big')
    return private, der(0x30, body, sha, der(3, b'\0', signed))


# ── 2. and 12. The version, and the file in the root ────────────────────────────────────

def next_version(version):
    major, minor, build = version.split('.')
    return f'{major}.{minor}.{int(build) + 1}'


def main():
    args = sys.argv[1:]
    if set(args) - {'--no-bump', '--next', '--try', '--emulator', '--all', '--game'}:
        sys.exit(__doc__)
    sandbox = '--game' not in args
    note, before = ROOT / 'version.txt', (ROOT / 'version.txt').read_text()
    version = before.strip()
    want = [EMULATOR] if '--emulator' in args else [PHONE, EMULATOR] if '--all' in args else [PHONE]
    if PHONE in want and not {'--no-bump', '--try'} & set(args) and ('--next' in args or (ROOT / f'Agon-v{version}.apk').exists()):
        version = next_version(version)
        note.write_text(version + '\n')
    told = {file: file.read_text(encoding='utf-8') for file in (ROOT / 'docs/STATUS.md', ROOT / 'README.md')}        # they name the version of the APK, and lie inside it
    try:
        for file, text in told.items():
            steps.write(file, re.sub(r'(Agon-v|\| Version \| `)\d+\.\d+\.\d+', rf'\g<1>{version}', text).encode())
        with fetch_toolchain.heavy():
            program.prepare(sandbox)
            simulation = program.identity()
            for abi in want:
                made = pack(OUT / f'Agon-{abi}.apk', abi, version, simulation, sandbox)
                if abi == EMULATOR:
                    target = steps.BUILD / 'Agon-emulator.apk'
                elif '--try' in args:
                    target = steps.BUILD / 'Agon-try.apk'
                else:
                    target = ROOT / f'Agon-v{version}.apk'
                    source = None if sandbox else program.mod_source(ROOT / f'agonmod-source-v{version}.zip')          # the same file as inside
                    for old in (*ROOT.glob('Agon-v*.apk'), *ROOT.glob('agonmod-source-v*.zip')):
                        if old not in (target, source):
                            old.unlink()
                if not target.exists() or target.read_bytes() != made.read_bytes():
                    shutil.copyfile(made, target)
                print(f'{target.relative_to(ROOT)}: {target.stat().st_size / 1e6:.2f} MB')
    except (steps.Failed, OSError, subprocess.SubprocessError) as problem:
        note.write_text(before)
        for file, text in told.items():
            file.write_text(text, encoding='utf-8')
        sys.exit(f'FAILED; the old APK is untouched\n{problem}')


if __name__ == '__main__':
    main()
