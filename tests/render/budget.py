#!/usr/bin/env python3
"""What the picture costs on a phone, in milliseconds, by Arm's offline compiler for the Mali-G715. Owner: WS6.

    python3 tests/render/budget.py [--parts] [--compiler <malioc>] [--json <file>]

The compiler is part of Arm Performance Studio (free of charge, not in this repository). Its cycles are per thread on one core
(128 multiply-adds or 8 texture reads are one cycle). The slowest phone Agon is made for has 7 cores at 890 MHz: 6.23 million core
cycles are a millisecond (docs/PLAN.md §5). Pictures are 540 x 1200 inside and 1080 x 2400 on the screen.

How it counts. The world is not mine, so every pass is compiled with a world that answers at once; what is left is this package's own work.
What only some pixels do (glass, varnish, thin edges) is counted by itself and added by its share; --parts shows it. The chip calculates,
reads buffers and reads textures at the same time; the largest of the three is what a pass costs.

Rays: RAYS below, for every pass that sends some. They were counted by drawing two views of WS3's landscape with this renderer at a phone's full
size, through WS3's real pages (v0.0.18, the door of shaders/render/world.glsl; the sun 38 degrees high), and priced with the cycles WS3's
tests/world/tools/cost.py gets from the same compiler. That 16 rays wait for the longest of them is in it.

Memory: the chip reaches 64 bytes in a cycle, and threads that run together share them ("The Valhall shader core", Arm 102203, Load/store unit).
So a read of a buffer costs one 16th of what the compiler says if neighbours read the same 64 bytes, and all of it if each reads elsewhere;
both ends are shown. A pixel that is written lies beside those of its neighbours, always: 16 of 4 bytes are 64 bytes, of a group of 8 x 8
they lie in two such pieces at most. That is what it costs at the high end (the compiler says 2 cycles for each write).
Not in here: waiting for memory outside the chip. THIS IS NOT A MEASUREMENT ON A PHONE.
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

# The world without a world: a few sums say what a ray met
WORLD = '''
#ifndef AGON_RENDER_WORLD
#define AGON_RENDER_WORLD
#include "common.glsl"
const int NOTHING = -1;
struct Met { float far; int what; float left; };
vec4 answer(vec3 p, vec3 w) { return vec4(dot(p, w), p.y * w.x + 9.0, w.z - p.x, p.z + w.y); }
bool find(vec3 from, vec3 along, float begin, float end, float wide, int inside, out Met met) { vec4 a = answer(from, along); met = Met(a.x, int(a.y), a.z); return a.w > begin; }
bool find_down(vec3 at, vec3 along, float high, float end, float wide, out Met met) { return find(at, along, high, end, wide, NOTHING, met); }
float clear_way(vec3 from, vec3 along, float begin, float end, float wide) { return answer(from, along).x; }
vec3 normal_of(Met met, vec3 p) { return normalize(answer(p, p).xyz); }
uint look_at(Met met) { return uint(met.what); }
bool looks_clear(int what) { return what > 7; }
bool moves(Met met) { return met.what > 9; }
float open_from(vec3 from, float round_, vec3 along, float begin, float end, float disc) { return answer(from, along).x + round_; }
float open_to(vec3 from, vec3 along, float begin, float end, float disc, bool through) { return answer(from, along)[through ? 0 : 1]; }
#endif
'''

# What only some materials have: a metal's or a clear thing's second eight numbers; light of its own
RARE_LOOKS = [('looks at metal or something clear', '@looks.glsl if (k.body.w > 0.0 || k.face.w > 0.5)', 'if (false)', 0.15), ('looks at something that glows', '@looks.glsl if ((w.y & 0x8000u) != 0u)', 'if (false)', 0.05)]
# Three of each of three kinds of cells: the compiler counts all nine. 16 pixels that run together wait for 0.95 of them, as a mean of the whole picture, where
# the pool is seen from the side at a phone's full size (0.106 of nine; if water is all over the picture 4.7)
NINE_CELLS = ('@caustics.glsl for (int i = 0; i < (soft ? 3 : 1); ++i) {', 'for (int i = 0; false; ) {')
# name, shader, threads in a frame, and what only some threads do: what it is, how to take it out of the shader (old text, new text), and
# the share of all threads that do it. The shares are guesses for a scene with water, glass, varnish and much sky. A fifth entry names the
# part inside which it lies: its share is one of those.
PASSES = [
    ('start', 'start.comp PASS=0', PIXELS / 64, []),
    ('closer', 'start.comp PASS=1', QUADS, []),
    ('primary', 'primary.comp', PIXELS, [
        ('goes on through glass or from a mirror', 'if (!clear && !is_mirror(k)) { look = here;', 'if (true) { look = here;', 0.2),
        ('is kept as turned', 'if (!straight_on) {', 'if (false) {', 0.2), *RARE_LOOKS]),
    ('bounce', 'light.comp PASS=0', 288 * 608, [                         # (whole squares of 32 x 32)
        ('remembers nothing at the place beside', '@memory.glsl if (((kept.w >> 8) & 1023u) == 0u) {', 'if (false) {', 0.05),
        ('ray for the first face of glass', 'if (how == RAY_GLASS) {', 'if (false) {', 0.1),
        ('ray for metal or varnish', 'else if (how == RAY_GLOSS) {', 'else if (false) {', 0.1),
        ('goes on through glass or from a mirror', '@ray.glsl if (!is_clear(k) && !is_mirror(k)) {', 'if (true) {', 0.1),
        ('sees sharply what is lit by way of glass', '@ray.glsl if (sharp || (under && !r.known)) sun += ', 'if (false) sun += ', 0.2),
        ('reads small cells there: nine', *NINE_CELLS, 0.1, 'sees sharply what is lit by way of glass'),
        ('makes or keeps remembered light', '@memory.glsl if (asks) {', 'if (false) {', 0.25), *RARE_LOOKS]),
    ('mirror', 'light.comp PASS=2', PIXELS, [('what glass or water mirrors', 'if (!glass && frame.anchor.w == 0) return;', 'return;', 0.2),
        ('looks itself', 'if (wanted || frame.anchor.w != 0) {', 'if (false) {', 0.2, 'what glass or water mirrors'),
        ('reads small cells there: nine', *NINE_CELLS, 0.004, 'what glass or water mirrors')]),                # (of the pool's water at a phone's full size 9 in 100 pixels do, and 26 in 100 groups of 16 have one: these all wait)
    ('learn 0', 'learn.comp PASS=0', 131072, []),
    ('learn 1', 'learn.comp PASS=1', 4096, []),
    ('filter', 'filter.comp', QUADS, [('something that comes into sight', 'if (old.a < 4.0) {', 'if (false) {', 0.1)]),
    ('sun 0', 'sun.comp PASS=0', PIXELS / 64, []),
    ('sun 1', 'sun.comp PASS=1', PIXELS / 16, []),
    ('sun 2', 'sun.comp PASS=2', QUADS, []),
    ('light', 'light.comp PASS=1', PIXELS, [
        ('an edge or something thin', 'if (!found) {', 'if (false) {', 0.05),
        ('more than one try for a quad', 'for (int i = 0; i < 4 && !found; ++i) {', 'for (int i = 0; i < 1; ++i) {', 0.1),
        ('varnish', 'if (needs == NEEDS_BOTH) {', 'if (false) {', 0.1),
        ('under water: by wavelengths', 'if (wet) {', 'if (false) {', 0.15),
        ('air on the way', 'if (!sky && hazy > 0.0) {', 'if (false) {', 0.5),
        ('sunlight by way of glass or mirrors', '@caustics.glsl if (whole == NO_CELL) return vec3(0.0);', 'return vec3(0.0);', 0.3),
        ('looks for a cell in the second place', '@caustics.glsl if (any(equal(keys, uvec4(0u)))) return NO_CELL;', 'return NO_CELL;', 0.05, 'sunlight by way of glass or mirrors'),
        ('reads small cells: nine', *NINE_CELLS, 0.35, 'sunlight by way of glass or mirrors'),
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
WRITTEN = dict(start=1, closer=1, sun=1, primary=4, bounce=2, filter=2, light=1, gather=5, tone=1)                 # pixels of images, by each thread
# What the rays of a thread cost: cycles of arithmetic (16 wait for the longest), and pieces of 64 bytes they read, shared by those 16. Two views: from
# 1.7 m and from 60 m above the ground. Together 4.17 and 4.40 ms in the 24th frame
# (before the evening of 2026-12-23: 8.0 and 7.7).
RAYS = {'1.7 m': {'start': (15.2, 4.9), 'closer': (11.3, 3.1), 'primary': (16.3, 1.8), 'bounce': (54.7, 20.8), 'sun 0': (28.5, 10.7), 'sun 1': (8.7, 2.3), 'sun 2': (8.6, 2.3), 'light': (2.5, 0.5), 'learn 1': (108.8, 30.9), 'caustics 1': (22.7, 10.7)},
        '60 m': {'start': (14.2, 4.6), 'closer': (11.1, 3.2), 'primary': (18.4, 2.2), 'bounce': (51.3, 19.4), 'sun 0': (20.0, 7.1), 'sun 1': (10.1, 2.9), 'sun 2': (11.2, 3.1), 'light': (3.1, 0.5), 'learn 1': (105.8, 27.6), 'caustics 1': (14.2, 6.7)}}
# Passes whose threads walk a table in order or all read the same place, so that neighbours read alike always: pieces of 64 bytes a thread, and one
# cycle for each number all of them add to
IN_ORDER = {'learn 0': 2.3, 'caustics 2': 0.6, 'final': 1 / 16}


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
    print(f'{"pass":9}{"threads":>10}  cycles a thread: arithmetic (usual way), buffers, textures  registers spilled 16 bit   ms in a frame without rays (neighbours read alike ... each elsewhere), with those of the view from 1.7 m, from 60 m')
    sums, own_sum = {v: [0.0, 0.0] for v in RAYS}, [0.0, 0.0]
    for r in rows:
        a, b, t, name = *r['cycles'], r['name']
        own = min(2.0 * WRITTEN.get(name.split()[0], 0), b)
        near, far = b / 16, IN_ORDER.get(name, b - own + own * 2 / 16)                          # neighbours read alike, each reads elsewhere
        cost = lambda ray: [max(a + ray[0], m + ray[1], t) * r['threads'] / milli for m in (near, far)]
        alone, views = cost((0, 0)), [cost(RAYS[v].get(name, (0, 0))) for v in RAYS]
        own_sum = [x + y for x, y in zip(own_sum, alone)]
        for v, c in zip(RAYS, views):
            sums[v] = [x + y for x, y in zip(sums[v], c)]
        print(f'{name:11}{r["threads"]:8.0f}  {a:20.2f} ({r["usual"][0]:5.2f}) {b:12.2f} {t:8.2f} {r["registers"]:15} {r["spilled"]:6} {r["half"]:5.0f} %   {alone[0]:6.2f} ... {alone[1]:.2f}'
              + (''.join(f'   {c[0]:6.2f} ... {c[1]:.2f}' for c in views) if name in RAYS['60 m'] else ''))
        if '--parts' in sys.argv:
            for what, share, e in r['extra']:
                print(f'{"":21}{e[0]:18.2f}   ' + (f'{share * 100:3.0f} % of them' if share <= 1 else f'{share:3.0f} times each') + f': {what}')
    print(f'without rays {own_sum[0]:.1f} ... {own_sum[1]:.1f} ms; with them ' + ', '.join(f'from {v} above the ground {c[0]:.1f} ... {c[1]:.1f}' for v, c in sums.items())
          + '. docs/PLAN.md §5 gives the picture 5.8 ms by the count and 8.2 ms with cache misses')
    if '--json' in sys.argv:
        Path(sys.argv[sys.argv.index('--json') + 1]).write_text(json.dumps(rows, indent=1))


if __name__ == '__main__':
    main()
