"""Draws one scene with several versions of the shaders at the same time, each on its own core.
draw(scene file, {name: [(file, old, new), ...]}, frames, size) gives {name: folder with pic.pfm and pic.png}; an empty list is the tree as it is.
Needs the program that tests/render/picture.py builds: draw any picture once before, and again whenever something in src/ has changed."""
import shutil, subprocess, sys
from pathlib import Path
R = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(R / 'scripts'))
PASSES = {'primary': 'primary.comp', 'bounce': 'light.comp PASS=0', 'light': 'light.comp PASS=1', 'filter': 'filter.comp', 'gather': 'gather.comp', 'learn 0': 'learn.comp PASS=0', 'learn 1': 'learn.comp PASS=1',
          'caustics 0': 'caustics.comp PASS=0', 'caustics 1': 'caustics.comp PASS=1', 'caustics 2': 'caustics.comp PASS=2'}
def draw(scene, versions, frames=64, size=(480, 270), exposure='0.00004', more=(), at_once=4, out=R / 'build/study'):
    import steps, test
    g = str(next(Path('/tmp/agon-toolchain').rglob('glslc')))
    box, src, out = steps.BUILD / 'test/render-picture', R / 'shaders/render', Path(out)
    shutil.rmtree(out, ignore_errors=True); out.mkdir(parents=True)
    env = test.environment(box / 'files'); env.update(LP_NUM_THREADS=str(max(1, 4 // min(at_once, len(versions)))))
    waiting, running, done = [], [], {}
    for n, cuts in versions.items():
        d = out / n.replace(' ', '_').replace(',', ''); (d / 'render').mkdir(parents=True); (d / 'common').symlink_to(R / 'shaders/common')
        texts = {f.name: f.read_text() for f in src.iterdir() if f.suffix in ('.glsl', '.comp')}
        for f, a, b in cuts:
            assert a in texts[f], (n, a[:80]); texts[f] = texts[f].replace(a, b)
        for f, t in texts.items(): (d / 'render' / f).write_text(t)
        args = []
        for name, shader in PASSES.items():
            file, *sw = shader.split(); spv = d / (name.replace(' ', '_') + '.spv')
            r = subprocess.run([g, '--target-env=vulkan1.1', '-O', *[f'-D{s}' for s in sw], '-o', str(spv), str(d / 'render' / file)], capture_output=True, text=True)
            if r.returncode: sys.exit(f'{n}, {name}: {r.stderr[:1500]}')
            args += ['pass', name, str(spv)]
        waiting.append((n, d, [str(box / 'test'), str(Path(scene).resolve()), str(size[0]), str(size[1]), str(frames), exposure, str(d / 'pic'), *args, *map(str, more)]))
    while waiting or running:
        while waiting and len(running) < at_once:
            n, d, c = waiting.pop(0); running.append((n, d, subprocess.Popen(c, env=env, cwd=box / 'run', stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)))
        n, d, p = running.pop(0); o = p.communicate()[0]; (d / 'said.txt').write_text(o)          # (also how many cells are in use)
        if p.returncode: print(n, 'exit', p.returncode, o[-800:])
        else: done[n] = d
    return done

# Changes that leave only the caustics in a picture: beside `truth picture ... only`
CAUSTIC = 'caustic_light(s.p, s.n, uint(pixel.y * frame.size.x + pixel.x)) * (frame.down.w / PI * out_of(s.inside))'
LAST = '        light = color_of(sent) * frame.down.w + around * color_of('
ONLY = [('light.comp', LAST, '        sent = bands(0.0); around = gloss ? vec3(0.0) : ' + CAUSTIC + ';\n' + LAST),
        ('light.comp', '            light += texelFetch(bounce_image, q, 0).rgb;\n            found = true;', '            found = true;'),
        ('light.comp', 'light = color_of(sky_light(s.along) + sun_disc(s.along)) * frame.down.w;', 'light = vec3(0.0);')]
