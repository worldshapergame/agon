#!/usr/bin/env python3
"""Playing together with mods (WS2, docs/MULTIPLAYER.md §12): two programs, a host and a guest, each with its own empty device, the real src/mods,
src/data, agonc and libagonmod, and a real socket between them. The packages session and net do not exist yet: doubles (TOGETHER in doubles.py)
send the lists of orders and the files, and notice when one tick ran with other data on the two sides.
Run it alone or through scripts/test.py mods/together.

  together_test.py --show    prints what both sides said"""
import concurrent.futures
import re
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path[:0] = [str(ROOT / 'scripts'), str(HERE)]
import bridge_test
import doubles
import steps
import test as runner

OUT = steps.BUILD / 'mod/test/together'


# ── the two devices ─────────────────────────────────────────────────────────────────────

def begin(name, who, script, folders, wire=None, listens=False, keep=False):
    """Starts one device with these mods. folders: {id or path: {file: text}}."""
    box = OUT / 'runs' / name / who
    if not keep:
        shutil.rmtree(box, ignore_errors=True)
        (box / 'run').mkdir(parents=True)
        (box / 'files').mkdir()
    for folder, files in folders.items():
        for file, text in files.items():
            path = box / 'files' / (f'mods/{folder}' if '.' in folder else folder) / file
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
    (box / 'script.txt').write_text(script)
    command = [OUT / 'together', box / 'script.txt', who, *([wire, 'listen' if listens else 'call'] if wire else [])]
    return box, subprocess.Popen(command, stdout=open(box / 'said.txt', 'w'), stderr=open(box / 'errors.txt', 'w'), cwd=box / 'run', env=runner.environment(box / 'files'))


def end(name, who, box, program):
    try:
        program.wait(timeout=100)
    except subprocess.TimeoutExpired:
        program.kill()
        program.wait()
    said, errors = (box / 'said.txt').read_text(errors='replace'), (box / 'errors.txt').read_text(errors='replace')
    if '--show' in sys.argv:
        print(f'── {name}, {who}\n{said}\n{errors}')
    fine = program.returncode == 0 and 'BAD' not in said
    return said.splitlines(), errors.splitlines(), '' if fine else f'{name}: {who} ended with {program.returncode}\n{said[-2500:]}\n{errors[-1500:]}'


def play(name, host, guest):
    """host and guest: (script, mods). Returns what each of them said."""
    folder = OUT / 'runs' / name
    folder.mkdir(parents=True, exist_ok=True)
    wire = Path('/tmp') / f'agon-{name}-{steps.os.getpid()}.wire'       # a socket has a short name
    try:
        a = begin(name, 'Ana', host[0], host[1], wire, True)
        b = begin(name, 'Ben', guest[0], guest[1], wire)
        host_said, guest_said = end(name, 'Ana', *a), end(name, 'Ben', *b)
    finally:
        wire.unlink(missing_ok=True)
    wrong = '\n'.join(filter(None, (host_said[2], guest_said[2])))
    assert not wrong, wrong
    return host_said, guest_said


def after(lines, mark):
    """The lines between this one and the next mark."""
    at = lines.index(mark) + 1
    ends = [i for i in range(at, len(lines)) if lines[i].startswith('== ')]
    return lines[at:ends[0] if ends else len(lines)]


def the(lines, start):
    found = [line[len(start):] for line in lines if line.startswith(start)]
    assert len(found) == 1, f'{len(found)} lines begin with "{start}":\n' + '\n'.join(lines[-40:])
    return found[0]


# ── the mods ────────────────────────────────────────────────────────────────────────────

COUNTER = {'world.goose': '''struct State { n: i32 = 0 }
struct Shared { n: i32 = 0 }
fn on_tick(s: State&, shared: Shared&) { s.n += 1; shared.n = s.n; }
fn on_start(s: State&) { agon::log("begins at ", s.n); }
fn on_message(s: State&, m: agon::Message) { agon::log(str("from ", m.from, ": ", m.text)); }
''', 'screen.goose': '''struct Local { sent: bool = false }
fn on_ui(ui: agon::Ui&, l: Local&, shared: const Shared&) {
    ui.label("Count ", shared.n);
    if shared.n > 5 && !l.sent { l.sent = true; agon::send("hello", 0.0, agon::pos(0.0, 0.0, 0.0), "I see it"); }
}
''', 'mod.json': '{ "name": "Counter", "version": "2.0.0", "author": "Ana" }'}
HOT = {'matter/w.json': '{ "change": { "water": { "boil_start": "= heat + 273.15" } } }',
       'mod.json': '''{ "name": "Hot", "version": "1.0.0", "author": "Ana", "settings": {
  "heat": { "name": "Water boils at", "slider": [20, 100], "start": 60, "for": "everyone" },
  "glow": { "name": "Glow", "slider": [0, 10], "start": 1, "for": "me" } } }'''}
