#!/usr/bin/env python3
"""Code mods for real (WS2, plan: docs/plans/ws2-data-layer-and-on-device-compile.md §3): agonc makes one C text of all mods, libagonmod turns it
into machine code in memory, and native/mod/mod.c lets the mods and a stand-in for the engine (unit/engine.goose) take turns.

  unit_test.py              on this PC; scripts/test.py runs it so
  unit_test.py android      all of it as arm64 Android code in an emulated processor. QEMU=<path of qemu-aarch64-static>, or in the search path
  unit_test.py windows      all of it as Windows code in Wine
  unit_test.py --time       also measures
"""
import concurrent.futures
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path[:0] = [str(ROOT / 'scripts'), str(ROOT / 'native/mod'), str(HERE / 'unit')]
import build
import fetch_toolchain
import jobs
import mods
import steps

OUT = steps.BUILD / 'mod/test'
EXAMPLES = ('philipi.fireworks', 'philipi.geyser', 'philipi.guard', 'philipi.honey', 'philipi.pond', 'philipi.thermometer')
P, V = '1.5,-2.25,1000000.125', '0.5,-0.25,8.0'                    # the place and the direction in mods.ALL
ALL_WORLD = f'''log material 3
value 3 viscosity
log value 0.25
look {P}
log cell agon::Cell {{ agon::Material {{ 3 }}, 295.4, 1.5, 0.5, 101325.0, true, agon::Dir {{ 0.1, 0.2, 0.3 }} }}
surface {P}
log surface -0.75
ray {P} {V} 50.0
log hit agon::Hit {{ agon::Pos {{ 11.0, 12.0, 13.0 }}, agon::Dir {{ 0.0, 1.0, 0.0 }}, 4.5, agon::Material {{ 17 }} }}
rule gravity
log rule 9.81
log setting 0.05
log player agon::Player {{ 1, "Ana", agon::Pos {{ 0.0, 0.0, 0.0 }}, agon::Dir {{ 0.0, 0.0, 1.0 }}, true }}
log player agon::Player {{ 2, "Ana", agon::Pos {{ 1.0, 0.0, 0.0 }}, agon::Dir {{ 0.0, 0.0, 1.0 }}, false }}
parts of lamp
log part agon::Part {{ 500, "lamp", agon::Pos {{ 1.0, 2.0, 3.0 }}, agon::Dir {{ 1.0, 0.0, 0.0 }} }}
pour {P} 0.6 3 368.0 {V}
take {P} 0.7
turn {P} 0.8 21
heat {P} 0.9 -40.0
charge {P} 1.1 230.0
push {P} 1.2 {V}
set_value 3 viscosity 0.01
set_rule gravity 1.62
build ball 2.5 at {P} 21
build block 1.0,2.0,3.0 round 0.125 at {P} 3
carve tube 0.25 4.0 at {P}
carve ring 3.5 0.5 at {P}
remove 4294967301
start heat 1.5 50.0 at {P}
start wind 2.0 {V} at {P}
start pull 2.5 9.0 at {P}
start spring 0.3 3 0.5 290.0 at {P}
start drain 0.4 0.75 at {P}
stop 8589934599
place lamp {P} 0.0,1.0,0.0
place battery {P} {V}
log volts 9.5
set_volts 8589934600 power 12.0
knob 8589934600 rate
log knob 0.125
set_knob 8589934600 rate 0.375
wire 8589934600 plus 8589934600 power
remove 8589934600
put house {P} 45.0
remove 17179869193
pause true
tell -1 one 2 three
move_player 2 {P}
note 1 boom 0.5 {P} text
log random 3.0
save_point before
go_back before
log back true
sound glug {P} 0.8'''
ALL_SCREEN = '''card Card
label a 1 b
button Press
log pressed
toggle Switch true
log on false
slider Size 0.5 0.25 0.75
log size 0.75
card ends
log rows 4
line 10.0,1.0,20.0 11.0,3.0,19.0 16746496
ring 10.0,1.0,20.0 0.0,1.0,0.0 0.5 2164230144
text_at 11.0,3.0,19.0 here
light 11.0,3.0,19.0 16777215 1500.0
play click 10.0,1.0,20.0 0.9
send go 7.0 11.0,3.0,19.0 now'''


# ── the programs ────────────────────────────────────────────────────────────────────────

