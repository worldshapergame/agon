"""blocks.py as.txt: the machine code of a shader in pieces between labels and jumps: line, name, cycles (repeats and pauses counted), loads and stores of memory, how it ends."""
import re, sys
lines=open(sys.argv[1]).read().split('\n')
start=max(i for i,l in enumerate(lines) if re.match(r'^\s*(preamble|:.*|; .*)?$',l) or 'getone' in l and False or i==0) if False else 0
# the last machine code listing: after the last line with '@' or NIR text
for i,l in enumerate(lines):
    if re.search(r'@|decl_|block b\d',l): start=i
name='begin'; n=0; mem=0; out=[]; first=start
def cost(l):
    m=re.search(r'\(rpt(\d+)\)',l); r=int(m.group(1)) if m else 0
    m=re.search(r'\(nop(\d+)\)',l); p=int(m.group(1)) if m else 0
    return 1+r+p
for i in range(start+1,len(lines)):
    l=lines[i].strip()
    if not l or l.startswith(';'): continue
    m=re.match(r'^(l\d+):$',l)
    if m: out.append((first,name,n,mem,'falls into')); name=m.group(1); n=mem=0; first=i; continue
    if not re.match(r'^(\(|[a-z])',l): continue
    n+=cost(l)
    if re.search(r'\b(ldib|stib|isam|ldg|stg|atomic|sam|ldc)',l): mem+=1
    if re.search(r'\b(br|jump|end|predt|predf|prede|getone|bar)\b|\bbr\b',l): out.append((first,name,n,mem,l[:60])); name='  …'; n=mem=0; first=i+1
print('\n'.join(f'{a:5} {b:8} {c:5} {d:4}  {e}' for a,b,c,d,e in out if c)); print('all', sum(o[2] for o in out))