WORDS = {'world.goose': '''struct Shared { words: u8[..24][>..] = [], sum: i64 = 0 }
fn on_start(shared: Shared&) { for i in 400 { var w: u8[..24] = ""; format(w, "word number ", i); shared.words.push(w); shared.sum += i * w.len; } }
''', 'screen.goose': '''fn on_ui(ui: agon::Ui&, shared: const Shared&) {
    var sum: i64 = 0;
    for i in shared.words.len { sum += i * shared.words[i].len; }
    ui.label(if shared.words.len == 400 && sum == shared.sum { "All 400 words" } else { "Words missing" });
}
''', 'mod.json': '{ "name": "Words", "version": "1.0.0", "author": "Ana" }'}
RAIN = {'matter/w.json': '{ "change": { "water": { "viscosity": 0.5 } } }', 'mod.json': '{ "name": "Rain", "version": "1.0.0", "author": "Ben" }'}
NIGHT = {'text/en.json': '{ "add": { "ben_night": "Night" } }', 'screen.goose': 'fn on_ui(ui: agon::Ui&) { ui.label("Ben sees the night"); }', 'mod.json': '{ "name": "Night", "version": "1.0.0", "author": "Ben" }'}


# ── the checks ──────────────────────────────────────────────────────────────────────

def visit():
    """A guest with other mods comes, sees, changes along with the host, and goes home."""
    later = COUNTER['screen.goose'].replace('Count ', 'Number ')
    host = ('''on ana.hot
on ana.counter
on philipi.honey
set ana.hot heat 70
set ana.hot glow 9
until quiet
until shown Count
host
frame 3
say == start
world host
mods
until word in
until same
say == change
set ana.hot heat 55
until same
frame 5
world host
tell changed
until word saw
say == new
on ana.words
until same
frame 5
mods
tell words
until word saw
say == edit
copy later/screen.goose mods/ana.counter/screen.goose
until shown Number
until same
tell edited
until word saw
say == warned
on philipi.night-vision
until same
mods
tell night
until word gone
say == again
until word back
log
shared
''', {'ana.hot': HOT, 'ana.counter': COUNTER, 'ana.words': WORDS, 'later': {'screen.goose': later}})
    guest = ('''on ben.rain
on ben.night
until quiet
until shown Ben sees the night
say == home
world home
mods
file packs/my-mods.json
join
until shown The world of
say == asks
page
press Join
until state In
say == in
until quiet
world guest
mods
setting ana.hot heat
setting ana.hot glow
until shown Count
until shown Ben sees the night
forge
frame 30
told
tell in
until word changed
until runs ana.hot
frame 5
say == change
world guest
setting ana.hot heat
tell saw
until word words
until shown All 400 words
say == new
mods
tell saw
until word edited
until shown Number
tell saw
until shown Ana changed the mods
say == warned
page
press Go on
until word night
until runs philipi.night-vision
mods
say == own
set ana.hot glow 4
frame 3
setting ana.hot glow
open yes
frame 2
press Hot 1.0.0
page
press Night 1.0.0
frame 3
open no
until gone Ben sees the night
mods
file packs/my-mods.json
leave
frame 5
until quiet
say == left
world home
mods
installed ana.hot
files cache/guest
file packs/my-mods.json
tell gone
join
until state In
say == back
until quiet
until shown Number
mods
open yes
look ana.hot
frame 2
press Keep Hot
frame 2
leave
frame 5
installed ana.hot
installed ana.counter
tell back
''', {'ben.rain': RAIN, 'ben.night': NIGHT})
    (ana, ana_log, _), (ben, ben_log, _) = play('visit', host, guest)
    assert any('ana.counter: begins at 0' in line for line in ana_log) and not any('begins at' in line for line in ben_log), 'world code of the host ran in the own world of the guest'
    home, in_ = after(ben, '== home'), after(ben, '== in')
    assert not the(in_, 'told ').startswith('0123456789abcdef'), 'a note from another player counted as one from the game itself'
    asks = '\n'.join(after(ben, '== asks'))
    assert '  | label The world of Ana uses 3 mods.' in asks and '  | label 2 of them are new to you' in asks and 'Hot · Counter · Honey' in asks, asks
    assert ana.count('sent a file') == 4 and ben.count('fetches a file') == 4, 'two at the start, Words, and the new Counter; Honey is an example, everybody has it'
    first = after(ana, '== start')
    same_mods = lambda lines: [' '.join(line.split(' ')[1:4]) for line in lines if line.startswith('runs ')]
    assert the(in_, 'world ').split(' ')[0] == the(first, 'world ').split(' ')[0] != the(home, 'world ').split(' ')[0]
    assert same_mods(in_)[:3] == same_mods(first) and same_mods(in_)[3].startswith('ben.night') and len(same_mods(in_)) == 4, in_
    assert the(in_, 'setting ana.hot heat = ') == '70.0' and the(in_, 'setting ana.hot glow = ') == '1.0', 'the value for everyone comes from the host, the personal one does not'
    a, b = after(ana, '== change'), after(ben, '== change')
    assert the(a, 'world ').split(' ')[0] == the(b, 'world ').split(' ')[0] != the(first, 'world ').split(' ')[0] and the(b, 'setting ana.hot heat = ') == '55.0'
    ticks = [line for line in ana if line.startswith('all change in tick ')]
    assert len(ticks) == 4 and ticks == [line for line in ben if line.startswith('all change in tick ')], (ticks, [line for line in ben if 'all change' in line])
    assert same_mods(after(ana, '== new')) == same_mods(after(ben, '== new'))[:4] and 'philipi.night-vision' in same_mods(after(ben, '== warned'))[4]
    warned = '\n'.join(after(ben, '== warned'))
    assert 'night-vision uses its own graphics code.' in warned and 'are new to you' not in warned, warned
    own = after(ben, '== own')
    assert the(own, 'setting ana.hot glow = ') == '4.0' and any(line.startswith('  | label You use the mods of Ana.') for line in own), own
    assert 'ben.night' not in ' '.join(same_mods(own)), own
    left, back = after(ben, '== left'), after(ben, '== back')
    assert the(left, 'world ') == the(home, 'world ') and [m.split(' ')[0] for m in same_mods(left)] == ['ben.rain'] and 'pack My mods' in left and not any(line.startswith('installed') for line in left), left
    assert '"ben.night", "version": "1.0.0", "on": false' in '\n'.join(left) and 'ana.' not in the(left, 'file packs/my-mods.json'), left
    assert not any('The world of' in line for line in ben[ben.index('== left'):]), 'nobody is asked again about files that are here'
    assert 'installed ana.hot 1.0.0' in back and not any(line.startswith('installed ana.counter') for line in back), back
    said = [line for line in ana if line.startswith('log line: ana.counter from ')]
    assert 'log line: ana.counter from 1: I see it' in said, said
    size, ticks_all = map(int, re.fullmatch(r'(\d+) bytes in (\d+) ticks', the(ana, 'shared ')).groups())
    return (f'a guest comes, gets only the files it does not have ({the(after(ben, "== left"), "files in cache/guest: ")} mods in all), has the same world in every tick, changes along four times, and gets its own pack back; '
            f'Shared took {size / ticks_all * 60:.0f} bytes a second')


