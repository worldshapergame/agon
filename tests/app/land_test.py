#!/usr/bin/env python3
"""Does scripts/land.py land exactly the commit that it has tested, from any folder? (WS8, for WS1.) Small repositories instead of the real ones: a GitHub, a chat
with its folder, a second folder of it, and a `freebuff` that does what the real one does: `git push <branch>` sends the HEAD of the chat's own folder, wherever it
is called. The tests and the build of the landing take no time here. Nothing leaves this machine.

  land_test.py [another land.py]      the second form tries an older one: which cases does it not survive?"""
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
LAND = Path(sys.argv[1] if len(sys.argv) > 1 else ROOT / 'scripts/land.py').read_text(encoding='utf-8')
WHO = ['-c', 'user.name=Test', '-c', 'user.email=test@localhost']

FREEBUFF = '''#!/usr/bin/env python3
import os, subprocess, sys
chat, branch = os.environ['CHAT'], sys.argv[3]
def run(*c): return subprocess.run(['git', '-C', chat, '-c', 'user.name=Test', '-c', 'user.email=test@localhost', *c], capture_output=True, text=True)
how = os.environ.get('HOW', '')
if how == 'busy':                           # somebody works on in the folder of the chat and commits in just this moment
    print('commit there:', run('commit', '--allow-empty', '-m', 'work that goes on').returncode)
what = run('rev-parse', 'HEAD~1').stdout.strip() if how == 'other' else 'HEAD'     # the tool sends something else than we think
if how == 'late' and branch == 'freebuff-base' and not os.path.exists(os.environ['BOX'] + '/late'):     # another chat lands between the two pushes
    open(os.environ['BOX'] + '/late', 'w').close()
    subprocess.run([sys.executable, os.environ['BOX'] + '/another.py'], check=True)
print(run('push', os.environ['GITHUB'], f'{what}:refs/heads/{branch}').stderr)
'''
ANOTHER = '''import os, subprocess
f = os.environ['BOX'] + '/another'
def git(*c): subprocess.run(['git', '-C', f, '-c', 'user.name=Other', '-c', 'user.email=other@localhost', *c], check=True, capture_output=True)
git('fetch', 'origin'); git('reset', '--hard', 'origin/freebuff-base')
open(f + '/other.txt', 'a').write('x'); git('add', '-A'); git('commit', '-m', 'Agon v0.0.9: other work'); git('push', 'origin', 'HEAD:refs/heads/freebuff-base')
'''
TESTS = '''import os, subprocess, sys
box = os.environ['BOX']
subprocess.run(['git', 'rev-parse', 'HEAD'], stdout=open(box + '/tested', 'a'), check=True)      # what was tested
if os.environ.get('MEANWHILE') and not os.path.exists(box + '/once'):
    open(box + '/once', 'w').close()
    sys.exit(subprocess.run(os.environ['MEANWHILE'], shell=True, stdout=subprocess.DEVNULL).returncode)
'''
BUILD = '''import re
from pathlib import Path
v = Path('version.txt'); a, b, c = v.read_text().strip().split('.'); new = f'{a}.{b}.{int(c) + 1}'
Path(f'Agon-v{a}.{b}.{c}.apk').unlink(missing_ok=True); Path(f'Agon-v{new}.apk').write_text('made ' + new); v.write_text(new + chr(10))
r = Path('README.md'); r.write_text(re.sub('Agon-v[0-9.]+[.]apk', f'Agon-v{new}.apk', r.read_text()))
'''


