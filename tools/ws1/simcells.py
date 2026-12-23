"""simcells.py: instructions of whole waves for the pass over the cells, with the real lists of the scene."""
import struct
from math import ceil
EMPTY=650; START=650; ROUND=14+70+143; ENTRY=357; END=200
def load(t):
    c=struct.unpack('<32768i',open(f'/tmp/ws1/lists/count-{t}.bin','rb').read()); out=[]
    for b in range(512):
        cells=[]
        for l in range(64):
            v=c[b*64+l]
            if v:
                x=(b>>6)*4+(l>>4); y=(b>>3&7)*4+(l>>2&3); z=(b&7)*4+(l&3)
                need=lambda p:1 if p in(1,30) else 2 if p in(2,29) else 3
                cells.append((v,need(x),need(y),need(z)))
        out.append(cells)
    return out
def pieces(v,L):
    r=[]
    if L>=16: r=[min(v,L)]+([v-L] if v>L else [])
    else:
        k=0
        while k<min(v,16): r.append(min(L,min(v,16)-k)); k+=L
        if v>16: r.append(v-16)
    return r
def sim(data,L=8,skip=False,sort=True,early=False,group=1,entry=ENTRY,rnd=ROUND,start=START,end=END,busy=None):
    total=0; work=0
    for g in range(0,512,group):
        cells=[c for b in data[g:g+group] for c in b]
        if not cells: total+=(10 if early else EMPTY)*1; continue
        units=[]
        for v,nx,ny,nz in cells:
            np=min(nx,ny) if skip else 3
            for p in pieces(v,L): units+= [p]*np
        if sort: units.sort(reverse=True)
        work+=sum(units)*entry+len(units)*rnd
        total+=start+end*group
        for i in range(0,len(units),64): total+=rnd+entry*max(units[i:i+64])
    return total/1e6, work/64/1e6
if __name__=='__main__':
    for t in (1,40,90,180):
        d=load(t); print('tick',t)
        for name,k in [('now',{}),('not sorted, no pieces',dict(L=24,sort=False)),('+ empty blocks leave at once',dict(early=True)),('+ planes skipped',dict(early=True,skip=True)),
            ('  pieces of 16',dict(early=True,skip=True,L=16)),('  pieces of 6',dict(early=True,skip=True,L=6)),('  pieces of 5',dict(early=True,skip=True,L=5)),('  pieces of 4',dict(early=True,skip=True,L=4)),('  pieces of 3',dict(early=True,skip=True,L=3)),
            ('two blocks in a group',dict(early=True,skip=True,group=2)),('two blocks, pieces of 4',dict(early=True,skip=True,group=2,L=4))]:
            a,b=sim(d,**k); print(f'  {name:32} {a:.3f} M   ideal {b:.3f}   busy {b/a:.2f}')