def compilers(system):
    """agonc, and the stand-in for the engine with mod.c, both for `system`."""
    stage, box = OUT / 'engine', OUT / system
    for name in ('core', 'host', 'data'):
        for file in sorted((ROOT / 'src' / name).glob('*.goose')):
            steps.write(stage / name / file.name, file.read_bytes())
    steps.write(stage / 'shapes.goose', (ROOT / 'src/mods/shapes.goose').read_bytes())
    steps.write(stage / 'engine.goose', (HERE / 'unit/engine.goose').read_bytes())
    game, header = OUT / 'build/gen/game.c', OUT / 'build/gen/game.h'
    command = [fetch_toolchain.goose(), '--standalone', '--stack-reserve', '16M', '--color', 'never', '--header', header, '-o', game, stage / 'engine.goose']
    inputs = sorted(stage.rglob('*.goose'))
    if not steps.fresh(game, inputs, command) or not header.exists():
        game.parent.mkdir(parents=True, exist_ok=True)
        steps.run(command, 'compiling the stand-in for the engine')
        steps.made(game, inputs, command)
    for name in ('abi.h', 'mod/mod.c', 'mod/mod.h', 'mod/unit.h', 'mod/api.inc'):         # mod.c takes game.h from the build folder above native/
        steps.write(OUT / 'native' / name, (ROOT / 'native' / name).read_bytes())
    for name in ('main.c', 'sdl.c'):
        steps.write(OUT / 'native/test' / name, (HERE / 'unit' / name).read_bytes())
    steps.write(OUT / 'native/small/SDL3/SDL.h', (HERE / 'unit/sdl.h').read_bytes())
    c, _ = build.compilers(system)
    c = [*c, '-std=gnu11', '-O1', '-ffunction-sections', '-fdata-sections', '-DAGON_MODS', '-D_GNU_SOURCE']
    sources = [OUT / 'native/mod/mod.c', OUT / 'native/test/main.c', game, ROOT / 'native/platform/squeeze.c', *sorted((ROOT / 'native/third').glob('mono*.c')), ROOT / 'native/third/miniz.c']
    agonc = None if system in ('android', 'emulator') else build.alone(system)
    if system == 'linux':
        objects = [compiled([*c, '-I', fetch_toolchain.path('sdl') / 'include'], f, box) for f in sources]
        shutil.copyfile(build.library('linux'), box / 'libagonmod.so')
        steps.write(box / 'libSDL3.so.0', (fetch_toolchain.path('sdl-linux') / 'lib/libSDL3.so.0').read_bytes())
        steps.write(box / 'libiconv.so.2', (steps.BUILD / 'linux-libraries/libiconv.so.2').read_bytes())
        more = [box / 'libSDL3.so.0', box / 'libiconv.so.2', '-lm', '-lpthread', '-ldl', '-Wl,-rpath,$ORIGIN']
    else:
        objects = [compiled([*c, '-I', OUT / 'native/small'], f, box) for f in [*sources, OUT / 'native/test/sdl.c']]
        library, more = build.library(system), ['-static', '-Wl,--gc-sections', '-lm']
        if system == 'windows':
            shutil.copyfile(library, box / library.name)
        else:                                                     # everything in one static program, also agonc
            more += ['-Wl,-z,max-page-size=16384', '-ldl']
            objects += [library.parent / 'unit.o', library.parent / 'libtcc.o']
            agonc = build.alone(system, box, more)
    return agonc, linked(box / ('engine.exe' if system == 'windows' else 'engine'), objects, c, more)


def linked(target, objects, command, more):
    link = [*command, '-o', target, *objects, *more]
    if not steps.fresh(target, objects, link):
        steps.run(link, f'linking {target.name}')
        steps.made(target, objects, link)
    return target


def compiled(command, source, box):
    target = box / f'{Path(source).stem}.o'
    steps.compile_one(source, target, command)
    return target


