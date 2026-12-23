#!/usr/bin/env python3
"""The bridge between running mods and the game (WS2): the real src/mods, src/data, native/mod, agonc and libagonmod in the frame order of the
game, with doubles for the packages behind it (doubles.py). Every one of the 52 functions has to become the right command or question, every handler
has to be called with the right values, and State has to follow the world. Run it alone or through scripts/test.py mods/bridge.

  bridge_test.py --time     measures what 20 mods cost, with the C text made fast (-O2) and doubles that print nothing; it checks nothing"""
import concurrent.futures
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path[:0] = [str(ROOT / 'scripts'), str(ROOT / 'native/mod'), str(HERE), str(HERE / 'unit')]
import build
import doubles
import fetch_toolchain
import mods
import steps
import test as runner

TIME = '--time' in sys.argv
OUT = steps.BUILD / f'mod/test/bridge{"-time" if TIME else ""}'


# ── the program ─────────────────────────────────────────────────────────────────────────

def program(name='bridge', bodies=doubles.DOUBLES, out=OUT):
    """tests/mods/<name>.goose with its main loop <name>.c, the native part for mods, the compiler and the library beside it."""
    runner.contracts.check()                                       # copies src/ and tests/ into build/tree
    command, libraries, archive = runner.prepare()
    for file in sorted((runner.contracts.TREE / 'src').rglob('*.goose')):
        package = file.relative_to(runner.contracts.TREE / 'src').parts[0]
        text = file.read_text()
        if package in bodies and file.stem == package:
            text = doubles.with_doubles(package, text, TIME, bodies)
        steps.write(out / file.relative_to(runner.contracts.TREE), text)
    steps.write(out / f'tests/mods/{name}.goose', (HERE / f'{name}.goose').read_bytes())
    game = out / 'build/gen/game.c'
    game.parent.mkdir(parents=True, exist_ok=True)
    goose = [fetch_toolchain.goose(), '--standalone', '--debug', *runner.program.RESERVE, '--color', 'never', '--header', game.with_suffix('.h'), '-o', game, out / f'tests/mods/{name}.goose']
    inputs = sorted((out / 'src').rglob('*.goose')) + [out / f'tests/mods/{name}.goose']
    if not steps.fresh(game, inputs, goose):
        steps.run(goose, f'compiling the program of the {name} test')
        steps.made(game, inputs, goose)
    for part in ('abi.h', 'mod/mod.c', 'mod/mod.h', 'mod/unit.h', 'mod/api.inc'):         # mod.c takes game.h from the build folder above native/
        steps.write(out / 'native' / part, (ROOT / 'native' / part).read_bytes())
    steps.write(out / f'native/test/{name}.c', (HERE / f'{name}.c').read_bytes())
    sources = [game, out / 'native/mod/mod.c', out / f'native/test/{name}.c']
    target = out / name
    speed = '-O2' if TIME else '-O0'
    whole = [*command, '-std=gnu11', speed, '-ffp-contract=off', '-w', '-DAGON_MODS', *runner.program.headers(), '-o', target, *sources, archive, libraries / 'libSDL3.so.0', libraries / 'libiconv.so.2',
             '-lm', '-lpthread', '-ldl', f'-Wl,-rpath,{libraries}']
    inputs = [*sources, game.with_suffix('.h'), out / 'native/mod/unit.h', archive]
    if not steps.fresh(target, inputs, whole):
        steps.run(whole, f'compiling the C of the {name} test')
        steps.made(target, inputs, whole)
    if not (out / 'assets').exists():
        (out / 'assets').symlink_to(steps.BUILD / 'assets')
    shutil.copy2(build.agonc('linux'), out / 'agonc')
    shutil.copy2(build.library('linux'), out / 'libagonmod.so')
    return target


def play(name, script, folders):
    """Runs a script with these mods on an empty device. folders: {id or path: {file: text or bytes}}."""
    box = OUT / 'runs' / name
    shutil.rmtree(box, ignore_errors=True)
    (box / 'run').mkdir(parents=True)
    for folder, files in folders.items():
        for file, text in files.items():
            path = box / 'files' / (f'mods/{folder}' if '.' in folder else folder) / file
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(text if isinstance(text, bytes) else text.encode())
    (box / 'script.txt').write_text(script)
    done = subprocess.run([OUT / 'bridge', box / 'script.txt'], capture_output=True, text=True, errors='replace', timeout=100, cwd=box / 'run', env=runner.environment(box / 'files'))
    (box / 'said.txt').write_text(done.stdout + '\n--- errors\n' + done.stderr)
    assert done.returncode == 0, f'{name}: ended with {done.returncode}\n{done.stdout[-3000:]}\n{done.stderr[-3000:]}'
    assert 'BAD' not in done.stdout, f'{name}:\n{done.stdout[-3000:]}\n{done.stderr[-2000:]}'
    return done.stdout.splitlines(), done.stderr.splitlines()


# ── numbers, calculated here once more and in another way ───────────────────────────────

def near(x):
    """Rounded like the engine does it: halves away from zero."""
    return int(x + 0.5) if x >= 0 else -int(-x + 0.5)


def f32(x):
    return struct.unpack('f', struct.pack('f', x))[0]


