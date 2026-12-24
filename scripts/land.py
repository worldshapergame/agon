#!/usr/bin/env python3
"""The only way into the common base branch, `freebuff-base` on GitHub. Owner: WS1. Rule: docs/WORKSTREAMS.md §1 number 12.

  land.py -m "what changed"   commits everything that is changed in this folder, then lands it
  land.py                     lands what is committed
  land.py --check             the same without the last step: nothing leaves your branch
  land.py --here              everything, but the base moves only on this machine: without a connection to GitHub

It merges the base into your branch, runs all tests, builds the APK, commits it and moves the base forward. If another
chat was faster, it starts again. When something fails, the base stays as it was and your commits stay on your branch.

What lands is the commit that was tested, plus the files that the build makes, from any folder: also from a second one
(`git worktree`), while you go on working in the first. If anything else changes in the folder of the landing while
the tests run, nothing lands. The commit goes to your own branch on GitHub first; the base moves only when exactly
this commit has arrived there. Test: tests/app/land_test.py.
"""
import argparse
import contextlib
import os
import re
import signal
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import fetch_toolchain

ROOT = Path(__file__).resolve().parent.parent
BASE = 'freebuff-base'
GITHUB = 'https://github.com/worldshapergame/agon'
THERE = 'refs/agon/base'                                       # what GitHub's base was when we looked last
CHATS = Path('/workspace/chats')                               # each chat has its own folder there, called like its home folder
# True: the version stays as it is. It did until 2026-12-23, when Philipi asked for the next one; since then every landing adds 1 to the build.
HOLD_VERSION = False
MADE = re.compile(r'^(Agon-v[\d.]+\.apk|agonmod-source-v[\d.]+\.zip|version\.txt|images/INDEX\.md)$')  # files that tools make; in a conflict they are made again
RAISED = re.compile(r'^(README\.md|docs/STATUS\.md)$')          # here the build writes the number of the new version


def git(*args, ok=(0,)):
    who = [] if subprocess.run(['git', 'config', 'user.email'], cwd=ROOT, capture_output=True).stdout.strip() else \
        ['-c', 'user.name=Freebuff', '-c', 'user.email=cloud@freebuff.local']
    run = subprocess.run(['git', *who, *args], cwd=ROOT, capture_output=True, text=True)
    if run.returncode not in ok:
        sys.exit(f'git {" ".join(args)}\n{run.stdout}{run.stderr}')
    return run


def head():
    return git('rev-parse', 'HEAD').stdout.strip()


def local():
    """This machine's branch of that name. A new machine comes with an empty one that has nothing to do with the game: that counts as none."""
    at = git('rev-parse', '--verify', '-q', f'refs/heads/{BASE}', ok=(0, 1)).stdout.strip()
    return at if at and git('ls-tree', at).stdout.strip() else ''


def base(here):
    """The newest common base. Every chat has a machine of its own, so what all of them share is the branch on GitHub."""
    if here and local():
        return local()
    git('fetch', '--no-tags', GITHUB, f'+refs/heads/{BASE}:{THERE}')
    return git('rev-parse', THERE).stdout.strip()


def is_in(old, new):
    return git('merge-base', '--is-ancestor', old, new, ok=(0, 1)).returncode == 0


def github(branch):
    """Where this branch is on GitHub now. Empty: there is none."""
    return git('ls-remote', GITHUB, f'refs/heads/{branch}').stdout.split('\t')[0]


def only_made(tested):
    """The files that the build has made. Stops if anything else is not as it was tested: an edit, or a commit, from the minutes in between."""
    def plain(text):
        return re.sub(r'\d+\.\d+\.\d+', '', text)
    changed = [x[3:] for x in git('status', '--porcelain', '-z', '--no-renames', '--untracked-files=all').stdout.split('\0') if x]
    other = [f for f in changed if not MADE.match(f)
             and not (RAISED.match(f) and (ROOT / f).exists() and plain((ROOT / f).read_text(encoding='utf-8')) == plain(git('show', f'{tested}:{f}').stdout))]
    if head() != tested or other:
        sys.exit('While the tests ran, something changed in this folder that they did not see. Nothing was landed.\n'
                 'Commit it and run land.py again; to go on working meanwhile, land from a second folder (git worktree add):\n  '
                 + '\n  '.join(other or [f'the newest commit is {head()[:7]}, tested was {tested[:7]}']))
    return changed


def chat_folder():
    for place in (CHATS / Path.home().name, *reversed(ROOT.parents)):
        if (place / '.git').exists():
            return place
    return ROOT


@contextlib.contextmanager
def sends(commit):
    """`freebuff git push` always sends the HEAD of the chat's own folder, wherever it is called and whatever the branch is called. So for these
    seconds that HEAD is `commit`. No file changes there, and HEAD.lock, git's own lock, keeps everybody from committing there meanwhile."""
    chat = str(chat_folder())
    folder = Path(git('-C', chat, 'rev-parse', '--absolute-git-dir').stdout.strip())
    if git('-C', chat, 'cat-file', '-e', f'{commit}^{{commit}}', ok=(0, 1, 128)).returncode:
        git('-C', chat, 'fetch', '--no-tags', '--no-write-fetch-head', str(ROOT), 'HEAD')         # the folder of the landing is a clone of its own
    place, lock, new = folder / 'HEAD', folder / 'HEAD.lock', folder / 'HEAD.land'
    for _ in range(300):
        try:
            os.close(os.open(lock, os.O_CREAT | os.O_EXCL | os.O_WRONLY))
            break
        except FileExistsError:
            time.sleep(0.1)
    else:
        sys.exit(f'{lock} is there for 30 s already: another git works in {chat}, or it was stopped. Nothing was landed.')

    def point(to):
        new.write_bytes(to)
        os.replace(new, place)
    was = place.read_bytes()
    try:
        point(f'{commit}\n'.encode())
        yield
    finally:
        point(was)
        lock.unlink()


