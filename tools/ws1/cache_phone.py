"""cache_phone.py program file.spv …: runs tools/ws1/cache.c two times on the running virtual phone (see cache.sh)."""
import sys
from pathlib import Path
R = Path(__file__).resolve().parents[2]; sys.path[:0] = [str(R / 'tools'), str(R / 'scripts')]
import phone
p = phone.Phone(install=False, start=False); there = '/data/local/tmp/agon-cache'
p.device.shell(f'rm -rf {there}; mkdir -p {there}')
for f in sys.argv[1:]: p.device.adb('push', f, there)
names = ' '.join(Path(f).name for f in sys.argv[2:])
for n in (1, 2): print(p.device.shell(f'cd {there}; chmod 755 {Path(sys.argv[1]).name}; ./{Path(sys.argv[1]).name} store.bin {names} 2>&1', check=False).strip())
print(p.device.shell(f'ls -l {there}/store.bin; rm -rf {there}', check=False).strip())