def fine(x, y, z):
    parts = [near(v * 16 * 32768) for v in (x, y, z)]
    return f'core::FinePos {{ core::CellPos {{ {parts[0] >> 15}, {parts[1] >> 15}, {parts[2] >> 15} }}, [{parts[0] & 32767}, {parts[1] & 32767}, {parts[2] & 32767}] }}'


def level(size):
    """The finest level on which this size has at most 16 cells."""
    return next(l for l in range(-12, 41) if size * 16 / 2 ** l <= 16)


def cells(size, l):
    return near(f32(size) * 16 / 2 ** l * 65536)


def motion(speed, l):
    return '[' + ', '.join(str(near(v * 16 / 2 ** l / 360 * 2 ** 24)) for v in speed) + ']'


A = (1.5, -2.25, 1000000.125)                                      # the place and the speed in mods.ALL
V = (0.5, -0.25, 8.0)
AT = fine(*A)
STILL = 'core::Turn { [0, 0, 0, 16384] }'
AWAY = 'core::Turn { [11742, 0, -734, 11403] }'                      # upward turned to V: (z, 0, -x, 1 + y) of V with length 1, again with length 1
WORLD = 'core::PlayerId { 255 }'


def brush(kind, radius, recipe=0, heat=0, charge=0, speed=(0, 0, 0)):
    l = level(radius)
    return f'order 0 Matter {{ matter::Brush {{ BrushKind.{kind}, {AT}, {cells(radius, l)}, {l}, 65536, {recipe}, {heat}, {charge}, {motion(speed, l)} }} }}'


def shape(number, op, form, l, recipe):
    return f'order 0 AddShape {{ core::EditId {{ {number} }}, world::Edit {{ EditOp.{op}, {form}, {l}, core::PieceId {{ 0 }}, {AT}, {STILL}, 0, 65536, {recipe}, {WORLD} }} }}'


def part(number, kind, turn, knobs):
    return f'order 0 PlacePart {{ core::PartId {{ {number} }}, logic::Part {{ {kind}, core::PieceId {{ 0 }}, {AT}, {turn}, [{", ".join(map(str, knobs))}], {WORLD} }} }}'


def say(what, to, name, value, at, text):
    return f'Say {{ Talk.{what}, core::PlayerId {{ {to} }}, 0, "{name}", {value}, {at}, "{text}" }}'


ID = 2 ** 31                                                       # the numbers that session::reserve gives out in the double
ALL_WORLD = [
    'probe core::CellPos { 24, -36, 16000002 }', f'distance {AT}', f'ray_from {AT} vec3<f32> {{ 0.062347967, -0.031173984, 0.9975675 }} 50.0',
    brush('Pour', 0.6, 3, 368 * 256, speed=V), brush('Take', 0.7), brush('Turn', 0.8, 21), brush('Heat', 0.9, heat=-40 * 256), brush('Charge', 1.1, charge=230000), brush('Push', 1.2, speed=V),
    'order 0 MaterialValue { 3, 154, 0.01 }', 'order 0 Rule { 7, 1.62 }',
    shape(ID + 1, 'Add', f'Ball {{ {cells(2.5, 2)} }}', 2, 21), shape(ID + 2, 'Add', f'Block {{ [{cells(0.5, 1)}, {cells(1, 1)}, {cells(1.5, 1)}], {cells(0.125, 1)} }}', 1, 3),
    shape(ID + 3, 'Remove', f'Tube {{ {cells(0.25, 1)}, {cells(2, 1)} }}', 1, 0), shape(ID + 4, 'Remove', f'Ring {{ {cells(3.5, 2)}, {cells(0.5, 2)} }}', 2, 0),
    f'order 0 RemoveShape {{ core::EditId {{ {ID + 1} }} }}',
    # knobs of the double: rate, radius, kelvin_per_second, speed, strength, material, litres_per_second, kelvin, all in thousandths
    part(ID + 5, 2, STILL, [0, 1500, 50000, 0, 0, 0, 0, 0]), part(ID + 6, 3, AWAY, [0, 2000, 0, 8020, 0, 0, 0, 0]), part(ID + 7, 4, STILL, [0, 2500, 0, 0, 9000, 0, 0, 0]),
    part(ID + 8, 5, STILL, [0, 300, 0, 0, 0, 3000, 500, 290000]), part(ID + 9, 6, STILL, [0, 400, 0, 0, 0, 0, 750, 0]),
    f'order 0 RemovePart {{ core::PartId {{ {ID + 5} }} }}', part(ID + 10, 1, STILL, [0] * 8), part(ID + 11, 0, AWAY, [0] * 8),
    f'volts logic::Pin {{ core::PartId {{ {ID + 10} }}, 1 }}', f'order 0 Drive {{ logic::Pin {{ core::PartId {{ {ID + 10} }}, 1 }}, 12000, true }}',
    f'order 0 Knob {{ core::PartId {{ {ID + 10} }}, 0, 375 }}',
    f'order 0 Wire {{ logic::Pin {{ core::PartId {{ {ID + 11} }}, 0 }}, logic::Pin {{ core::PartId {{ {ID + 10} }}, 1 }}, true }}',
    f'order 0 RemovePart {{ core::PartId {{ {ID + 10} }} }}', 'learn 5 bytes',
    f'order 0 PlacePiece {{ core::PieceId {{ {ID + 12} }}, 77, world::Piece {{ {AT}, core::Turn {{ [0, 6270, 0, 15137] }}, 65536, false, {WORLD} }} }}',      # 45 degrees
    f'order 0 RemovePiece {{ core::PieceId {{ {ID + 12} }} }}', 'order 0 Run { Running.Off }',
    'order 0 ' + say('Tell', 254, '', 0.0, fine(0, 0, 0), 'one 2 three'), f'order 0 MovePlayer {{ core::PlayerId {{ 3 }}, {AT} }}', 'order 0 ' + say('Note', 1, 'boom', 0.5, AT, 'text'),
    'save_point before', 'go_back before', 'order 0 ' + say('Sound', 254, '', '0.800000011920929', AT, 'test.all:glug'),
]
ALL_SCREEN = '''card core::Rect { 12.0, 64.0, 260.0, 282.0 } Card
label a 1 b
button Press
toggle Switch false
slider Size 0.75 0.25 0.75
card_end
line vec3<f32> { 10.0, 1.0, 20.0 } vec3<f32> { 11.0, 3.0, 19.0 } 4294936576
ring vec3<f32> { 10.0, 1.0, 20.0 } vec3<f32> { 0.0, 1.0, 0.0 } 0.5 2164230144
text_at vec3<f32> { 11.0, 3.0, 19.0 } here
lamp vec3<f32> { 11.0, 3.0, 19.0 } 4294967295 1500.0
play test.all:click core::CellPos { 160, 16, 320 } 0.9'''.splitlines()
ALL_LOG = ['material 3', 'value 0.0010000000474974513', 'cell agon::Cell { agon::Material { 3 }, 295.4, 1.5, 0.5, 101325.0, true, agon::Dir { 0.1, 0.2, 0.3 } }', 'surface -0.75',
           'hit agon::Hit { agon::Pos { 5.5, -0.25, 1000000.625 }, agon::Dir { 0.0, 1.0, 0.0 }, 4.5, agon::Material { 17 } }', 'rule 9.81', 'setting 1.0',
           'player agon::Player { 0, "Ana", agon::Pos { 2.0, 0.0, -1.0 }, agon::Dir { 1.0, 0.0, -6.123234e-17 }, true }',
           'player agon::Player { 3, "Ben", agon::Pos { 200.03125, 0.0, 0.0 }, agon::Dir { 0.0, 0.70710677, -0.70710677 }, false }',
           'part agon::Part { 8589934633, "lamp", agon::Pos { 10.0, 0.0, -2.0 }, agon::Dir { 0.0, 1.0, 0.0 } }', 'volts 9.5', 'knob 0.0', 'random 2.5', 'back true']