def takes_over():
    """The host goes. The guest goes on with the same mods, and State of world code comes along."""
    host = ('on ana.counter\nuntil quiet\nuntil shown Count\nhost\nframe 50\nsets\nuntil word in\nuntil same\nframe 60\nhand\n', {'ana.counter': COUNTER})
    guest = ('on ben.night\nuntil quiet\njoin\nuntil shown The world of\npress Join\nuntil state In\nuntil quiet\nuntil shown Count\ntell in\nuntil state Hosting\nframe 30\nsets\nmods\npage\nlog\nfile packs/my-mods.json\n', {'ben.night': NIGHT})
    (ana, _, _), (ben, _, _) = play('over', host, guest)
    assert the(ana, 'set ') == the(ben, 'set ') and any(line.startswith('runs ana.counter') for line in ben), ben
    count = [int(line.rsplit(' ', 1)[1]) for line in ben if line.startswith('  | label Count ')]
    assert len(count) == 1 and count[0] > 60, f'world code began anew: {count}'
    assert 'log line: ana.counter from 0: I see it' not in ana, ana
    return f'the guest takes over with the same set, and the State of world code goes on (count {count[0]})'


def harm():
    """Damaged files and lists from somebody who wants to do harm."""
    host = ('on ana.hot\nuntil quiet\nhost\nuntil word done\n', {'ana.hot': HOT})
    guest = ('join\nuntil shown The world of\ndamage 1\npress Join\nuntil state In\nuntil quiet\nsay == once\nmods\nleave\nframe 3\nstop\ntell done\n', {})
    (ana, _, _), (ben, _, _) = play('damaged', host, guest)
    assert ana.count('sent a file') == 2 and any(line.startswith('runs ana.hot 1.0.0') for line in after(ben, '== once')), 'a damaged file is fetched once more'
    guest = ('world home\njoin\nuntil shown The world of\ndamage 9\npress Join\nuntil shown Hot arrived damaged\nsay == over\npage\npress OK\nframe 3\nmods\nworld home\nfiles cache/guest\ntell done\n', {})
    (ana, _, _), (ben, _, _) = play('broken', host, guest)
    over = after(ben, '== over')
    assert ana.count('sent a file') == 3 and the(over, 'files in cache/guest: ') == '0' and not any(line.startswith('runs ') for line in over) and 'does not want these mods' in ben and the(ben[:3], 'world ') == the(over, 'world '), over

    good = "{ 'id': 'eve.x', 'version': '1.0.0', 'hash': 'b2:" + 'ab' * 32 + "', 'bytes': 10, 'name': 'X', 'author': 'Eve', 'brings': '' }"
    bad = {'a path': good.replace('eve.x', '../eve.x'), 'no hash': good.replace("'hash'", "'hush'"), 'a short hash': good.replace('ab' * 32, 'ab'), 'much too large': good.replace("'bytes': 10", "'bytes': 1e300"),
           'less than nothing': good.replace("'bytes': 10", "'bytes': -5"), 'twice': good + ', ' + good, 'no size': good.replace("'bytes': 10", "'bytes': 'many'")}
    lists = [f"{{ 'name': 'Bad', 'mods': [{mod}], 'choices': {{}} }}" for mod in bad.values()] + ['[1, 2', '7', "{ 'mods': 'none' }" * 2]
    script = ''.join(f'fake {text}\nuntil shown The list of mods from this world\npress OK\n' for text in lists)
    # one that is fine in form, with control characters in its name, and asks for a file that never comes; the player says no
    script += "fake { 'name': 'Good', 'mods': [" + good.replace("'name': 'X'", "'name': 'X\\u000aY'") + "], 'choices': {} }\nuntil shown The world of Eve uses 1 mods\npage\npress Not now\nframe 3\nmods\n"
    box, program = begin('hostile', 'Ben', script, {})
    said, _, wrong = end('hostile', 'Ben', box, program)
    assert not wrong, wrong
    assert said.count('does not want these mods') == len(lists) + 1 and '  | label X Y' in said and 'pack My mods' in said, said
    return f'a damaged file is fetched again and never used; {len(lists)} harmful lists are refused'


