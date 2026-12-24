"""tests/gfx/layout_test.py (WS1): tools/layout_check.py finds what is different between a Goose struct and the same struct in a
shader, and is silent when both are equal."""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path[:0] = [str(ROOT / 'tools'), str(ROOT / 'scripts')]
import contracts
import fetch_toolchain
import layout_check
import steps

goose = layout_check.Goose(contracts.TREE / 'src', fetch_toolchain.path('goose') / 'stdlib')


def differences(name, there, here, array=False):
    """there: the struct in GLSL, here: in Goose."""
    memory = f'layout(std430, binding = 0) buffer B {{ Same all[]; }}; void main() {{ all[0] = all[1]; }}' if array else \
        'layout(std430, binding = 0) buffer B { Same one; uint other; }; void main() { Same s = one; one = s; other = 1u; }'
    file, target = Path(f'{name}.comp'), Path(f'{name}.spv')
    file.write_text(f'#version 450\nlayout(local_size_x = 1) in;\nstruct Same {{ {there} }};\n{memory}\n')
    steps.run([fetch_toolchain.path('ndk') / 'shader-tools/linux-x86_64/glslc', '--target-env=vulkan1.1', '-g', '-O0', file, '-o', target], name)
    goose.packages['test'] = layout_check.goose_structs(here)
    shader = layout_check.Shader(target.read_bytes())
    kind, stride = shader.find('Same')
    fields, size = goose.lay('test', 'Same')
    found = layout_check.compare(fields, shader.lay(kind), size, stride)
    print(f'{name}: {found}')
    return found


# Equal ones: vectors, whole numbers of all kinds, bytes inside one whole number, structs in structs, lists, names for types.
assert not differences('plain', 'vec4 a; vec2 b; uint c; int d;', 'struct Same { a: float4, b: float2, c: u32, d: i32 }', True)
assert not differences('bytes', 'uint a; int b;', 'struct Same { a: u8[4] = [0; 4], b: i16[2] = [0; 2] }')
assert not differences('names', 'vec2 size; uint kind;', '''
struct Same {                    // a comment, with a comma
    size: float2 = float2 { 1.0, 2.0 },      // { and }
    kind: Kind = 3,
}
type Kind = u32;
''')
assert not differences('lists', 'int a[4]; vec2 b[2];', 'let MANY: i64 = 4;\nstruct Same { a: i32[MANY] = [0; MANY], b: Two }\nstruct Two { x: float2, y: float2 }')

# Different ones.
assert any('`b.x` lies at byte 4' in d for d in differences('gap', 'float a; vec3 b;', 'struct Same { a: f32, b: float3 }'))
assert any('lies at byte 12' in d for d in differences('pairs', 'int a[3]; vec2 b[2];', 'struct Same { a: i32[3] = [0; 3], b: float2, c: float2 }'))        # a vec2 starts at a multiple of 8
assert any('`b` ' in d or 'begins at' in d for d in differences('packed', 'uint a, b;', 'struct Same { a: u8, b: u32 }', True))           # Goose leaves no gap behind a byte
assert any('exchanged' in d for d in differences('exchanged', 'float far, near;', 'struct Same { near: f32, far: f32 }'))
assert any('`a` is u32' in d for d in differences('kind', 'float a;', 'struct Same { a: u32 }'))
assert any('16 bytes in GLSL' in d for d in differences('apart', 'vec3 a;', 'struct Same { a: float3 }', True))
assert any('has no number in Goose' in d for d in differences('more', 'uint a, b;', 'struct Same { a: u32 }'))
assert any('nothing' in d for d in differences('less', 'uint a;', 'struct Same { a: u32, b: u32 }', True))
try:
    differences('text', 'uint a;', 'struct Same { a: u8[..16] = "" }')
    raise SystemExit('a text is no plain number')
except layout_check.Wrong as problem:
    print(problem)