class Place:
    """A GitHub with a base, a chat with its folder, and a second folder for landings."""

    def __init__(self, box, where):
        self.box, self.github, self.chat = box, box / 'github.git', box / 'chats/me'
        self.env = dict(os.environ, HOME=str(box / 'homes/me'), PATH=f'{box / "bin"}:{os.environ["PATH"]}', CHAT=str(self.chat), GITHUB=str(self.github), BOX=str(box),
                        GIT_CONFIG_GLOBAL='/dev/null', PYTHONDONTWRITEBYTECODE='1')
        for x in ('AGON_HEAVY', 'GIT_DIR', 'GIT_WORK_TREE', 'HOW', 'MEANWHILE'):
            self.env.pop(x, None)
        for folder in ('homes/me', 'bin', 'chats'):
            (box / folder).mkdir(parents=True)
        self.git(box, 'init', '-q', '--bare', '-b', 'freebuff-base', str(self.github))
        self.git(box, 'init', '-q', '-b', 'freebuff/me', str(self.chat))
        text = re.sub(r"^GITHUB = .*$", f"GITHUB = '{self.github}'", LAND, flags=re.M)
        text = re.sub(r"^CHATS = Path\(.*?\)", f"CHATS = Path('{box / 'chats'}')", text, flags=re.M)
        for name, content in {'scripts/land.py': text, 'scripts/test.py': TESTS, 'scripts/build_android.py': BUILD, 'tools/screenshot.py': '', 'version.txt': '0.0.1\n', 'game.txt': 'game\n',
                              'README.md': 'Take Agon-v0.0.1.apk\n', 'Agon-v0.0.1.apk': 'made 0.0.1', '.gitignore': '/build/\n',
                              'scripts/fetch_toolchain.py': 'import contextlib\n@contextlib.contextmanager\ndef heavy(): yield\n'}.items():
            (self.chat / name).parent.mkdir(exist_ok=True)
            (self.chat / name).write_text(content)
        self.commit(self.chat, 'the base')
        self.git(self.chat, 'push', '-q', str(self.github), 'HEAD:refs/heads/freebuff-base')
        self.git(box, 'clone', '-q', str(self.github), str(box / 'another'))
        (box / 'another.py').write_text(ANOTHER)
        (box / 'bin/freebuff').write_text(FREEBUFF)
        (box / 'bin/freebuff').chmod(0o755)
        # The work to land. In a second folder: and the chat goes on in its own, with commits that nobody has tested, on top of the newest base.
        self.folder = {'own': self.chat, 'second': self.chat / 'build/land', 'outside': box / 'elsewhere', 'clone': box / 'copy'}[where]
        if where == 'clone':
            self.git(box, 'clone', '-q', str(self.github), str(self.folder))
            self.git(self.folder, 'switch', '-q', '-c', 'freebuff/me-land')
        elif where != 'own':
            self.git(self.chat, 'worktree', 'add', '-q', '-b', 'freebuff/me-land', str(self.folder))
        (self.folder / 'game.txt').write_text('better game\n')
        self.commit(self.folder, 'WS0: better')
        if where != 'own':
            (self.chat / 'game.txt').write_text('half done\n')
            self.commit(self.chat, 'not tested')
            (self.chat / 'open.txt').write_text('not even committed\n')
        self.before = self.state()

    def git(self, folder, *args, good=True):
        run = subprocess.run(['git', '-C', str(folder), *WHO, *args], capture_output=True, text=True, env=self.env)
        assert not good or run.returncode == 0, f'git {args}: {run.stderr}'
        return run.stdout.strip()

    def commit(self, folder, text):
        self.git(folder, 'add', '-A')
        self.git(folder, 'commit', '-q', '-m', text)

    def base(self):
        return self.git(self.github, 'rev-parse', 'refs/heads/freebuff-base')

    def state(self):                                         # the folder of the chat: branch, commit, files
        return self.git(self.chat, 'symbolic-ref', 'HEAD', good=False), self.git(self.chat, 'rev-parse', 'HEAD'), self.git(self.chat, 'status', '--porcelain')

    def land(self, **env):
        run = subprocess.run([sys.executable, 'scripts/land.py'], cwd=self.folder, env=dict(self.env, **env), capture_output=True, text=True, timeout=60)
        self.said = run.stdout + run.stderr
        self.tested = (self.box / 'tested').read_text().split() if (self.box / 'tested').exists() else []
        return run.returncode

    def is_right(self):
        """The base is one commit after the last one that was tested, and only files of the build are different in it."""
        base = self.base()
        assert self.git(self.github, 'rev-parse', f'{base}^') == self.tested[-1], 'the base is not the commit that was tested'
        files = set(self.git(self.github, 'diff', '--name-only', '--no-renames', f'{base}^', base).split('\n'))
        version = self.git(self.github, 'show', f'{base}:version.txt')
        assert f'Agon-v{version}.apk' in files and all(re.fullmatch(r'Agon-v[\d.]+\.apk|version\.txt|README\.md', f) for f in files), f'files of the last commit: {files}'
        assert self.git(self.github, 'show', f'{base}:game.txt') == 'better game', 'the base has another game'
        title = self.git(self.github, 'log', '-1', '--format=%s', base)
        assert title == f'Agon v{version}: WS0: better', title

    def chat_is_as_before(self):
        assert self.state() == self.before, f'the folder of the chat was changed: {self.before} is {self.state()}'
        assert not [x for x in Path(self.git(self.chat, 'rev-parse', '--absolute-git-dir')).glob('HEAD.l*')], 'a lock stayed behind'