THINGS = {'parts/rocket.json': '{ "add": { "rocket": { "name": "Rocket" } } }', 'sounds/some.json': '{ "add": { "glug": {}, "click": {} } }', 'builds/house.agonpiece': b'house'}
LISTEN = '''
fn on_action(a: agon::Action&) -> bool { agon::log("action ", a); return true; }
fn on_event(e: agon::Event) { agon::log("event ", e); }
fn on_part(p: agon::Part, t: agon::Tick) { agon::log(str("part ", p, " in tick ", t.number)); }
fn on_message(m: agon::Message) { agon::log("message ", m); }
'''


# ── the checks ──────────────────────────────────────────────────────────────────────

def expect(lines, *wanted):
    """Every wanted line is there, in this order."""
    at = 0
    for want in wanted:
        try:
            at = lines.index(want, at) + 1
        except ValueError:
            close = [line for line in lines if line[:18] == want[:18]]
            raise AssertionError('this line is missing, or in the wrong place:\n  ' + want + '\nsimilar ones:\n  ' + '\n  '.join(close[:12] or lines[:40]))


def logged(lines, who):
    """What a mod wrote into the mod log, without the number of the tick."""
    return [m[1] for line in lines if (m := re.fullmatch(rf'log line: {re.escape(who)} \d+ (.*)', line))]


def everything():
    all_of_it = {**mods.ALL, **THINGS, 'world.goose': mods.ALL['world.goose'].replace('move_player(2, a)', 'move_player(3, a)') + LISTEN}
    lines, _ = play('all', 'on test.all\nwait\npress Switch\nkey j\nkey k\ntool\nnote 0\nframe 3\nview\nlog\nstop\n', {'test.all': all_of_it})
    expect(lines, *ALL_WORLD)
    at = lines.index(ALL_WORLD[0])
    assert lines[at:at + len(ALL_WORLD)] == ALL_WORLD, 'there are lines between the commands that nobody ordered'
    expect(lines, *ALL_SCREEN, 'submit ' + say('Message', 255, 'go', 7.0, fine(11, 3, 19), 'now'))
    expect(lines, 'gesture j is used')
    assert 'gesture k is used' not in lines
    expect(lines, 'view core::CellPos { 0, 0, 0 } vec3<f32> { 0.0, 4.7, 0.0 } 1.3089969')              # three frames, a metre up each time; 75 degrees
    log = logged(lines, 'test.all')
    expect(log, 'key j', 'key k', *ALL_LOG)
    expect(log, 'tool agon::Stroke { "own_brush", StrokeStep.Move, agon::Pos { 1.0, 2.0, 3.0 }, agon::Dir { 0.0, 1.0, 0.0 }, 0.3, 0.6 }')
    expect(log, 'note agon::Message { 255, "boom", 1.5, agon::Pos { 1.0, 2.0, 3.0 }, "hello" }', 'message agon::Message { 0, "go", 7.0, agon::Pos { 11.0, 3.0, 19.0 }, "now" }')
    return 'all 52 functions become the right command or question, and what they answer arrives'