def remembers():
    """A world tells with which pack it was used; the player is asked once, and only when something is missing."""
    pack = "{ 'name': 'Lava night', 'version': '1.0.0', 'mods': [%s] }"
    one, two = "{ 'id': 'ana.words', 'version': '1.0.0' }", "{ 'id': 'ana.hot', 'version': '1.0.0' }"
    script = f"""on ana.hot
until quiet
frame 600
kept
other {pack % two}
frame 700
page
say == fits
kept
other {pack % (one + ', ' + two)}
until shown This world was last used with the pack Lava night
say == asks
page
press Go on with mine
frame 700
say == mine
page
mods
other {pack % (one + ', ' + two)}
until shown This world was last used
press Use the pack
until runs ana.words
until quiet
frame 700
say == theirs
page
mods
kept
other
frame 700
say == new
kept
"""
    box, program = begin('worlds', 'Ana', script, {'ana.hot': HOT, 'ana.words': {'mod.json': WORDS['mod.json'], **RAIN, 'mod.json': WORDS['mod.json']}})
    said, _, wrong = end('worlds', 'Ana', box, program)
    assert not wrong, wrong
    text = '\n'.join(said)
    assert '"name": "My mods"' in text.split('== fits')[0] and '| card' not in text.split('== fits')[0], 'the same mods: no question'
    asks, mine, theirs, new = after(said, '== asks'), after(said, '== mine'), after(said, '== theirs'), after(said, '== new')
    assert '  | label Words' in asks and not any('Hot' in line for line in asks), asks
    assert not any('| card' in line for line in mine + theirs), 'it asks only once'
    assert [line.split(' ')[1] for line in mine if line.startswith('runs')] == ['ana.hot'] and 'pack My mods' in mine, mine
    assert [line.split(' ')[1] for line in theirs if line.startswith('runs')] == ['ana.words', 'ana.hot'] and 'pack Lava night' in theirs, theirs
    assert '"name": "Lava night"' in '\n'.join(new), 'a new world gets the pack that is on'
    return 'a world remembers its pack, asks once, and only when mods of it are off'


