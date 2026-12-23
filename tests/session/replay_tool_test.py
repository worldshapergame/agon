"""tests/session/replay_tool (WS8): tools/replay.py with the packages of the game as they are now: a recording that is made and played again is equal,
and one changed bit is noticed at the right place."""
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent


def tool(*args):
    run = subprocess.run([sys.executable, str(ROOT / 'tools/replay.py'), *map(str, args)], capture_output=True, text=True)
    said = '\n'.join(line for line in (run.stdout + run.stderr).split('\n') if line and not line.startswith('agon: '))
    print(said)
    return run.returncode, said


file = Path('sample.agonplay').resolve()
code, said = tool('--make', file, 900)
assert code == 0 and file.stat().st_size > 1000, said
code, said = tool(file)
assert code == 0 and re.search(r'equal: 899 ticks, (\d+) check values', said).group(1) == '29', said
code, said = tool('--change', 400, file)
found = re.search(r'one bit changed in tick (\d+)[\s\S]*differs from tick (\d+) to (\d+) on: edits and bricks', said)
assert code == 1 and found and int(found[2]) <= int(found[1]) <= int(found[3]), said
broken = Path('broken.agonplay').resolve()
broken.write_bytes(file.read_bytes()[:-100])
code, said = tool(broken)
assert code == 1 and 'damaged' in said, said
