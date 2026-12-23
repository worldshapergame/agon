"""The exact pass refuses what Vulkan leaves open, names the line and the way out, and never trips over damaged files."""
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts'))
import fetch_toolchain
import steps

native = [ROOT / 'native/exact/exact.c', ROOT / 'native/vk/spirv.c']
tool = steps.host_tool('shadertool', [ROOT / 'native/exact/tool.c', *native])
glslc = fetch_toolchain.path('ndk') / 'shader-tools/linux-x86_64/glslc'
HEAD = '''#version 450
layout(local_size_x = 1) in;
layout(std430, binding = 3) buffer A { float a[]; };
layout(std430, binding = 4) buffer Never { float never[]; };
layout(binding = 5) uniform sampler2D t;
layout(push_constant) uniform P { vec4 v; float x, y; int i; mat3 m; };
'''


def compile_shader(body, name='test.comp'):
    Path(name).write_text(HEAD + body)
    subprocess.run([glslc, '--target-env=vulkan1.1', '-g', '-O0', name, '-o', 'test.spv'], check=True)
    return subprocess.run([tool, 'exact', 'test.spv', 'out.spv'], capture_output=True, text=True)


REFUSED = {                                    # expression: what the message must say
    'x / y': 'exact_rcp', 'sqrt(x)': '`sqrt`', 'inversesqrt(x)': '`inversesqrt`', 'sin(x)': '`sin`', 'dot(v, v)': 'exact_dot',
    'mix(x, y, 0.5)': '`mix`', 'mod(x, y)': '`mod`', '(m * v.xyz).x': 'matrix', 'length(v)': '`length`', 'min(x, y)': '`min`',
    'clamp(x, 0.0, 1.0)': '`clamp`', 'floor(x)': '`floor`', 'texture(t, v.xy).x': 'texelFetch', 'textureLod(t, v.xy, 0.0).x': 'texelFetch',
    'float(double(x))': '64 bits', 'fma(x, y, x)': '`fma`', 'pow(x, y)': '`pow`', 'normalize(v).x': '`normalize`',
}
for expression, message in REFUSED.items():
    run = compile_shader(f'void main() {{\n  a[0] = {expression};\n}}\n')
    assert run.returncode == 1 and message in run.stderr, (expression, run)
    assert 'test.comp:8: ' in run.stderr or '64 bits' in message, (expression, run.stderr)
run = compile_shader('void main() { mediump float q = x * y; a[0] = q; }')
assert run.returncode == 1 and 'mediump' in run.stderr, run

ALLOWED = ['x + y * x - y', '-x', 'abs(x)', 'float(max(i, 3))', 'x < y ? x : y', 'intBitsToFloat(floatBitsToInt(x) ^ 1)', 'texelFetch(t, ivec2(i), 0).x',
           '(x * v).y', 'float(findMSB(i) + sign(i))']
for expression in ALLOWED:
    run = compile_shader(f'void main() {{ a[0] = {expression}; }}')
    assert run.returncode == 0, (expression, run)

# Only what is really used counts, also behind a function; the size of the push block is right.
run = compile_shader('float f() { return a[1]; }\nvoid main() { a[0] = f() + x; }')
assert run.stdout.split()[:8] == ['buffers', '1', 'images', '0', 'textures', '0', 'push', '80'], run.stdout
# The marks are really there, and the result is valid.
run = compile_shader('void main() { a[0] = x * y + x; }')
text = subprocess.run([glslc.parent / 'spirv-dis', 'out.spv'], capture_output=True, text=True, check=True).stdout
assert text.count('NoContraction') == 2 and 'RoundingModeRTE 32' in text and 'SPV_KHR_float_controls' in text and 'OpName' not in text
subprocess.run([glslc.parent / 'spirv-val', '--target-env', 'vulkan1.1', 'out.spv'], check=True)

# Damaged files: every answer is fine, a crash is not.
Path('fuzz.c').write_text('''
#include "exact.h"
#include "../vk/spirv.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
int main(int argc, char **argv) {
    (void)argc;
    static uint32_t good[1 << 16];
    FILE *f = fopen(argv[1], "rb"); uint64_t n = fread(good, 4, 1 << 16, f); fclose(f);
    uint64_t r = 88172645463325252ull; unsigned fine = 0;
    for (int round = 0; round < 20000; round++) {
        uint64_t len = n;
#define NEXT (r ^= r << 13, r ^= r >> 7, r ^= r << 17)
        if (NEXT % 4 == 0) len = NEXT % n;
        uint32_t *bad = malloc(len * 4 + 1);
        memcpy(bad, good, len * 4);
        for (int k = NEXT % 6; k >= 0 && len; k--) {
            uint32_t *w = bad + NEXT % len;
            switch (NEXT % 4) { case 0: *w = (uint32_t)NEXT; break; case 1: *w ^= 1u << NEXT % 32; break; case 2: *w = NEXT % 400; break; default: *w = 0xffffffff; }
        }
        Exact e = exact_pass(bad, len); ShaderNeeds needs;
        if (e.code && !spirv_read(e.code, e.words, &needs)) fine++;
        free(e.code); spirv_read(bad, len, &needs); free(bad);
    }
    printf("%u of 20000 damaged shaders were still usable\\n", fine);
}''')
compile_shader('float f() { return a[1] * texelFetch(t, ivec2(i), 0).x; }\nvoid main() { a[0] = f() + x; atomicAdd(b[1], 1); }'
               .replace('float f()', 'layout(std430, binding = 9) buffer B { int b[]; };\nfloat f()'))
subprocess.run(['gcc', '-std=c11', '-O1', '-g', '-fsanitize=address,undefined', '-fno-sanitize-recover=all', '-I', ROOT / 'native/exact', 'fuzz.c', *native, '-o', 'fuzz'], check=True)
subprocess.run(['./fuzz', 'test.spv'], check=True, timeout=100)
