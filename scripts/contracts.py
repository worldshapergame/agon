#!/usr/bin/env python3
"""The package contracts of docs/ARCHITECTURE.md as code. Owner: WS1. Plan: docs/plans/ws1-contracts-boot-and-gpu.md §2.

  contracts.py check            type-check the whole program and compare every package with its block
  contracts.py start <package>  write the block of a package as its first file, for its owner; never overwrites
  contracts.py tree             make build/tree: the real packages, and a stand-in for each one that does not exist yet

A stand-in is the block of the document with bodies that return neutral values, so that the whole program compiles
and starts while packages are still missing. All builds and tests compile build/tree, never src/ directly.
A package may have a stand-in that really does something, scripts/standin/<package>.goose, so that others can see and test
their work. What it says replaces the neutral text of the same name, the rest stays neutral. It has to keep the contract, and
is used only as long as src/<package>/ has no entry file.
"""
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOC = ROOT / 'docs/ARCHITECTURE.md'
TREE = ROOT / 'build/tree'

# Functions whose neutral answer is "yes": nothing is missing, nothing failed, nothing to wait for.
YES = {'data::open', 'mods::boot', 'ui::create', 'render::create', 'world::begin_tick', 'world::add_piece', 'world::read',
       'matter::late', 'matter::write', 'matter::read', 'solid::create', 'solid::late', 'solid::write', 'solid::read',
       'logic::read', 'session::open', 'session::may'}
# Functions whose neutral answer is one of their own parameters.
ECHO = {'ui::tr': 'key'}


def split_top(text, sep=','):
    """Splits at separators that are not inside brackets or strings."""
    out, depth, cur, quoted = [], 0, '', False
    for c in text:
        if c == '"':
            quoted = not quoted
        if not quoted:
            if c in '([{':
                depth += 1
            elif c in ')]}':
                depth -= 1
            elif c == sep and depth == 0:
                out.append(cur)
                cur = ''
                continue
        cur += c
    if cur.strip():
        out.append(cur)
    return [p.strip() for p in out]


def blocks():
    """{'src/world/world.goose': [block, block, ...]} in the order of the document."""
    files = {}
    for body in re.findall(r'^```goose\n(.*?)^```', DOC.read_text(encoding='utf-8'), re.M | re.S):
        first, _, rest = body.partition('\n')
        if m := re.match(r'// (src/\w+/\w+\.goose)', first):
            files.setdefault(m[1], []).append(rest)
    return files


def allowed():
    """{'world': ['core', 'gfx', 'data'], ...}: the import table of §1, which is the only place where it is written."""
    text = DOC.read_text(encoding='utf-8')
    table = text[text.index('| Package | May import |'):text.index('2. **Only `app`')]
    deps = {'core': []}
    for names, may in re.findall(r'^\s*\| (`[^|]+) \| ([^|]+) \|', table, re.M):
        for name in re.findall(r'`(\w+)`', names):
            deps[name] = [may.strip()]
    everything = [p for p in deps]
    for name, (may,) in list((k, v) for k, v in deps.items() if v):
        if may.startswith('everything except'):
            without = re.findall(r'\w+', may.split('except')[1])
            deps[name] = [p for p in everything if p not in without and p != name and p != 'and']
        else:
            deps[name] = [p.strip() for p in may.split(',')]
    return deps


def functions(text):
    """Yields (start, end of signature, end, name) of every 'fn name(...) ...;' without a body."""
    i = 0
    while i < len(text):
        if text.startswith('//', i):
            i = text.find('\n', i)
            if i < 0:
                return
            continue
        m = re.compile(r'\bfn ([\w:]+)').match(text, i)
        if not m or (i and (text[i - 1].isalnum() or text[i - 1] == '_')):
            i += 1
            continue
        j, depth = m.end(), 0
        while True:
            c = text[j]
            if text.startswith('//', j):
                j = text.index('\n', j)
                continue
            if c == '{' and depth == 0:                      # has a body already
                break
            if c == ';' and depth == 0:
                yield i, j, j + 1, m[1]
                break
            depth += (c in '([{') - (c in ')]}')
            j += 1
        i = j + 1


