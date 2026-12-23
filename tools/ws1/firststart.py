"""firststart.py: a first start of the program in a window without a screen: what lies in its folder after some seconds, and the log."""
import sys, time, os, shutil
sys.path[:0] = ['/workspace/chats/a5ef43ab8d5a74a400a2e6cd/tools', '/workspace/chats/a5ef43ab8d5a74a400a2e6cd/scripts']
import screenshot as S
from pathlib import Path
files = Path('/tmp/ws1/files-first'); shutil.rmtree(files, ignore_errors=True); files.mkdir()
with S.Game((800, 600), 1.0, files) as g:
    g.wait('screen:', 60)
    for i in range(4):
        time.sleep(0.5); there = [f'{p.relative_to(files)} {p.stat().st_size}' for p in files.rglob('*') if p.is_file() and 'cache' not in p.name]
        pass
    print(round(i * 0.5 + 0.5, 1), 's', there); print('\n'.join(l for l in g.output().split('\n') if '\t' not in l and 'buttons' not in l)[-1500:])
