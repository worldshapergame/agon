"""The lines of light as a phone shows them: near.scene is 480 x 270 pixels out of the middle of a phone's 2400 x 1080, with cells as large as they are there.
usage: phone.py <truth.pfm>,<second truth.pfm> [moves]   (of near.scene, 480 x 270, `only`, with `moves` at 0.4 s; 3 to 5 minutes on two cores: run it in the background)"""
import subprocess, sys
from pathlib import Path
import variants
SHARE = 'max(float(max(frame.size.x, frame.size.y)) / 600.0, 1.0)'
size = lambda s: [('caustics.glsl', SHARE, str(s))]                       # so many inner pixels wide at least, twice as many at most; 2.0: a phone's
lasts = lambda n: [('caustics.comp', '(lately >> 12) != 0u ? float(frame.work.w)', f'(lately >> 12) != 0u ? {n}')]     # so many frames count in the cells where water moves (caustic_moving_frames)
joined = lambda n: [('gather.comp', 'waves ? frame.old_ahead.w', f'waves ? {n}')]                                      # and so many in the finished picture (waves_frames)

# (2026-12-23, share of the true lines in the right places: before the regular grid 0.24; cells 4 and picture 4: 0.43; 2 and 4: 0.64; 1 and 4: 0.70; 1 and 2: 0.77; 1 and 1: 0.85, 0.89 since the parallelograms overlap; 1 and a half: 0.91)
overlap = lambda n: [('caustics.comp', 'const float OVERLAP = 1.0;', f'const float OVERLAP = {n};')]
most = lambda a, b: [('caustics.comp', 'float[2](20.0, 40.0)', f'float[2]({a}.0, {b}.0)')]
MOVING = {'phone': size(2.0)}
STILL = MOVING
if __name__ == '__main__':
    moves = sys.argv[2:3] == ['moves']
    for n, d in variants.draw(Path(__file__).with_name('near.scene'), {n: variants.ONLY + v for n, v in (MOVING if moves else STILL).items()}, frames=24 if moves else 64, more=['moves'] if moves else [],
                              out=variants.R / f'build/study/phone{"-moves" if moves else ""}').items():
        out = subprocess.run([sys.executable, str(Path(__file__).with_name('pool.py')), sys.argv[1], str(d / 'pic.pfm'), '--floor', '60,60,420,210'], capture_output=True, text=True).stdout
        print('──', n, *[l for l in (d / 'said.txt').read_text().splitlines() if 'cells' in l]); print('\n'.join(l for l in out.splitlines() if l.startswith(('sunlit', '    without'))), flush=True)
