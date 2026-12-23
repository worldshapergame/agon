#!/usr/bin/env python3
"""Compiles mods the way the phone does, on this PC and as Android arm64 code, and checks what bad mods can break.

    python3 tests/mods/phone_path/run.py [--time]

Needs, by environment variable (see README.md for where to get them):
    GOOSE_SRC   source tree of Goose v2026.6         GOOSE_BIN   its Linux release folder
    NDK         Android NDK r27 or newer             QEMU        qemu-aarch64-static
Without NDK and QEMU only the PC part runs, and the script says so. WORK is where it builds (default /tmp/agon_phone_path).
"""
import os, re, shutil, subprocess, sys, tempfile, time
from pathlib import Path

HERE = Path(__file__).resolve().parent
WORK = Path(os.environ.get("WORK", "/tmp/agon_phone_path"))
SRC, BIN = (Path(os.environ[v]).resolve() if v in os.environ else None for v in ("GOOSE_SRC", "GOOSE_BIN"))
NDK, QEMU = os.environ.get("NDK"), os.environ.get("QEMU")
# What a mod may already use in code that changes the world. The rest waits for our own maths library.
MUST_MATCH = {"whole", "add_mul_div", "sqrt", "floor_round"}


def generated_headers(out):
    """The headers Goose's CMake build would write."""
    tcc = SRC / "third_party/tinycc"
    names = [m.group(1) for h in ("runtime.h", "runtime_ext.h") for line in (SRC / "src/runtime" / h).read_text().splitlines()
             if line.startswith("GS_API ") and (m := re.search(r"(gs_\w+)\(", line))]
    files = {
        "goose_version.h": '#define GOOSE_VERSION "v2026.6"\n',
        "build_paths.h": '#pragma once\n#define GOOSE_TCC_LIB_PATH ""\n#define GOOSE_STDLIB_PATH ""\n',
        "jit_symbols.inc": "".join(f"GS_JIT_SYMBOL({n})\n" for n in names),
        "builtin_packages.h": '#pragma once\nnamespace goose {\ninline const char *blessed_table = R"GSBL(' + (SRC / "src/blessed.txt").read_text() +
            ')GSBL";\ninline const BuiltinPackage builtin_packages[] = { { nullptr, nullptr, nullptr, nullptr } };\n}\n',
        "jit_c_text.h": 'static const char jit_c_text[] = R"GSRT(' + (SRC / "src/runtime/jit_c.h").read_text() + ')GSRT";\n',
        "config.h": f'#define TCC_VERSION "{(tcc / "VERSION").read_text().strip()}"\n#define CONFIG_TCC_PREDEFS 0\n#define CONFIG_TCC_BACKTRACE 1\n'
            '#define CONFIG_TCC_BCHECK 0\n#define CONFIG_TCC_SYSINCLUDEPATHS "{B}/include"\n#define CONFIG_TCC_CRTPREFIX "{B}"\n#define CONFIG_TCC_LIBPATHS "{B}"\n',
    }
    out.mkdir(parents=True, exist_ok=True)
    for name, text in files.items():
        if not (out / name).exists() or (out / name).read_text() != text:
            (out / name).write_text(text)


def run_all(jobs):
    """Runs commands side by side. The first failure ends the script at once, with that command's output."""
    running = []
    for job in jobs:
        log = tempfile.TemporaryFile("w+")
        running.append((job, subprocess.Popen([str(a) for a in job], stdout=log, stderr=log), log))
    while any(p.poll() is None for _, p, _ in running) or any(p.returncode for _, p, _ in running):
        for job, p, log in running:
            if p.poll():
                for _, other, _ in running:
                    if other.poll() is None:
                        other.kill()
                log.seek(0)
                sys.exit(f"FAILED: {' '.join(map(str, job))}\n{log.read()[-3000:]}")
        time.sleep(0.05)