def players():
    """Every command a player can give, as on_action sees it; refused and changed ones."""
    log = 'fn on_action(a: agon::Action&) -> bool { agon::log("action ", a); return true; }'
    lines, _ = play('orders', 'on test.log\nwait\norders all\nframe 1\nlog\n', {'test.log': {'world.goose': log}})
    far, ground, piece, lamp = 'agon::Pos { 200.03125, 0.0, 0.0 }', 'agon::Pos { 10.0, 2.0, 3.0 }', 'agon::Pos { 30.0, 2.0, 3.0 }', 'agon::Pos { 1.0, 2.0, 3.0 }'
    wanted = [('Smooth', ground, 1.0, 0.5, 21, 'ice_brush'), ('Pour', 'agon::Pos { 10.0625, 2.0, 2.96875 }', 1.0, 1.0, 3, 'test.all:own_brush'), ('Change', 'agon::Pos { 50.0, 2.0, 3.0 }', 1.0, 0.5, 21, 'ice_brush'),
              ('Add', ground, 0.25, 1.0, 3, ''), ('Change', ground, 0.25, 1.0, 3, ''), ('Remove', 'agon::Pos { 20.0, 0.0, 0.0 }', 0.25, 1.0, 21, ''), ('Pour', 'agon::Pos { 20.0, 2.0, 3.0 }', 0.25, 1.0, 3, ''),
              ('Copy', piece, 0.0, 0.0, 0, ''), ('Remove', far, 0.0, 0.0, 0, ''), ('PlacePiece', piece, 0.0, 0.0, 0, ''), ('Move', piece, 0.0, 0.0, 0, ''), ('Remove', 'agon::Pos { 10.0, 0.0, 0.0 }', 0.0, 0.0, 0, ''),
              ('Move', 'agon::Pos { 40.0, 2.0, 3.0 }', 0.0, 0.0, 0, ''), ('PlacePart', 'agon::Pos { 16.0, 4.0, -2.0 }', 0.0, 0.0, 0, 'lamp'), ('RemovePart', lamp, 0.0, 0.0, 0, 'battery'), ('Wire', lamp, 0.0, 0.0, 0, 'battery'),
              ('TurnKnob', lamp, 0.0, 0.0, 0, 'battery'), ('Use', lamp, 0.0, 0.0, 0, 'battery'), ('NewMaterial', far, 0.0, 0.0, 3, ''), ('EditMaterial', far, 0.0, 2.5, 3, ''), ('EditRule', far, 0.0, 1.5, 0, ''),
              ('Undo', 'agon::Pos { 50.0, 2.0, 3.0 }', 0.0, 0.0, 0, ''), ('Redo', 'agon::Pos { 50.0, 2.0, 3.0 }', 0.0, 0.0, 0, ''), ('Pause', far, 0.0, 0.0, 0, '')]
    wanted = [f'action agon::Action {{ 3, Doing.{d}, {at}, {r}, {a}, agon::Material {{ {m} }}, "{tool}" }}' for d, at, r, a, m, tool in wanted]
    got = logged(lines, 'test.log')
    assert got == wanted, f'{len(got)} instead of {len(wanted)}\n' + '\n'.join(f'wanted {w}\ngot    {g}' for w, g in zip(wanted, got) if w != g)
    before = [line for line in lines if line.startswith('goes on ')]
    assert len(before) == 29 and not any(line.startswith('refused ') for line in lines), len(before)

    refuse = 'fn on_action(a: agon::Action&) -> bool { return a.doing == agon::Doing.Use; }'
    lines, _ = play('refuse', 'on test.no\nwait\norders all\nframe 1\n', {'test.no': {'world.goose': refuse}})
    refused, on = [line[8:] for line in lines if line.startswith('refused ')], [line[8:] for line in lines if line.startswith('goes on ')]
    assert len(refused) == 23 and [line.split(' ')[0] for line in on] == ['StrokeEnd', 'Pick', 'Use', 'Pose', 'Join', 'Leave'], f'{len(refused)} refused, goes on: {on}'

    change = 'fn on_action(a: agon::Action&) -> bool { if a.doing == agon::Doing.Pour { a.at.y += 1.0; a.radius *= 2.0; a.material = agon::material("honey"); } if a.doing == agon::Doing.Smooth { a.amount = 0.25; } if a.doing == agon::Doing.EditRule { a.amount = 9.0; } return true; }'
    lines, _ = play('change', 'on test.more\nwait\norders all\nframe 1\n', {'test.more': {'world.goose': change}})
    after = [line for line in lines if line.startswith('goes on ')]
    different = [b for a, b in zip(before, after) if a != b]
    assert different == [
        f'goes on StrokeStart {{ 5, session::Stroke {{ 2, Act.Smooth, 21, 1, 524288, 0, 16384, [0, 0, 0] }}, core::PieceId {{ 0 }}, {fine(10, 2, 3)} }}',
        f'goes on Matter {{ matter::Brush {{ BrushKind.Pour, {fine(20, 3, 3)}, {cells(0.5, level(0.5))}, {level(0.5)}, 65536, 21, 70000, 0, [0, 0, 0] }} }}',
        'goes on Rule { 7, 9.0 }'], '\n'.join(different)
    return '24 kinds of actions reach on_action, 23 of them refused, and only what a mod changed is changed'


