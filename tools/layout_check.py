#!/usr/bin/env python3
"""Compares structs of Goose with the same structs in shaders: every number at the same byte. Owner: WS1.
Docs: docs/ARCHITECTURE.md §2.2 rule 4.

  layout_check.py          compares all of them; scripts/test.py does it too
  layout_check.py --show   also prints where every number lies

How to use it: write the name of the Goose struct behind the first line of the struct or block in GLSL.

  struct Mark { vec2 at, size; uint glyph; };                       // layout: gfx.CheckMark
  layout(push_constant) uniform Push { uint count; };               // layout: gfx.CheckCount

The Goose side comes from the sources: Goose packs its structs, so every field begins where the one before it ends. The GLSL side
comes from the compiled shader, so from what the graphics chip really reads. Two traps this finds: in GLSL a number starts at a multiple of 4 bytes, a vec2
at a multiple of 8, a vec3 or vec4 at a multiple of 16, in Goose anywhere; and two fields of the same type that were exchanged on one side only.
"""
import re
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / 'scripts'))
import build_shaders
import contracts
import fetch_toolchain
import steps

PLAIN = {'u8': ('u', 1), 'i8': ('i', 1), 'bool': ('u', 1), 'u16': ('u', 2), 'i16': ('i', 2), 'u32': ('u', 4), 'i32': ('i', 4), 'f32': ('f', 4),
         'u64': ('u', 8), 'i64': ('i', 8), 'f64': ('f', 8)}


class Wrong(Exception):
    pass


# ── Goose ───────────────────────────────────────────────────────────────────────────────

def parts(text):
    """Splits at the commas that stand in no bracket."""
    out, depth, start = [], 0, 0
    for i, c in enumerate(text):
        depth += (c in '([{') - (c in ')]}')
        if c == ',' and depth == 0:
            out.append(text[start:i])
            start = i + 1
    return [p.strip() for p in out + [text[start:]] if p.strip()]


def goose_structs(text):
    """{name: [(field, type)]} of one source text; also {name: type} of other names for types, and {name: number} of constants."""
    text = re.sub(r'//[^\n]*', '', re.sub(r'"(?:\\.|[^"\\\n])*"', '""', text))
    found = {m[1]: int(m[2]) for m in re.finditer(r'^let (\w+)(?:: \w+)? = (\d+);', text, re.M)}
    found |= {m[1]: m[2] for m in re.finditer(r'^type (\w+) = ([\w.:]+);', text, re.M)}
    for m in re.finditer(r'\bstruct\s+(\w+)\s*\{', text):
        depth, end = 1, m.end()
        while depth and end < len(text):
            depth += (text[end] == '{') - (text[end] == '}')
            end += 1
        fields = []
        for part in parts(text[m.end():end - 1]):
            name, _, kind = part.partition(':')
            fields.append((name.strip(), kind.split('=')[0].strip()))
        found[m[1]] = fields
    return found


class Goose:
    def __init__(self, src, stdlib):
        vec = (Path(stdlib) / 'vec.goose').read_text(encoding='utf-8')
        self.src, self.packages = Path(src), {'vec': {m[1]: [(c, m[3]) for c in 'xyzw'[:int(m[2])]] for m in re.finditer(r'^type (\w+) = vec(\d)<(\w+)>;', vec, re.M)}}

    def structs(self, package):
        if package not in self.packages:
            files = sorted((self.src / package).glob('*.goose'))
            if not files:
                raise Wrong(f'there is no package `{package}`')
            self.packages[package] = {k: v for f in files for k, v in goose_structs(f.read_text(encoding='utf-8')).items()}
        return self.packages[package]

    def lay(self, package, kind, at=0, name=''):
        """([(byte, kind, bytes, name)], size) of a type. Goose leaves no gaps."""
        array = re.fullmatch(r'(.+)\[(\w+)\]', kind)
        if array:
            count = array[2] if array[2].isdigit() else self.structs(package).get(array[2])
            if not str(count).isdigit():
                raise Wrong(f'the length `{array[2]}` is unknown')
            out, one = [], 0
            for i in range(int(count)):
                more, one = self.lay(package, array[1], at + i * one, f'{name}[{i}]')
                out += more
            return out, one * int(count)
        if kind in PLAIN:
            sign, size = PLAIN[kind]
            return [(at, sign, size, name)], size
        if re.search(r'[\[<]', kind):
            raise Wrong(f'`{kind}` is no plain number')
        home, _, short = kind.replace('::', '.').rpartition('.')
        home = home or (package if short in self.structs(package) else 'vec')
        if short not in self.structs(home):
            raise Wrong(f'`{kind}` in {package} is no struct of plain numbers')
        if isinstance(self.structs(home)[short], str):
            return self.lay(home, self.structs(home)[short], at, name)
        out, end = [], 0
        for field, inner in self.structs(home)[short]:
            more, size = self.lay(home, inner, at + end, f'{name}.{field}' if name else field)
            out, end = out + more, end + size
        return out, end


