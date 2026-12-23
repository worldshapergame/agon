#!/usr/bin/env python3
"""Works out the measured tables of the truth renderer and writes them to tables.goose, beside this file.

    python3 tests/render/truth/tables.py [--cache <folder>]

Needs numpy, scipy and pyyaml. Downloads are kept in the cache folder. Only the numbers worked out here are part of the
repository, not the files they come from:

    CIE 1931 colour matching functions, D65    cie.co.at, CC BY-SA 4.0 (used by tests only, never by the game)
    Sun outside the air                        TSIS-1 HSRS, Coddington et al. 2021, LASP, free to use
    Ozone                                      Serdyuchenko et al. 2014, IUP Bremen, free to use with this citation
    Air                                        Bodhaine et al. 1999, by formula, refraction by Peck and Reeder 1972
    Clear water, what it takes                 Pope and Fry 1997
    Metals, glasses, refraction of water       refractiveindex.info, CC0
"""
import sys
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy as np
import yaml
from scipy.interpolate import PchipInterpolator

HERE = Path(__file__).resolve().parent
CACHE = Path(sys.argv[sys.argv.index("--cache") + 1] if "--cache" in sys.argv else "/tmp/agon_truth_data")
NM = np.arange(380, 731, 5.0)
CIE = "https://files.cie.co.at/Publications-datasets/"
INDEX = "https://raw.githubusercontent.com/polyanskiy/refractiveindex.info-database/main/database/data/"
SOURCES = {
    "cie.csv": CIE + "CIE_xyz_1931_2deg.csv",
    "d65.csv": CIE + "CIE_std_illum_D65.csv",
    "sun.csv": "https://lasp.colorado.edu/lisird/latis/dap/tsis1_hsrs_p1nm.csv?wavelength,irradiance&wavelength%3E=350&wavelength%3C=850",
    "ozone.dat": "https://www.iup.uni-bremen.de/gruppen/molspec/downloads/serdyuchenkogorshelev5digits.dat",
    "water.txt": "https://omlc.org/spectra/water/data/pope97.txt",
}
METALS = {"SILVER": "main/Ag/nk/Johnson", "GOLD": "main/Au/nk/Johnson", "COPPER": "main/Cu/nk/Johnson", "ALUMINIUM": "main/Al/nk/Rakic",
          "IRON": "main/Fe/nk/Johnson", "TITANIUM": "main/Ti/nk/Johnson", "CHROMIUM": "main/Cr/nk/Johnson", "TUNGSTEN": "main/W/nk/Werner"}
CLEAR = {"WATER": "main/H2O/nk/Daimon-20.0C", "SILICA": "main/SiO2/nk/Malitson", "CROWN": "specs/schott/optical/N-BK7",
         "FLINT": "specs/schott/optical/N-SF11", "DIAMOND": "main/C/nk/Peter", "SAPPHIRE": "main/Al2O3/nk/Malitson-o"}
SOURCES |= {f"{name}.yml": f"{INDEX}{path}.yml" for name, path in (METALS | CLEAR).items()}


def fetch(name):
    path = CACHE / name
    if not path.exists():
        with urllib.request.urlopen(urllib.request.Request(SOURCES[name], headers={"User-Agent": "curl"}), timeout=50) as f:
            path.write_bytes(f.read())
    return name


def mean_around(nm, values, width=5.0):
    """The mean over `width` nanometres around each of NM."""
    total = np.concatenate([[0], np.cumsum(0.5 * (values[1:] + values[:-1]) * np.diff(nm))])
    return (np.interp(NM + width / 2, nm, total) - np.interp(NM - width / 2, nm, total)) / width


def refraction(name):
    """n at NM by the database's formula, and k where it is measured (else 0)."""
    n, k, um = None, np.zeros(len(NM)), NM / 1000
    for part in yaml.safe_load((CACHE / f"{name}.yml").read_text())["DATA"]:
        if part["type"].startswith("formula"):
            c = [float(x) for x in part["coefficients"].split()]
            square = 1 + c[0]
            for a, b in zip(c[1::2], c[2::2]):
                square = square + a * um**2 / (um**2 - (b**2 if part["type"] == "formula 1" else b))
            n = np.sqrt(square)
        else:
            rows = np.array([[float(x) for x in line.split()] for line in part["data"].strip().split("\n")])
            if part["type"] == "tabulated nk":
                n = PchipInterpolator(rows[:, 0], rows[:, 1])(um)
            k = PchipInterpolator(rows[:, 0], rows[:, -1])(um)
    return n, k


