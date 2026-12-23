"""checkpage.py name w h scale: the page Check this phone from the start page to its end, in a window; pictures and report in /tmp/ws1."""
import sys, time
sys.path[:0] = ['/workspace/chats/a5ef43ab8d5a74a400a2e6cd/tools', '/workspace/chats/a5ef43ab8d5a74a400a2e6cd/scripts']
import screenshot as S
from pathlib import Path
name, w, h, scale = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), float(sys.argv[4])
files = Path(f'/tmp/ws1/files-{name}'); files.mkdir(exist_ok=True)
start = time.time()
with S.Game((w, h), scale, files, program=sys.argv[5] if len(sys.argv) > 5 else None) as g:
    g.wait('screen:', 30); time.sleep(6)
    Path(f'/tmp/ws1/{name}-0.png').write_bytes(S.png(*g.shot()))
    g.do("tap 'Check this computer'")
    time.sleep(9)
    Path(f'/tmp/ws1/{name}-1.png').write_bytes(S.png(*g.shot()))
    g.wait('the check is done', 170)
    time.sleep(2)
    Path(f'/tmp/ws1/{name}-2.png').write_bytes(S.png(*g.shot()))
    out = g.output()
print('\n'.join(l for l in out.split('\n') if 'speed of' in l or 'waited' in l or 'ERROR' in l or 'warning' in l))
print('exit code', g.process.returncode, 'after', round(time.time() - start), 's')
print((files / 'check.txt').read_text())
