#!/usr/bin/env python3
"""The shader hooks of mods (WS2): agonc builds the engine's shaders again with the functions of mods inside, and the results run on the
software driver. Checked: every shader of the engine as it is, hooks of several mods in their order, loops that never end, the exact pass
for matter, and what a modder reads after each kind of mistake. docs/MODDING.md §6, §23. Alone or through scripts/test.py mods/shader.

  shader_test.py --picture <file.glsl> <from.png> <to.png>     puts a finish hook on a picture of the game
"""
import concurrent.futures
import os
import shutil
import struct
import subprocess
import sys
import time
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path[:0] = [str(ROOT / 'scripts'), str(ROOT / 'native/mod'), str(ROOT / 'tools')]
import build
import build_shaders
import fetch_toolchain
import steps
import test as runner

OUT = steps.BUILD / 'mod/test/shader'
HEAD = '#version 450\n#extension GL_GOOGLE_include_directive : require\n#include "../common/bindings.glsl"\n'
TAIL = '''layout(local_size_x = 1) in;
layout(std430, binding = AT_CHECK) buffer Out { vec4 result; };
'''
# Three small shaders with a hook, as an engine shader has it. The renderer and the matter solver get their calls from WS6 and WS4.
FINISH = ('engine render/try.comp', f'{HEAD}#include "mod/finish.glsl"\n{TAIL}void main() {{ result = vec4(hook_finish(vec3(0.25, 0.5, 0.75), vec2(0.5, 0.25)), 1.0); }}\n')
MATTER = ('engine matter/try.comp', f'''{HEAD}#include "../common/exact.glsl"
struct Cell {{ vec3 move; uint material; }};
struct Place {{ vec3 at; uint tick; }};
#include "mod/matter.glsl"
{TAIL}void main() {{ Cell c = Cell(vec3(1.0, 2.0, 4.0), 17u); hook_matter(c, Place(vec3(0.0), 3u)); result = vec4(c.move, 1.0); }}
''')
PICTURE = ('engine render/picture.comp', f'''{HEAD}#include "mod/finish.glsl"
layout(local_size_x = 8, local_size_y = 8) in;
layout(std430, binding = AT_CHECK) buffer Out {{ uint after[]; }};
layout(std430, binding = AT_CHECK + 1) buffer In {{ uint pixels[]; }};
layout(push_constant) uniform Push {{ uvec2 size; }};
void main() {{
    uvec2 at = gl_GlobalInvocationID.xy;
    if (any(greaterThanEqual(at, size))) return;
    vec3 c = unpackUnorm4x8(pixels[at.y * size.x + at.x]).rgb;
    after[at.y * size.x + at.x] = packUnorm4x8(vec4(hook_finish(c, (vec2(at) + 0.5) / vec2(size)), 1.0));
}}
''')
problems = []


def check(fine, what):
    if not fine:
        problems.append(what)
        print(f'NOT     {what}')


def agonc(name, *lines):
    """Runs one job. (exit code, what it printed, {name of the shader: SPIR-V}, seconds)"""
    box = OUT / name.replace(' ', '-')
    shutil.rmtree(box, ignore_errors=True)
    box.mkdir(parents=True)
    job = b''
    for line in lines:
        if isinstance(line, tuple):                                # a file: its line has the size, and the text follows
            text = line[1].encode()
            job += f'{line[0]} {len(text)}\n'.encode() + text + b'\n'
        else:
            job += line.encode() + b'\n'
    (box / 'job.txt').write_bytes(job)
    start = time.time()
    run = subprocess.run([build.alone(), 'shader', box], capture_output=True, text=True, timeout=60)
    seconds, made = time.time() - start, {}
    if (box / 'shaders.bin').exists():
        data, at = (box / 'shaders.bin').read_bytes(), 0
        while at < len(data):
            end = data.index(b'\n', at)
            _, size, _, shader = data[at:end].decode().split(' ', 3)
            made[shader] = data[end + 1:end + 1 + int(size)]
            at = end + 2 + int(size)
    return run.returncode, run.stdout + run.stderr, made, seconds


def hook(name, text):
    return f'file shaders/{name}.glsl', text


def valid(shaders):
    """spirv-val on many shaders at the same time; the names of those it refuses."""
    tool = fetch_toolchain.path('ndk') / 'shader-tools/linux-x86_64/spirv-val'
    def one(item):
        return item[0], subprocess.run([tool, '--target-env', 'vulkan1.1', '-'], input=item[1], capture_output=True)
    with concurrent.futures.ThreadPoolExecutor(os.cpu_count() or 2) as pool:
        return [f'{name}: {r.stderr.decode()[:200]}' for name, r in pool.map(one, shaders.items()) if r.returncode]


