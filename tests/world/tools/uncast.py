# Removes casts that the Goose compiler calls redundant, from the warnings in a log. The marked range is "expression as type".
import re,sys
import os
root=os.path.abspath(os.path.dirname(__file__)+'/../../..')+'/'
log=[l[4:] if l.startswith('    ') and ('/build/tree/' in l or True) else l for l in open(sys.argv[1]).read().split('\n')]
raw=open(sys.argv[1]).read().split('\n')
todo={}
for i,l in enumerate(raw):
    m=re.match(r'(\s*)(?:.*/build/tree/)(\S+?):(\d+): warning: redundant `as (\w+)`',l)
    if m and m[2].startswith(('src/world','tests/world')):
        pad=len(m[1]); mark=raw[i+2][pad:]
        todo.setdefault((m[2],int(m[3])),set()).add((len(mark.rstrip()),m[4]))
n=0
for (f,row),ends in todo.items():
    lines=open(root+f).read().split('\n'); s=lines[row-1]
    for end,t in sorted(ends,reverse=True):
        tail=' as '+t
        if s[:end].endswith(tail): s=s[:end-len(tail)]+s[end:]; n+=1
        else: print('not found',f,row,repr(s[max(0,end-20):end]))
    # (x) that lost its cast keeps its brackets only where they are needed
    lines[row-1]=s; open(root+f,'w').write('\n'.join(lines))
print(n,'casts removed')