def happenings():
    lines, _ = play('events', 'on test.all\nwait\norders all\nevents\nsignal 41 9\nframe 1\nframe 1\nlog\n', {'test.all': {**THINGS, 'world.goose': LISTEN.replace('agon::log("action ", a); ', '')}})
    at = 'agon::Pos { 1.03125, 2.03125, -2.96875 }'                  # the middle of the cell
    log = logged(lines, 'test.all')
    rocket = 'agon::Part { 8589934635, "test.all:rocket", agon::Pos { 4.0, 2.0, 0.0 }, agon::Dir { 1.0, 0.0, 0.0 } }'
    parts = [line for line in log if line.startswith('part ')]
    ticks = [int(line.rsplit(' ', 1)[1]) for line in parts]
    assert len(ticks) >= 2 and ticks == list(range(ticks[0], ticks[0] + len(ticks))) and all(line.startswith(f'part {rocket} in tick ') for line in parts), '\n'.join(parts)
    assert [line[6:] for line in log if line.startswith('event ')] == [
        'PlayerJoined { 4 }', 'PlayerLeft { 5 }', f'PhaseChanged {{ {at}, agon::Material {{ 3 }}, Phase.Liquid, Phase.Gas }}', f'CaughtFire {{ {at}, agon::Material {{ 40 }} }}',
        f'Hit {{ {at}, agon::Material {{ 21 }}, 7.5 }}', f'Broke {{ {at}, agon::Material {{ 21 }}, 12.5 }}', 'PinChanged { 8589934633, 9.0 }'], '\n'.join(log)
    return 'every event once, and a part of the mod in every tick'


def remembers():
    """State goes into the world with every tick and comes back with it; on_start tells the mod that the world is another one."""
    count = """struct State { n: i32 = 0, words: u8[..8][>..] = [] }
struct Shared { n: i32 = 0 }
fn on_start(s: State&) { agon::log("start with ", str(s.n, " ", s.words.len)); }
fn on_tick(s: State&, shared: Shared&) { s.n += 1; shared.n = s.n; if s.n % 10 == 0 { s.words.push("ten"); } }
fn on_message(s: State&, m: agon::Message) { agon::log(str("state ", s.n, " ", s.words)); }
"""
    screen = """struct Local { asked: bool = false, frames: i32 = 0 }
fn on_open() { agon::log("opened"); }
fn on_frame(l: Local&) { l.frames += 1; }
fn on_note(l: Local&, shared: const Shared&) { agon::log(str("screen ", l.frames > 0, " ", shared.n)); agon::send("tell"); }
"""
    ask = 'note 0\nframe 2\n'
    script = ('on test.count\nwait\nframe 12\n' + ask + 'world store\nframe 7\n' + ask + 'world load\nframe 1\n' + ask + 'world new\nframe 3\n' + ask
              + 'copy later/world.goose mods/test.count/world.goose\nwait\n' + ask + 'log\n')
    lines, errors = play('state', script, {'test.count': {'world.goose': count, 'screen.goose': screen}, 'later': {'world.goose': count.replace('n: i32 = 0, words', 'more: f64 = 0.5, n: i64 = 0, words').replace('shared.n = s.n', 'shared.n = s.n as! i32').replace('str("state "', 'str("new code ", s.more, " state "')}})
    log = logged(lines, 'test.count')
    first, second, loaded, fresh, coded = [int(m[1]) for line in log if (m := re.search(r'\bstate (\d+) \[', line))]
    stored = first + 1                                             # a message comes before on_tick of the same tick
    assert second == stored + 7 + 1 and loaded == stored + 1 + 1 and fresh == 3 + 1 and coded > fresh, log
    starts = [line for line in log if line.startswith('start with ')]
    assert starts[0] == 'start with 0 0' and starts[1] == f'start with {stored} {stored // 10}' and starts[2] == 'start with 0 0' and len(starts) == 3, log
    assert log.count('opened') == 1 and any(line.startswith('new code 0.5 state ') for line in log) and not any(line.startswith('screen false') for line in log), log
    return f'State after {stored} ticks comes back with its world, starts at 0 in a new one, and survives new code with other fields'