def device(jobs):
    """Runs shaders on the software driver. jobs: [(SPIR-V, width, height, bytes in)]; gives back [bytes out]."""
    runner.contracts.check()
    box = OUT / 'device'
    for part in ('run', 'files'):
        shutil.rmtree(box / part, ignore_errors=True)
        (box / part).mkdir(parents=True)
    program = runner.compile_goose(HERE / 'shader.goose', box, runner.prepare())
    if not (box / 'assets').exists():
        (box / 'assets').symlink_to(steps.BUILD / 'assets')
    lines = []
    for i, (spirv, width, height, data) in enumerate(jobs):
        (box / f'run/{i}.spv').write_bytes(spirv)
        (box / f'run/{i}.in').write_bytes(data)
        lines.append(f'{i}.spv {width} {height} {i}.in {i}.out\n')
    (box / 'run/run.txt').write_text(''.join(lines))
    run = subprocess.run([program], capture_output=True, text=True, timeout=100, cwd=box / 'run', env=runner.environment(box / 'files'))
    if run.returncode or 'vulkan check' in run.stdout + run.stderr:
        sys.exit(f'the shaders did not run\n{(run.stdout + run.stderr)[-3000:]}')
    return [(box / f'run/{i}.out').read_bytes() for i in range(len(jobs))], run.stdout


NIGHT = '''// The last step for every pixel.
vec3 mod_finish(vec3 color, vec2 uv) {
    float light = dot(color, vec3(0.2, 0.7, 0.1));
    return vec3(0.15, 1.0, 0.25) * light * 3.0;
}
'''
HALF = '''#define PART 0.5
const float FULL = 1.0, NONE = 0.0;
struct Lamp { float light, off; };
float light(Lamp lamp) { return lamp.light * PART; }       /* the same name as a field, and as a word of the other mod */
vec3 mod_finish(vec3 c, vec2 uv) { Lamp lamp = Lamp(1.0, 0.0); return c * light(lamp) * FULL + lamp.off; }
'''
ADD = 'const float FULL = 0.25;\nfloat light(vec3 c) { return FULL; }\nvec3 mod_finish(vec3 c, vec2 uv) { return c + light(c) + vec3(uv, 0.0); }\n'
STICKY = '''void mod_matter(inout Cell c, const Place p) {
    if (c.material == MAT_honey) { c.move *= 0.98; }
    c.move.z = exact_rcp(c.move.z);
}
'''
ENDLESS = '''float turns = 0.0;
vec3 mod_finish(vec3 c, vec2 uv) {
    float n = 0.0;
    for (int i = 0; i < 8; ++i) for (int j = 0; j < 4; ++j) n += 1.0;
    int k = 5;
    while (k > 0) { k--; n += 100.0; }
    float m = 0.0;
    for (;;) { m += 1.0; if (m < 0.0) break; }
    do { m += 0.0; } while (true);
    return vec3(n, m, 7.0);
}
'''
# (what the modder wrote, the line, the sentence)
MISTAKES = [
    ('vec3 mod_finish(vec3 c, vec2 uv) {\n    return c * lihgt;\n}\n', 2, 'there is no lihgt here'),
    ('vec3 mod_finish(vec3 c, vec2 uv) {\n    float x = c;\n    return c * x;\n}\n', 2, 'a vec3 cannot become a float'),
    ('vec3 mod_finish(vec3 c, vec2 uv) {\n    return glow(c);\n}\n', 2, 'there is no function glow that takes these values'),
    ('vec3 mod_finish(vec3 c, vec2 uv) {\n    float a = 1.0\n    return c;\n}\n', 3, ', or ; is missing before return'),
    ('// nothing yet\n', 1, 'there is no function vec3 mod_finish(vec3 color, vec2 uv) in this file'),
    ('\n\nfloat mod_finish(vec3 c) { return 1.0; }\n', 3, 'this function must be written vec3 mod_finish(vec3 color, vec2 uv)'),
    ('void mod_finish(vec3 c, vec2 uv) { }\n', 1, 'this function must be written vec3 mod_finish(vec3 color, vec2 uv)'),
    ('vec3 mod_finish(vec3 c, vec2 uv) {\n    if (c.x > 0.0) {\n    return c;\n}\n', 1, 'this { is never closed'),
    ('vec3 mod_finish(vec3 c, vec2 uv) {\n    return c;\n}\n}\n', 4, 'this } closes nothing'),
    ('/* a note\nvec3 mod_finish(vec3 c, vec2 uv) { return c; }\n', 1, 'this /* has no */'),
    ('#if 1\nvec3 mod_finish(vec3 c, vec2 uv) { return c; }\n', 1, 'this #if has no #endif'),
    ('#include "render/world.glsl"\nvec3 mod_finish(vec3 c, vec2 uv) { return c; }\n', 1, '#include cannot stand in a hook'),
    ('\nlayout(binding = 0) buffer World { uint world[]; };\nvec3 mod_finish(vec3 c, vec2 uv) { return c; }\n', 2, 'layout belongs to the engine, a hook cannot use it'),
    ('float a(float x) { return a(x - 1.0); }\nvec3 mod_finish(vec3 c, vec2 uv) { return c * a(1.0); }\n', 2, 'a function of this file calls itself; shaders cannot do that'),
    ('#define EVER (;;)\nvec3 mod_finish(vec3 c, vec2 uv) {\n    for EVER c *= 1.0;\n    return c;\n}\n', 3, 'a for loop is written for (int i = 0; i < 8; ++i)'),
    ('vec3 mod_finish(vec3 c, vec2 uv) {\n    while (bool more = c.x > 1.0) c *= 0.5;\n    return c;\n}\n', 2, 'declare more before the loop'),
]