class Runner:
    def __init__(self, system, box=None):
        self.agonc, self.engine = compilers(system)
        self.box = box or OUT / f'run-{system}'
        shutil.rmtree(self.box, ignore_errors=True)
        self.before, self.env = [], None
        if system == 'android':
            self.before = [os.environ.get('QEMU') or shutil.which('qemu-aarch64-static') or sys.exit('set QEMU to the path of qemu-aarch64-static')]
        if system == 'windows':
            self.before = [fetch_toolchain.path('wine') / 'bin/wine']
            self.env = {**os.environ, 'WINEPREFIX': str(OUT / 'wine'), 'WINEDEBUG': '-all', 'WINEDLLOVERRIDES': 'mscoree,mshtml='}

    def unit(self, name, wanted):
        """agonc for these mods. Returns (exit code, what it said, the C text)."""
        folder = jobs.make(self.box / name, wanted)
        done = subprocess.run([*self.before, self.agonc, 'code', folder], capture_output=True, text=True, timeout=100, env=self.env)
        c = folder / 'unit.c'
        return done.returncode, done.stdout + (done.stderr if self.env is None else ''), c if c.exists() else None      # Wine talks about its fonts

    def play(self, name, script, *before):
        """The engine with a script. Returns the lines it printed."""
        file = self.box / f'{name}.txt'
        file.write_text(script)
        done = subprocess.run([*self.before, *before, self.engine, file], capture_output=True, text=True, timeout=100, env=self.env)
        assert done.returncode == 0, f'{name}: the engine ended with {done.returncode}\n{done.stdout[-3000:]}\n{done.stderr[-3000:]}'
        return done.stdout.splitlines()


# ── the checks ──────────────────────────────────────────────────────────────────────────

def expect(lines, *wanted):
    """Every wanted line is there, in this order."""
    at = 0
    for want in wanted:
        try:
            at = lines.index(want, at) + 1
        except ValueError:
            raise AssertionError(f'this line is missing, or in the wrong place:\n  {want}\nin:\n  ' + '\n  '.join(lines))


def examples(r):
    """The six example mods as they lie in mods/examples/."""
    code, said, c = r.unit('examples', {n: jobs.read(ROOT / 'mods/examples' / n) for n in EXAMPLES})
    assert (code, said) == (0, ''), said
    lines = r.play('examples', f'unit {c}\nattach\nfire\nmessage philipi.honey pour_jar\naction 5\naction 50\n' + 'frame\n' * 10 + 'part philipi.fireworks\n' + 'frame\n' * 49 + 'part philipi.fireworks\nframe\ndetach\n')
    expect(lines, 'attached', 'philipi.pond log fish: fish', 'philipi.pond log fish: eel', 'philipi.guard tell 7 This place is protected.',
           'action: false x=5.0 radius=0.5 doing=Doing.Pour tool=ice_brush', 'action: true x=50.0 radius=0.5 doing=Doing.Pour tool=ice_brush')
    expect(lines, 'philipi.fireworks pour 1.0,2.5,3.0 0.1 40 1400.0 0.0,6.0,0.0', 'philipi.fireworks sound fire_crackle 1.0,2.0,3.0 1.0', 'philipi.fireworks heat 4.0,5.0,6.0 0.3 200.0')
    assert sum(line.startswith('philipi.fireworks heat') for line in lines) == 1, 'the rocket must pulse only in tick 60'
    expect(lines, 'philipi.honey pour 7.0,9.0,9.0 0.15 21 293.0 0.0,0.0,0.0')
    expect(lines, 'philipi.honey toggle Honey panel false', 'philipi.honey card Honey', 'philipi.honey button Pour a jar here', 'philipi.honey send pour_jar 0.0 10.0,1.0,20.0 ', 'philipi.honey card ends')
    expect(lines, 'philipi.geyser label Eruptions: 0', 'philipi.thermometer label 22 °C')
    return 'six example mods from the guide'


def geyser(r):
    """The geyser erupts, tells everyone, and the counter on the screen follows."""
    code, said, c = r.unit('geyser', {'philipi.geyser': jobs.read(ROOT / 'mods/examples/philipi.geyser')})
    assert code == 0, said
    lines = r.play('geyser', f'unit {c}\nattach\n' + 'frame\n' * 310)       # the first eruption is after 5 seconds
    expect(lines, 'philipi.geyser label Eruptions: 0', 'philipi.geyser pour 12.0,0.5,-8.0 0.6 3 368.0 0.0,14.0,0.0', 'philipi.geyser tell 1 The geyser erupts!', 'philipi.geyser tell 2 The geyser erupts!',
           'shared of philipi.geyser changed', 'philipi.geyser label Eruptions: 1', 'philipi.geyser label Eruptions: 2')
    return 'the geyser over 310 ticks'