class Target:
    def __init__(self, name):
        self.name, self.dir, self.lib = name, WORK / name, WORK / name / "tcclib"
        clang = Path(NDK or "/") / "toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android29-clang"
        self.cc, self.cxx = ("gcc", "g++") if name == "pc" else (clang, f"{clang}++")
        self.define = "-DTCC_TARGET_X86_64" if name == "pc" else "-DTCC_TARGET_ARM64"
        self.objects = []
        (self.dir / "obj").mkdir(parents=True, exist_ok=True)

    def compile_jobs(self):
        """Objects that are out of date. The compiler itself is one large file and takes almost three minutes the first time."""
        tcc, gen = SRC / "third_party/tinycc", WORK / "gen"
        inc = [f"-I{p}" for p in (HERE / "host", SRC / "src", gen, SRC / "third_party/subprocess", SRC / "third_party/cute_spirv")]
        flags = ["-O1", "-fPIC", "-fvisibility=hidden", "-fno-omit-frame-pointer", "-w"]
        cxx, c = [self.cxx, "-std=c++20", *flags, *inc], [self.cc, "-std=gnu11", *flags, *inc]
        units = [(HERE / "host/compiler.cpp", [*cxx, f"-I{tcc}", '-DGOOSE_BUILD_CONFIG="Release"']),
                 (tcc / "libtcc.c", [self.cc, "-std=gnu99", *flags, self.define, "-DONE_SOURCE=1", f"-I{gen}", f"-I{tcc}"]),
                 (SRC / "src/shaderc.c", c), (HERE / "host/runtime.c", c), (HERE / "host/host.c", c), (HERE / "game/glue.c", c)]
        units += [(SRC / f"src/{n}.cpp", cxx) for n in ("process", "progress", "version")]
        jobs = []
        for source, command in units:
            o = self.dir / f"{source.stem}.o"
            self.objects.append(o)
            newest = max(p.stat().st_mtime for p in (source, HERE / "host/host.h"))
            if not o.exists() or o.stat().st_mtime < newest:
                jobs.append([*command, "-c", source, "-o", o])
        if not (self.lib / "libtcc1.a").exists():
            jobs.append(["gcc", "-std=gnu99", "-O1", "-w", self.define, "-DONE_SOURCE=1", f"-I{gen}", f"-I{tcc}", tcc / "tcc.c", "-o", self.dir / "tcc", "-lm", "-ldl"])
        return jobs

    def support_library(self):
        """TinyCC's small support archive for this target, built by TinyCC itself."""
        if (self.lib / "libtcc1.a").exists():
            return
        tcc, gen = SRC / "third_party/tinycc", WORK / "gen"
        shutil.copytree(tcc / "include", self.lib / "include", dirs_exist_ok=True)
        (self.lib / "goose/include").mkdir(parents=True, exist_ok=True)
        for h in ("stdint", "string", "stdlib", "math"):
            shutil.copy(SRC / "src/runtime/jit_c.h", self.lib / f"goose/include/{h}.h")
        own = ["libtcc1.c", "va_list.c"] if self.name == "pc" else ["lib-arm64.c", "armflush.c"]
        cc = [self.dir / "tcc", f"-B{self.lib}", "-nostdinc", "-nostdlib", "-Wl,-nostdlib", f"-I{self.lib}/include", f"-I{gen}", f"-I{tcc}", "-c"]
        parts = [*own, "stdatomic.c", "atomic.S", "builtin.c", "alloca.S", "alloca-bt.S", "dsohandle.c"]
        run_all([[*cc, tcc / "lib" / p, "-o", self.dir / "obj" / (Path(p).stem + ".o")] for p in parts])
        run_all([[*cc, tcc / "lib/runmain.c", "-o", self.lib / "runmain.o"]])
        run_all([[self.dir / "tcc", "-ar", "rcs", self.lib / "libtcc1.a", *[self.dir / "obj" / (Path(p).stem + ".o") for p in parts]]])

    def link_jobs(self):
        host = [o for o in self.objects if o.name != "glue.o"]
        library = [o for o in self.objects if o.name != "host.o"]
        if self.name == "pc":
            return [[self.cxx, *host, "-o", self.dir / "host", "-ldl", "-lpthread", "-lm"],
                    [self.cxx, "-shared", *library, "-o", self.dir / "libagonmod.so", "-ldl", "-lpthread", "-lm"]]
        return [[self.cxx, "-static", "-Wl,-z,max-page-size=16384", *host, "-o", self.dir / "host", "-lm", "-ldl"],
                [self.cxx, "-shared", "-static-libstdc++", "-s", "-Wl,-z,max-page-size=16384", "-Wl,--gc-sections", *library, "-o", self.dir / "libagonmod.so", "-lm", "-ldl"]]

    def start(self, label, good, *before, timing=False):
        work = WORK / "run" / label
        work.mkdir(parents=True, exist_ok=True)
        command = [*before, self.dir / "host", BIN / "stdlib", self.lib, work, HERE / "mods", good] + (["time"] if timing else [])
        return label, subprocess.Popen([str(a) for a in command], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)