class StandIn:
    def __init__(self, package, bodies):
        self.package, self.extra = package, []
        text = '\n'.join(bodies)
        self.text = text.replace(f'namespace {package};\n', '', 1).lstrip('\n')
        code = re.sub(r'//[^\n]*', '', self.text)
        self.enums = {m[1]: m[2] for m in re.finditer(r'\benum (\w+) \{\s*(\w+)', all_code())}
        self.uses = sorted(set(re.findall(r'\b([a-z]\w*)::', code)) & set(allowed()) - {package})

    def value(self, t, name):
        """The neutral value of a type."""
        full = f'{self.package}::{name}'
        t = t.strip()
        if t == 'bool':
            return 'true' if full in YES else 'false'
        if re.fullmatch(r'[iu](8|16|32|64)', t):
            return '0'
        if re.fullmatch(r'f(32|64)', t):
            return '0.0'
        if m := re.fullmatch(r'float([234])', t):
            return f'float{m[1]} {{ {", ".join(["0.0"] * int(m[1]))} }}'
        if re.fullmatch(r'(const )?u8\[:\]', t):
            return ECHO.get(full, '""')
        if m := re.fullmatch(r'(const )?([\w:]+)\[:\]', t):
            what = ('nothing_' if m[1] else 'none_yet_') + m[2].replace('::', '_').lower()
            line = f'let {what}: {m[2]}[] = [];' if m[1] else f'var {what}: {m[2]}[>..];'
            if line not in self.extra:
                self.extra.append(line)
            return what
        if m := re.fullmatch(r'const ([\w:]+)&', t):
            what = 'no_' + m[1].replace('::', '_').lower()
            line = f'let {what} = {m[1]} {{ .. }};'
            if line not in self.extra:
                self.extra.append(line)
            return what
        leaf = t.split('::')[-1]
        if leaf in self.enums:
            return f'{t}.{self.enums[leaf]}'
        return f'{t} {{ .. }}'

    def source(self):
        out, last = '', 0
        for start, sig_end, end, name in functions(self.text):
            sig = self.text[start:sig_end]
            code = re.sub(r'//[^\n]*', '', sig)
            depth, close = 0, None
            for k in range(code.index('('), len(code)):
                depth += (code[k] in '([{') - (code[k] in ')]}')
                if depth == 0:
                    close = k
                    break
            result = code[close + 1:].strip()
            body = ' { }'
            if result.startswith('->'):
                values = [self.value(t, name.split('::')[-1]) for t in split_top(result[2:])]
                body = f' {{ return {", ".join(values)}; }}'
            out += self.text[last:start] + sig.rstrip() + body
            last = end
        out += self.text[last:]
        lines = ['import vec;'] if re.search(r'\bfloat[234]\b', out) else []
        lines += [f'import {p};' for p in self.uses]
        head = (f'// The contract of `{self.package}` (docs/ARCHITECTURE.md §2 to §10) with bodies that return neutral values.\n'
                '// An unfinished body never calls abort: that would hide mistakes in every caller.\n')
        extra = ('\n' + '\n'.join(self.extra) + '\n') if self.extra else ''
        return head + ''.join(l + '\n' for l in lines) + f'namespace {self.package};\n' + extra + '\n' + out.rstrip() + '\n'


_all_code = None


def all_code():
    global _all_code
    if _all_code is None:
        _all_code = re.sub(r'//[^\n]*', '', '\n'.join(b for bs in blocks().values() for b in bs))
    return _all_code


def entry(package):
    return f'src/{package}/{"game" if package == "main" else package}.goose'


def write(path, text):
    if not path.exists() or path.read_text(encoding='utf-8') != text:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding='utf-8', newline='\n')


def items(text):
    """Yields (kind, name, text) of everything at the top level of a file: imports, the comment lines before a thing, functions
    with their bodies."""
    string, comment = re.compile(STRING), re.compile(r'//[^\n]*')
    i = start = 0
    while i < len(text):
        depth, body = 0, False
        while i < len(text):
            if m := string.match(text, i) or comment.match(text, i):
                i = m.end()
                continue
            c = text[i]
            i += 1
            depth += (c in '([{') - (c in ')]}')
            body = body or (c == '{' and depth == 1)
            if depth == 0 and (c == ';' or (c == '}' and not re.match(r'\s*;', text[i:]) and not re.match(r'(let|var)\b', bare(text[start:i]).strip()))):
                break
        while i < len(text) and text[i] in ' \t' or comment.match(text, i):
            i = comment.match(text, i).end() if comment.match(text, i) else i + 1
        piece = text[start:i].strip('\n')
        m = re.match(r'(?:export (?:"\w+" )?|recursive )?(fn|root struct|struct|enum|let|var|import|namespace) ([\w:.]+)', bare(piece).strip())
        if piece.strip():
            yield (m[1], m[2]) if m else ('', ''), piece
        start = i


