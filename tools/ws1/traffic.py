"""traffic.py [tick …]: one step of the solver scene, counted from its real particles: megabytes through memory and waves of instructions, for 0.0.12 (now),
A (0.0.13: small hot records) and B (solver-b.patch: also no stored images at straight walls). Lists: tools/ws1/lists_test.goose -> /tmp/ws1/lists."""
import struct, sys
from collections import Counter, defaultdict
N=25536; CELL=1<<20
def one(t):
    st=struct.unpack(f'<{N*28}i',open(f'/tmp/ws1/lists/state-{t}.bin','rb').read())
    cnt=struct.unpack('<32768i',open(f'/tmp/ws1/lists/count-{t}.bin','rb').read())
    real=Counter(); img=Counter(); slope=Counter(); kinds=Counter(); near1=Counter(); P=[]
    for i in range(N):
        x,y,z=st[i*28:i*28+3]; k=st[i*28+25]&3; p=(x/CELL,y/CELL,z/CELL); c=tuple(v>>20 for v in (x,y,z)); real[c]+=1
        axes=[]
        for a in range(3):
            if p[a]<4.5: axes.append((a,6*CELL-(x,y,z)[a]))
            elif p[a]>27.5: axes.append((a,58*CELL-(x,y,z)[a]))
        for m in range(1,1<<len(axes)):
            q=[x,y,z]
            for j,(a,v) in enumerate(axes):
                if m>>j&1: q[a]=v
            img[tuple(v>>20 for v in q)]+=1
        d=-0.6*p[0]+0.8*p[1]+12; s=0
        if d<1.5 and len(axes)<3:
            s=1; q=(int(x+1.2*d*CELL)>>20,int(y-1.6*d*CELL)>>20,z>>20); slope[q]+=1
            for a,v in axes:
                if a==2: slope[(q[0],q[1],v>>20)]+=1; s=2
        P.append((k!=0,len(axes)+(d<1.5),c[0]>>2,c[1]>>2,c[2]>>2,(1<<len(axes))-1,s,len(axes)))
    total=sum(cnt); mine=N+sum(img.values())+sum(slope.values())
    return P,real,img,slope,total,mine
def planes(v): return max(0,min(v,31-v,3))
def pieces(v): return [min(8,v-k) for k in range(0,min(v,16),8)]+([v-16] if v>16 else []) if v else []
def cells_cost(lists):          # lists: [(cell, entries, planes, extra per entry)]
    blocks=defaultdict(list)
    for c,v,n,x in lists:
        for p in pieces(v): blocks[(c[0]>>2,c[1]>>2,c[2]>>2)]+=[(p,x)]*n
    cost=0
    for u in blocks.values():
        u.sort(key=lambda a:(-a[0]*(328+a[1])))
        cost+=800+sum(235+u[i][0]*(328+u[i][1]) for i in range(0,len(u),64))
    return cost/1e6,len(blocks)
def src(v): return {1:4,2:3,29:28,30:27}.get(v,v)
def report(t):
    P,real,img,slope,total,mine=one(t)
    assert abs(total-mine)<60,(total,mine)
    order=sorted(range(N),key=lambda i:(P[i][0],min(P[i][1],3),P[i][2:5])); solids=sum(p[0] for p in P)
    allc=Counter(real); allc.update(img); allc.update(slope)
    now,live=cells_cost([(c,v,min(planes(c[0]),planes(c[1])),0) for c,v in allc.items()])
    st=Counter(real); st.update(slope); lst=[(c,v,min(planes(c[0]),planes(c[1])),0) for c,v in st.items()]
    for c in img:           # what a derived cell walks over: everything in the cell on the other side of the wall
        lst.append((c,real[tuple(src(v) for v in c)],min(planes(c[0]),planes(c[1])),24))
    new,_=cells_cost(lst)
    low=lambda c:min(planes(v) for v in c)
    best,_=cells_cost([(c,v,low(c),x) for c,v,n,x in lst]); keep,_=cells_cost([(c,v,low(c),0) for c,v in allc.items()])
    a=b=c_=0
    for w in range(0,N,64):
        q=[P[i] for i in order[w:w+64]]; solid=any(p[0] for p in q); near=max(p[1] for p in q); im=max(p[5] for p in q); s=max(p[6] for p in q)
        base=(384 if solid else 0)+(10+near*(127+(85 if solid else 0))+33 if near else 0)
        a+=1220+base+(164+im*154 if near else 0); b+=1200+base+(164+s*154 if s else 20 if near else 0)
    slopes=sum(slope.values()); images=sum(img.values())
    MB=1e6; win=live*324*16*2/MB; nod=live*1.3*64*20*2/MB
    m0=(N*112+N*96+total*64*2)/MB+win+nod
    state=(N*16*2+solids*32*2)/MB; tick=(N*(112+16)+solids*32+N*112)/MB/6
    mA=state+tick+total*64*2/MB+win+nod; mB=state+tick+(N+slopes)*64*2/MB+win+nod
    print(f'tick {t:3}: entries {total} = {N} + {images} images + {slopes} at the slope; blocks {live}; solids {solids}')
    print(f'   memory a step: now {m0:.1f} MB, A {mA:.1f} ({1-mA/m0:.0%} less), B {mB:.1f} ({1-mB/m0:.0%} less);  a tick at 15.6 GB/s: {m0*6/15.6:.1f} -> {mA*6/15.6:.1f} -> {mB*6/15.6:.1f} ms')
    print(f'   instructions: cells {now:.2f} -> {new:.2f} M (all three axes: stored {keep:.2f}, B {best:.2f}), particles {a/1e6:.2f} -> {b/1e6:.2f} M')
if __name__=='__main__':
    for t in map(int,sys.argv[1:] or (1,40,90,180)): report(t)
