"""pair.py folder tick x y w h factor out.png: the same part of the fine (left) and the coarse (right) picture, enlarged."""
import sys
sys.path.insert(0,'/tmp/ws1')
from zoom import read, write
d,t=sys.argv[1:3]; x,y,w,h,f=map(int,sys.argv[3:8]); rows=[]
_,_,a=read(f'{d}/fine-{t}.png'); _,_,b=read(f'{d}/coarse-{t}.png')
write(sys.argv[8],[[a[y+j//f][x+i//f] for i in range(w*f)]+[bytes((255,255,255))]*6+[b[y+j//f][x+i//f] for i in range(w*f)] for j in range(h*f)])
