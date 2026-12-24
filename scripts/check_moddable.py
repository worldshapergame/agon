#!/usr/bin/env python3
"""Can mods really change everything? Compares the code with what docs/MODDING.md promises. Owner: WS2.

  check_moddable.py            checks everything and lists what each package reads from data files
  check_moddable.py --write    also writes what is made from the code: mods/sdk/schemas/ and the language template
  check_moddable.py --strict   what is still missing counts as wrong too

Wrong (exit code 1): the 52 functions or a struct differ between the places where they stand; an example is not the one that is
printed in the handbook; a file of the base game, an example or a template has a mistake; a file made from the code is old.
Still missing (only told): a package that does not read a kind it should; a field that no file of the base game writes; a number
without unit, limits or a line of help. When all parts of the game are there, scripts/test.py should ask for --strict."""
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import contracts
import fetch_toolchain
import steps

ROOT = steps.ROOT
OUT = steps.BUILD / 'moddable'
SDK = ROOT / 'mods/sdk'
HANDBOOK = ROOT / 'docs/MODDING.md'
wrong, missing = [], []


def text_of(path):
    return Path(path).read_text(encoding='utf-8')


def bare(code):
    """Goose without remarks, every gap one blank."""
    return ' '.join(re.sub(r'//[^\n]*', '', code).split())


# ── the contract of the mods ────────────────────────────────────────────────────────────

def shapes(code):
    """{'Pos': 'struct Pos { … }', …}: every struct and enum, without remarks."""
    found = {}
    code = re.sub(r'//[^\n]*', '', code)
    for m in re.finditer(r'\b(struct|enum) (\w+)[^{]*\{', code):
        depth, i = 1, m.end()
        while depth:
            depth += (code[i] == '{') - (code[i] == '}')
            i += 1
        found[m[2]] = bare(code[m.start():i])
    return found


def the_contract():
    sdk = text_of(SDK / 'agon.goose')
    plan = re.search(r'^```goose\n(.*?)^```', text_of(ROOT / 'docs/plans/contract-mod-api-v1.md'), re.M | re.S)[1]
    if bare(sdk) != bare(plan):
        a, b = bare(sdk), bare(plan)
        at = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
        wrong.append(f'mods/sdk/agon.goose and docs/plans/contract-mod-api-v1.md differ: "{a[max(at - 40, 0):at + 40]}" and "{b[max(at - 40, 0):at + 40]}"')
    asked = set(re.findall(r'extern fn (mx_\w+)', sdk))
    for place, names in (('native/mod/api.inc', re.findall(r'API\((mx_\w+)\)', text_of(ROOT / 'native/mod/api.inc'))),
                         ('src/mods/bridge.goose', re.findall(r'export "(mx_\w+)"', text_of(ROOT / 'src/mods/bridge.goose')))):
        for name in sorted(asked ^ set(names)):
            wrong.append(f'{name} stands {"only in mods/sdk/agon.goose" if name in asked else "not in mods/sdk/agon.goose"}, compared with {place}')
        if len(names) != 52:
            wrong.append(f'{place} has {len(names)} functions, not 52')
    ours, theirs = shapes(text_of(ROOT / 'src/mods/shapes.goose')), shapes(sdk)
    for name, text in ours.items():
        if theirs.get(name) != text:
            wrong.append(f'{name} in src/mods/shapes.goose is not the one of mods/sdk/agon.goose')
    chapter = text_of(HANDBOOK).split('\n## 13.')[1].split('\n## 14.')[0]
    told = '\n'.join(re.findall(r'^```goose\n(.*?)^```', chapter, re.M | re.S))
    told = set(re.findall(r'(?:\bfn |\bui\.)(\w+)\(', re.sub(r'//[^\n]*', '', told)))
    real = set(re.findall(r'^fn (\w+)', sdk, re.M))
    for name in sorted(real ^ told):
        wrong.append(f'the function {name} stands {"not in docs/MODDING.md §13" if name in real else "only in docs/MODDING.md §13"}')
    return f'{len(asked)} functions and {len(ours)} structs are the same in all places'