def goes_on():
    """A mod with a mistake is stopped alone. A mod that leaves may still tidy up, also when it was the last one."""
    bad = 'fn on_tick(t: agon::Tick) { let few = [1, 2, 3]; let i = t.number; if t.number > 5 { agon::log(few[i]); } }\n'
    lamp = """struct State { lamp: i64 = 0, n: i32 = 0 }
fn on_tick(s: State&) { if s.n == 0 { s.lamp = agon::place("lamp", agon::pos(1.0, 2.0, 3.0)).id; } s.n += 1; }
fn on_message(s: State&, m: agon::Message) { agon::log(str("n ", s.n)); }
fn on_stop(s: State&) { agon::remove(agon::Part { id: s.lamp }); agon::log(str("left after ", s.n)); }
"""
    lines, errors = play('fault', 'on test.lamp\nwait\non test.bad\nwait\nwait\nframe 5\noff test.lamp\nframe 60\nwait\nframe 2\nlog\n', {'test.lamp': {'world.goose': lamp}, 'test.bad': {'world.goose': bad}})
    assert any(line.endswith('test.bad was stopped: world.goose line 1: index ' + line.split('index ')[1]) for line in errors if 'was stopped' in line), errors
    place, remove = f'order 0 PlacePart {{ core::PartId {{ {ID + 1} }}', f'order 65534 RemovePart {{ core::PartId {{ {ID + 1} }} }}'
    assert sum(line.startswith(place) for line in lines) == 1 and lines.count(remove) == 1, lines                    # once, although three units ran
    assert [line for line in logged(lines, 'test.lamp') if line.startswith('left after ')], lines

    # a mistake already in the start values: that unit never runs. The good mod goes on with its State, and alone the bad one hurts nobody.
    start = 'let FEW: i32[] = [1, 2, 3];\nfn pick(i: i32) -> i32 { return FEW[i]; }\nstruct State { n: i32 = pick(5) }\nfn on_tick(s: State&) { s.n += 1; }\n'
    count = 'struct State { n: i32 = 0 }\nfn on_tick(s: State&) { s.n += 1; }\nfn on_message(s: State&, m: agon::Message) { agon::log(str("n ", s.n)); }\nfn on_note(m: agon::Message) { agon::send("tell"); }\n'
    good = {'world.goose': count.split('fn on_note')[0], 'screen.goose': 'fn on_note' + count.split('fn on_note')[1]}
    lines, errors = play('start', 'on test.start\nwait\nframe 5\non test.good\nwait\nframe 20\nnote 1\nframe 2\noff test.start\non test.start\nwait\nwait\nframe 5\nnote 1\nframe 2\nlog\n', {'test.good': good, 'test.start': {'world.goose': start}})
    assert sum('test.start was stopped: world.goose line 2: index 5' in line for line in errors) == 2, errors           # told each time it was turned on
    n = [int(line[2:]) for line in logged(lines, 'test.good')]
    assert len(n) == 2 and n[0] >= 20 and n[1] >= n[0] + 5, n
    return 'a mod with a mistake is stopped alone, also when it cannot even start, and the last commands of a mod that leaves arrive'


def names():
    """Wrong names are told once per mod, never stop it, and a mod finds its own things first."""
    world = """fn on_tick(t: agon::Tick) {
    agon::pour(agon::pos(0.0, 0.0, 0.0), 1.0, "nonsense");
    agon::set_rule("nonsense", 1.0);
    agon::place("nonsense", agon::pos(0.0, 0.0, 0.0));
    agon::log(str("material ", agon::material("own").id, " ", agon::material("ember").id, " ", agon::material("test.all:own").id));
}
"""
    lines, _ = play('names', 'on test.all\nwait\non test.other\nwait\nframe 4\nlog\n', {'test.all': {'world.goose': world}, 'test.other': {'world.goose': world}})
    all_, other = logged(lines, 'test.all'), logged(lines, 'test.other')
    assert not any(line.startswith('order') for line in lines), lines
    assert all_.count('material 50 40 50') >= 4 and other.count('material 4294967295 40 50') >= 4, (all_, other)
    for what in ('material called nonsense', 'rule called nonsense', 'part called nonsense', 'material called own'):
        assert other.count(f'there is no {what}') == 1, (what, other)
    return 'a wrong name is told once, and does nothing'


