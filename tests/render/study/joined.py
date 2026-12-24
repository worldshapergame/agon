"""HISTORY: fits the shaders of commit 029417e, not today's. What came of it: only the size of the cells and the gathering mattered. Today: phone.py.
What takes strength from the lines of light besides the size of the cells? The caustics alone, cells half as wide, beside two truths of `picture ... only`:
frames joined by plain light instead of by how bright it looks; what is not seen near by kept; cells read without luck.
usage: joined.py <truth.pfm>,<second truth.pfm>   (5 minutes on two cores: run it in the background)"""
import subprocess, sys
from pathlib import Path
import variants
from sharp import half
G = 'gather.comp'
plain = [(G, '    float y = brightness(c);\n    c *= 1.0 / (1.0 + y);', '    c *= 0.01;\n    float y = brightness(c);\n    c *= 1.0 / (1.0 + y);'),
         (G, '    mediump float s = 1.0 / (1.0 + dot(c, vec3(0.2627, 0.6780, 0.0593)));', '    c *= 0.01;\n    mediump float s = 1.0 / (1.0 + dot(c, vec3(0.2627, 0.6780, 0.0593)));'),
         (G, 'blue), 0.0) / max(1.0 - l.x, 1.0e-3);', 'blue), 0.0) * 100.0 / max(1.0 - l.x, 1.0e-3);'), (G, '0.02 * mean.x + 1.0e-4', '0.02 * mean.x + 1.0e-6'), (G, 'spread.x > 0.04', 'spread.x > 0.0004')]
free = [(G, 'float in_reach = 1.0 / max(max(max(far.x, far.y), far.z), 1.0)', 'float in_reach = 1.0')]
no_luck = [('caustics.glsl', 'vec2(h & 0xFFFFu, h >> 16) * (1.0 / 65536.0)) - 0.5;', 'vec2(h & 0xFFFFu, h >> 16) * (1.0 / 65536.0)) - 0.5; luck *= 0.001;')]
base = variants.ONLY + half
if __name__ == '__main__':
    for n, d in variants.draw(variants.R / 'tests/render/golden/pool.scene', {'half': base, 'plain light': base + plain, 'nothing cut': base + free, 'plain, nothing cut': base + plain + free}, out=variants.R / 'build/study/joined').items():
        out = subprocess.run([sys.executable, str(Path(__file__).with_name('pool.py')), sys.argv[1], str(d / 'pic.pfm')], capture_output=True, text=True).stdout
        print('──', n); print('\n'.join(l for l in out.splitlines() if l.startswith(('sunlit', '    without'))), flush=True)
