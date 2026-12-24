"""tests/app/report.py (WS1): what the report of the page Check this phone must say, on every system."""
import re

TICKS = {1: '8ee655d574460a31', 2: 'b2374e0e8b5bcad4', 10: 'fb09eb4b1c18a781', 25: '82c4909b94f71d9b', 60: 'b8979f6b29710ef9', 180: 'f07efba4873ae891'}
MATTER = {'water, rubber and sand in a box': '22ca4bc3c30f0e8f', 'fire, steam and a breaking beam': 'd33beb191f8e0587', 'water across cells of three sizes': 'f9823cdd817ac093'}      # docs/status/ws4.md


def check(report):
    alone = 'exact: NO, plays alone' in report           # this graphics driver does not promise equal rounding
    assert ('\nExact numbers: ok, but not promised\n' if alone else '\nExact numbers: ok\n') in report, 'Exact numbers'
    for name in ('Order of work', 'Image formats', 'Files'):
        assert f'\n{name}: ok\n' in report, name
    assert '\nSame world: ok\n' in report and 'WRONG' not in report
    found = dict(re.findall(r'^Tick (\d+): ([0-9a-f]{16}) ok$', report, re.M))
    assert found == {str(tick): hash_ for tick, hash_ in TICKS.items()}, found
    found = dict(re.findall(r'^Matter, (.+): ([0-9a-f]{16}) ok$', report, re.M))
    assert found == MATTER and '\nSame matter: ok\n' in report, found
    found = re.search(r'^Water, fire, solids: ([\d.]+) ms', report, re.M)
    assert found and 0.01 < float(found[1]) < 1000 and 'FAULTS' not in report, 'Water, fire, solids'
    found = re.search(r'^What the chip can do in a second, in billions: exact products and sums ([\d.]+), the same without exactness ([\d.]+), .+ one place after the other ([\d.]+)$', report, re.M)
    assert found and 0.1 < float(found[1]) < 100000 and 0.1 < float(found[2]) < 100000, 'What the chip can do'
    found = re.search(r'^Sound: (.+), 0 orders lost$', report, re.M)
    assert found and (found[1] == 'no loudspeaker' or re.fullmatch(r'\w+, \d+ Hz, \d channels, \d+ samples at once, open after \d+ ms', found[1])), 'Sound'