def finish(started, limit=100):
    """Waits for one test program and prints its results. Returns whether all were right, and its checksums."""
    label, p = started
    try:
        out, err = p.communicate(timeout=limit)
    except subprocess.TimeoutExpired:
        p.kill()
        out, err = p.communicate()
    print(f"\n{label}")
    numbers = {}
    for line in out.splitlines():
        if line.startswith("number "):
            _, name, value = line.split()
            numbers[name] = value
        elif line != "end":
            print("  " + line)
    ok = p.returncode == 0 and out.rstrip().endswith("end")
    if not ok:
        print(f"  BAD: ended with {p.returncode}\n" + err[-1500:])
    return ok, numbers


def goose_game(pc):
    """A compiled Goose program that has the mods in its own process."""
    goose, out = BIN / "goose", WORK / "run/game"
    out.mkdir(parents=True, exist_ok=True)
    run_all([[goose, "-o", out / "game.c", HERE / "game/game.goose"], [goose, "--emit-runtime", out / "runtime.c"]])
    run_all([["gcc", "-O2", "-w", out / "game.c", out / "runtime.c", "-o", out / "game", f"-L{pc.dir}", "-lagonmod", f"-Wl,-rpath,{pc.dir}", "-lm", "-lpthread"]])
    env = {**os.environ, "MODS": str(HERE / "mods"), "WORK": str(out), "GOOSE_STDLIB": str(BIN / "stdlib"), "TCCLIB": str(pc.lib)}
    r = subprocess.run([str(out / "game")], env=env, capture_output=True, text=True, timeout=60)
    print("\nA compiled Goose game with mods, PC\n  " + (r.stdout.strip() or f"BAD: ended with {r.returncode}\n{r.stderr[-1500:]}"))
    return r.returncode == 0 and "ok goose game" in r.stdout


def main():
    if not (SRC and BIN and (SRC / "src/main.cpp").exists() and (BIN / "goose").exists()):
        sys.exit("Set GOOSE_SRC and GOOSE_BIN, see tests/mods/phone_path/README.md")
    version = subprocess.run([str(BIN / "goose"), "version"], capture_output=True, text=True).stdout.strip()
    if "v2026.6 " not in version:
        sys.exit(f"The pinned compiler is v2026.6, this is: {version}")
    print(version)
    began = time.time()
    phone_too = bool(NDK and QEMU)
    generated_headers(WORK / "gen")
    targets = [Target("pc")] + ([Target("phone")] if phone_too else [])
    run_all([j for t in targets for j in t.compile_jobs()])
    for t in targets:
        t.support_library()
    run_all([j for t in targets for j in t.link_jobs()])
    print(f"built in {time.time() - began:.0f} s")
    if phone_too:
        print(f"the library for the phone: {(targets[1].dir / 'libagonmod.so').stat().st_size / 1e6:.1f} MB")

    # The PC run goes alone, so that its times mean something. The emulated runs then share the machine.
    good, pc_numbers = finish(targets[0].start("PC", 20, timing="--time" in sys.argv))
    good &= goose_game(targets[0])
    if not phone_too:
        print("\nSKIPPED: the phone part. Set NDK and QEMU to run it.")
        print("\nPC part passed" if good else "\nFAILED")
        sys.exit(0 if good else 1)
    runs = [targets[1].start("Phone code, 4 KB pages", 4, QEMU), targets[1].start("Phone code, 16 KB pages", 4, QEMU, "-p", "16384")]
    results = [finish(r) for r in runs]
    good &= all(ok for ok, _ in results)
    print("\nSame numbers on PC and phone code")
    for name, value in pc_numbers.items():
        same = all(n.get(name) == value for _, n in results)
        note = "" if name in MUST_MATCH else "   (not allowed in world code until our own maths library exists)"
        print(f"  {'same     ' if same else 'DIFFERENT'} {name}{note}")
        good &= same or name not in MUST_MATCH
    good &= MUST_MATCH <= pc_numbers.keys()
    print("\nAll checks passed" if good else "\nFAILED")
    sys.exit(0 if good else 1)


main()