def the_examples():
    """Every file that is printed in the handbook is the one in mods/examples/."""
    count = 0
    for body in re.findall(r'^```\w+\n(// mods/.*?)^```', text_of(HANDBOOK), re.M | re.S):
        for part in re.split(r'^(?=// mods/)', body, flags=re.M):
            if not part.strip():
                continue
            name = part.split('\n')[0][3:].split('   ')[0].strip()
            file = ROOT / name.replace('mods/', 'mods/examples/', 1)
            count += 1
            if not file.exists():
                wrong.append(f'docs/MODDING.md prints {name}, but {file.relative_to(ROOT)} does not exist')
            elif text_of(file).strip() != part.strip():
                wrong.append(f'{file.relative_to(ROOT)} is not what docs/MODDING.md prints')
    return f'{count} files of examples are the ones that the handbook prints'


# ── what the packages read ──────────────────────────────────────────────────────────────

# Lines for a copy of src/data/fill.goose: it keeps the form of every struct that is asked for.
SEEN = '''
struct Seen { reader: i32 = 0, names: i64 = 0, names_len: i64 = 0, fresh: i64 = 0, fresh_len: i64 = 0, about: i64 = 0 }
var seen: Seen[>..] = [];
var seen_bytes: u8[>..] = [];
var seen_about: About[>..] = [];
'''
LOOK = '''    let at_names = seen_bytes.len; seen_bytes.append(map.names); let at_fresh = seen_bytes.len; seen_bytes.append(map.fresh);
    seen.push(Seen { reader: me, names: at_names, names_len: map.names.len, fresh: at_fresh, fresh_len: map.fresh.len, about: seen_about.len });
    seen_about.append(map.about);
'''
MARK = '    // scripts/check_moddable.py puts a line here in its own copy, to look at every struct\n'


def in_order():
    """The packages, each one after those it imports."""
    may, order = contracts.allowed(), []

    def put(package):
        for other in may.get(package, []):
            put(other)
        if package not in order and (contracts.TREE / 'src' / package).exists():
            order.append(package)
    for package in may:
        put(package)
    return [p for p in order if p not in ('core', 'host', 'gfx', 'data', 'mods', 'main')]