def everything(r):
    """All 52 functions of the API, with the exact values on both sides."""
    code, said, c = r.unit('all', {'test.all': mods.ALL})
    assert (code, said) == (0, ''), said
    lines = r.play('all', f'unit {c}\nattach\nkey j\nkey k\ntool test.all\nnote test.all boom\nframe\n')
    text = '\n'.join(lines)
    for part in (ALL_WORLD, ALL_SCREEN):
        want = '\n'.join(f'test.all {line}' for line in part.splitlines())
        if want not in text:
            expect(lines, want.splitlines()[0])
            for a, b in zip(want.splitlines(), text[text.index(want.splitlines()[0]):].splitlines()):
                assert a == b, f'wanted {a}\ngot    {b}'
            raise AssertionError('lines are missing')
    expect(lines, 'test.all log key j', 'input used: true', 'test.all log key k', 'input used: false')
    expect(lines, 'camera: 75.0 y=2.7', 'test.all log tool agon::Stroke { "honey_brush", StrokeStep.Move, agon::Pos { 1.0, 1.0, 1.0 }, agon::Dir { 0.0, 1.0, 0.0 }, 0.3, 0.6 }',
           'test.all log note agon::Message { 3, "boom", 1.5, agon::Pos { 7.0, 8.0, 9.0 }, "hello" }')
    api = set(re.findall(r'API\((mx_\w+)\)', (ROOT / 'native/mod/api.inc').read_text()))
    assert len(api) == 52, api
    return 'all 52 functions with exact values'


def bad_ones(r):
    """Ten mods with mistakes between two good ones; then the good ones go on in a new unit, one of them with another State."""
    _, said, c = r.unit('bad', {'test.counter': mods.COUNTER, **mods.BAD, 'test.late': mods.COUNTER})
    assert said == '', said
    _, said, c2 = r.unit('good', {'test.counter': mods.COUNTER_2, 'test.late': mods.COUNTER})
    assert said == '', said
    both = 'message test.counter x\nmessage test.late x\n'
    lines = r.play('bad', f'unit {c}\nattach\nmessage bad.abort x\nframe\nframe\nframe\n{both}frame\nnote test.counter x\nnote test.late x\nframe\nunit {c2}\nwait\nframe\n{both}note test.counter x\nframe\ndetach\n')
    faults = [line for line in lines if line.startswith('FAULT')]
    wanted = {'bad.abort event 5': 'my own words (m9/world.goose:1)', 'bad.index event 1': 'index 7 out of bounds (length 3) (m1/world.goose:4)', 'bad.zero event 1': 'division by zero (m8/world.goose:1)',
              'bad.deep event 1': '', 'bad.tail event 1': 'native call stack overflow', 'bad.again event 1': 'native call stack overflow', 'bad.memory event 1': 'data stack overflow', 'bad.endless event 8': 'an endless loop', 'bad.while event 9': 'an endless loop',
              'bad.state event 1': 'assert failed (m10/world.goose:2)'}
    assert len(faults) == len(wanted), f'every bad mod must be stopped once and then left alone:\n' + '\n'.join(faults)
    for who, why in wanted.items():
        assert any(f.startswith(f'FAULT {who}: ') and why in f for f in faults), f'{who} ({why}) is missing in\n' + '\n'.join(faults)
    assert not any('never' in line for line in lines), 'a line after a mistake was still reached'
    expect(lines, 'bad.state log items 1', 'bad.state log items 2', 'bad.state log items 3')
    expect(lines, 'test.counter log ticks 3 names ["n1", "n3"] best 1.5', 'test.late log ticks 3 names ["n1", "n3"] best 1.5', 'test.counter log frames 5 shared 5', 'test.late log frames 5 shared 5',
           'attached', 'test.counter log ticks 6 names ["n1", "n3", "n5"] mood new', 'test.late log ticks 6 names ["n1", "n3", "n5"] best 1.5', 'test.counter log frames 7 shared 7',
           'test.counter log stops at 7', 'test.late log stops at 7')
    return 'nine kinds of mistakes, State through a changed struct'


def bad_start(r):
    """A mistake in the start values: the unit does not start, its author is named, and the next unit works."""
    _, said, c = r.unit('start', {'test.counter': mods.COUNTER, 'bad.start': mods.BAD_START})
    assert said == '', said
    _, _, c2 = r.unit('start2', {'test.counter': mods.COUNTER})
    lines = r.play('start', f'unit {c}\nattach\nframe\nunit {c2}\nwait\nframe\nmessage test.counter x\nframe\nnone\nwait\nframe\n')
    expect(lines, 'FAULT bad.start event -1: goose runtime error: index 5 out of bounds (length 3) (m1/world.goose:3)', 'nothing attached', 'attached', 'test.counter log ticks 1 names ["n1"] best 1.5',
           'test.counter log stops at 2', 'nothing attached')
    first = 'let FEW: i32[] = [1, 2, 3];\nfn pick(i: i32) -> i32 { return FEW[i]; }\nstruct State { n: i32 = pick(5) }\nfn on_tick(s: State&) { s.n += 1; }\n'
    _, said, c = r.unit('start3', {'bad.state': {'world.goose': first}, 'test.counter': mods.COUNTER})     # the first of two, and in its State: still the right one is told
    assert said == '', said
    expect(r.play('start3', f'unit {c}\nattach\n'), 'FAULT bad.state event -1: goose runtime error: index 5 out of bounds (length 3) (m0/world.goose:2)', 'nothing attached')
    return 'a mistake in start values, and no mods at all'