def examples():
    """The example mods as they lie in mods/examples/, all six at once, for more than thirty seconds of the world: the geyser waits that long."""
    folder = ROOT / 'mods/examples'
    ids = ['philipi.fireworks', 'philipi.geyser', 'philipi.guard', 'philipi.honey', 'philipi.pond', 'philipi.thermometer']
    files = {i: {f.relative_to(folder / i).as_posix(): f.read_bytes() for f in sorted((folder / i).rglob('*')) if f.is_file()} for i in ids}
    files['someone.fish'] = {'fish/more.json': '{ "add": { "pike": { "name": "Pike" } } }'}
    lines, _ = play('examples', ''.join(f'on {i}\n' for i in [*ids, 'someone.fish']) + 'wait\npress Honey panel\nframe 1\npress Pour a jar here\norders all\nevents\nframe 2\npress\nframe 1850\norders far\nframe 1\nlog\ncosts\n', files)
    places = {line.split(' ')[1] for line in lines if line.startswith('order ')}
    pond = logged(lines, 'philipi.pond')
    assert pond[:3] == ['fish: Koi', 'fish: Eel', 'fish: Pike'], pond
    vent, up = fine(12, 0.5, -8), motion((0, 14, 0), level(0.6))
    poured = [line for line in lines if f'BrushKind.Pour, {vent}' in line]
    assert len(poured) == 2 and all(line.endswith(f'{cells(0.6, 0)}, 0, 65536, 3, {368 * 256}, 0, {up} }} }}') for line in poured), poured
    first = lines.count('label Eruptions: 1')                      # one tick more or less: seconds are decimals, and the mod adds them up
    assert abs(first - 30 * 60) <= 1 and lines.count('label Eruptions: 2') > 0, f'{first} ticks between two eruptions'
    assert sum(line.startswith('order') and '"The geyser erupts!"' in line for line in lines) == 2 * len(poured)
    assert any(line.startswith('refused StrokeStart') for line in lines) and any(line.startswith('goes on AddShape') and '{ 1600, 32, 48 }' in line for line in lines), 'the guard protects 20 m around the start, not more'
    assert any('BrushKind.Pour' in line and line.endswith(f'{fine(10, 2, 20)}, {cells(0.15, level(0.15))}, {level(0.15)}, 65536, 21, {293 * 256}, 0, [0, 0, 0] }} }}') or f'{fine(10, 2, 20)}' in line for line in lines), 'no honey'
    spark = [line for line in lines if 'BrushKind.Pour' in line and fine(1.03125, 2.53125, -2.96875) in line]
    assert len(spark) == 1 and ', 40, 358400, ' in spark[0], spark
    assert 'label 22 °C' in lines, 'the thermometer'
    # a setting of the pack reaches the code that runs, at once and without a new unit: every 5 seconds, then every 10
    lines, _ = play('setting', 'on philipi.geyser\nset philipi.geyser pause 5\nwait\nframe 890\nset philipi.geyser pause 10\nframe 1200\nunits\n', {'philipi.geyser': files['philipi.geyser']})
    shown = [int(line.rsplit(' ', 1)[1]) for line in lines if line.startswith('label Eruptions: ')]
    lasted = [shown.count(n) for n in range(1, max(shown))]
    assert len(lasted) == 4 and all(abs(a - b) <= 1 for a, b in zip(lasted, [300, 300, 300, 600])), lasted
    assert lines[-1] == 'units begun: 1', lines[-1]
    return 'the six example mods and somebody\'s fish for 1850 ticks: eruptions 1800 ticks apart as its page says, and other times as soon as the player sets them'


def templates():
    """The code of every template in mods/sdk/templates/, as somebody gets it who taps "Start with: …"."""
    folder = ROOT / 'mods/sdk/templates'
    files = {f'me.{t.name.replace("_", "-")}': {f.relative_to(t).as_posix(): f.read_bytes() for f in sorted(t.rglob('*')) if f.is_file()} for t in sorted(folder.iterdir()) if any(t.glob('*.goose'))}
    assert sorted(files) == ['me.screen-code', 'me.small-game', 'me.world-code'], sorted(files)
    script = ''.join(f'on {i}\n' for i in files) + """wait
        set me.small-game seconds 10
        say round 1
        press Begin here
        frame 1
        press
        set me.world-code what "sand"
        frame 599
        say late
        frame 60
        set me.small-game degrees 20
        say round 2
        press Begin here
        frame 1
        press
        frame 100
        log
        """
    lines, _ = play('templates', script, files)
    first, late, second = (lines[lines.index(a):lines.index(b) if b else None] for a, b in (('round 1', 'late'), ('late', 'round 2'), ('round 2', None)))
    told = lambda part: [line.rsplit('"', 2)[1] for line in part if 'Talk.Tell' in line]
    # Two players, one of them on this device: each text goes out once, to all.
    assert told(first) == ['Heat the iron ball!'] and told(late) == ['Too late.'] and told(second) == ['Heat the iron ball!', 'Hot enough: one point!'], (told(first), told(late), told(second))
    ball = [line for line in lines if line.startswith('order') and 'AddShape' in line]
    assert len(ball) == 2 and all(f'EditOp.Add, Ball {{ {cells(0.5, level(0.5))} }}, {level(0.5)}, ' in line and '{ 160, 32, 320 }' in line and ', 65536, 5, core::PlayerId' in line for line in ball), ball
    assert sum(line.startswith('order') and 'RemoveShape' in line for line in lines) == 2 and 'label Seconds left: 5' in first and 'label Points: 1' in second and 'label Points: 1' not in late
    # Rain over both players at once, then every 5 seconds: water (3), and sand (4) after the change. The pointer shows what is under it.
    rain = [line for line in lines if 'BrushKind.Pour' in line]
    assert len(rain) == 6 and all(', 65536, 3, ' in line for line in rain[:2]) and all(', 65536, 4, ' in line for line in rain[2:]), rain
    assert 'label Temperature: 22 °C' in lines and 'label Solid' in lines and any(line.startswith('ring ') for line in lines)
    assert not any(line.startswith('log line') for line in lines), [line for line in lines if line.startswith('log line')]
    return 'the three code templates of the SDK run as they are: rain, what is under the pointer, and two rounds of the small game, one lost and one won'


