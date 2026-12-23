#!/usr/bin/env python3
"""tests/session/rules (WS8): the files in mods/agon.base/rules/ and the defaults in src/session/rules.goose say the same."""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
UNITS = {'': 1, 'm/s²': 1, 'm/s': 1, 'm': 1, 'cm': 0.01, 'kg': 1, 'min': 60, 's': 1, 'deg': 1, 'K': 1}


def value(v):
    if not isinstance(v, str):
        return float(v)
    number, unit = re.fullmatch(r'(-?[\d.]+) ?(.*)', v).groups()
    return round(float(number) + 273.15, 9) if unit == '°C' else round(float(number) * UNITS[unit], 9)


def main():
    code = (ROOT / 'src/session/rules.goose').read_text(encoding='utf-8')
    body = re.search(r'^struct RuleRow \{(.*?)^\}', code, re.S | re.M).group(1)
    fields = [(f, float(v)) for f, v in re.findall(r'(\w+): f64 = ([\d.e-]+)', re.sub(r'//.*', '', body))]
    items, firsts = (re.findall(r'"(\w+)"', re.search(rf'^let {name}: .*? = \[(.*?)\];', code, re.M).group(1)) for name in ('ITEMS', 'FIRSTS'))
    in_code = {item: {} for item in items}
    item = -1
    for name, start in fields:
        if item + 1 < len(items) and name == firsts[item + 1]:
            item += 1
        in_code[items[item]][name] = start
    count = 0
    for item in items:
        text = (ROOT / f'mods/agon.base/rules/{item}.json').read_text(encoding='utf-8')
        plain = re.sub(r',(\s*[}\]])', r'\1', re.sub(r'(?m)(^|\s)//.*$', '', text))
        file = {f: value(v) for f, v in json.loads(plain)['add'][item].items()}
        assert file == in_code[item], f'{item}: {set(file.items()) ^ set(in_code[item].items())}'
        count += len(file)
    assert count == len(fields) == 43
    print(f'{count} rules in {len(items)} files, the same as in the code')


main()
