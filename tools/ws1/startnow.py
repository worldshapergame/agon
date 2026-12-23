"""startnow.py w h scale seconds name: the start page as it is now: a picture, and the lines of the log about speed."""
import sys, time, os
sys.path[:0] = ['/workspace/chats/a5ef43ab8d5a74a400a2e6cd/tools', '/workspace/chats/a5ef43ab8d5a74a400a2e6cd/scripts']
os.environ['AGON_DETAILS'] = '1'
import screenshot as S
from pathlib import Path
w, h, scale, seconds, name = int(sys.argv[1]), int(sys.argv[2]), float(sys.argv[3]), float(sys.argv[4]), sys.argv[5]
files = Path(f'/tmp/ws1/files-{name}'); files.mkdir(exist_ok=True)
with S.Game((w, h), scale, files) as g:
    g.wait('screen:', 60); t = time.time(); time.sleep(seconds)
    Path(f'/tmp/ws1/{name}.png').write_bytes(S.png(*g.shot()))
    print('picture after', round(time.time() - t, 1), 's'); print('\n'.join(l for l in g.output().split('\n') if '\t' not in l and 'buttons' not in l)[-2500:])