def main():
    build.alone()
    # 1. The engine as it is: the same shaders as the build makes, and valid.
    code, said, made, seconds = agonc('every', 'every')
    build_shaders.build()
    folder = ROOT / 'shaders'
    names = {f.relative_to(folder).as_posix() + end for f in folder.rglob('*') if f.suffix in ('.comp', '.vert', '.frag') and 'check' not in f.relative_to(folder).parts
             for end, _ in build_shaders.variants(f.read_text())}
    check(code == 0 and not said and set(made) == names, f'all shaders of the engine: {said} {names ^ set(made)}')
    check(not (bad := valid(made)), f'valid: {bad}')
    print(f'{len(made)} shaders of the engine without hooks: {seconds * 1000:.0f} ms, {sum(map(len, made.values())) // 1024} KB, all valid')

    # 2. Hooks: values, order, the end of loops, the exact pass.
    code, said, night, seconds = agonc('night', FINISH, MATTER, 'mod ana.night', hook('finish', NIGHT))
    check((code, said, list(night)) == (0, '', ['render/try.comp']), f'only the shader with the hook is built: {code} {said} {list(night)}')
    print(f'one hook: {seconds * 1000:.0f} ms')
    first = agonc('half add', FINISH, 'mod ana.half', hook('finish', HALF), 'mod ben.add', hook('finish', ADD))
    last = agonc('add half', FINISH, 'mod ben.add', hook('finish', ADD), 'mod ana.half', hook('finish', HALF))
    loops = agonc('endless', FINISH, 'mod ana.endless', hook('finish', ENDLESS))
    sticky = agonc('sticky', MATTER, 'mod ana.sticky', 'number MAT_honey 17', hook('matter', STICKY))
    results = [night, first[2], last[2], loops[2], sticky[2]]
    for name, (code, said, made, _) in (('half, add', first), ('add, half', last), ('endless', loops), ('sticky', sticky)):
        check(code == 0 and not said and len(made) == 1, f'{name}: {code} {said}')
        check(not (bad := valid(made)), f'{name} is valid: {bad}')
    example = lambda id: (ROOT / f'mods/examples/{id}/shaders')
    code, said, made, _ = agonc('examples', FINISH, MATTER, 'mod philipi.night-vision', hook('finish', (example('philipi.night-vision') / 'finish.glsl').read_text()),
                                'mod philipi.sticky', 'number MAT_honey 17', hook('matter', (example('philipi.sticky') / 'matter.glsl').read_text()))
    check(code == 0 and not said and len(made) == 2 and not valid(made), f'the two examples that come with the game: {code} {said}')
    if not problems:
        got, _ = device([(*made.values(), 1, 1, bytes(16)) for made in results])
        numbers = [struct.unpack('4f', g)[:3] for g in got]
        light = 0.25 * 0.2 + 0.5 * 0.7 + 0.75 * 0.1
        for name, have, want in (('night', numbers[0], (0.45 * light, 3 * light, 0.75 * light)), ('half, then add', numbers[1], (0.875, 0.75, 0.625)),
                                 ('add, then half', numbers[2], (0.5, 0.5, 0.5)), ('loops', numbers[3], (532, numbers[3][1], 7)),
                                 ('sticky', numbers[4], (0.98, 1.96, 1 / 3.92))):
            print(f'{name}: {" ".join(f"{h:g}" for h in have)}')
            check(all(abs(h - w) < 1e-5 for h, w in zip(have, want)), f'{name} should be {want}')
        check(900 < numbers[3][1] <= 1000, f'the endless loop ends after {numbers[3][1]} rounds')

    # 3. Mistakes: each is named with its mod, file, line and a plain sentence, and the mods without a mistake are built all the same.
    lines = []
    for i, (text, _, _) in enumerate(MISTAKES):
        lines += [f'mod someone.number-{i}', hook('finish', text)]
    code, said, made, seconds = agonc('mistakes', FINISH, *lines, 'mod ana.night', hook('finish', NIGHT), hook('finnish', NIGHT), hook('passes/glow', ''))
    check(code == 0 and made == night_as(night, len(MISTAKES), made), 'the mod without a mistake is built')
    want = {f'error\t{i}\tshaders/finish.glsl\t{line}\t{sentence}' for i, (_, line, sentence) in enumerate(MISTAKES)}
    want |= {f'note\t{len(MISTAKES)}\tshaders/finnish.glsl\t0\tno hook has this name; the hooks are matter, surface, volume, sky, finish and ui',
             f'note\t{len(MISTAKES)}\tshaders/passes/glow.glsl\t0\tthis version of Agon cannot build passes of mods yet'}
    have = set(said.splitlines())
    for line in sorted(want ^ have):
        check(False, ('missing: ' if line in want else 'too much: ') + line.replace('\t', ' | '))
    print(f'{len(MISTAKES)} mods with a mistake and one without: {seconds * 1000:.0f} ms')
    code, said, made, _ = agonc('inexact', MATTER, 'mod ana.wave', hook('matter', 'void mod_matter(inout Cell c, const Place p) {\n    c.move.x = sin(c.move.x);\n    c.move.y = c.move.y / 3.0;\n}\n'))
    rows = [line.split('\t') for line in said.splitlines()]
    check(code == 0 and not made and [r[:4] for r in rows] == [['error', '0', 'shaders/matter.glsl', '2'], ['error', '0', 'shaders/matter.glsl', '3']], f'the exact pass names both lines: {said}')
    print('\n'.join(' | '.join(r[2:]) for r in rows))
    code, said, made, _ = agonc('nobody calls it', MATTER, 'mod ana.night', hook('finish', NIGHT))
    check((code, said, made) == (0, 'note\t0\tshaders/finish.glsl\t0\tnothing in this version of Agon calls this hook yet\n', {}), f'a hook that no shader calls is named: {code} {said} {list(made)}')
    code, said, _, _ = agonc('cut off', 'mod ana.night', 'file shaders/finish.glsl 5000')
    check(code == 1 and 'nothing to compile' in said, f'a job that was cut off: {code} {said}')
    sys.exit(f'{len(problems)} problems' if problems else 0)