def air():
    """What one molecule of air scatters, in square centimetres, by wavelength."""
    um = NM / 1000
    wave = 1 / um**2
    n = 1 + 1e-8 * (8060.51 + 2480990 / (132.274 - wave) + 17455.7 / (39.32957 - wave))
    king = (78.084 * (1.034 + 3.17e-4 * wave) + 20.946 * (1.096 + 1.385e-3 * wave + 1.448e-4 * wave**2) + 0.934 + 0.042 * 1.15) / 100.006
    cm = um * 1e-4
    return 24 * np.pi**3 * (n**2 - 1) ** 2 / (cm**4 * 2.546899e19**2 * (n**2 + 2) ** 2) * king


def main():
    CACHE.mkdir(parents=True, exist_ok=True)
    with ThreadPoolExecutor(8) as pool:
        list(pool.map(fetch, SOURCES))
    cie = np.loadtxt(CACHE / "cie.csv", delimiter=",")
    d65 = np.loadtxt(CACHE / "d65.csv", delimiter=",")
    sun = np.loadtxt(CACHE / "sun.csv", delimiter=",", skiprows=1)
    ozone = np.loadtxt(CACHE / "ozone.dat", skiprows=45)
    water = np.loadtxt(CACHE / "water.txt", skiprows=6, encoding="latin-1")
    tables = {"CIE_X": np.interp(NM, cie[:, 0], cie[:, 1]), "CIE_Y": np.interp(NM, cie[:, 0], cie[:, 2]), "CIE_Z": np.interp(NM, cie[:, 0], cie[:, 3]),
              "D65": np.interp(NM, d65[:, 0], d65[:, 1]) / 100, "SUN": mean_around(sun[:, 0], sun[:, 1]),
              # (per molecule, and 223 K is what it is like where most of the ozone is)
              "AIR": air(), "OZONE": mean_around(ozone[:, 0], ozone[:, 8])}
    for name in METALS:
        tables[f"{name}_N"], tables[f"{name}_K"] = refraction(name)
    for name in CLEAR:
        n, k = refraction(name)
        tables[f"{name}_N"] = n
        # (what a metre takes: 4 pi k / wavelength. Pope and Fry end at 727.5 nm)
        tables[f"{name}_TAKES"] = np.interp(NM, water[:, 0], water[:, 1]) * 100 if name == "WATER" else 4 * np.pi * np.maximum(k, 0) / (NM * 1e-9)

    lines = ["// Written by tables.py, which names where each table comes from. One value every 5 nm from 380 to 730.", "",
             "namespace tables;", "", "let COUNT = 71;", "let FIRST = 380.0;", "let STEP = 5.0;", ""]
    for name, values in tables.items():
        assert len(values) == 71 and np.all(np.isfinite(values)) and np.all(values >= 0), name
        numbers = [f"{v:.7g}" for v in values]
        numbers = [t if any(c in t for c in ".e") else t + ".0" for t in numbers]
        rows = [", ".join(numbers[i:i + 12]) for i in range(0, 71, 12)]
        lines += [f"const {name}: f64[COUNT] = [", *(f"    {row}," for row in rows[:-1]), f"    {rows[-1]}", "];"]
    (HERE / "tables.goose").write_text("\n".join(lines) + "\n")

    lux = 683 * np.sum(sun[:-1, 1] * np.interp(sun[:-1, 0], cie[:, 0], cie[:, 2]) * np.diff(sun[:, 0]))
    coarse = 683 * 5 * np.sum(tables["SUN"] * tables["CIE_Y"])
    at = lambda table, nm: np.interp(nm, NM, tables[table])
    print(f"sun outside the air      {lux:.0f} lux (from the 5 nm table {coarse:.0f})")
    print(f"air straight up, 550 nm  {at('AIR', 550) * 2.1478e25:.4f} optical depth (Bodhaine et al.: 0.0970)")
    print(f"ozone at 602 nm          {at('OZONE', 602):.3e} cm2 (measured peak about 5.1e-21)")
    print(f"crown glass n(d)         {at('CROWN_N', 587.6):.5f} (Schott: 1.51680), F-C {at('CROWN_N', 486.1) - at('CROWN_N', 656.3):.6f} (0.008054)")
    print(f"flint glass n(d)         {at('FLINT_N', 587.6):.5f} (Schott: 1.78472)")
    print(f"water n(589)             {at('WATER_N', 589):.4f} (1.3330)")
    for m in ("GOLD", "COPPER", "SILVER"):
        f = lambda nm: ((at(m + "_N", nm) - 1) ** 2 + at(m + "_K", nm) ** 2) / ((at(m + "_N", nm) + 1) ** 2 + at(m + "_K", nm) ** 2)
        print(f"{m.lower():8s} gives back      {f(450):.3f} at 450 nm, {f(550):.3f} at 550, {f(650):.3f} at 650")


main()
