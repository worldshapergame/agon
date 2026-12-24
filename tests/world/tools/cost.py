#!/usr/bin/env python3
"""cost.py [the output of look.sh with TEST=view] (WS3): what rays through pages cost on a phone, by Arm's offline compiler for the Mali-G715
(free: Arm Performance Studio, unpacked under /tmp; not in this repository). THIS IS NOT A MEASUREMENT ON A PHONE.

What its numbers mean (Arm's user guide 2026.7 section 2.7.2 and 3.2, and small shaders I compiled to be sure):
  arithmetic   core cycles for one ray, if the 16 rays that run together all do it. So a group pays for its longest ray.
  buffers      one reading of up to 4 words beside each other is 1.0. That is the worst case: all rays of a group that read in the same 64
               bytes are served together, so it can be 1/16. tests/world/view_test.goose counts how many such lines there are.
  textures     one sample of the pool is 0.125.
Arithmetic, buffers and textures work side by side: the largest of the three is what a ray costs. Memory that is not in the caches comes on top.
The slowest phone Agon is made for has 7 cores at 890 MHz: 6.23 million core cycles are a millisecond (docs/PLAN.md section 5).

It compiles small shaders that do one thing more than an empty one, and multiplies with the counts of a real picture of 1200 x 540 pixels."""
import json
import pathlib
import re
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'scripts'))
import fetch_toolchain                          # noqa: E402

MILLI = 7 * 890e6 / 1000                        # core cycles in a millisecond
HEAD = '''#version 450
#extension GL_GOOGLE_include_directive : require
#include "world/trace_cost.glsl"
layout(local_size_x = 8, local_size_y = 8) in;
layout(push_constant) uniform Push { vec4 one, two; int level; };
layout(std430, binding = 40) writeonly buffer Out { vec4 out_[]; };
void main() {
    vec3 q = one.xyz + vec3(gl_GlobalInvocationID) * one.w, along = normalize(two.xyz + vec3(gl_GlobalInvocationID.yxz) * two.w);
    uint i = gl_GlobalInvocationID.x + gl_GlobalInvocationID.y * 1024u;
    %s
}
'''
START = 't_setup(); r_start(q, along, 0); r_level = level + int(i & 3u); r_known_till = two.w; uint kind; int lowest; TraceMet met; '
PARTS = {
    'nothing': 't_setup(); r_start(q, along, 0); out_[i] = vec4(q + along + t_reach + r_per + r_ahead, one.x + float(level) + r_near);',
    'a look': START + 'float t = one.w + q.z; bool sure = r_look(t, one.x, kind, lowest); Between b = r_between(0.0); r_climb(b.above, q.y); out_[i] = vec4(b.enter, b.leave, float(r_level + b.side), sure ? r_go : t);',
    'nothing of a sample': 't_setup(); t_in.word = uint(q.x); out_[i] = vec4(q + along + t_reach, one.x + float(level) + float(t_in.word) + dot(clamp(q + along * one.x, 0.0, 1.0), one.xyz));',
    'a sample': 't_setup(); t_in.word = uint(q.x); out_[i] = vec4(q + along + t_reach, one.x + float(level) + t_brick(t_in.word & P_BRICK, clamp(q + along * one.x, 0.0, 1.0)));',
    'the eye, one round of all': 'TraceMet met; bool there = trace_find(q, along, one.w, two.w, one.x, 0u, met); out_[i] = vec4(met.far, met.left, float(met.recipe + met.clear), there ? 1.0 : 0.0);',
    'the sun, one round of all': 'out_[i] = vec4(trace_open(q, along, one.w, two.w, one.x, false));',
    'the beam, one round of all': 'out_[i] = vec4(trace_clear_way(q, along, one.w, two.w, one.x));',
    'a normal': 't_setup(); t_level = level; out_[i] = vec4(trace_normal(q, along, one.w, one.x, 0u), 1.0);',
}


