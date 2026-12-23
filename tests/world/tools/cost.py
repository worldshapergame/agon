#!/usr/bin/env python3
"""cost.py [looks samples steps [light_looks light_samples light_steps]] (WS3): what rays through pages cost on a phone, by Arm's offline compiler for the Mali-G715
(free: Arm Performance Studio, unpacked under /tmp; not in this repository). Cycles are per thread on one core. The slowest phone Agon is made
for has 7 cores at 890 MHz: 6.23 million core cycles are a millisecond (docs/PLAN.md section 5). THIS IS NOT A MEASUREMENT ON A PHONE.

It compiles small shaders that do one thing more than an empty one: one look (block and page word), one sample of a brick, the whole loop of
trace_find gone through once. How many of each a pixel needs is counted by tests/world/view_test.goose in a real picture."""
import json
import pathlib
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
PARTS = {
    'nothing': 't_setup(); t_in.word = uint(q.x); t_in.at = fract(q); t_in.cell = q.y; out_[i] = vec4(q + t_reach, float(t_in.word) * t_in.cell);',
    'a look': 't_setup(); uint k = t_look(q, level + int(i & 3u), T_ASK); out_[i] = vec4(q + t_reach + t_in.at, float(t_in.word + k) * t_in.cell * t_in.size);',
    'a sample': 't_setup(); t_in.word = uint(q.x); t_in.at = fract(q); t_in.cell = q.y; uint what; out_[i] = vec4(q + t_reach, float(t_in.word) * t_in.cell + t_value(t_in.at, 0u, false, what));',
    'a step': 'TraceMet met; bool there = trace_find(q, along, one.w, two.w, one.x, 0u, met); out_[i] = vec4(met.far, met.left, float(met.recipe + met.clear), there ? 1.0 : 0.0);',
    'a step to the sun': 'out_[i] = vec4(trace_open(q, along, one.w, two.w, one.x, false));',
    'a normal': 't_setup(); t_level = level; out_[i] = vec4(trace_normal(q, along, one.w, one.x, 0u), 1.0);',
}


def cost(box, malioc, glslc, name, once, quiet):
    text = (ROOT / 'shaders/world/trace.glsl').read_text()
    if quiet:                                   # seven of eight rays ask for nothing
        for old, new in [('bool t_ready = false, t_notes;', 'const bool t_notes = false; bool t_ready = false;'), ('    t_notes = ((TRACE_TURN + t_now) & 7u) == 0u;', '')]:
            assert old in text, old
            text = text.replace(old, new)
    if once:                                    # every loop once: then the compiler can add up the whole way
        for old, new in [('i < 3 * P_LEVELS', 'i < 1'), ('step < TRACE_STEPS && t < end', 'step < 1'), ('for (; step < TRACE_STEPS; step++)', 'for (int once = 0; once < 1; once++)'),
                         ('step < 96 && t < end', 'step < 1'), ('step < 64 && t < end', 'step < 1')]:
            assert old in text, old
            text = text.replace(old, new)
    here = pathlib.Path(tempfile.mkdtemp(dir=box))
    (here / 'world').mkdir()
    (here / 'common').symlink_to(ROOT / 'shaders/common')
    (here / 'world/pages.glsl').symlink_to(ROOT / 'shaders/world/pages.glsl')
    (here / 'world/trace_cost.glsl').write_text(text)
    (here / 'x.comp').write_text(HEAD % PARTS[name])
    subprocess.run([glslc, '--target-env=vulkan1.1', '-O', '-o', here / 'x.spv', here / 'x.comp'], check=True)
    said = subprocess.run([malioc, '--vulkan', '-c', 'Mali-G715', '--compute', '--format', 'json', here / 'x.spv'], capture_output=True, text=True).stdout
    v = json.loads(said)['shaders'][0]['variants'][0]
    names = v['performance']['pipelines']
    total = {p: c or 0.0 for p, c in zip(names, v['performance']['total_cycles']['cycle_count'])}
    facts = {p['name']: p['value'] for p in v['properties']}
    return dict(arith=max(total.get(p, 0.0) for p in ('arith_total', 'arith_fma', 'arith_cvt', 'arith_sfu')), buffer=total['load_store'], texture=total['texture'],
                registers=facts.get('work_registers_used'), spilled=facts.get('stack_spill_bytes') or 0)


def main():
    malioc = next(iter(sorted(pathlib.Path('/tmp').glob('*/arm/*/mali_offline_compiler/malioc'))), None)
    if not malioc:
        sys.exit('skipped: malioc of Arm Performance Studio is not installed')
    glslc = fetch_toolchain.path('ndk') / 'shader-tools/linux-x86_64/glslc'
    got = {}
    with tempfile.TemporaryDirectory() as box:
        for name in PARTS:
            got[name] = cost(box, malioc, glslc, name, name not in ('nothing', 'a look', 'a sample'), True)
        got['a look that asks'] = cost(box, malioc, glslc, 'a look', False, False)
    for name, c in got.items():
        print(f'{name:18} arithmetic {c["arith"]:6.2f}, buffers {c["buffer"]:6.2f}, textures {c["texture"]:5.2f}   registers {c["registers"]}, spilled {c["spilled"]}')
    less = lambda a: {k: got[a][k] - got['nothing'][k] for k in ('arith', 'buffer', 'texture')}
    look, sample = less('a look'), less('a sample')
    print('alone: a look', {k: round(v, 3) for k, v in look.items()}, ' a sample', {k: round(v, 3) for k, v in sample.items()})


main()
