import sys; sys.path.insert(0, '/tmp/ws1')
from zoom import read, write
a, b, out = sys.argv[1:4]
w, h, A = read(a); _, _, B = read(b)
n = big = 0; box = [w, h, 0, 0]
D = []
for y in range(h):
    row = []
    for x in range(w):
        d = max(abs(p - q) for p, q in zip(A[y][x], B[y][x]))
        if d: n += 1
        if d > 24:
            big += 1; box = [min(box[0], x), min(box[1], y), max(box[2], x), max(box[3], y)]
        row.append(bytes([255, 40, 40]) if d > 24 else bytes([90, 90, 0]) if d else bytes([v // 4 for v in A[y][x]]))
    D.append(row)
print(a.split('/')[-1], 'different:', n, 'clearly different:', big, 'of', w * h, box)
write(out, D)