# A round of the loop when only one thing can happen in it: then its cost is that of this way, not the sum of all ways.
EYE = ('if (!sure) { if (r_level >= P_LEVELS) return false; continue; }\n', '            if (b.enter >= b.leave) {\n                if (b.side < 0 &&', '} else if (!finest) { r_deeper(t)', 'if (there) {')
SUN = ('if (!sure) { if (r_level >= P_LEVELS) break; continue; }\n', '            if (b.enter >= b.leave) { if (b.side < 0 &&', 'else if (r_level > lowest && p_page_error(t_in.word) * t_in.cell > 0.3 * max(wide, begin))', None)
WAYS = {
    'before the first round': lambda kind, meets, coarse, there: [],
    'free': lambda kind, meets, coarse, there: [(kind, 'kind = P_FREE;\n'), (there, 'if (false) {')],
    'beside the plate': lambda kind, meets, coarse, there: [(kind, 'kind = P_HERE;\n'), (meets, meets.replace('b.enter >= b.leave', 'true').replace('b.side < 0', 'false')), (there, 'if (false) {')],
    'to a finer level': lambda kind, meets, coarse, there: [(kind, 'kind = P_HERE;\n'), (meets, meets.replace('b.enter >= b.leave', 'false')), (coarse, coarse.replace('!finest', 'true') if 'finest' in coarse else 'else if (true)'), (there, 'if (false) {')],
}


def cost(box, malioc, glslc, name, once, quiet, edits=False, way=None):
    text = (ROOT / 'shaders/world/trace.glsl').read_text()
    if quiet:                                   # seven of eight rays ask for nothing
        for old, new in [('bool t_ready = false, t_notes;', 'const bool t_notes = false; bool t_ready = false;'), ('    t_notes = ((TRACE_TURN + t_now) & 7u) == 0u;', '')]:
            assert old in text, old
            text = text.replace(old, new)
    old = '    if (kind == P_NOTHING) {\n        vec3 way'                    # in a picture that is ready no page is missing
    assert old in text
    text = text.replace(old, old.replace('kind == P_NOTHING', 'false'))
    if not edits:                               # no small edits lie in the pages it meets; asking for that is still counted
        for old, new in [('if (dusty && t_dust() >= lowest + TRACE_UP) {', 'if (dusty) {'), ('if (kind == P_FREE) a = r_to_dust();', ''), ('else if (out_ < 3u) { Between b = r_between(float(out_) * t_in.cell); a = b.enter < b.leave ? b.enter : r_go; }', '')]:
            assert old in text, old
            text = text.replace(old, new)
    for old, new in WAYS[way](*(EYE if 'eye' in name else SUN)) if way else []:
        if old:
            assert text.count(old) == 1, old
            text = text.replace(old, new)
    if way:                                     # what the next round would need has to come out, or the compiler leaves it away
        text = text.replace('r_climb(above, t);', 'r_climb(above, t); r_till = t;')
    if way == 'before the first round':
        text = re.sub(r'for \(int step_ = 0; step_ < (TRACE_STEPS|48|64) && t < end; step_\+\+\)', 'r_till = t + end + dot(r_per, r_ahead) + r_near; for (int step_ = 0; false; )', text)
    elif once:                                    # every loop once: then the compiler can add up the whole way
        for old, new in [('i < 3 * P_LEVELS', 'i < 1'), ('step_ < TRACE_STEPS && t < end', 'step_ < 1'), ('i < 24', 'i < 1'), ('i < 12 && a < b.leave', 'i < 1'),
                         ('step_ < 48 && t < end', 'step_ < 1'), ('step_ < 64 && t < end', 'step_ < 1'), ('i < ((t_in.word >> 24) & 3u)', 'i < 0u'), ('i < more', 'i < 0u')]:
            assert old in text, old
            text = text.replace(old, new)
    here = pathlib.Path(tempfile.mkdtemp(dir=box))
    (here / 'world').mkdir()
    (here / 'common').symlink_to(ROOT / 'shaders/common')
    (here / 'world/pages.glsl').symlink_to(ROOT / 'shaders/world/pages.glsl')
    (here / 'world/trace_cost.glsl').write_text(text)
    (here / 'x.comp').write_text(HEAD % (PARTS[name] + (' out_[i] += vec4(r_till, float(r_level), r_known_till, 0.0);' if way else '')))
    subprocess.run([glslc, '--target-env=vulkan1.1', '-O', '-o', here / 'x.spv', here / 'x.comp'], check=True)
    said = subprocess.run([malioc, '--vulkan', '-c', 'Mali-G715', '--compute', '--format', 'json', here / 'x.spv'], capture_output=True, text=True).stdout
    v = json.loads(said)['shaders'][0]['variants'][0]
    names = v['performance']['pipelines']
    total = {p: c or 0.0 for p, c in zip(names, v['performance']['total_cycles']['cycle_count'])}
    facts = {p['name']: p['value'] for p in v['properties']}
    return dict(arith=max(total.get(p, 0.0) for p in ('arith_total', 'arith_fma', 'arith_cvt', 'arith_sfu')), buffer=total['load_store'], texture=total['texture'],
                registers=facts.get('work_registers_used'), spilled=facts.get('stack_spill_bytes') or 0)