def look(mods):
    """Runs tests/mods/moddable.goose: every package reads the base game, then the base game with each of these mods. Returns what it saw."""
    import test as runner
    command, libraries, archive = runner.prepare()
    imports, calls = '', ''
    for package in in_order():                                     # every package with `fn reload(x: Thing&, d: const data::Store&)`
        imports += f'import {package} from "../../src/{package}";\n'
        for file in sorted((contracts.TREE / 'src' / package).glob('*.goose')):
            if m := re.search(r'^fn reload\(\w+: (\w+)&, \w+: const data::Store&\)', text_of(file), re.M):
                imports += f'var the_{package} = {package}::{m[1]} {{ .. }};\n'
                calls += f'    {package}::reload(the_{package}, d);    if ask {{ read_by("{package}"); }}\n'
    for file in [*(contracts.TREE / 'src').rglob('*.goose'), ROOT / 'tests/mods/moddable.goose']:
        inside = file.relative_to(contracts.TREE if file.is_relative_to(contracts.TREE) else ROOT)
        text = text_of(file)
        if inside.name == 'moddable.goose':
            text = re.sub(r'// the packages: .*\n', lambda _: imports, text) + f'fn reload_all(ask: bool) {{\n{calls}}}\n'
        if inside.as_posix() == 'src/data/fill.goose':
            assert text.count(MARK) == 1, 'the mark for the checker is gone from src/data/fill.goose'
            text = text.replace(MARK, LOOK) + SEEN
        steps.write(OUT / inside, text)
    for file in list((OUT / 'src').rglob('*.goose')):
        if not (contracts.TREE / file.relative_to(OUT)).exists():
            file.unlink()
    source, target = OUT / 'moddable.c', OUT / 'moddable'
    goose = [fetch_toolchain.goose(), '--standalone', '--debug', *runner.program.RESERVE, '--color', 'never', '-o', source, OUT / 'tests/mods/moddable.goose']
    inputs = [*sorted((OUT / 'src').rglob('*.goose')), OUT / 'tests/mods/moddable.goose']
    if not steps.fresh(source, inputs, goose):
        steps.run(goose, 'compiling what looks at the packages')
        steps.made(source, inputs, goose)
    whole = [*command, '-std=gnu11', '-O0', '-ffp-contract=off', '-w', '-o', target, source, archive, libraries / 'libSDL3.so.0', libraries / 'libiconv.so.2',
             '-lm', '-lpthread', '-ldl', f'-Wl,-rpath,{libraries}']
    if not steps.fresh(target, [source, archive], whole):
        steps.run(whole, 'compiling its C')
        steps.made(target, [source, archive], whole)
    box = OUT / 'run'
    shutil.rmtree(box, ignore_errors=True)
    (box / 'files').mkdir(parents=True)
    shutil.copytree(ROOT / 'mods/agon.base', box / 'files/base')
    for name, folder in mods.items():
        shutil.copytree(folder, box / 'files/mods' / name)
    (box / 'files/mods.txt').write_text(' '.join(mods))
    if not (OUT / 'assets').exists():
        (OUT / 'assets').symlink_to(steps.BUILD / 'assets')
    done = subprocess.run([target], capture_output=True, text=True, errors='replace', timeout=100, cwd=box, env=runner.environment(box / 'files'))
    result = box / 'files/moddable.json'
    if done.returncode or not result.exists():
        sys.exit(f'the program that looks at the packages ended with {done.returncode}\n{done.stdout[-3000:]}\n{done.stderr[-3000:]}')
    return json.loads(text_of(result))


def readers_in_the_plan():
    """{'matter': ['matter', 'logic', …]}: who should read what, docs/ARCHITECTURE.md §13.1."""
    table = text_of(contracts.DOC).split('| Kind | Owner | Read by |')[1].split('\n\n')[0]
    plan = {}
    for kinds, readers in re.findall(r'^\| (`[^|]+) \| [^|]+ \| ([^|]+) \|', table, re.M):
        for kind in re.findall(r'`(\w+)`', kinds):
            plan[kind] = re.findall(r'[a-z]+', re.sub(r'\([^)]*\)', '', readers))
    return plan


def the_readers(seen, there):
    """Tells who reads what, and what is still missing. Returns the kinds that their main reader, the first one in the plan, reads: only
    about them it is certain which fields there are."""
    plan = readers_in_the_plan()
    known = {kind for kind, readers in plan.items() if any(r['package'] == readers[0] and r['kind'].split('/')[0] == kind for r in seen['read'])}
    print(f'  {"package":10}{"reads":10}{"fields":>7}{"in the base game":>18}{"described":>11}')
    for r in seen['read']:
        fields = [f for f in r['fields'] if f['top']]
        numbers = [f for f in r['fields'] if f['number']]
        told = sum(f['described'] for f in numbers)
        print(f'  {r["package"]:10}{r["kind"]:10}{len(fields):7}{sum(f["base"] for f in fields):18}{f"{told} of {len(numbers)}":>11}')
        if none := [f['path'] for f in fields if not f['base']]:
            missing.append(f'mods/agon.base/{r["kind"]}/ writes none of these fields that {r["package"]} reads: {", ".join(none)}')
        if none := [f['path'] for f in numbers if not f['described']]:
            missing.append(f'{r["package"]} says no unit, limits or help for these numbers of {r["kind"]}/: {", ".join(none)}')
    for kind, readers in plan.items():
        real = {r['package'] for r in seen['read'] if r['kind'].split('/')[0] == kind}
        if late := [p for p in readers if p in there and p not in real]:
            missing.append(f'{kind}/ is not read by {", ".join(late)} yet' + ('' if real else ': by nobody'))
    return known


