"""tools/ws1/publish.py "message" [--dry] (WS1): brings the sources of HEAD to the branch of this chat on GitHub, through the connected account, on top of what is there. Never forces.
First: git fetch --no-tags https://github.com/worldshapergame/agon '+refs/heads/*:refs/ws1/gh/*'
What is larger than one call may carry stays here and is named in the message; for docs/ARCHITECTURE.md its differences go along as a patch."""
import json, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor
import base64
OWNER, REPO = 'worldshapergame', 'agon'
def ask(what, body):
    p = subprocess.run(['freebuff', 'integrations', what], input=json.dumps(body), capture_output=True, text=True, timeout=110)
    try: return json.loads(p.stdout)
    except ValueError: return {'ok': False, 'error': (p.stdout + p.stderr)[:600]}
def account():                                     # the connected account that owns the repository
    for app in ask('search', {'queries': ['create a git blob in a GitHub repository']})['result']['apps']:
        for a in app['accounts'] if app['app'] == 'github' else []:
            if a.get('label') == OWNER: return a['account']
    raise SystemExit('no connected GitHub account owns ' + OWNER)
ACCOUNT = account()
def run(calls): return ask('run', {'calls': [{'tool': t, 'arguments': dict(a, owner=OWNER, repo=REPO), 'account': ACCOUNT} for t, a in calls]})
BRANCH = subprocess.run(['git', 'branch', '--show-current'], capture_output=True, text=True).stdout.strip(); MOST = 48300
git = lambda *a, raw=False: subprocess.run(['git', *a], capture_output=True, check=True).stdout if raw else subprocess.run(['git', *a], capture_output=True, check=True, text=True).stdout.strip()
def one(tool, **a):
    r = run([(tool, a)])
    if not r.get('ok') or 'data' not in r['result']['results'][0]: raise SystemExit(f'{tool}: {json.dumps(r)[:700]}')
    return r['result']['results'][0]['data']
have = subprocess.run(['git', 'rev-parse', '-q', '--verify', f'refs/ws1/gh/{BRANCH}'], capture_output=True, text=True).stdout.strip()
base = have or git('rev-parse', 'refs/ws1/gh/freebuff-base'); shared = git('rev-parse', 'refs/ws1/gh/freebuff-base')
entries, send, large = [], [], []
for line in git('diff', '--no-renames', '--raw', '--no-abbrev', base, 'HEAD').split('\n'):
    if not line: continue
    meta, path = line.split('\t', 1); _, mode, _, sha, kind = meta.split(' ')
    if path == 'docs/status/ws1-architecture.patch': continue
    if kind == 'D': entries.append({'path': path, 'mode': '100644', 'type': 'blob', 'sha': None}); continue
    data = git('cat-file', 'blob', sha, raw=True)
    try: content, how = data.decode(), 'utf-8'
    except UnicodeDecodeError: content, how = base64.b64encode(data).decode(), 'base64'
    if len(json.dumps(content)) > MOST: large.append((path, len(data))); continue
    entries.append({'path': path, 'mode': mode, 'type': 'blob', 'sha': sha}); send.append((sha, content, how))
patch = git('diff', shared, 'HEAD', '--', 'docs/ARCHITECTURE.md') + '\n'
if len(patch) > 2:
    p = subprocess.run(['git', 'hash-object', '--stdin'], input=patch, capture_output=True, text=True).stdout.strip()
    entries.append({'path': 'docs/status/ws1-architecture.patch', 'mode': '100644', 'type': 'blob', 'sha': p}); send.append((p, patch, 'utf-8'))
print(len(entries), 'files,', len(send), 'to send,', sum(len(c) for _, c, _ in send), 'letters; patch', len(patch), '; too large:', [(p, n) for p, n in large if not p.startswith('images/')], 'and', sum(p.startswith('images/') for p, _ in large), 'pictures; on top of', base[:7])
if '--dry' in sys.argv: raise SystemExit
lots, lot, size = [], [], 0
for s in sorted(send, key=lambda s: len(s[1])):
    n = len(json.dumps(s[1])) + 300
    if lot and (size + n > MOST or len(lot) == 8): lots.append(lot); lot, size = [], 0
    lot.append(s); size += n
if lot: lots.append(lot)
def give(lot):
    for attempt in range(3):
        r = run([('GITHUB_CREATE_A_BLOB', {'content': c, 'encoding': h}) for _, c, h in lot])
        if r.get('ok') and all(x.get('data', {}).get('sha') == s for x, (s, _, _) in zip(r['result']['results'], lot)): return len(lot)
        time.sleep(2)
    raise SystemExit('a blob did not arrive as it is here: ' + json.dumps(r)[:500])
t = time.time()
with ThreadPoolExecutor(4) as pool: done = sum(pool.map(give, lots))
print(done, 'arrived in', round(time.time() - t, 1), 's, every one with the check sum it has here')
tree = one('GITHUB_CREATE_A_TREE', tree=entries, base_tree=git('rev-parse', f'{base}^{{tree}}'))['sha']
text = sys.argv[1] + '\n\nSources only. Too large for this way: ' + ', '.join(p for p, _ in large if not p.startswith('images/')) + f' and {sum(p.startswith("images/") for p, _ in large)} pictures. The changes to docs/ARCHITECTURE.md are in\ndocs/status/ws1-architecture.patch (git apply). Local commit: ' + git('rev-parse', 'HEAD') + '\n\nCo-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>'
commit = one('GITHUB_CREATE_A_COMMIT', message=text, tree=tree, parents=[base])['sha']
if have: one('GITHUB_UPDATE_A_REFERENCE', ref=f'heads/{BRANCH}', sha=commit, force=False)
else: one('GITHUB_CREATE_A_REFERENCE', ref=f'refs/heads/{BRANCH}', sha=commit)
print('on GitHub:', commit)