def tally(path):                                # the last lines "eye" and "light" that belong to the whole picture
    got = {}
    for line in open(path):
        m = re.match(r'  (eye|light) *: looks ([\d.]+), waiting for the longest of 16: ([\d.]+); lines of memory: levels ([\d.]+), blocks ([\d.]+), pages ([\d.]+); samples ([\d.]+), waiting ([\d.]+)', line)
        if m and m[1] not in got:
            got[m[1]] = [float(v) for v in m.groups()[1:]]
    return got


def main():
    malioc = next(iter(sorted(pathlib.Path('/tmp').glob('*/arm/*/mali_offline_compiler/malioc'))), None)
    if not malioc:
        sys.exit('skipped: malioc of Arm Performance Studio is not installed')
    glslc = fetch_toolchain.path('ndk') / 'shader-tools/linux-x86_64/glslc'
    got = {}
    with tempfile.TemporaryDirectory() as box:
        for name in PARTS:
            got[name] = cost(box, malioc, glslc, name, name not in ('nothing', 'nothing of a sample', 'a look', 'a sample'), True)
        for kind in ('the eye', 'the sun'):
            for way in WAYS:
                got[f'{kind}, {way}'] = cost(box, malioc, glslc, kind + ', one round of all', True, True, False, way)
        got['a look that asks'] = cost(box, malioc, glslc, 'a look', False, False)
        got['a look, small edits there'] = cost(box, malioc, glslc, 'a look', False, True, True)
    for name, c in got.items():
        print(f'{name:28} arithmetic {c["arith"]:6.2f}, buffers {c["buffer"]:6.2f}, textures {c["texture"]:5.2f}   registers {c["registers"]}, spilled {c["spilled"]}')
    empty = got['nothing']['arith']
    look, sample = got['a look']['arith'] - empty, got['a sample']['arith'] - got['nothing of a sample']['arith']
    # A round costs as much as the dearest of its three ways. What a ray does once, or on the few levels that count: the round of all, without its look.
    first = {'eye': got['the eye, before the first round']['arith'], 'light': got['the sun, before the first round']['arith']}
    round_ = {'eye': max(got[f'the eye, {way}']['arith'] for way in WAYS) - first['eye'], 'light': max(got[f'the sun, {way}']['arith'] for way in WAYS) - first['light']}
    once = {'eye': got['the eye, one round of all']['arith'] - round_['eye'], 'light': got['the sun, one round of all']['arith'] - round_['light']}
    print(f'alone: a look {look:.2f}, a round of the eye {round_["eye"]:.2f}, of the sun {round_["light"]:.2f}, a sample {sample:.2f}, the rest of the eye {once["eye"]:.2f}, of the sun {once["light"]:.2f}')
    for path in sys.argv[1:]:
        whole = 0.0
        print(path)
        for kind, (looks, waiting, levels, blocks, pages, samples, waiting_samples) in tally(path).items():
            arith, lines = waiting * round_[kind] + waiting_samples * sample + once[kind], levels + blocks + pages
            cycles = max(arith, lines, samples * 0.125)
            whole += cycles
            print(f'{kind:6} arithmetic {arith:6.2f}, lines of memory {lines:5.2f}, textures {samples * 0.125:5.2f} core cycles for a pixel: {cycles * 1200 * 540 / MILLI:.2f} ms')
        print(f'both {whole * 1200 * 540 / MILLI:.2f} ms (docs/PLAN.md section 5 counts 2.3 to 3.4 ms for all rays of a picture)')


main()