# ── what is made from the code ──────────────────────────────────────────────────────────

def schemas(seen, known):
    """{kind: text}: one JSON schema per data folder. Several packages may read one folder; then a field is allowed that any of them knows."""
    kinds = {}
    for r in seen['read']:
        if r['kind'].split('/')[0] in known:
            kinds.setdefault(r['kind'].split('/')[0], []).append(r)
    out = {}
    for kind, readers in sorted(kinds.items()):
        fields = {}
        for r in readers:
            for name, what in r['schema'].items():
                old = fields.get(name, what)
                if {**old, 'description': ''} == {**what, 'description': ''}:                       # the same: the longer line of help
                    fields[name] = max(old, what, key=lambda x: len(x.get('description', '')))
                else:
                    wrong.append(f'{kind}/ {name} is {old} for one package and {what} for {r["package"]}')
        change = {'type': ['number', 'string']}
        names = {'additionalProperties': {'$ref': '#/definitions/item'}, 'type': 'object'}
        out[kind] = lines({
            '$schema': 'http://json-schema.org/draft-07/schema#', 'title': f'Agon data folder {kind}/', 'type': 'object', 'additionalProperties': False,
            'properties': {'$schema': {'type': 'string'}, 'add': {'description': 'New items', **names},
                           'change': {'description': 'Items that exist, or tag:metal for all with this tag', **names},
                           'remove': {'description': 'Items to take out', 'type': 'array', 'items': {'type': 'string'}}},
            'definitions': {
                'number': {'anyOf': [{'type': 'number'}, {'type': 'string'}, {'type': 'object', 'additionalProperties': False,
                                                                               'properties': {w: change for w in ('times', 'plus', 'at_least', 'at_most')}}]},
                'item': {'type': ['object', 'string', 'number'], 'additionalProperties': any(r['free_names'] for r in readers), 'properties': fields}},
        }) + '\n'
    return out


def lines(value, depth=0):
    """JSON with one line for each field, so that a change shows up as one line."""
    if not isinstance(value, dict) or depth > 3 or not value:
        return json.dumps(value, ensure_ascii=False)
    gap = '\n' + ' ' * (depth + 1)
    return '{' + ','.join(f'{gap}{json.dumps(k)}: {lines(v, depth + 1)}' for k, v in value.items()) + '\n' + ' ' * depth + '}'


def texts():
    """{key: English} of every text of the pages: t(all, "key", "English")."""
    found = {}
    for file in sorted((ROOT / 'src/mods').glob('*.goose')):
        for key, english in re.findall(r'\bt\(all, "([^"]+)", "((?:[^"\\]|\\.)*)"\)', text_of(file)):
            if found.setdefault(key, english) != english:
                wrong.append(f'{file.relative_to(ROOT)}: the text {key} is "{english}" here and "{found[key]}" elsewhere')
    return found


def language(words):
    lines = ''.join(f'    "mods.{key}": "{english}",\n' for key, english in sorted(words.items()))
    return ('// Every text of the pages of mods, in English. Name this file like your language (de.json, fr.json, pt.json) and translate what stands\n'
            '// after the colons. {1}, {2} and {3} stand for names and numbers: put them where your language needs them.\n'
            '// This file is made by scripts/check_moddable.py --write.\n{\n  "add": {\n' + lines + '  },\n}\n')