def panels():
    """Panels of mods stand below each other, and in a second column when the first one is full. None covers another one."""
    screen = """fn on_ui(ui: agon::Ui&) {
    ui.card("One") { ui.label("short"); ui.button("A"); ui.button("B"); }
    ui.card("Two") { ui.label("a sentence that is much too long to stand in one single line of it"); }
    for i in 9 { ui.card(["a", "b", "c", "d", "e", "f", "g", "h", "i"][i]) { ui.button("here"); } }
}
"""
    lines, _ = play('panels', 'on test.all\nwait\nframe 4\nevents\nframe 1\n', {'test.all': {'screen.goose': screen}})
    last = [i for i, line in enumerate(lines) if line.startswith('card ') and line.endswith(' One')][-1]
    cards = [[float(x) for x in re.findall(r'-?\d+\.\d+', line)] for line in lines[last:] if line.startswith('card ')]
    assert [c[3] for c in cards[:3]] == [56 + 36 + 2 * 56 + 8, 56 + 3 * 32 + 4 + 8, 56 + 56 + 8], cards
    for i, (x, y, w, h) in enumerate(cards):
        for a, b, c, d in cards[:i]:
            assert x >= a + c or y >= b + d, cards
    columns = sorted({c[0] for c in cards})
    assert len(cards) >= 8 and len(columns) >= 2 and all(c[1] == 64.0 for c in cards if c == next(k for k in cards if k[0] == c[0])), cards
    # The cross folds a panel to its title, and opens it again. Where a page is open there is no panel.
    script = 'on test.all\nwait\nframe 4\nsay 1\nframe 1\npress x One\nframe 1\npress\nsay 2\nframe 1\npress x One\nframe 1\npress\nsay 3\nframe 1\nroom 0 0 400 300\nsay 4\nframe 1\nroom 0 0 200 300\nsay 5\nframe 1\n'
    lines, _ = play('fold', script, {'test.all': {'screen.goose': screen}})
    seen = {n: lines[lines.index(str(n)) + 1:lines.index(str(n + 1)) if n < 5 else len(lines)] for n in (1, 2, 3, 4, 5)}
    high = {n: [[float(x) for x in re.findall(r'-?\d+\.\d+', line)][3] for line in seen[n] if line.startswith('card ') and line.endswith(' One')] for n in seen}
    assert high[1][0] == 212.0 and high[2][0] == 56.0 and high[3][0] == 212.0 and 'button A' not in seen[2][:seen[2].index('card_end')] and 'button A' in seen[3], (high, seen[2][:8])
    left = [line for line in seen[4] if line.startswith('card ')]
    assert len(left) == 1 and left[0].endswith(' One') and not any(line.startswith('card ') for line in seen[5]), (left, seen[5])
    return f'{len(cards)} panels in {len(columns)} columns, none covers another one or a page, and the cross folds one'


def cost():
    """20 mods: the six examples and 14 more. Against the same frames without any mod."""
    folder = ROOT / 'mods/examples'
    six = ['philipi.fireworks', 'philipi.geyser', 'philipi.guard', 'philipi.honey', 'philipi.pond', 'philipi.thermometer']
    six = {i: {f.relative_to(folder / i).as_posix(): f.read_bytes() for f in sorted((folder / i).rglob('*')) if f.is_file()} for i in six}
    small = {'world.goose': 'struct State { n: i32 = 0 }\nstruct Shared { n: i32 = 0 }\nfn on_tick(s: State&, shared: Shared&) { s.n += 1; shared.n = s.n; }\n',
             'screen.goose': 'fn on_ui(ui: agon::Ui&, shared: const Shared&) { ui.label("Count: ", shared.n); }\n'}
    # 1500 names of 16 letters in its State from the start, and a number that changes in every tick
    large = {**small, 'world.goose': small['world.goose'].replace('{ n: i32 = 0 }\nstruct Shared', '{ n: i32 = 0, names: u8[..16][>..] = [] }\nstruct Shared')
             .replace('s.n += 1;', 's.n += 1; if s.names.len == 0 { for _ in 1500 { s.names.push("a name of 16 let"); } }')}
    out = []
    for title, more in (('20 mods', small), ('20 mods, 14 of them remember 25 KB each', large)):
        many = {**six, **{f'time.m{i}': more for i in range(14)}}
        script = 'frame 100\ntime\nframe 3000\ntime\n' + ''.join(f'on {i}\n' for i in many) + 'wait\nframe 100\ntime\nframe 3000\ntime\norders all\nevents\nframe 1\ntime\n'
        lines, _ = play('cost', script, many)
        told = [line.split(' ') for line in lines if line.startswith('time ')]
        rounds = [{name: (float(mean), float(most)) for _, name, mean, _, most in told[i:i + 5]} for i in range(0, len(told), 5)]
        for what, r in (('no mods', rounds[1]), (title, rounds[3]), (f'{title}, a tick with 29 orders and 4 events', rounds[4])):
            out.append(f'{what}: ' + ', '.join(f'{name} {r[name][0]:.4f}' for name in ('input', 'tick', 'screen', 'poll', 'frame')) + f' ms; longest frame {r["frame"][1]:.3f} ms')
    return '\n'.join(out)


ALL = [everything, players, happenings, remembers, goes_on, names, examples, templates, panels]

if __name__ == '__main__':
    try:
        program()
        if TIME:
            print(cost())
            sys.exit()
        with concurrent.futures.ThreadPoolExecutor(3) as pool:       # each one plays in its own folder
            for done in [pool.submit(check) for check in ALL]:
                print('ok     ', done.result(), flush=True)
        print('ok')
    except steps.Failed as problem:
        sys.exit(f'FAILED\n{problem}')
    except AssertionError as problem:
        sys.exit(f'FAILED\n{problem}')