def lands(where, **env):
    def case(box):
        p = Place(box, where)
        assert p.land(**env) == 0, p.said
        p.is_right()
        if where != 'own':
            p.chat_is_as_before()
        return p
    return case


def stops(where, words, **env):
    def case(box):
        p = Place(box, where)
        old = p.base()
        assert p.land(**env) != 0, f'it landed:\n{p.said}'
        assert p.base() == old, 'the base was moved'
        assert words in p.said, p.said
        if where != 'own':
            p.chat_is_as_before()
        return p
    return case


def faster(box, how):
    p = lands('second', **how)(box)
    assert len(p.tested) == 2, f'tested {len(p.tested)} times, not twice'
    assert p.git(p.github, 'show', f'{p.base()}:other.txt'), 'the work of the other chat is gone'


def busy(box):
    p = lands('second', HOW='busy')(box)
    p.git(p.chat, 'commit', '--allow-empty', '-m', 'the same a moment later')          # now it can


EDIT, COMMIT = 'echo late >> game.txt', 'echo late >> game.txt; git -c user.name=T -c user.email=t@localhost commit -qam late'
CASES = {
    'from the folder of the chat': lands('own'),
    'from a second folder, untested work in the first': lands('second'),
    'from a folder somewhere else': lands('outside'),
    'from a clone': lands('clone'),
    'an edit while the tests run': stops('own', 'game.txt', MEANWHILE=EDIT),
    'a new file while the tests run': stops('second', 'new.txt', MEANWHILE='echo late > new.txt'),
    'a README with other words while the tests run': stops('second', 'README.md', MEANWHILE='echo late >> README.md'),
    'a commit while the tests run': stops('own', 'the newest commit is', MEANWHILE=COMMIT),
    'the tests fail': stops('second', 'tests: failed', MEANWHILE='false'),
    'a test has tested nothing (exit code 3)': stops('second', 'tests: failed', MEANWHILE='exit 3'),
    'somebody commits in the chat during the push': busy,
    'freebuff sends another commit than we think': stops('second', 'The base was not touched', HOW='other'),
    'another chat lands while the tests run': lambda box: faster(box, {'MEANWHILE': f'{sys.executable} "$BOX/another.py"'}),
    'another chat lands between the two pushes': lambda box: faster(box, {'HOW': 'late'}),
}

if __name__ == '__main__':
    bad = 0
    for name, case in CASES.items():
        box = Path(tempfile.mkdtemp(prefix='agon-land-'))
        try:
            case(box)
            print(f'right   {name}')
        except (AssertionError, subprocess.TimeoutExpired) as problem:
            bad += 1
            print(f'WRONG   {name}: ' + str(problem).replace('\n', '\n          '))
        finally:
            shutil.rmtree(box)
    print(f'{len(CASES) - bad} of {len(CASES)} right')
    sys.exit(1 if bad else 0)