def nothing_yet(write):
    """src/mods/today.goose tells players which hooks and functions do nothing yet. The lists come from the code, so the page never says it of something that works."""
    hooks = {m for file in sorted((ROOT / 'shaders').rglob('*')) if file.is_file() for m in re.findall(r'^\s*#include "(?:\.\./)?mod/(\w+)\.glsl"', text_of(file), re.M)}
    sides = {'ui': ('line', 'ring', 'text_at'), 'render': ('lamp',)}
    empty = [('light' if name == 'lamp' else name) for package, names in sides.items() for name in names
             if any(re.search(rf'^fn {name}\([^\n]*\) \{{ *\}}', text_of(file), re.M) for file in (contracts.TREE / 'src' / package).glob('*.goose'))]
    path = ROOT / 'src/mods/today.goose'
    old = text_of(path)
    new = re.sub(r'(let HOOKS_CALLED = )"[^"]*"', rf'\g<1>"{" ".join(sorted(hooks))}"', old)
    new = re.sub(r'(let CALLS_EMPTY = )"[^"]*"', rf'\g<1>"{" ".join(sorted(empty))}"', new)
    drawn = any(re.search(r'^\s*#include "\.\./matter/', text_of(file), re.M) for file in (ROOT / 'shaders/render').rglob('*') if file.is_file())
    new = re.sub(r'(let POURED_IS_DRAWN = )\w+', rf'\g<1>{str(drawn).lower()}', new)
    the_made_files({path: new}, write)
    return f'nothing yet: hooks that are called: {", ".join(sorted(hooks)) or "none"}; functions without a body: {", ".join(sorted(empty)) or "none"}'


def the_made_files(made, write):
    for path, text in made.items():
        old = text_of(path) if path.exists() else ''
        if old != text and write:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding='utf-8', newline='\n')
            print(f'written: {path.relative_to(ROOT)}')
        elif old != text:
            wrong.append(f'{path.relative_to(ROOT)} is not what the code says any more: python3 scripts/check_moddable.py --write')


# ── data files as an editor sees them ───────────────────────────────────────────────────

def relaxed(text):
    """JSON as Agon reads it: with remarks and with commas at the end."""
    out, i, quoted = [], 0, False
    while i < len(text):
        c = text[i]
        if quoted:
            out.append(text[i:i + 2] if c == '\\' else c)
            i += 2 if c == '\\' else 1
            quoted = c != '"'
            continue
        if text.startswith('//', i):
            i = text.find('\n', i) if '\n' in text[i:] else len(text)
            continue
        if text.startswith('/*', i):
            i = text.index('*/', i) + 2
            continue
        quoted = c == '"'
        out.append(c)
        i += 1
    return json.loads(re.sub(r',(\s*[}\]])', r'\1', ''.join(out)))


KINDS = {'object': dict, 'array': list, 'string': str, 'boolean': bool, 'null': type(None)}


def fits(value, schema, whole, path=''):
    """The first thing in which a value does not follow its schema, or None. Only what our schemas use."""
    if '$ref' in schema:
        schema = whole['definitions'][schema['$ref'].split('/')[-1]]
    if 'type' in schema:
        types = schema['type'] if isinstance(schema['type'], list) else [schema['type']]
        if not any(isinstance(value, KINDS[t]) if t != 'number' else isinstance(value, (int, float)) and not isinstance(value, bool) for t in types):
            return f'{path}: must be {" or ".join(types)}'
    if 'enum' in schema and value not in schema['enum']:
        return f'{path}: "{value}" is none of {", ".join(map(str, schema["enum"]))}'
    if 'pattern' in schema and isinstance(value, str) and not re.search(schema['pattern'], value):
        return f'{path}: "{value}" does not look right'
    for one in schema.get('allOf', []):
        if bad := fits(value, one, whole, path):
            return bad
    if 'anyOf' in schema:
        bad = [fits(value, one, whole, path) for one in schema['anyOf']]
        if all(bad):
            return bad[-1]
    if isinstance(value, str) and len(value.encode()) > schema.get('maxLength', 1 << 30):
        return f'{path}: too long'
    if isinstance(value, list):
        if len(value) > schema.get('maxItems', 1 << 30):
            return f'{path}: too many'
        for i, x in enumerate(value):
            if bad := fits(x, schema.get('items', {}), whole, f'{path}[{i}]'):
                return bad
    if isinstance(value, dict):
        known, others = schema.get('properties', {}), schema.get('additionalProperties', True)
        for name in schema.get('required', []):
            if name not in value:
                return f'{path}: {name} is missing'
        for name, x in value.items():
            if name in known:
                bad = fits(x, known[name], whole, f'{path}.{name}')
            elif others is False:
                bad = f'{path}: there is no field {name}'
            else:
                bad = fits(x, others, whole, f'{path}.{name}') if isinstance(others, dict) else None
            if bad:
                return bad
    return None


