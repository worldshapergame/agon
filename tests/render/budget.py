#!/usr/bin/env python3
"""What the picture costs on a phone, in milliseconds, by Arm's offline compiler for the Mali-G715. Owner: WS6.

    python3 tests/render/budget.py [--parts] [--compiler <malioc>] [--json <file>]

The compiler is part of Arm Performance Studio (free of charge, not in this repository). Its cycles are per thread on one core
(128 multiply-adds or 8 texture reads are one cycle). The slowest phone Agon is made for has 7 cores at 890 MHz: 6.23 million core
cycles are a millisecond (docs/PLAN.md §5). Pictures are 540 x 1200 inside and 1080 x 2400 on the screen.

How it counts. The world is not mine, so every pass is compiled with a world that answers at once; what is left is this
package's own work. What only some pixels do (glass, varnish, thin edges) is counted by itself and added by its share;
--parts shows it. Rays are added by their steps: docs/PLAN.md §5 counted 23 to 34 steps for each inner pixel in real terrain,
of 0.93 cycles each. Memory: the chip reaches 64 bytes in a cycle, and threads that run together share them ("The Valhall shader
core", Arm 102203, Load/store unit). So a read of a buffer costs one 16th of what the compiler says if neighbours read the same
64 bytes, and all of it if each reads elsewhere; both ends are shown. A pixel that is written lies beside those of its neighbours,
always: 16 of 4 bytes are 64 bytes, of a group of 8 x 8 they lie in two such pieces at most. That is what it costs at the high end
(the compiler says 2 cycles for each write). Not in here: waiting for memory outside the chip. The plan's 8.2 ms has 4.5 ms for rays
in it, with such waiting; here rays have 3.4 at most. THIS IS NOT A MEASUREMENT ON A PHONE.
"""
import concurrent.futures
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts'))
import fetch_toolchain  # noqa: E402

CORES, CLOCK = 7, 890e6
INNER, OUTER = (540, 1200), (1080, 2400)
PIXELS, QUADS, FOURS = INNER[0] * INNER[1], INNER[0] * INNER[1] // 4, OUTER[0] * OUTER[1] // 4

# The world without a world: one read says what a ray met
WORLD = '''
#ifndef AGON_RENDER_WORLD
#define AGON_RENDER_WORLD
#include "common.glsl"
const int NOTHING = -1;
struct Met { float far; int what; float left; };
layout(std430, binding = AT_STAND_IN) readonly buffer StandIn { vec4 answers[]; };
vec4 answer(vec3 p, vec3 w) { return answers[(floatBitsToUint(p.x + w.y) ^ floatBitsToUint(p.y + w.z)) >> 20]; }
bool find(vec3 from, vec3 along, float begin, float end, float wide, int inside, out Met met) { vec4 a = answer(from, along); met = Met(a.x, int(a.y), a.z); return a.w > begin; }
float clear_way(vec3 from, vec3 along, float begin, float end, float wide) { return answer(from, along).x; }
vec3 normal_of(Met met, vec3 p) { return normalize(answer(p, p).xyz); }
uint look_at(Met met) { return uint(met.what); }
bool looks_clear(int what) { return what > 7; }
bool moves(Met met) { return met.what > 9; }
float open_to(vec3 from, vec3 along, float begin, float end, float disc, bool through) { return answer(from, along)[through ? 0 : 1]; }
#endif
'''

