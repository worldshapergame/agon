"""pkg3.py linux|windows: unpacks this package into an empty folder and starts what is inside, like a player would: a new world, the list of worlds, the check to its end."""
import shutil, sys, tarfile, time, zipfile
from pathlib import Path
R = Path('/workspace/chats/a5ef43ab8d5a74a400a2e6cd'); sys.path[:0] = [str(R / 'tools'), str(R / 'scripts')]
import screenshot
kind = sys.argv[1]; T = time.time()
box = Path(f'/tmp/ws1/unpacked-{kind}'); shutil.rmtree(box, ignore_errors=True); box.mkdir(); to = box / 'package'
pack = next(R.glob(f'Agon-v*-{kind}-x64.*'))
if kind == 'linux':
    with tarfile.open(pack) as t: t.extractall(to, filter='data')
else:
    with zipfile.ZipFile(pack) as z: z.extractall(to)
print(pack.name, sorted(p.name for p in (to / 'Agon').iterdir()), len(list((to / 'Agon/assets/docs').rglob('*.md'))), 'documents', flush=True)
with screenshot.Game((1000, 640), 1.0, box / 'files', program=to / 'Agon' / ('agon' if kind == 'linux' else 'agon.exe'), wine=kind == 'windows') as g:
    g.find('Start', 90); print(f'{time.time()-T:5.1f} start page', flush=True); time.sleep(6)
    g.tap('Check this computer'); g.wait('the check is done', 120); time.sleep(0.6)
    open(f'/tmp/ws1/pkg-{kind}-check.png', 'wb').write(screenshot.png(*g.shot())); print(f'{time.time()-T:5.1f} checked', flush=True)
    g.key('Escape'); g.find('Start', 10); g.tap('New world'); g.find('Create'); g.tap('Create'); time.sleep(0.8); g.key('Escape'); g.tap('Worlds'); g.find('World 1'); time.sleep(0.4)
    open(f'/tmp/ws1/pkg-{kind}.png', 'wb').write(screenshot.png(*g.shot()))
    print('\n'.join(l for l in g.lines if '\t' not in l and 'buttons' not in l and 'waited' not in l), flush=True)
print(kind, 'exit', g.process.returncode, sorted(p.name for p in (box / 'files/worlds').glob('*')), flush=True)