def night_as(night, number, made):
    """The same shader; only the names were left out, so the number of the mod does not matter."""
    return night if len(made) == 1 and made.keys() == night.keys() and len(*made.values()) == len(*night.values()) else None


def pixels_of(file):
    """(width, height, RGBA) of a PNG with 8 bits and 3 or 4 colours."""
    data, at, packed = Path(file).read_bytes(), 8, b''
    while at < len(data):
        size, kind = struct.unpack('>I4s', data[at:at + 8])
        body = data[at + 8:at + 8 + size]
        if kind == b'IHDR':
            width, height, bits, colours = struct.unpack('>IIBB', body[:10])
        packed += body if kind == b'IDAT' else b''
        at += size + 12
    deep = {2: 3, 6: 4}[colours]
    raw, stride, before, out = zlib.decompress(packed), width * deep, bytearray(width * deep), bytearray()
    for y in range(height):
        way, row = raw[y * (stride + 1)], bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for i in range(stride if way else 0):
            a, b, c = row[i - deep] if i >= deep else 0, before[i], before[i - deep] if i >= deep else 0
            near = min((abs(b - c), 0, a), (abs(a - c), 1, b), (abs(a + b - 2 * c), 2, c))[2]
            row[i] = (row[i] + (0, a, b, (a + b) // 2, near)[way]) & 255
        for x in range(width):
            out += row[x * deep:x * deep + 3] + b'\xff'
        before = row
    return width, height, bytes(out)


def picture(glsl, source, target):
    import screenshot
    width, height, pixels = pixels_of(source)
    code, said, made, seconds = agonc('picture', PICTURE, 'mod my.hook', hook('finish', Path(glsl).read_text()))
    print(said, end='')
    if not made:
        sys.exit(1)
    got, times = device([(made['render/picture.comp'], width, height, pixels)])
    Path(target).write_bytes(screenshot.png(width, height, b''.join(got[0][i:i + 3] for i in range(0, len(got[0]), 4))))
    print(f'{target}: {width} x {height}, compiled in {seconds * 1000:.0f} ms, drawn in {float(times.split()[-1]):.0f} ms on the software driver')


if __name__ == '__main__':
    if len(sys.argv) == 5 and sys.argv[1] == '--picture':
        picture(*sys.argv[2:])
    else:
        main()