# What only some materials have: a metal's or a clear thing's second eight numbers; light of its own
RARE_LOOKS = [('looks at metal or something clear', '@looks.glsl if (k.body.w > 0.0 || k.face.w > 0.5)', 'if (false)', 0.15), ('looks at something that glows', '@looks.glsl if ((w.y & 0x8000u) != 0u)', 'if (false)', 0.05)]
# name, shader, threads in a frame, and what only some threads do: what it is, how to take it out of the shader (old text, new text), and
# the share of all threads that do it. The shares are guesses for a scene with water, glass, varnish and much sky. A fifth entry names the
# part inside which it lies: its share is one of those.
PASSES = [
    ('start', 'start.comp', PIXELS / 64, []),
    ('primary', 'primary.comp', PIXELS, [
        ('goes on through glass or from a mirror', 'if (!clear && !is_mirror(k)) { look = here;', 'if (true) { look = here;', 0.2),
        ('is kept as turned', 'if (!straight_on) {', 'if (false) {', 0.2), *RARE_LOOKS]),
    ('bounce', 'light.comp PASS=0', QUADS, [
        ('ray for the first face of glass', 'if (how == RAY_GLASS) {', 'if (false) {', 0.1),
        ('ray for metal or varnish', 'else if (how == RAY_GLOSS) {', 'else if (false) {', 0.1),
        ('goes on through glass or from a mirror', '@ray.glsl if (!is_clear(k) && !is_mirror(k)) {', 'if (true) {', 0.1),
        ('sees sharply what is lit by way of glass', '@ray.glsl if (sharp) sun += ', 'if (false) sun += ', 0.2),
        ('makes or keeps remembered light', '@memory.glsl if (asks) {', 'if (false) {', 0.25), *RARE_LOOKS]),
    ('learn 0', 'learn.comp PASS=0', 131072, []),
    ('learn 1', 'learn.comp PASS=1', 4096, []),
    ('filter', 'filter.comp', QUADS, [('something that comes into sight', 'if (old.a < 4.0) {', 'if (false) {', 0.1)]),
    ('light', 'light.comp PASS=1', PIXELS, [
        ('an edge or something thin', 'if (!found) {', 'if (false) {', 0.05),
        ('more than one try for a quad', 'for (int i = 0; i < 4 && !found; ++i) {', 'for (int i = 0; i < 1; ++i) {', 0.1),
        ('varnish', 'if (needs == NEEDS_BOTH) {', 'if (false) {', 0.1),
        ('behind glass', 'if (glass) {', 'if (false) {', 0.2),
        ('air on the way', 'if (!sky && hazy > 0.0) {', 'if (false) {', 0.5),
        ('sunlight by way of glass or mirrors', '@caustics.glsl if (whole == NO_CELL) return vec3(0.0);', 'return vec3(0.0);', 0.3),
        ('looks for a cell in the second place', '@caustics.glsl if (any(equal(keys, uvec4(0u)))) return NO_CELL;', 'return NO_CELL;', 0.05, 'sunlight by way of glass or mirrors'),
        ('sky', 'if (sky) {', 'if (false) {', 0.2), *RARE_LOOKS]),
    ('caustics 0', 'caustics.comp PASS=0', 384, []),
    ('caustics 1', 'caustics.comp PASS=1', 10240, [('gives light to a cell, for each cell', '                for (; x <= end; x += step_) {', '                for (; false; ) {', 6.5),
        ('looks in the second place', '@caustics.glsl if (any(equal(keys, uvec4(0u)))) return NO_CELL;', 'return NO_CELL;', 0.05, 'gives light to a cell, for each cell'),
        ('makes one, at the first try', '@caustics.glsl if (slot != NO_CELL) return slot;', 'return slot;', 0.3, 'gives light to a cell, for each cell')]),      # (study/counts.py: 13 small and large ones for each path that lands, and some walked over; 4,733 of 10,240 threads are such paths)
    ('caustics 2', 'caustics.comp PASS=2', 131072, [('a cell in use', 'if (cell_keys[i >> 2][i & 3u] == 0u) return;', 'return;', 0.4)]),
    ('gather', 'gather.comp', FOURS, [('something that comes into sight', 'if (few) {', 'if (false) {', 0.15), ('an edge', 'if (edge) light', 'if (false) light', 0.25)]),
    ('meter', 'tone.comp PASS=1', PIXELS / 16, []),
    ('tone', 'tone.comp PASS=0', 32 ** 3, []),                          # only while the eye gets used to another light
    ('final', 'final.frag', OUTER[0] * OUTER[1], []),
]
WRITTEN = dict(start=1, primary=4, bounce=2, filter=2, light=1, gather=5, tone=1)                 # pixels of images, by each thread
RAY_STEPS, STEP = (23, 34), 0.93
CAUSTIC_STEPS = 2048 * 28 + 8192 * 3.5 * 28                             # looks from the sun, and paths that meet 3 or 4 faces: not in the plan's count


def compiler():
    if '--compiler' in sys.argv:
        return sys.argv[sys.argv.index('--compiler') + 1]
    found = shutil.which('malioc') or next(iter(sorted(Path('/tmp').glob('*/arm/*/mali_offline_compiler/malioc'))), None)
    if not found:
        sys.exit('skipped: malioc of Arm Performance Studio is not installed')
    return str(found)


