#!/usr/bin/env python3
"""Do the documents still say what is there? Owner: WS1. Runs with every scripts/test.py.

  check_docs.py           says what is wrong, one line each; exit code 1 if anything is

- Every link leads to a file that exists, and to a heading that exists.
- Every "`ARCHITECTURE.md` §5.3" names a section that exists, in the documents and in the comments of the code.
- The version is the same everywhere: version.txt, the APK in the root, docs/STATUS.md, README.md.
- Pictures: every file in images/ has a valid name and a line in images/INDEX.md, newest first.
Imports between packages and the Goose blocks of ARCHITECTURE.md are compared with the code by scripts/contracts.py.
"""
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CODE = {'.goose', '.c', '.h', '.py', '.java', '.comp', '.vert', '.frag', '.glsl', '.xml'}
PICTURE = re.compile(r'\d{7}-\d{8}-\d{4}-[a-z0-9]+(-[a-z0-9]+)*\.png')


def documents():
    return [f for f in [ROOT / 'README.md', ROOT / 'THIRD_PARTY.md', ROOT / 'images/INDEX.md', *sorted((ROOT / 'docs').rglob('*.md'))] if f.exists()]


def sources():
    known = subprocess.run(['git', 'ls-files', '--cached', '--others', '--exclude-standard'], cwd=ROOT, capture_output=True, text=True).stdout.split('\n')
    return [ROOT / f for f in known if Path(f).suffix in CODE and (ROOT / f).exists() and not f.startswith('native/third/')]


def text_of(file):
    return file.read_text(encoding='utf-8', errors='replace')


def without_code(text):
    return re.sub(r'^```.*?^```', lambda m: '\n' * m[0].count('\n'), text, flags=re.M | re.S)


def anchor(heading):
    """The name GitHub gives a heading."""
    heading = re.sub(r'\[([^\]]*)\]\([^)]*\)', r'\1', heading.strip().lower())
    return re.sub(r'[^\w\- ]', '', heading).replace(' ', '-')


def headings(file):
    return re.findall(r'^#{1,6} (.+)$', without_code(text_of(file)), re.M)


def links(file, problems):
    for number, line in enumerate(without_code(text_of(file)).split('\n'), 1):
        for target in re.findall(r'\]\(([^)\s]+)\)', re.sub(r'`[^`]*`', '', line)):
            if re.match(r'[a-z]+:', target):
                continue                                         # the web: not our files
            path, _, name = target.partition('#')
            to = (file.parent / path).resolve() if path else file
            if not to.exists():
                problems.append(f'{file.relative_to(ROOT)}:{number}: {target} does not exist')
            elif name and to.suffix == '.md' and name not in {anchor(h) for h in headings(to)}:
                problems.append(f'{file.relative_to(ROOT)}:{number}: {target}: no such heading')


def sections(files, problems):
    numbers = {}                                                 # {'ARCHITECTURE.md': {'5', '5.3', ...}}
    for file in documents():
        if file.parent == ROOT / 'docs':
            numbers[file.name] = {m[1] for h in headings(file) if (m := re.match(r'(\d+(?:\.\d+)*)\.? ', h))}
    for file in files:
        for number, line in enumerate(text_of(file).split('\n'), 1):
            # `ARCHITECTURE.md` §5.3, docs/PLAN.md §5: also "§5.1, §11" and "§10.5 and §12" behind it
            for name, rest in re.findall(r'\b([A-Z_]+\.md)`?\)? ((?:(?:, | and | to )?(?:§|section )\d+(?:\.\d+)*)+)', line):
                for section in re.findall(r'\d+(?:\.\d+)*', rest):
                    if name in numbers and section not in numbers[name]:
                        problems.append(f'{file.relative_to(ROOT)}:{number}: {name} has no section {section}')


def version(problems):
    now = (ROOT / 'version.txt').read_text().strip()
    packages = [p.name for p in ROOT.glob('Agon-v*.apk')]
    if packages not in ([], [f'Agon-v{now}.apk']):           # none: a copy of the sources that has not built yet
        problems.append(f'version.txt says {now}, in the root lie: {", ".join(packages)}')
    for file in (ROOT / 'README.md', ROOT / 'docs/STATUS.md'):
        for other in set(re.findall(r'Agon-v(\d+\.\d+\.\d+)', text_of(file))) - {now}:
            problems.append(f'{file.relative_to(ROOT)}: speaks of version {other}, version.txt says {now}')


def pictures(problems):
    names = sorted(p.name for p in (ROOT / 'images').glob('*') if p.suffix != '.md' and p.name != '.gitkeep')
    listed = re.findall(r'^- \[`([^`]+)`\]', text_of(ROOT / 'images/INDEX.md'), re.M)
    problems += [f'images/{n}: the name does not follow ARCHITECTURE.md §9.4' for n in names if not PICTURE.fullmatch(n)]
    if listed != names:
        problems.append('images/INDEX.md does not list exactly the pictures that are there, newest first: python3 tools/screenshot.py --index')


def check():
    problems = []
    for file in documents():
        links(file, problems)
    sections(documents() + sources(), problems)
    version(problems)
    pictures(problems)
    return problems


if __name__ == '__main__':
    if sys.argv[1:]:
        sys.exit(__doc__)
    found = check()
    print('\n'.join(found) if found else 'documents: links, sections, version and pictures are right')
    sys.exit(1 if found else 0)
