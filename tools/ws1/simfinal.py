"""simfinal.py: work of one step for the phone's chip in millions of instructions of a whole wave: before (0.0.11) and now, with the real lists of the scene."""
import sys, struct; sys.path.insert(0,'/tmp/ws1')
from simcells import load, sim, pieces
N=25536
def parts(P,order,new):
    c=0
    for w in range(0,N,64):
        q=[P[i] for i in order[w:w+64]]; solid=any(x[0] for x in q); near=max(x[1]+x[2] for x in q); im=max((1<<x[1])-1 for x in q)
        if new: c+=1220+(384 if solid else 0)+(10+near*(127+(85 if solid else 0))+33+164+im*154 if near else 0)
        else: c+=2+111+14+637+749+68+4+37+159+22+19+55+11+106+22+15+15+8+(384 if solid else 0)+im*(11+74+22+19+13)+(72 if near else 0)
    return c/1e6
for t in (1,40,90,180):
    d=load(t); old,_=sim(d); new=0; used=set()
    for b,cells in enumerate(d):
        if not cells: new+=69; continue
        used.add(b); units=[]
        for v,nx,ny,nz in cells:
            for p in pieces(v,8): units+=[p]*min(nx,ny)
        units.sort(reverse=True); new+=800
        for i in range(0,len(units),64): new+=235+328*units[i]
    st=struct.unpack(f'<{N*28}i',open(f'/tmp/ws1/lists/state-{t}.bin','rb').read()); P=[]
    for i in range(N):
        p=[st[i*28+k]/1048576 for k in range(3)]; P.append(((st[i*28+25]&3)!=0,sum(1 for c in p if c<4.5 or c>27.5),(-0.6*p[0]+0.8*p[1]+12)<1.5,int(p[0])>>2,int(p[1])>>2,int(p[2])>>2))
    by_number=list(range(N)); by_place=sorted(by_number,key=lambda i:(P[i][0],min(P[i][1]+P[i][2],3),P[i][3:]))
    reach={((b>>6)+i,(b>>3&7)+j,(b&7)+k) for b in used for i in(-1,0,1) for j in(-1,0,1) for k in(-1,0,1)}; reach={r for r in reach if min(r)>=0 and max(r)<8}
    a=(old,parts(P,by_number,False),512*900/1e6); b=(new/1e6,parts(P,by_place,True)+0.02,(len(reach)*NODE+(512-len(reach))*46)/1e6) if False else None
    NODE=2+25+19+18+15+12+4*105+10+95
    b=(new/1e6,parts(P,by_place,True)+0.02,(len(reach)*NODE+(512-len(reach))*46)/1e6)
    print(f'tick {t:3}: cells {a[0]:.2f} -> {b[0]:.2f}, particles {a[1]:.2f} -> {b[1]:.2f}, nodes {a[2]:.2f} -> {b[2]:.2f}, all {sum(a):.2f} -> {sum(b):.2f}: {sum(a)/sum(b):.2f} times less')