def count(box, malioc, glslc, shader, cuts):
    """Cycles of the longest way through a shader with these parts taken out: arithmetic, buffers, textures; and facts about it"""
    file, *switches = shader.split()
    here = Path(tempfile.mkdtemp(dir=box))
    shutil.copytree(ROOT / 'shaders/render', here / 'render')
    (here / 'common').symlink_to(ROOT / 'shaders/common')
    (here / 'render/world.glsl').write_text(WORLD)
    for old, new in cuts:
        other = re.match(r'@(\S+) ', old)
        at, old = here / 'render' / (other[1] if other else file), old[other.end():] if other else old
        text = at.read_text()
        if old not in text:
            sys.exit(f'{at.name} no longer has the line "{old}": put PASSES of tests/render/budget.py right')
        at.write_text(text.replace(old, new))
    subprocess.run([glslc, '--target-env=vulkan1.1', '-O', *[f'-D{s}' for s in switches], '-o', here / 'x.spv', here / 'render' / file], check=True)
    kind = '--fragment' if file.endswith('.frag') else '--compute'
    said = subprocess.run([malioc, '--vulkan', '-c', 'Mali-G715', kind, '--format', 'json', here / 'x.spv'], capture_output=True, text=True).stdout
    variant = json.loads(said)['shaders'][0]['variants'][0]
    names, performance = variant['performance']['pipelines'], variant['performance']
    whole, longest = ({p: c for p, c in zip(names, performance[k]['cycle_count'])} for k in ('total_cycles', 'longest_path_cycles'))
    use = whole if longest['arith_total'] is None else {p: min(whole[p] or 0.0, longest[p] or 0.0) if p == 'load_store' else longest[p] for p in names}
    facts = {p['name']: p['value'] for p in variant['properties']}
    cycles = [max(use[p] or 0.0 for p in ('arith_total', 'arith_fma', 'arith_cvt', 'arith_sfu')), use['load_store'] or 0.0, use['texture'] or 0.0]
    return cycles, dict(registers=facts.get('work_registers_used'), spilled=facts.get('stack_spill_bytes') or 0, half=facts.get('fp16_arithmetic') or 0)


def main():
    malioc = compiler()
    glslc = fetch_toolchain.path('ndk') / 'shader-tools/linux-x86_64/glslc'
    jobs, rows = {}, []
    with tempfile.TemporaryDirectory() as box, concurrent.futures.ThreadPoolExecutor(4) as pool:
        for name, shader, threads, some in PASSES:
            cuts = [(old, new) for _, old, new, *_ in some]
            names = [s[0] for s in some]
            kept = [{i, names.index(s[4])} if len(s) > 4 else {i} for i, s in enumerate(some)]       # what stays in the shader for each part to be counted
            jobs[name] = [pool.submit(count, box, malioc, glslc, shader, cuts)] + [pool.submit(count, box, malioc, glslc, shader, [c for i, c in enumerate(cuts) if i not in k]) for k in kept] + [pool.submit(count, box, malioc, glslc, shader, [])]
        for name, shader, threads, some in PASSES:
            (usual, facts), *more, (_, facts_all) = (j.result() for j in jobs[name])
            names, extra = [s[0] for s in some], []
            for what, m in zip(some, more):
                around = names.index(what[4]) if len(what) > 4 else None
                extra.append((what[0], what[3] * (some[around][3] if around is not None else 1.0), [max(a - b, 0.0) for a, b in zip(m[0], more[around][0] if around is not None else usual)]))
            cycles = [u + sum(share * e[i] for _, share, e in extra) for i, u in enumerate(usual)]
            rows.append(dict(name=name, threads=threads, usual=usual, extra=extra, cycles=cycles, **facts_all))
    milli = CORES * CLOCK / 1000
    print(f'{"pass":9}{"threads":>10}  cycles a thread: arithmetic (usual way), buffers, textures  registers spilled 16 bit   ms in a frame (neighbours read alike ... each elsewhere)')
    low = high = 0.0
    for r in rows:
        a, b, t = r['cycles']
        own = min(2.0 * WRITTEN.get(r['name'], 0), b)
        best, worst = max(a, b / 16, t) * r['threads'] / milli, max(a, b - own + own * 2 / 16, t) * r['threads'] / milli
        low, high = low + best, high + worst
        print(f'{r["name"]:11}{r["threads"]:8.0f}  {a:20.2f} ({r["usual"][0]:5.2f}) {b:12.2f} {t:8.2f} {r["registers"]:15} {r["spilled"]:6} {r["half"]:5.0f} %   {best:6.2f} ... {worst:.2f}')
        if '--parts' in sys.argv:
            for what, share, e in r['extra']:
                print(f'{"":21}{e[0]:18.2f}   ' + (f'{share * 100:3.0f} % of them' if share <= 1 else f'{share:3.0f} times each') + f': {what}')
    rays = [(s * PIXELS + CAUSTIC_STEPS) * STEP / milli for s in RAY_STEPS]
    print(f'{"rays":9}{PIXELS:10}  {RAY_STEPS[0]} to {RAY_STEPS[1]} steps of {STEP} cycles for each inner pixel (the plan\'s count), and the caustics\'{"":14} {rays[0]:6.2f} ... {rays[1]:.2f}')
    print(f'together {low + rays[0]:.1f} ... {high + rays[1]:.1f} ms by the count, {low:.1f} ... {high:.1f} of it without rays; docs/PLAN.md §5 gives the picture 5.8 ms by the count and 8.2 ms with cache misses')
    if '--json' in sys.argv:
        Path(sys.argv[sys.argv.index('--json') + 1]).write_text(json.dumps(rows, indent=1))


if __name__ == '__main__':
    main()
