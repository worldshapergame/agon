"""What the paths of sunlight do at a phone's full size: from the side (golden/pool.scene) and with water all over the picture (close.scene), both at once.
usage: counts.py [<frames, 8>]   A minute on four cores. Pictures: build/pictures/count-side.png, count-close.png. A small picture says too little:
its cells are wider, so a path covers fewer of them (render/caustics counts 480 x 270)."""
import subprocess, sys
from pathlib import Path
R = Path(__file__).resolve().parents[3]
sys.path[:0] = [str(R / 'scripts'), str(R / 'tests/render')]
import picture, steps, test
frames = sys.argv[1] if len(sys.argv) > 1 else '8'
box, folder = steps.BUILD / 'test/render-picture', steps.BUILD / 'pictures'
sys.argv = ['picture.py', 'pool', '64', '64', '1']; picture.main()                # (builds the program and the shaders)
env = test.environment(box / 'files'); env.update(LP_NUM_THREADS='2')
views = {'count-side': ('golden/pool.scene', 2400, 1080), 'count-close': ('study/close.scene', 1080, 2400)}
runs = {n: subprocess.Popen([str(box / 'test'), str(R / 'tests/render' / s), str(w), str(h), frames, '0.00004', str(folder / n), 'moves', 'count'], env=env, cwd=box / 'run', stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True) for n, (s, w, h) in views.items()}
for n, run in runs.items():
    said = run.communicate()[0]; s, w, h = views[n]
    if run.returncode: sys.exit(f'{n}: {said[-800:]}')
    picture.png(folder / f'{n}.png', w, h, (folder / f'{n}.rgba').read_bytes())
    print(n, *[l for l in said.splitlines() if 'cells' in l or 'frames of' in l], sep='\n    ')
