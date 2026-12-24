"""tests/sandbox/record_test.py (sandbox): the recorded beginning (mods/agon.base/sandbox/beginning.bin) was made by the solver, the scene and the materials as they are now.
When one of them changed since, the phone would show one thing during its first start and calculate another one after it: python3 tools/sandbox/record.py makes it anew."""
import struct
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
run = subprocess.run([sys.executable, str(ROOT / 'tools/sandbox/record.py'), '--check'], capture_output=True, text=True)
print(run.stdout.strip() or run.stderr.strip())
data = (ROOT / 'mods/agon.base/sandbox/beginning.bin').read_bytes()
pictures, every, states, apart = struct.unpack_from('<4I', data, 8)
rows = struct.unpack_from(f'<{pictures * 2 + states * 3}I', data, 24)
first = [rows[i * 2] for i in range(pictures)]
many = [rows[i * 2 + 1] for i in range(pictures)]
print(f'{pictures} pictures, one each {every} ticks, with {min(many)} to {max(many)} particles; {states} states, one each {apart} ticks')
assert first == [sum(many[:i]) for i in range(pictures)], 'the pictures do not follow one another'
assert pictures * every == states * apart, 'the last state is not where the last picture is'
for i in range(states):
    tick, at, count = rows[pictures * 2 + i * 3:pictures * 2 + i * 3 + 3]
    assert tick == (i + 1) * apart and (at + count * 28) * 4 <= len(data) and count == many[tick // every - 1], f'state {i} does not fit its picture'
sys.exit(run.returncode)
