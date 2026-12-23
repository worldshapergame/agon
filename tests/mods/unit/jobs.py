"""Folders with mods for agonc, as src/mods/ makes them in the game."""
import json
import re
import shutil
from pathlib import Path


def loads(text):
    """JSON with // comments and commas at the end."""
    out, i = [], 0
    while i < len(text):
        if text[i] == '"':
            j = i + 1
            while text[j] != '"':
                j += 2 if text[j] == '\\' else 1
            out.append(text[i:j + 1])
            i = j + 1
        elif text.startswith('//', i):
            i = text.find('\n', i) if '\n' in text[i:] else len(text)
        else:
            out.append(text[i])
            i += 1
    return json.loads(re.sub(r',(\s*[}\]])', r'\1', ''.join(out)))


def read(folder):
    """A mod from the disk: {file: text}."""
    return {f.relative_to(folder).as_posix(): f.read_text() for f in sorted(Path(folder).rglob('*')) if f.suffix in ('.goose', '.json')}


def make(folder, mods):
    """mods: {id: {file: text}} in load order. Writes job.txt and the code."""
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    lines = []
    for number, (name, files) in enumerate(mods.items()):
        about = loads(files.get('mod.json', '{}'))
        lines.append(f'mod {name}')
        for file, text in files.items():
            if file.endswith('.goose') and not file.startswith('patch/'):
                lines.append(f'file {file}')
                (folder / str(number) / file).parent.mkdir(parents=True, exist_ok=True)
                (folder / str(number) / file).write_text(text)
        lines += [f'setting {s}' for s in about.get('settings', {})] + [f'opens {o}' for o in about.get('opens', [])]
        lines += [f'needs {other.split(".", 1)[1]} {other}' for other in about.get('needs', {}) if other in mods]
    (folder / 'job.txt').write_text('\n'.join(lines) + '\n')
    return folder
