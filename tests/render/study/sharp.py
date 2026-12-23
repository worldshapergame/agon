"""HISTORY: fits the shaders of commit 029417e, not today's. What came of it: only the size of the cells and the gathering mattered. Today: phone.py.
What makes the lines of light soft? The caustics alone beside `truth picture ... only`: smaller cells, cells that keep their light longer, paths without width.
usage: sharp.py <caustics alone, truth.pfm>   (2 to 3 minutes: run it in the background. Written on 2026-12-23, stopped before it had a result)"""
import subprocess, sys
from pathlib import Path
import variants
CELL = 'int cell_power(float far) { return clamp('
half, quarter = ([('caustics.glsl', CELL + 'int(ceil(', CELL + f'-{k} + int(ceil(')] for k in (1, 2))
kept = [('caustics.comp', '(lately >> 12) != 0u ? float(frame.work.w) : frame.keeps.w', 'frame.keeps.w')]
wide = 'int points = longest < cell ? 4 : 16, side = longest < cell ? 2 : 4;'
narrow = [('caustics.comp', wide, wide + ' pu *= 0.01; pv *= 0.01;')]
only = variants.ONLY
if __name__ == '__main__':
    for k, vs in enumerate([{'as it is': only, 'cells half': only + half, 'cells a quarter': only + quarter, 'cells a quarter, kept': only + quarter + kept},
                            {'kept': only + kept, 'cells half, kept': only + half + kept, 'cells half, kept, narrow': only + half + kept + narrow, 'narrow': only + narrow}]):
        for n, d in variants.draw(variants.R / 'tests/render/golden/pool.scene', vs, out=variants.R / f'build/study/sharp{k}').items():
            out = subprocess.run([sys.executable, str(Path(__file__).with_name('pool.py')), sys.argv[1], str(d / 'pic.pfm')], capture_output=True, text=True).stdout
            print('──', n); print('\n'.join(l for l in out.splitlines() if l.startswith(('sunlit', 'lines'))), flush=True)
