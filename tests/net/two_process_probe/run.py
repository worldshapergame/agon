# Runs the WS8 probe: a real host process and real client processes on this machine, five cases at the same time.
# It is a toy, not Agon code: it proves the method (host orders, everybody computes) and this test rig, nothing else.
#   GOOSE=/path/to/goose python3 tests/net/two_process_probe/run.py
import subprocess,time,threading,os,re,signal,glob,sys,tempfile
SRC=os.path.join(os.path.dirname(os.path.abspath(__file__)),'probe.goose'); GOOSE=os.environ.get('GOOSE','goose')
tmp=tempfile.TemporaryDirectory(prefix='ws8probe.'); P=tmp.name+'/'; REL,DBG=P+'probe_release',P+'probe_debug'
def build(out,*flags): return subprocess.Popen([GOOSE,'build',SRC,'-o',out,*flags],env={**os.environ,'GOOSE_HOME':out+'.home'},stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
for b in [build(REL),build(DBG,'--debug')]:
    log=b.communicate(timeout=100)[0]
    if b.returncode: sys.exit('build failed:\n'+log)
sd=P+'saves'; os.makedirs(sd)
def start(b,*a): return subprocess.Popen([b,*map(str,a)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
def fin(p):
    try: return p.communicate(timeout=30)[0].strip()
    except subprocess.TimeoutExpired: p.kill(); return 'TIMEOUT '+p.communicate()[0]
out={}
def clean(n,port):
    h=start(REL,'host',port,0,2); c=[start(REL,'client',port,i,0,0,'-','ok') for i in (1,2)]
    out[n]=[fin(x) for x in (*c,h)]
def lossy(n,port):
    h=start(REL,'host',port,10,2); c=[start(REL,'client',port,1,10,200,'-','ok'),start(REL,'client',port,2,10,0,'-','ok')]
    out[n]=[fin(x) for x in (*c,h)]
def killed(n,port):
    s=sd+'/k'; h=start(REL,'host',port,0,2); a=start(REL,'client',port,1,0,0,s,'ok'); b=start(REL,'client',port,2,0,0,'-','ok')
    time.sleep(4.3); a.send_signal(signal.SIGKILL); a.wait(); rc=a.returncode
    logs=glob.glob(s+'.*.log'); note=f'killed with signal {-rc}; files {sorted(os.path.basename(f)+":"+str(os.path.getsize(f)) for f in glob.glob(s+"*"))}'
    newest=max(logs,key=os.path.getmtime)
    with open(newest,'ab') as f: f.write(b'\x02'+b'\x07'*11)      # half a record, as a crash in the middle of a write leaves it
    time.sleep(1.0); a=start(REL,'client',port,1,0,0,s,'ok')
    out[n]=[note]+[fin(x) for x in (a,b,h)]
def late(n,port):
    h=start(REL,'host',port,0,2); a=start(REL,'client',port,1,0,0,'-','ok'); time.sleep(5); b=start(DBG,'client',port,2,0,0,'-','ok')
    out[n]=[fin(x) for x in (a,b,h)]
def cheat(n,port):
    h=start(REL,'host',port,0,2); c=[start(REL,'client',port,1,0,0,'-','ok'),start(REL,'client',port,2,0,0,'-','cheat')]
    out[n]=[fin(x) for x in (*c,h)]
S=[('clean, 2 players',clean),('10% loss both ways + 2 s break, new port',lossy),('SIGKILL at 4.3 s, torn log, restart from save',killed),
   ('late join at 5 s, debug build against release host',late),('CONTROL: one wrong cell at tick 300',cheat)]
t=time.time(); th=[threading.Thread(target=f,args=(n,41001+i)) for i,(n,f) in enumerate(S)]
[x.start() for x in th]; [x.join() for x in th]
allok=True
for n,f in S:
    txt='\n'.join(out[n]); peers=re.findall(r'peer (\d+) reached (\d+) equal (\d+) different (\d+)',txt)
    digs=set(re.findall(r'digest (\d+)',txt)); ok=len(peers)==2 and all(p[1]=='600' for p in peers)
    ok=ok and ((peers[0][3]=='0' or peers[1][3]=='0') and any(int(p[3])>0 for p in peers) and len(digs)==2 if 'CONTROL' in n else all(p[3]=='0' for p in peers) and len(digs)==1)
    allok&=ok; print(('PASS ' if ok else 'FAIL ')+n); print('   '+txt.replace('\n','\n   '))
print('all as expected' if allok else 'NOT as expected','in %.1f s'%(time.time()-t))
sys.exit(0 if allok else 1)
