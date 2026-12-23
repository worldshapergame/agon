"""What the build scripts share: running programs, compiling C only when something changed. Owner: WS1."""
import concurrent.futures
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import fetch_toolchain

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / 'build'
EXE = '.exe' if os.name == 'nt' else ''
LINUX, WINDOWS = 'x86_64-linux-gnu.2.28', 'x86_64-windows-gnu'     # glibc 2.28: every Linux since 2018


class Failed(Exception):
    """A step did not work. The text is for people."""


def run(command, what='', **options):
    """Runs a program and returns everything it says."""
    done = subprocess.run([str(c) for c in command], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors='replace', **options)
    if done.returncode:
        raise Failed(f'{what or Path(str(command[0])).name}: exit code {done.returncode}\n  {" ".join(map(str, command))[:600]}\n{done.stdout}')
    return done.stdout


def sha(data):
    return hashlib.sha256(data if isinstance(data, bytes) else data.encode()).hexdigest()


_seen = {}


def file_sha(path):
    """The hash of a file; read again only when size or time changed."""
    path = str(path)
    try:
        now = os.stat(path)
    except OSError:
        return None
    key = (now.st_size, now.st_mtime_ns)
    if path not in _seen or _seen[path][0] != key:
        _seen[path] = (key, sha(Path(path).read_bytes()))
    return _seen[path][1]


def write(path, text):
    """Writes only what changed, so that later steps can be skipped."""
    data = text if isinstance(text, bytes) else text.encode()
    if not path.exists() or path.read_bytes() != data:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)


def fresh(target, inputs, command):
    """True when `target` was made by the same command from the same files."""
    note = Path(f'{target}.made')
    if not Path(target).exists() or not note.exists():
        return False
    try:
        made = json.loads(note.read_text())
    except ValueError:
        return False
    wanted = {str(i) for i in inputs}
    return made['command'] == sha(json.dumps([str(c) for c in command])) and wanted <= set(made['files']) and \
        all(file_sha(f) == h for f, h in made['files'].items())


def made(target, inputs, command):
    Path(f'{target}.made').write_text(json.dumps({'command': sha(json.dumps([str(c) for c in command])),
                                                  'files': {str(i): file_sha(i) for i in inputs}}))


def zig(kind='cc'):
    os.environ.setdefault('ZIG_GLOBAL_CACHE_DIR', str(fetch_toolchain.shared(fetch_toolchain.BASE / 'zig-cache')))
    os.environ.setdefault('ZIG_LOCAL_CACHE_DIR', str(BUILD / 'zig-cache'))
    return [str(fetch_toolchain.path('zig') / f'zig{EXE}'), kind]


def compile_one(source, target, command):
    whole = [*command, '-c', source, '-o', target]
    if fresh(target, [source], whole):
        return
    target.parent.mkdir(parents=True, exist_ok=True)
    depfile = Path(f'{target}.d')
    run([*whole, '-MD', '-MF', depfile], f'compiling {source}')
    text = depfile.read_text().replace('\\\n', ' ')
    files = [f.replace('\\ ', ' ') for f in re.split(r'(?<!\\)\s+', text.split(': ', 1)[1].strip()) if f]
    made(target, [source, *[f for f in files if str(fetch_toolchain.BASE) not in f]], whole)
    depfile.unlink()


def compile_c(sources, folder, command, each=lambda source: []):
    """Compiles C files at the same time. `each` gives extra switches for single files. Returns the object files."""
    jobs = []
    for source in sources:
        name = str(Path(source).relative_to(ROOT)) if str(source).startswith(str(ROOT)) else Path(source).name
        jobs.append((source, folder / (name.replace('/', '-').replace('\\', '-') + '.o'), [*command, *each(source)]))
    with concurrent.futures.ThreadPoolExecutor(os.cpu_count() or 2) as pool:
        list(pool.map(lambda job: compile_one(*job), jobs))
    return [target for _, target, _ in jobs]


def host_tool(name, sources):
    """A small C program that runs on this computer during the build."""
    target = BUILD / 'tools' / (name + EXE)
    command = [*zig(), '-O2', '-std=c11', '-o', target, *sources]
    headers = [h for s in sources for h in Path(s).parent.glob('*.h')]
    if not fresh(target, [*sources, *headers], command):
        target.parent.mkdir(parents=True, exist_ok=True)
        run(command, f'building {name}')
        made(target, [*sources, *headers], command)
    return target