# ── The compiled shader ─────────────────────────────────────────────────────────────────

def text_of(words):
    return struct.pack(f'<{len(words)}I', *words).split(b'\0')[0].decode()


class Shader:
    def __init__(self, data):
        words = struct.unpack(f'<{len(data) // 4}I', data)
        self.names, self.fields, self.offsets, self.strides, self.types, self.values, at = {}, {}, {}, {}, {}, {}, 5
        while at < len(words):
            count, op = words[at] >> 16, words[at] & 0xffff
            w = words[at + 1:at + count]
            if op == 5: self.names[w[0]] = text_of(w[1:])
            elif op == 6: self.fields[w[0], w[1]] = text_of(w[2:])
            elif op == 71 and w[1] == 6: self.strides[w[0]] = w[2]                      # ArrayStride
            elif op == 72 and w[2] == 35: self.offsets[w[0], w[1]] = w[3]               # Offset
            elif op == 43: self.values[w[1]] = w[2]
            elif 19 <= op <= 33: self.types[w[0]] = (op, w[1:])
            at += count

    def lay(self, kind, at=0, name=''):
        """[(byte, kind, bytes, name)]; an array without an end counts once."""
        op, w = self.types[kind]
        if op == 21: return [(at, 'i' if w[1] else 'u', w[0] // 8, name)]
        if op == 22: return [(at, 'f', w[0] // 8, name)]
        if op == 23:
            size = self.lay(w[0])[0][2]
            return [x for i in range(w[1]) for x in self.lay(w[0], at + i * size, f'{name}.{"xyzw"[i]}')]
        if op == 24:                                                                    # columns of vectors, 16 bytes apart but for vec2
            step = 8 if self.types[w[0]][1][1] == 2 else 16
            return [x for i in range(w[1]) for x in self.lay(w[0], at + i * step, f'{name}[{i}]')]
        if op == 28:
            return [x for i in range(self.values[w[1]]) for x in self.lay(w[0], at + i * self.strides[kind], f'{name}[{i}]')]
        if op == 29: return self.lay(w[0], at, f'{name}[]')
        if op == 30:
            return [x for i, inner in enumerate(w) for x in self.lay(inner, at + self.offsets[kind, i], f'{name}.{self.fields[kind, i]}' if name else self.fields[kind, i])]
        raise Wrong(f'a type of kind {op} cannot be compared')

    def find(self, name):
        """(type, bytes from one to the next in an array, or None) of the struct or block with this name that lies in memory."""
        for kind, (op, w) in self.types.items():
            if op == 30 and self.names.get(kind, '').split('.')[-1] == name and (not w or (kind, 0) in self.offsets):
                strides = [self.strides[a] for a, (o, inner) in self.types.items() if o in (28, 29) and inner[0] == kind and a in self.strides]
                return kind, max(strides, default=None)
        return None


# ── Both ────────────────────────────────────────────────────────────────────────────────

def compare(goose, glsl, size, stride):
    """What is different, as sentences. Bytes and halves in Goose may lie together inside one whole number in GLSL."""
    out, end = [], max((at + bytes_ for at, _, bytes_, _ in glsl), default=0)
    places = {}
    for at, kind, bytes_, name in glsl:
        for byte in range(at, at + bytes_):
            places[byte] = (at, kind, bytes_, name)
    used = set()
    for at, kind, bytes_, name in goose:
        there = places.get(at)
        if not there:
            out.append(f'`{name}` lies at byte {at}, where GLSL has ' + (f'nothing (it ends at {end})' if at >= end else 'a gap'))
        elif not (there[1:3] == (kind, bytes_) and there[0] == at or (bytes_ < 4 and there[1] in 'iu' and at + bytes_ <= there[0] + there[2])):
            out.append(f'byte {at}: `{name}` is {kind}{bytes_ * 8}, `{there[3]}` in GLSL is {there[1]}{there[2] * 8}' + ('' if there[0] == at else f' and begins at {there[0]}'))
        else:
            used.add(there[0])
    for at, kind, bytes_, name in glsl:
        if at not in used and not any('`' + name + '`' in line for line in out):
            out.append(f'`{name}` in GLSL at byte {at} has no number in Goose')
    # The same names at other places: exchanged fields of one type.
    where = {re.sub(r'\.[xyzw]$|\[\d*\]', '', name): at for at, _, _, name in reversed(glsl)}
    for at, _, _, name in reversed(goose):
        short = re.sub(r'\.[xyzw]$|\[\d*\]', '', name)
        first = min(a for a, _, _, n in goose if re.sub(r'\.[xyzw]$|\[\d*\]', '', n) == short)
        if at == first and where.get(short, at) != at and not out:
            out.append(f'`{short}` lies at byte {at} in Goose and at byte {where[short]} in GLSL: exchanged?')
    if stride and stride != size:
        out.append(f'one after the other they are {size} bytes apart in Goose and {stride} bytes in GLSL')
    return out


def marks(text):
    """[(line number, name in GLSL, package, struct)]"""
    out = []
    for number, line in enumerate(text.split('\n'), 1):
        m = re.search(r'//.*\blayout: (\w+)\.(\w+)', line)
        if m:
            name = re.search(r'\b(?:struct|uniform|buffer)\s+(\w+)', line[:line.index('//')])
            if not name:
                raise Wrong(f'line {number}: `layout:` has to stand behind the first line of a struct or block')
            out.append((number, name[1], m[1], m[2]))
    return out


def compiled(file, name, switches, sources):
    """The shader with the names of its fields. The one inside the game has none: the exact pass leaves them out."""
    target = steps.BUILD / 'layouts' / (name.replace('/', '-').replace(' ', '-').replace('=', '') + '.spv')
    command = [fetch_toolchain.path('ndk') / 'shader-tools/linux-x86_64/glslc', '--target-env=vulkan1.1', '-g', '-O0', '-I', build_shaders.SHADERS, *switches, file, '-o', target]
    if not steps.fresh(target, sources, command):
        target.parent.mkdir(parents=True, exist_ok=True)
        steps.run(command, name)
        steps.made(target, sources, command)
    return target.read_bytes()


def check(show=False):
    """(how many were compared, [what is wrong], [push blocks that name no Goose struct])"""
    shaders, goose = ROOT / 'shaders', Goose(contracts.TREE / 'src', fetch_toolchain.path('goose') / 'stdlib')
    problems, silent, done = [], [], {}
    for file in sorted(f for f in shaders.rglob('*') if f.suffix in ('.comp', '.vert', '.frag')):
        name = file.relative_to(shaders).as_posix()
        sources = build_shaders.included(file)
        try:
            wanted = [(f, *mark) for f in sources for mark in marks(f.read_text(encoding='utf-8'))]
        except Wrong as problem:
            problems.append(f'{name}: {problem}')
            continue
        push = [f for f in sources for line in f.read_text(encoding='utf-8').split('\n') if 'push_constant' in line.split('//')[0] and not re.search(r'//.*\blayout: ', line)]
        silent += [f.relative_to(ROOT).as_posix() for f in push]
        for end, switches in build_shaders.variants(file.read_text(encoding='utf-8')) if wanted else []:
            shader = Shader(compiled(file, name + end, switches, sources))
            for source, line, block, package, wanted_struct in wanted:
                key, found = (source, line), shader.find(block)
                done.setdefault(key, False)
                if not found or done[key]:
                    continue                             # this variant does not use it, or it was compared already
                done[key] = True
                title = f'{source.relative_to(ROOT).as_posix()}:{line}: {block} and {package}.{wanted_struct}'
                try:
                    if wanted_struct not in goose.structs(package):
                        raise Wrong(f'there is no struct `{wanted_struct}` in src/{package}/')
                    fields, size = goose.lay(package, wanted_struct)
                    inner = shader.lay(found[0])
                    problems += [f'{title}: {line_}' for line_ in compare(fields, inner, size, found[1])]
                except Wrong as problem:
                    problems.append(f'{title}: {problem}')
                    continue
                if show:
                    print(f'{title}, {size} bytes')
                    for at, kind, bytes_, field in fields:
                        print(f'  {at:4} {kind}{bytes_ * 8:<3} {field}')
    problems += [f'{source.relative_to(ROOT).as_posix()}:{line}: no shader reads this struct from memory, so it cannot be compared' for (source, line), was in done.items() if not was]
    return sum(done.values()), problems, sorted(set(silent))


def main():
    with fetch_toolchain.heavy():
        contracts.tree()
        count, problems, silent = check('--show' in sys.argv)
    if silent:
        print(f'layouts: push blocks that name no Goose struct: {", ".join(silent)}')
    for problem in problems:
        print(f'WRONG {problem}')
    print(f'layouts: {count} compared, ' + (f'{len(problems)} differences' if problems else 'every number lies at the same byte'))
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
