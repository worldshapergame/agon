#!/usr/bin/env python3
"""The only way into the common base branch. Owner: WS1. Rule: docs/WORKSTREAMS.md §1 number 12.

  land.py -m "what changed"   commits everything that is changed in this folder, then lands it
  land.py                     lands what is committed
  land.py --check             the same without the last step: nothing leaves your branch

It merges the base into your branch, runs all tests, builds the APK, commits it and moves the base forward. If another
chat was faster, it starts again. When something fails, the base stays as it was and your commits stay on your branch.
"""
import argparse
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import fetch_toolchain

ROOT = Path(__file__).resolve().parent.parent
REPO = '/workspace/repo.git'
BASE = 'freebuff-base'
# True: the version stays as it is. It did until 2026-12-23, when Philipi asked for the next one; since then every landing adds 1 to the build.
HOLD_VERSION = False
MADE = re.compile(r'^(Agon-v[\d.]+\.apk|version\.txt|images/INDEX\.md)$')  # files that tools make; in a conflict they are made again


def git(*args, ok=(0,)):
    who = [] if subprocess.run(['git', 'config', 'user.email'], cwd=ROOT, capture_output=True).stdout.strip() else \
        ['-c', 'user.name=Freebuff', '-c', 'user.email=cloud@freebuff.local']
    run = subprocess.run(['git', *who, *args], cwd=ROOT, capture_output=True, text=True)
    if run.returncode not in ok:
        sys.exit(f'git {" ".join(args)}\n{run.stdout}{run.stderr}')
    return run


def head():
    return git('rev-parse', 'HEAD').stdout.strip()


def base():
    return git('rev-parse', f'refs/heads/{BASE}').stdout.strip()


def merge(target):
    """Brings the base into this branch. Files that the build makes never stop it."""
    if git('merge-base', '--is-ancestor', target, 'HEAD', ok=(0, 1)).returncode == 0:
        return
    run = git('merge', '--no-edit', target, ok=(0, 1))
    if run.returncode == 0:
        return
    open_files = [f for f in git('diff', '--name-only', '--diff-filter=U').stdout.split('\n') if f]
    mine = [f for f in open_files if not MADE.match(f)]
    if mine or not open_files:
        git('merge', '--abort')
        sys.exit('The base changed the same places as you. Nothing was landed, your branch is as before.\n'
                 f'Run `git merge {BASE}`, solve these files, commit, then run land.py again:\n  ' + '\n  '.join(mine or [run.stdout]))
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
    args = options.parse_args()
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
            target = base()
            merge(target)
            before = head()
            if before == target:
                print('nothing to land')
                return
            step('list of pictures', 'tools/screenshot.py', '--index')
            step('tests', 'scripts/test.py')
            if (ROOT / 'scripts/build_android.py').exists():
                step('APK', 'scripts/build_android.py', *(['--no-bump'] if HOLD_VERSION else []))
            if git('status', '--porcelain').stdout.strip():
                version = (ROOT / 'version.txt').read_text().strip()
                last = git('log', '-1', '--no-merges', '--format=%B', f'{target}..HEAD').stdout.strip()
                trailers = re.findall(r'^[A-Z][\w-]+-[Bb]y: .+$', last, re.M)
                git('add', '-A')
                git('commit', '-m', f'Agon v{version}: {last.splitlines()[0] if last else "build"}\n\n' + '\n'.join(trailers))
            if args.check:
                print(f'would land {head()[:7]}; the base stays at {target[:7]}')
                return
            run = git('push', REPO, f'HEAD:refs/heads/{BASE}', ok=(0, 1))
            if run.returncode == 0:
                print(f'landed {head()[:7]} in {BASE}')
                return
            if base() == target:
                sys.exit(f'the push failed:\n{run.stdout}{run.stderr}')
            print('another chat was faster; starting again', flush=True)
            git('reset', '--hard', before)
    sys.exit('six times another chat was faster; try again later')


if __name__ == '__main__':
    main()
