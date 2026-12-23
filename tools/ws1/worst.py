"""worst.py folder tick [k]: where the coarse picture differs most from the fine one (blocks of 8 x 8), and both parts enlarged side by side."""
import sys
sys.path.insert(0,'/tmp/ws1')
from zoom import read, write
d,t=sys.argv[1],sys.argv[2]; w,h,a=read(f'{d}/fine-{t}.png'); _,_,b=read(f'{d}/coarse-{t}.png')
B=8; bad=[]
A=[b''.join(r) for r in a]; C=[b''.join(r) for r in b]
for y in range(h//B):
    for x in range(w//B):
        m=0
        for k in range(3):
            s=0
            for j in range(B):
                o=(x*B)*3+k; s+=sum(A[y*B+j][o:o+B*3:3])-sum(C[y*B+j][o:o+B*3:3])
            if abs(s)/64>abs(m): m=s/64
        bad.append((m,x,y))
bad.sort(key=lambda v:-abs(v[0]))
print('worst (fine minus coarse):',[(round(m),x*B,y*B) for m,x,y in bad[:12]])
print('coarse darker by >24:',sum(m>24 for m,_,_ in bad),' coarse lighter by >24:',sum(m<-24 for m,_,_ in bad))
