"""same.py folder folder: two versions of the solver, compared bit by bit: all particles at ticks 1, 40, 90, 180, as lists_test.goose wrote them. Their order in memory is
free inside a group of the sort, so the records are compared as a set. The words that nobody uses (23, 26, 27) are left out."""
import sys
def records(folder, t):
    b = open(f'{folder}/state-{t}.bin', 'rb').read(); return sorted(b[i * 112:i * 112 + 92] + b[i * 112 + 96:i * 112 + 104] for i in range(25536))
for t in (1, 40, 90, 180):
    x, y = records(sys.argv[1], t), records(sys.argv[2], t); print(f'tick {t}: {sum(p != q for p, q in zip(x, y))} of {len(x)} particles differ')
