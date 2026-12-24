#!/usr/bin/env python3
"""Compiles all shaders and writes them into native/gen/shaders.c. Owner: WS1. Docs: docs/ARCHITECTURE.md §9.1, §11.

  build_shaders.py          compile what changed
  build_shaders.py --list   also print what every shader uses

Every shaders/**/*.{comp,vert,frag} becomes one embedded shader with the name "world/bake.comp". Lines in the file:
  // build: PASS=0,1,2      one shader for each value: "world/bake.comp PASS=0" and so on; more names multiply
  // picture only           a compute shader in world/, matter/ or solid/ that never changes the world: no exact pass
Compute shaders in world/, matter/, solid/ and common/check/ go through the exact pass, and so do those with the line
  // exact
"""
import concurrent.futures
import itertools
import os
import re
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import fetch_toolchain
import steps

SHADERS = steps.ROOT / 'shaders'
OUT = steps.BUILD / 'shaders'
TARGET = steps.ROOT / 'native/gen/shaders.c'
EXACT_FOLDERS = ('world/', 'matter/', 'solid/', 'common/check/')
MOST = {'buffers': 12, 'images': 4, 'textures': 16, 'push': 128}       # native/vk/vk.h, docs/ARCHITECTURE.md §5.1


def included(file, seen=None):
    """The file and everything it includes."""
    seen = seen if seen is not None else []
    if file in seen or not file.exists():
        return seen
    seen.append(file)
    for name in re.findall(r'^\s*#\s*include\s+"([^"]+)"', file.read_text(encoding='utf-8'), re.M):
        near = (file.parent / name).resolve()
        included(near if near.exists() else SHADERS / name, seen)
    return seen


def variants(text):
    """[('', []), ...]: the end of the name and the switches of every variant."""
    m = re.search(r'^// build: (.+)$', text, re.M)
    if not m:
        return [('', [])]
    lists = [[f'{part.split("=")[0]}={v}' for v in part.split('=')[1].split(',')] for part in m[1].split()]
    return [(' ' + ' '.join(choice), [f'-D{c}' for c in choice]) for choice in itertools.product(*lists)]


def one(job):
    name, file, switches, exact, tools = job
    ndk, tool = tools
    target = OUT / (name.replace('/', '-').replace(' ', '-').replace('=', '') + '.spv')
    raw = Path(f'{target}.raw')
    bin_ = ndk / 'shader-tools/linux-x86_64'
    command = [bin_ / 'glslc', '--target-env=vulkan1.1', '-g', '-O0', '-Werror', '-I', SHADERS, *switches, file, '-o', raw]
    inputs = [*included(file), tool]
    if not steps.fresh(target, inputs, [*command, exact]):
        target.parent.mkdir(parents=True, exist_ok=True)
        steps.run(command, name)
        facts = steps.run([tool, 'exact' if exact else 'picture', raw, target], f'{name}: not exact' if exact else name)
        steps.run([bin_ / 'spirv-val', '--target-env', 'vulkan1.1', target], f'{name}: the exact pass made an invalid shader')
        Path(f'{target}.txt').write_text(facts)
        raw.unlink()
        steps.made(target, inputs, [*command, exact])
    words = Path(f'{target}.txt').read_text().split()
    facts = dict(zip(words[::2], map(int, words[1::2])))
    for what, most in MOST.items():
        if facts[what] > most:
            raise steps.Failed(f'{name} uses {facts[what]} {what}, but only {most} are allowed (docs/ARCHITECTURE.md §5.1)')
    return name, target.read_bytes(), exact, facts


def build(show=False, only=None):
    """only: beginnings of names. These alone, into build/gen/shaders-sandbox.c: a program that needs few shaders carries few (scripts/program.py)."""
    root = steps.ROOT
    tools = (fetch_toolchain.path('ndk'), steps.host_tool('shadertool', [root / 'native/exact/tool.c', root / 'native/exact/exact.c', root / 'native/vk/spirv.c']))
    jobs = []
    for file in sorted(p for p in SHADERS.rglob('*') if p.suffix in ('.comp', '.vert', '.frag')):
        text, short = file.read_text(encoding='utf-8'), file.relative_to(SHADERS).as_posix()
        exact = file.suffix == '.comp' and (short.startswith(EXACT_FOLDERS) or bool(re.search(r'^// exact$', text, re.M)))
        if re.search(r'^// picture only', text, re.M):
            exact = False
        if only and not short.startswith(only):
            continue
        jobs += [(short + end, file, switches, exact, tools) for end, switches in variants(text)]
    problems, made = [], []
    with concurrent.futures.ThreadPoolExecutor(os.cpu_count() or 2) as pool:
        for work in [pool.submit(one, job) for job in jobs]:
            try:
                made.append(work.result())
            except steps.Failed as problem:
                problems.append(str(problem))
    if problems:
        raise steps.Failed('\n'.join(problems))
    text = '// Written by scripts/build_shaders.py. Do not edit.\n#include "' + ('../vk/vk.h' if not only else str(steps.ROOT / 'native/vk/vk.h')) + '"\n'
    for i, (name, code, _, _) in enumerate(made):
        words = struct.unpack(f'<{len(code) // 4}I', code)
        rows = [','.join(f'{w:#x}' for w in words[k:k + 16]) for k in range(0, len(words), 16)]
        text += f'static const uint32_t s{i}[] = {{   // {name}\n' + ',\n'.join(rows) + '\n};\n'
    text += 'const EmbeddedShader embedded_shaders[] = {\n' + ''.join(f'    {{"{name}", s{i}, sizeof s{i}}},\n' for i, (name, _, _, _) in enumerate(made))
    text += '    {0, 0, 0},\n};\n' + f'const uint32_t embedded_shader_count = {len(made)};\n'
    steps.write(steps.BUILD / 'gen/shaders-sandbox.c' if only else TARGET, text)
    if show:
        for name, code, exact, facts in made:
            print(f'{name:44} {len(code):7} bytes  {"exact" if exact else "     "}  ' + '  '.join(f'{k} {v}' for k, v in facts.items()))
    return len(made), sum(len(code) for _, code, _, _ in made)


if __name__ == '__main__':
    try:
        count, size = build('--list' in sys.argv)
        print(f'shaders: {count}, {size // 1024} KB')
    except steps.Failed as problem:
        sys.exit(str(problem))