def the_files(folders):
    """Every data file of the base game, the examples and the templates against the schemas in mods/sdk/schemas/."""
    known = {file.stem: json.loads(text_of(file)) for file in sorted((SDK / 'schemas').glob('*.json'))}
    checked, others = 0, set()
    for folder in folders:
        for file in sorted(folder.rglob('*.json')):
            inside = file.relative_to(folder)
            kind = 'mod' if inside.as_posix() == 'mod.json' else inside.parts[0] if len(inside.parts) > 1 else None
            try:
                value = relaxed(text_of(file))
            except ValueError as problem:
                wrong.append(f'{file.relative_to(ROOT)}: {problem}')
                continue
            if kind not in known:
                others.add(kind)
                continue
            checked += 1
            if bad := fits(value, known[kind], known[kind]):
                wrong.append(f'{file.relative_to(ROOT)}{bad} (mods/sdk/schemas/{kind}.json)')
    return f'{checked} data files follow their schemas' + (f'; no schema yet for {", ".join(sorted(map(str, others)))}' if others else '')


def main():
    if set(sys.argv[1:]) - {'--write', '--strict'}:
        sys.exit(__doc__)
    print(the_contract())
    print(the_examples())
    words = texts()
    print(f'{len(words)} texts of the pages')
    problems = contracts.check()
    if problems:
        sys.exit('\n'.join(problems))
    print(nothing_yet('--write' in sys.argv))
    there = [p for p in contracts.allowed() if (ROOT / contracts.entry(p)).exists()]
    templates = [f for f in sorted((SDK / 'templates').glob('*')) if f.is_dir()]
    examples = [f for f in sorted((ROOT / 'mods/examples').glob('*')) if f.is_dir()]
    seen = look({f.name: f for f in [*templates, *examples]})
    known = the_readers(seen, there)
    made = {SDK / 'schemas' / f'{kind}.json': text for kind, text in schemas(seen, known).items()}
    made[SDK / 'templates/translation/text/xx.json'] = language(words)
    the_made_files(made, '--write' in sys.argv)
    for x in seen['problems']:
        wrong.append(f'mods/agon.base/{x["file"]} line {x["line"]}: {x["text"]}')
    early = {}
    for f in [*templates, *examples]:
        for x in seen['mods'][f.name]:
            kind = x['file'].split('/')[0]
            if kind in readers_in_the_plan() and kind not in known:
                early.setdefault(kind, []).append(f.name)
                continue
            wrong.append(f'{f.relative_to(ROOT)}/{x["file"]} line {x["line"]}: {x["text"]}' if x['source'] != 'agon.base' else f'mods/agon.base/{x["file"]} line {x["line"]}, with {f.name}: {x["text"]}')
    for kind, names in early.items():
        missing.append(f'{kind}/ of {", ".join(sorted(set(names)))} cannot be checked before {readers_in_the_plan()[kind][0]} reads this folder')
    print(f'{len(templates)} templates and {len(examples)} examples read by {len({r["package"] for r in seen["read"]})} packages')
    print(the_files([ROOT / 'mods/agon.base', *templates, *examples]))
    for line in missing:
        print(f'missing  {line}')
    for line in wrong:
        print(f'WRONG    {line}')
    print(f'{len(wrong)} wrong, {len(missing)} still missing')
    sys.exit(1 if wrong or (missing and '--strict' in sys.argv) else 0)


if __name__ == '__main__':
    main()