def trusts():
    """"Always trust mods from this host": only for this very host, only for mods without graphics and engine code, and it can be taken back."""
    def mod(name, brings=''):
        return "{ 'id': 'eve.%s', 'version': '1.0.0', 'hash': 'b2:%s', 'bytes': 10, 'name': '%s', 'author': 'Eve', 'brings': '%s' }" % (name, name.encode().hex().ljust(64, '0'), name, brings)
    fake = lambda *mods: "fake { 'name': 'Eve', 'mods': [" + ', '.join(mods) + "], 'choices': {} }\n"
    eve, twin = 'ab' * 32, 'cd' * 32
    away = 'leave\nframe 3\n'
    script = (f'say == nobody\n{fake(mod("one", "code"))}until shown The world of Eve\npage\npress Not now\nframe 3\n'          # nobody can say who the host is
              f'key {eve}\nsay == no\n{fake(mod("one", "code"), mod("two"))}until shown The world of Eve\npress Always trust mods from Eve\nframe 2\npage\npress Not now\nframe 3\n'      # ticked, but then no
              f'say == yes\n{fake(mod("one", "code"))}until shown The world of Eve\npage\npress Always trust mods from Eve\nframe 2\npress Join\nuntil shown Fetching mods\n{away}'
              f'say == trusted\n{fake(mod("three", "code"))}until shown Fetching mods\npage\n{away}'
              f'say == warned\n{fake(mod("four", "code shaders"))}until shown The world of Eve\npage\n{away}{fake(mod("five", "patches"))}until shown The world of Eve\npage\n{away}'
              f'key {twin}\nsay == twin\n{fake(mod("six", "code"))}until shown The world of Eve\npage\n{away}frame 60\nfile mods.json\n')
    box, program = begin('trust', 'Ben', script, {})
    first, _, wrong = end('trust', 'Ben', box, program)
    assert not wrong, wrong
    script = (f'key {eve}\nsay == again\n{fake(mod("seven", "code"))}until shown Fetching mods\npage\n{away}'
              f'open yes\ngo packs\nframe 3\npage\npress Stop trusting the mods of Eve\nframe 3\nsay == back\npage\nopen no\n{fake(mod("eight", "code"))}until shown The world of Eve\npage\n{away}frame 60\nfile mods.json\n')
    box, program = begin('trust', 'Ben', script, {}, keep=True)
    second, _, wrong = end('trust', 'Ben', box, program)
    assert not wrong, wrong
    at = {mark: '\n'.join(after(said, f'== {mark}')) for said, marks in ((first, ('nobody', 'no', 'yes', 'trusted', 'warned', 'twin')), (second, ('again', 'back'))) for mark in marks}
    tick, still = '  | toggle Always trust mods from Eve', 'still ask.'
    assert tick not in at['nobody'], 'a name alone is easy to copy'
    assert f'{tick} (on)' in at['no'] and still in at['no'] and tick in at['yes'] and f'{tick} (on)' not in at['yes'], at['yes']
    assert 'The world of' not in at['trusted'] and 'Fetching mods. Still missing: 1' in at['trusted'] and 'fetches a file' in at['trusted'], at['trusted']
    assert 'four uses its own graphics code.' in at['warned'] and 'five changes the engine.' in at['warned'] and tick not in at['warned'] and 'fetches a file' not in at['warned'], at['warned']
    assert tick in at['twin'] and 'fetches a file' not in at['twin'], 'another host with the same name'
    assert eve in at['twin'] and twin not in at['twin'], at['twin']
    assert 'The world of' not in at['again'].split('button Stop trusting')[0] and 'fetches a file' in at['again'], at['again']
    assert 'you are asked about new mods again' in at['back'] and 'button Stop trusting' not in at['back'] and tick in at['back'] and eve not in at['back'], at['back']
    return 'a trusted host is not asked about again: only this very host, never for graphics or engine code, also after a restart, and it can be taken back'


ALL = [visit, takes_over, harm, remembers, trusts]

if __name__ == '__main__':
    try:
        bridge_test.program('together', doubles.TOGETHER, OUT)
        with concurrent.futures.ThreadPoolExecutor(1 if '--show' in sys.argv else 2) as pool:
            for done in [pool.submit(check) for check in ALL]:
                print('ok     ', done.result(), flush=True)
        print('ok')
    except steps.Failed as problem:
        sys.exit(f'FAILED\n{problem}')
    except AssertionError as problem:
        sys.exit(f'FAILED\n{problem}')
