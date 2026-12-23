"""tests/audio/base_test.py (WS1): mods/agon.base/sounds/base.json and the list BASE in src/audio/audio.goose say the same. The game uses
the list as long as `data` cannot read files."""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def value(text):
    number = re.fullmatch(r'(-?[\d.]+)(?: (ms|s))?', str(text))
    return round(float(number[1]) * (0.001 if number[2] == 'ms' else 1), 6) if number else text


code = (ROOT / 'src/audio/audio.goose').read_text(encoding='utf-8')
fields = set(re.findall(r'(\w+): [\w\[\]]+ = ', re.sub(r'//.*', '', re.search(r'^struct Sound \{(.*?)^\}', code, re.S | re.M)[1])))
in_code = {}
for name, body in re.findall(r'Named \{ name: "(\w+)", sound: Sound \{ (.*?), \.\. \} \}', re.search(r'^let BASE: .*? = \[\n(.*?)^\];', code, re.S | re.M)[1]):
    in_code[name] = {f: [value(x) for x in v[1:-1].split(', ')] if v[0] == '[' else value(v.split('.')[-1].lower() if v[0].isupper() else v)
                     for f, v in re.findall(r'(\w+): (\[.*?\]|[\w.]+)', body)}
text = re.sub(r'(?m)(^|\s)//.*$', '', (ROOT / 'mods/agon.base/sounds/base.json').read_text(encoding='utf-8'))
in_file = {name: {f: [value(x) for x in v] if isinstance(v, list) else value(v) for f, v in sound.items()}
           for name, sound in json.loads(re.sub(r',(\s*[}\]])', r'\1', text))['add'].items()}
assert len(in_code) >= 2 and in_code == in_file, f'code {in_code}\nfile {in_file}'
assert all(set(sound) <= fields for sound in in_file.values()), fields
print(f'{len(in_file)} sounds, the same in the file and in the code')