def refused(r):
    """Sources that must not run, or that need a plain sentence. The good mod beside them always runs."""
    def one(item):
        name, (files, want) = item
        code, said, c = r.unit(f'wrong/{name}', {name: files, 'test.counter': mods.COUNTER})
        assert code == 0 and want in said, f'{name} said:\n{said}\nwanted:\n{want}'
        about = c.read_text()
        assert 'mod 1 test.counter' in about, f'{name}: the good mod is missing'
        assert (f'mod 0 {name}' in about) == want.startswith('note'), f'{name}: must not be in the unit'
    with concurrent.futures.ThreadPoolExecutor(3) as pool:
        list(pool.map(one, mods.WRONG.items()))
    code, said, c = r.unit('wrong-all', {**{n: f for n, (f, _) in mods.WRONG.items()}, 'test.counter': mods.COUNTER})
    left = re.findall(r'^    "mod \d+ (\S+)\\n"$', c.read_text(), re.M)
    assert code == 0 and left == ['typo.handler', 'test.counter'], left
    code, said, c = r.unit('wrong-only', {'no.exit': mods.WRONG['no.exit'][0]})
    assert code == 1 and 'exit' in said and c is None, 'without a healthy mod there is nothing to run'
    return f'{len(mods.WRONG)} refused or explained sources'


def needing(r):
    """A mod calls another one by its short name; names that would collide do not."""
    jars = {'mod.json': '{ "settings": {} }', 'world.goose': 'import .shelf.jar;\nstruct State { filled: i32 = 0 }\nfn on_tick(s: State&) { s.filled += 1; }\n', 'shelf/jar.goose': 'fn fill(litres: f64) -> f64 { return litres * 2.0; }\nlet NAME = "jar";\n'}
    cook = {'mod.json': '{ "needs": { "a.jars-1": "^1.2" } }', 'world.goose': 'let NAME = "cook";\nfn fill() {}\nfn on_start() { fill(); agon::log(str(NAME, " ", jars_1::NAME, " ", jars_1::fill(2.5))); }\n'}
    twin = {'world.goose': 'let NAME = "twin";\nfn on_start() { agon::log(NAME); }\n'}
    broken = {**jars, 'shelf/jar.goose': 'fn fill(litres: f64) -> f64 { return "two"; }\n'}
    _, said, c = r.unit('needs', {'a.jars-1': jars, 'b.cook': cook, 'b-cook.x': twin, 'b.cook-x': twin})
    assert said == '', said
    expect(r.play('needs', f'unit {c}\nattach\nframe\n'), 'b.cook log cook jar 5.0', 'b-cook.x log twin', 'b.cook-x log twin')
    _, said, c = r.unit('needs-broken', {'a.jars-1': broken, 'b.cook': cook, 'b.cook-x': twin})
    assert 'error\t0\tshelf/jar.goose\t1\there belongs a number with a point (f64), and this is text' in said and 'error\t1\tmod.json\t0\tit needs a.jars-1, which has a mistake' in said, said
    expect(r.play('needs-broken', f'unit {c}\nattach\nframe\n'), 'attached', 'b.cook-x log twin')
    ring = {n: {'mod.json': f'{{ "needs": {{ "{other}": "*" }} }}', 'world.goose': 'fn on_tick() { nothing(); }\n'} for n, other in (('c.one', 'c.two'), ('c.two', 'c.one'))}
    code, said, _ = r.unit('needs-ring', ring)
    assert code == 1 and said.count('there is no function "nothing"') == 2, said
    return 'mods that need others, equal names'


def bad_unit(r):
    """A damaged C text from the cache is refused, and the unit before it goes on."""
    _, _, c = r.unit('damaged', {'test.counter': mods.COUNTER})
    broken = r.box / 'broken.c'
    broken.write_text(c.read_text()[:-4000])
    lines = r.play('damaged', f'unit {c}\nattach\nframe\nframe\nunit {broken}\nwait\nframe\nmessage test.counter x\nframe\n')
    assert any(line.startswith('BAD UNIT: ') for line in lines), lines
    expect(lines, 'test.counter log ticks 3 names ["n1", "n3"] best 1.5')
    return 'a damaged text'


