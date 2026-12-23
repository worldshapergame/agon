#!/usr/bin/env python3
"""How eight wavelengths come to stand for all of them: the numbers of src/render/sky.goose. Owner: WS6. Needs numpy and scipy.

    python3 tests/render/golden/eight.py

Sun, air and ozone are measured at every nanometre or so (tests/render/truth/tables.goose). Taken at the eight wavelengths alone, a
low sun and the sky around it get other colours than the whole spectrum gives. So the eight values are moved as little as
possible, until light straight from the sun and light that air scattered once have the right colours, from a sun straight above
to one that sets (0 to 18 times the air above). Prints how far off they are before and after, and the numbers.
"""
import re
from pathlib import Path

import numpy as np
from scipy.optimize import least_squares

TEXT = (Path(__file__).resolve().parents[1] / 'truth/tables.goose').read_text()
WAVES = np.array([417.5, 437.0, 463.5, 500.5, 542.5, 586.5, 620.0, 660.0])
# Specter's way from the eight to red, green and blue (spectral.goose), and CIE's from XYZ
TO_RGB = np.array([[0.01863, 0.04345, -0.00924, -0.29259, -0.14964, 0.60742, 0.62056, 0.16141],
                   [-0.01591, -0.04339, -0.01728, 0.26792, 0.66945, 0.19120, -0.03549, -0.01650],
                   [0.11377, 0.34914, 0.55272, 0.11049, -0.08432, -0.03156, -0.00955, -0.00069]])
FROM_XYZ = np.array([[3.2404542, -1.5371385, -0.4985314], [-0.9692660, 1.8760108, 0.0415560], [0.0556434, -0.2040259, 1.0572252]])
AIR_AMOUNTS = [0, 1, 1.5, 2, 3, 5, 8, 12, 18]                 # times what is straight above
HIGH = dict(air=8.43, haze=1.2, ozone=15.0)                   # kilometres of each, if it were as dense everywhere as where it is densest


def table(name):
    return np.array([float(x) for x in re.findall(r'[-+0-9.eE]+', re.search(r'const ' + name + r'[^=]*=\s*\[(.*?)\]', TEXT, re.S)[1])])


def number(name):
    return float(re.search(r'let ' + name + r'[^=]*=\s*([\d.]+)', TEXT)[1])


EYE, D65, SUN = np.array([table(n) for n in ('CIE_X', 'CIE_Y', 'CIE_Z')]), table('D65'), table('SUN')
nm = number('FIRST') + number('STEP') * np.arange(len(D65))
white = (D65 * EYE[1]).sum()
share = SUN / D65 * 683 * white * number('STEP') / 1000       # the sun as shares of daylight, 1,000 lux
air, ozone, haze = table('AIR') * 2.546899e24, table('OZONE') * 5.374e17, 0.05 * (nm / 550) ** -1.3          # taken by a kilometre
near = lambda v, reach: np.array([v[abs(nm - w) <= reach].mean() for w in WAVES])
sun8, air8, ozone8, haze8 = near(share, 12), near(air, 6), near(ozone, 10), 0.05 * (WAVES / 550) ** -1.3


def colours(sun, a8, o8):
    """For every amount of air: sunlight and scattered light, as red, green, blue: of the whole spectrum, and of the eight"""
    for times in AIR_AMOUNTS:
        left = share * np.exp(-times * (air * HIGH['air'] + haze * HIGH['haze'] + ozone * HIGH['ozone']))
        left8 = sun * np.exp(-times * (a8 * HIGH['air'] + haze8 * HIGH['haze'] + o8 * HIGH['ozone']))
        whole = lambda light: FROM_XYZ @ (EYE @ (light * D65)) / white
        yield times, whole(left), TO_RGB @ left8, whole(left * air), TO_RGB @ (left8 * a8)


def moved(p):
    return sun8 * np.exp(p[:8]), air8 * np.exp(p[8:16]), ozone8 * np.exp(p[16:])


def off(p):
    r = [np.concatenate([(b - f) / max(f[1], 1e-9), 0.7 * (d - s) / s[1]]) for _, f, b, s, d in colours(*moved(p))]
    return np.concatenate([*r, p[:8] * 0.05, p[8:16] * 0.1, p[16:] * 0.02])


for what, p in (('at the wavelengths alone', np.zeros(24)), ('moved', least_squares(off, np.zeros(24)).x)):
    print(f'{what}: red, green, blue beside the whole spectrum, of sunlight and of light that air scattered')
    for times, f, b, s, d in colours(*moved(p)):
        print(f'  {times:4} times the air  ', np.round(b / f, 3), np.round(d / s, 3))
for name, v, digits in zip(('SUN_ABOVE', 'AIR_TAKES', 'OZONE_TAKES'), moved(p), (2, 6, 7)):
    print(name, np.round(v, digits).tolist())
