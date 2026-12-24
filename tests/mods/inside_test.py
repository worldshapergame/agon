#!/usr/bin/env python3
"""The compiler of mods inside the game (WS2, native/mod/inside.c): one program loads libagonc, does many jobs with it, stops some at any moment,
and makes faults inside it. The program must go on, and the next job must be right. Alone or through scripts/test.py mods/inside."""
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path[:0] = [str(ROOT / 'scripts'), str(ROOT / 'native/mod'), str(HERE / 'unit'), str(HERE), str(ROOT / 'tools')]
import build
import steps
import jobs
import shader_test

OUT = steps.BUILD / 'mod/test/inside'


def main():
    if sys.platform != 'linux':
        print('not tested: needs Linux')
        return
    shutil.rmtree(OUT, ignore_errors=True)
    code, shader, program = OUT / 'code', OUT / 'shader', OUT / 'inside'
    shader.mkdir(parents=True)
    folders = [f for f in sorted((ROOT / 'mods/examples').iterdir()) if (f / 'world.goose').exists() or (f / 'screen.goose').exists()]
    jobs.make(code, {f.name: jobs.read(f) for f in folders})
    hook = (ROOT / 'mods/examples/philipi.night-vision/shaders/finish.glsl').read_text()
    job = b''
    for line, text in (shader_test.FINISH, ('mod philipi.night-vision', None), ('file shaders/finish.glsl', hook)):
        job += f'{line}\n'.encode() if text is None else f'{line} {len(text.encode())}\n'.encode() + text.encode() + b'\n'
    (shader / 'job.txt').write_bytes(job)
    library = build.agonc('linux')
    steps.run([*build.compilers('linux')[0], '-std=gnu11', '-O1', '-D_GNU_SOURCE', '-I', ROOT / 'native', HERE / 'inside.c', '-o', program, '-ldl', '-lpthread'], 'building the test program')
    done = subprocess.run([program, library, code, shader], timeout=200)
    if done.returncode:
        sys.exit(f'inside: ended with {done.returncode}')


if __name__ == '__main__':
    try:
        main()
    except steps.Failed as problem:
        sys.exit(f'FAILED\n{problem}')