def numbers(r):
    """What is the same on every device, and what is not (docs/MODDING.md §12). Only for a system that is not this PC."""
    pc = Runner('linux', r.box / 'pc-numbers')
    said = []
    for one in (pc, r):
        code, text, c = one.unit('numbers', {'test.numbers': mods.NUMBERS})
        assert (code, text) == (0, ''), text
        lines = one.play('numbers', f'unit {c}\nattach\nframe\n')
        said.append({line.split()[2]: line.split()[3] for line in lines if line.startswith('test.numbers log')})
    differ = sorted(k for k in said[0] if said[0][k] != said[1][k])
    assert len(said[0]) == 13 and said[0].keys() == said[1].keys(), said
    known = {'sin', 'cos', 'tan', 'atan2', 'cbrt', 'tanh'} | ({'exp', 'pow'} if r.env else set())       # Windows has its own exp and pow
    assert not set(differ) - known, f'these must be the same everywhere: {differ}'
    return f'numbers are the same as on this PC, except: {", ".join(differ) or "none"}'


def same_text(r):
    """agonc writes the same C text on every device."""
    pc = Runner('linux', r.box / 'pc-text')
    wanted = {n: jobs.read(ROOT / 'mods/examples' / n) for n in EXAMPLES} | {'test.all': mods.ALL}
    texts = [one.unit('same', wanted)[2].read_bytes() for one in (pc, r)]
    assert texts[0] == texts[1]
    return 'agonc writes the same C text as on this PC'


def in_a_row(r):
    """Many jobs in one program, as in the game: right ones, wrong ones, and all come out as if they were alone."""
    good = {n: jobs.read(ROOT / 'mods/examples' / n) for n in EXAMPLES}
    bad = {'test.bad': {'world.goose': 'fn on_tick(m: Mod&) { let x: i32 = "no"; }\n'}}
    folders = [jobs.make(r.box / f'row{i}', bad if i % 3 == 1 else good) for i in range(12)]
    done = subprocess.run([*r.before, r.agonc, 'code', *folders], capture_output=True, text=True, timeout=100, env=r.env)
    codes = [line.rsplit(' ', 1)[1] for line in done.stdout.splitlines() if ': code ' in line]
    assert len(codes) == 12 and len({c for i, c in enumerate(codes) if i % 3 != 1}) == 1 and codes[0] == '0', done.stdout[-2000:]
    texts = {(f / 'unit.c').read_bytes() for i, f in enumerate(folders) if i % 3 != 1}
    assert len(texts) == 1 and len(texts.pop()) > 1000
    return '12 jobs in one program, one after the other, every third with a mistake'


def times(r):
    """How long it takes with 20 mods."""
    many = {f'time.m{i}': mods.COUNTER for i in range(14)} | {n: jobs.read(ROOT / 'mods/examples' / n) for n in EXAMPLES}
    start = time.time()
    _, said, c = r.unit('many', many)
    middle = time.time()
    r.play('many', f'unit {c}\nattach\nframe\n')
    end = time.time()
    r.play('many2', f'unit {c}\nattach\n' + 'frame\n' * 2001)
    return f'20 mods: agonc {1000 * (middle - start):.0f} ms, start of the engine with TinyCC {1000 * (end - middle):.0f} ms, one frame with 20 mods {1000 * (time.time() - end - (end - middle)) / 2000:.3f} ms'


def main():
    system = next((s for s in ('android', 'windows') if s in sys.argv), 'linux')
    began = time.time()
    r = Runner(system)
    print(f'built in {time.time() - began:.0f} s')
    checks = [examples, geyser, everything, bad_ones, bad_start, needing, bad_unit, refused, in_a_row] + ([] if system == 'linux' else [numbers, same_text])
    failed = False
    with concurrent.futures.ThreadPoolExecutor(3) as pool:
        for check, job in [(c, pool.submit(c, r)) for c in checks]:
            try:
                print('ok     ', job.result(), flush=True)
            except (AssertionError, subprocess.TimeoutExpired, OSError, KeyError) as problem:
                failed = True
                print('FAILED ', check.__name__, problem, flush=True)
    if '--time' in sys.argv and not failed:
        print('       ', times(r))
    sys.exit(failed)


if __name__ == '__main__':
    try:
        main()
    except steps.Failed as problem:
        sys.exit(f'FAILED\n{problem}')