def forward(target, mine, branch, here):
    """Moves the base from `target` to the commit `mine`, never anywhere else. False: it is not where it was."""
    if not here and base(False) != target:
        return False
    before = git('rev-parse', '--verify', '-q', f'refs/heads/{BASE}', ok=(0, 1)).stdout.strip()
    if local() and not is_in(local(), mine):
        sys.exit(f'The branch {BASE} of this machine has commits that are not in yours: {local()[:7]}. Merge it first.')
    git('update-ref', f'refs/heads/{BASE}', mine)
    if here:
        return True
    with sends(mine):
        for name in branch, BASE:                              # the own branch first: if anything else arrives there, the base is not touched
            run = subprocess.run(['freebuff', 'git', 'push', name], cwd=ROOT, capture_output=True, text=True)      # never forces
            arrived = github(name)
            if arrived != mine:
                break
    if name == BASE and base(False) == mine:
        return True
    git('update-ref', f'refs/heads/{BASE}', before) if before else git('update-ref', '-d', f'refs/heads/{BASE}')
    if name != BASE:
        sys.exit(f'Tested was {mine[:7]}, but the branch {name} on GitHub is {arrived[:7] or "not there"} after the push. The base was not touched.\n{run.stdout}{run.stderr}')
    now = base(False)
    if now == target:
        sys.exit(f'the push failed, the base on GitHub is as before:\n{run.stdout}{run.stderr}')
    return False


def merge(target):
    """Brings the base into this branch. Files that the build makes never stop it."""
    if is_in(target, 'HEAD'):
        return
    run = git('merge', '--no-edit', target, ok=(0, 1))
    if run.returncode == 0:
        return
    open_files = [f for f in git('diff', '--name-only', '--diff-filter=U').stdout.split('\n') if f]
    mine = [f for f in open_files if not MADE.match(f)]
    if mine or not open_files:
        git('merge', '--abort')
        sys.exit('The base changed the same places as you. Nothing was landed, your branch is as before.\n'
                 f'Run `git merge {target[:12]}`, solve these files, commit, then run land.py again:\n  ' + '\n  '.join(mine or [run.stdout]))
    for file in open_files:
        there = git('cat-file', '-e', f'{target}:{file}', ok=(0, 1, 128)).returncode == 0
        git('checkout', '--theirs', '--', file) if there else git('rm', '-q', '--cached', '--', file)
        if there:
            git('add', '--', file)
        else:
            (ROOT / file).unlink(missing_ok=True)
    git('commit', '--no-edit')


def step(what, *command):
    print(f'── {what}', flush=True)
    if subprocess.run([sys.executable, *command], cwd=ROOT).returncode:
        sys.exit(f'{what}: failed. Nothing was landed; your commits are on your branch.')


def main():
    options = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    options.add_argument('-m', dest='message')
    options.add_argument('--check', action='store_true')
    options.add_argument('--here', action='store_true')
    args = options.parse_args()
    signal.signal(signal.SIGTERM, lambda *_: sys.exit('stopped'))      # so that `sends` tidies up
    branch = git('branch', '--show-current').stdout.strip()
    if branch in ('', BASE):
        sys.exit('run this on your own branch')
    if git('status', '--porcelain').stdout.strip():
        if not args.message:
            sys.exit('There are changes that are not committed. Commit them, or give a message with -m.')
        git('add', '-A')
        git('commit', '-m', args.message)
    with fetch_toolchain.heavy():
        for _ in range(6):
            target = base(args.here)
            merge(target)
            before = head()
            if before == target:
                print('nothing to land')
                return
            step('list of pictures', 'tools/screenshot.py', '--index')
            step('tests', 'scripts/test.py', '--stop')
            if (ROOT / 'scripts/build_android.py').exists():
                step('APK', 'scripts/build_android.py', '--no-bump' if HOLD_VERSION else '--next')
            made = only_made(before)
            if made:
                version = (ROOT / 'version.txt').read_text().strip()
                last = git('log', '-1', '--no-merges', '--format=%B', f'{target}..HEAD').stdout.strip()
                trailers = re.findall(r'^[A-Z][\w-]+-[Bb]y: .+$', last, re.M)
                title = re.sub(r'^Agon v[\d.]+: ', '', last.splitlines()[0]) if last else 'build'
                git('add', '-A', '--', *made)
                git('commit', '-m', f'Agon v{version}: {title}\n\n' + '\n'.join(trailers))
            mine = head()
            if args.check:
                print(f'would land {mine[:7]}; the base stays at {target[:7]}')
                return
            if forward(target, mine, branch, args.here):
                print(f'landed {mine[:7]} in {BASE}{" of this machine only" if args.here else " on GitHub"}')
                return
            print('another chat was faster; starting again', flush=True)
            if github(branch) != mine:                         # else it is on GitHub already, so it stays in the history
                git('reset', '--hard', before)
    sys.exit('six times another chat was faster; try again later')


if __name__ == '__main__':
    main()