def working(package, neutral=''):
    """The text of a stand-in: the one of scripts/standin/ with whatever it does not say itself from the neutral one."""
    file = ROOT / 'scripts/standin' / f'{package}.goose'
    if not file.exists():
        return neutral
    own = file.read_text(encoding='utf-8')
    said = {key for key, _ in items(own)}
    missing = [(key, text) for key, text in items(neutral) if key not in said and key[0] not in ('', 'namespace')]
    imports = [bare(text).strip() for key, text in missing if key[0] == 'import']
    at = own.index(f'namespace {package};')
    return own[:at] + ''.join(i + '\n' for i in imports) + own[at:].rstrip() + '\n\n' + '\n'.join(text for key, text in missing if key[0] != 'import') + '\n'


def tree():
    """Makes build/tree with src/ and tests/. Returns the packages that are stand-ins."""
    files, standins, keep = blocks(), [], set()
    for file in files:
        package = file.split('/')[1]
        if (ROOT / file).exists():
            continue
        if package == 'main':
            sys.exit(f'{file} is missing')
        write(TREE / file, working(package, StandIn(package, files[file]).source()))
        keep.add(TREE / file)
        standins.append(package)
    for top in ('src', 'tests'):
        for path in sorted((ROOT / top).rglob('*')):
            if path.is_file() and path.name != '.gitkeep' and path.stat().st_size < 1 << 20:
                to = TREE / path.relative_to(ROOT)
                keep.add(to)
                data = path.read_bytes()
                if not to.exists() or to.read_bytes() != data:
                    to.parent.mkdir(parents=True, exist_ok=True)
                    to.write_bytes(data)
    for top in ('src', 'tests'):
        for path in sorted((TREE / top).rglob('*')) if (TREE / top).exists() else []:
            if path.is_file() and path not in keep:
                path.unlink()
    return standins


# ── comparing a real package with its block ──────────────────────────────────────────────

STRING = r'"""(?:.|\n)*?"""|"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])\''


def bare(text):
    """Without comments; a "//" inside a text stays."""
    return re.sub(STRING + r'|//[^\n]*', lambda m: '' if m[0].startswith('//') else m[0], text)


def plain(text):
    """One line without comments and with single spaces, so that layout does not matter."""
    text = bare(text)
    text = re.sub(r'\s+', ' ', text)
    return re.sub(r' ?([(){}\[\],;:<>&?=]) ?', r'\1', text).replace(',}', '}').replace(',)', ')').strip()


def declarations(text):
    """{(kind, name): [plain text, ...]} of a file or block; functions without their bodies."""
    text = bare(text)
    found, i, depth = {}, 0, 0
    string = re.compile(STRING)
    start = re.compile(r'(?:export (?:"\w+" )?|recursive )?(fn|root struct|struct|enum|let|var) ([\w:]+)')
    while i < len(text):
        c = text[i]
        if c in '"\'' and (m := string.match(text, i)):
            i = m.end()
            continue
        if c in '{(':
            depth += 1
        elif c in '})':
            depth -= 1
        m = start.match(text, i) if depth == 0 and (i == 0 or not (text[i - 1].isalnum() or text[i - 1] == '_')) else None
        if not m:
            i += 1
            continue
        j, d = m.end(), 0
        while j < len(text):
            c = text[j]
            if c in '"\'' and (inner := string.match(text, j)):
                j = inner.end()
                continue
            if d == 0 and (c == ';' or (c == '{' and m[1] == 'fn')):
                break
            d += (c in '([{') - (c in ')]}')
            j += 1
            if d == 0 and c == '}' and m[1] in ('struct', 'root struct', 'enum'):
                break
        found.setdefault((m[1], m[2].split('::')[-1]), []).append(plain(text[i:j]).replace('export ', '').replace('recursive ', ''))
        i = j
    return found


