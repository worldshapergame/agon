#!/usr/bin/env python3
"""push.py [branch] (WS3): brings the commits of this folder to GitHub, on a branch of its own.

First it tries `freebuff git push`. When this chat has no connected repository, it stores the same commits through the GitHub
account that the user connected: files, folders and commits get exactly the same names (SHA-1) as here, so it is the same history.
It only ever moves a branch forward. Limit of that way: about 45 KB for one file.
"""
import json
import subprocess
import sys

OWNER, REPO = 'worldshapergame', 'agon'
LIMIT = 46000


def git(*args, binary=False):
    out = subprocess.run(['git', *args], check=True, capture_output=True).stdout
    return out if binary else out.decode().strip()


def run(calls):
    body = json.dumps({'calls': calls})
    got = subprocess.run(['freebuff', 'integrations', 'run'], input=body, capture_output=True, text=True).stdout
    answer = json.loads(got)
    if not answer.get('ok'):
        sys.exit(f'GitHub: {got[:600]}')
    results = answer['result'].get('results') or answer['result'].get('calls') or []
    out = []
    for r in results:
        text = json.dumps(r)
        if r.get('successful') is False or r.get('ok') is False or r.get('error'):
            sys.exit(f'GitHub: {text[:800]}')
        out.append(r)
    return out


def find(value, name):
    """The first value with this name anywhere in an answer."""
    if isinstance(value, dict):
        if name in value and isinstance(value[name], str):
            return value[name]
        for v in value.values():
            got = find(v, name)
            if got:
                return got
    elif isinstance(value, list):
        for v in value:
            got = find(v, name)
            if got:
                return got
    elif isinstance(value, str) and value.startswith('{'):
        try:
            return find(json.loads(value), name)
        except ValueError:
            pass
    return None


def account():
    """The handle of the connected GitHub account."""
    got = subprocess.run(['freebuff', 'integrations', 'search'], input='{"queries":["create a git blob in a GitHub repository"]}', capture_output=True, text=True).stdout
    return next(a['accounts'][0]['account'] for a in json.loads(got)['result']['apps'] if a['app'] == 'github')


def call(tool, **arguments):
    global handle
    handle = handle or account()
    return {'tool': tool, 'arguments': {'owner': OWNER, 'repo': REPO, **arguments}, 'account': handle}


handle = ''


def branches():
    # Through git itself: GitHub's web interface answers only 60 such questions an hour without a sign-in.
    lines = git('ls-remote', '--heads', f'https://github.com/{OWNER}/{REPO}.git').split('\n')
    return {name.removeprefix('refs/heads/'): sha for sha, name in (line.split('\t') for line in lines if line)}


def push(branch, head):
    there = branches()
    if there.get(branch) == head:
        return print(f'{branch} is already at {head[:7]}')
    known = [s for s in there.values() if subprocess.run(['git', 'cat-file', '-e', s], capture_output=True).returncode == 0]
    if branch in there and (there[branch] not in known or subprocess.run(['git', 'merge-base', '--is-ancestor', there[branch], head]).returncode):
        sys.exit(f'{branch} on GitHub has commits that are not here. Fetch and merge them first.')
    todo = git('rev-list', '--reverse', '--topo-order', head, *[f'^{s}' for s in known]).split()
    have = {line.split()[0] for line in git('rev-list', '--objects', *known).split('\n')}    # files that are there already
    for c in todo:
        parents = git('rev-list', '--parents', '-n', '1', c).split()[1:]
        nearest = min(parents, key=lambda p: len(git('diff-tree', '-r', '--no-renames', p, c)), default=None)
        changes = git('diff-tree', '-r', '--no-renames', nearest, c) if parents else ''
        if not parents and git('ls-tree', '-r', c):
            sys.exit(f'{c[:7]} is a first commit with files: push it another way')
        entries, files = [], []
        for line in changes.split('\n'):
            if not line:
                continue
            meta, path = line.split('\t', 1)
            _, mode, _, sha, state = meta.split()
            entries.append({'path': path, 'mode': '100644' if state == 'D' else mode, 'type': 'blob', 'sha': None if state == 'D' else sha})
            if state != 'D' and sha not in have:
                files.append((path, sha))
                have.add(sha)
        batch, size = [], 0
        def flush():
            nonlocal batch, size
            if batch:
                for (path, sha), r in zip(batch, run([b for _, b in calls])):
                    if find(r, 'sha') != sha:
                        sys.exit(f'{path} arrived differently: {json.dumps(r)[:300]}')
            batch, size = [], 0
            calls.clear()
        calls = []
        for path, sha in files:
            data = git('cat-file', 'blob', sha, binary=True)
            try:
                content, encoding = data.decode(), 'utf-8'
            except UnicodeDecodeError:
                import base64
                content, encoding = base64.b64encode(data).decode(), 'base64'
            one = call('GITHUB_CREATE_A_BLOB', content=content, encoding=encoding)
            long = len(json.dumps(one))
            if long > LIMIT:
                sys.exit(f'{path} is too large for this way ({long} bytes)')
            if size + long > LIMIT or len(batch) == 8:
                flush()
            batch.append((path, sha)); calls.append((path, one)); size += long
        flush()
        tree = git('rev-parse', f'{c}^{{tree}}')
        if entries:
            base = git('rev-parse', f'{nearest}^{{tree}}')
            got = find(run([call('GITHUB_CREATE_A_TREE', base_tree=base, tree=entries)]), 'sha')
            if got != tree:
                sys.exit(f'the folders of {c[:7]} arrived differently: {got} instead of {tree}')
        raw = git('cat-file', 'commit', c, binary=True).decode()
        message = raw.split('\n\n', 1)[1]
        who = git('show', '-s', '--format=%an%n%ae%n%at%n%cn%n%ce%n%ct', c).split('\n')
        stamp = lambda t: __import__('datetime').datetime.fromtimestamp(int(t), __import__('datetime').timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ')
        got = find(run([call('GITHUB_CREATE_A_COMMIT', message=message, tree=tree, parents=parents, author__name=who[0], author__email=who[1], author__date=stamp(who[2]),
                             committer__name=who[3], committer__email=who[4], committer__date=stamp(who[5]))]), 'sha')
        if got != c:
            sys.exit(f'commit {c[:7]} would get another name: {got}. Nothing was moved.')
        print(f'  {c[:7]} {message.splitlines()[0]}')
    if branch in there:
        run([call('GITHUB_UPDATE_A_REFERENCE', ref=f'heads/{branch}', sha=head)])
    else:
        run([call('GITHUB_CREATE_A_REFERENCE', ref=f'refs/heads/{branch}', sha=head)])
    print(f'{branch} on GitHub is now at {head[:7]}')


if __name__ == '__main__':
    name = sys.argv[1] if len(sys.argv) > 1 else git('rev-parse', '--abbrev-ref', 'HEAD')
    first = subprocess.run(['freebuff', 'git', 'push', name], capture_output=True, text=True)
    if first.returncode == 0 and '"ok":false' not in first.stdout:
        print(first.stdout.strip())
    else:
        print('freebuff git push:', first.stdout.strip() or first.stderr.strip())
        push(name, git('rev-parse', 'HEAD'))