def compare(package, files):
    """What the real package lacks or says differently than its block. A root struct may have any fields of its own, and those
    that the block calls private need not be there."""
    want = declarations('\n'.join(files[entry(package)]))
    have = {}
    for path in sorted((ROOT / 'src' / package).glob('*.goose')) if (ROOT / entry(package)).exists() else [TREE / entry(package)]:
        for key, texts in declarations(path.read_text(encoding='utf-8')).items():
            have.setdefault(key, []).extend(texts)
    problems = []
    for (kind, name), texts in want.items():
        mine = have.get((kind, name))
        for text in texts:
            if mine is None:
                problems.append(f'{package}: {kind} {name} is missing')
            elif kind == 'root struct':
                body = re.sub(r'/\*.*?\*/', '', re.sub(r'/\* private.*?\*/', '@', text[text.index('{') + 1:text.rindex('}')]))
                fields = [f for f in split_top(body) if f and '@' not in f]
                if not all(any(f in m for m in mine) for f in fields):
                    problems.append(f'{package}: {kind} {name} lacks a field of its contract\n    contract: {text}')
            elif text not in mine and package != 'main':
                problems.append(f'{package}: {kind} {name} differs\n    contract: {text}\n    code:     ' + '\n              '.join(mine))
    return problems


def layers():
    """Imports against the table of §1, and world-changing functions called outside the session (§1 rules 1 and 6)."""
    may, problems = allowed(), []
    names = {p for p in may} | {'main'}
    changers = []
    for file, bodies in blocks().items():
        package = file.split('/')[1]
        for body in bodies:
            for line in body.split('\n'):
                if '[session]' in line:
                    changers += [f'{package}::{n}' for n in re.findall(r'\bfn (\w+)', line.split('//')[0])]
            changers += [f'{package}::{n}' for n in re.findall(r'\bfn (\w+)\([^;]*;\s*// \[session\]', body)]
    pattern = re.compile(r'(?<![\w:])(' + '|'.join(sorted(set(changers))) + r')\s*\(') if changers else None
    for path in sorted((ROOT / 'src').rglob('*.goose')):
        package = path.relative_to(ROOT / 'src').parts[0]
        code = bare(path.read_text(encoding='utf-8'))
        if package == 'main':
            continue
        for other in re.findall(r'^\s*import (\w+)', code, re.M):
            if other in names and other != package and other not in may.get(package, []):
                problems.append(f'{path.relative_to(ROOT)}: {package} must not import {other} (ARCHITECTURE.md §1)')
        if package not in ('session', 'sandbox') and pattern:             # the sandbox is a program of its own without a session
            for m in pattern.finditer(code):
                if not m[1].startswith(package + '::'):
                    problems.append(f'{path.relative_to(ROOT)}: only the session may call {m[1]} (ARCHITECTURE.md §1 rule 6)')
    return problems


def goose():
    sys.path.insert(0, str(ROOT / 'scripts'))
    import fetch_toolchain
    return fetch_toolchain.goose()


def type_check(file, tool=None):
    """Runs `goose check` on a root file inside build/tree. Returns the messages, empty when all is well."""
    run = subprocess.run([str(tool or goose()), 'check', '--stack-reserve', '256M', '--color', 'never', str(file)], capture_output=True, text=True, cwd=TREE)
    return (run.stdout + run.stderr).strip() if run.returncode else ''


def check(quiet=False):
    files = blocks()
    standins = tree()
    problems = layers()
    for file in files:
        package = file.split('/')[1]
        if file == entry(package) and (package not in standins or working(package)):
            problems += compare(package, files)
    if message := type_check(TREE / entry('main')):
        problems.append(message)
    if not quiet:
        print(f'contracts: {len(files) - len(standins)} packages, {len(standins)} stand-ins' + (f' ({", ".join(standins)})' if standins else ''))
    return problems


def main():
    args = sys.argv[1:]
    if args == ['check']:
        problems = check()
        print('\n'.join(problems) if problems else 'contracts: whole program type-checks, every package matches its block')
        sys.exit(1 if problems else 0)
    if args == ['tree']:
        print('stand-ins:', ' '.join(tree()) or 'none')
        return
    if len(args) == 2 and args[0] == 'start':
        files, file = blocks(), entry(args[1])
        if file not in files:
            sys.exit(f'{args[1]}: no block in docs/ARCHITECTURE.md names {file}')
        if (ROOT / file).exists():
            sys.exit(f'{file} exists already; it is yours, nothing was changed')
        write(ROOT / file, StandIn(args[1], files[file]).source())
        shutil.rmtree(TREE / 'src' / args[1], ignore_errors=True)
        print(f'wrote {file}')
        return
    sys.exit(__doc__)


if __name__ == '__main__':
    main()
