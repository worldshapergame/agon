#!/usr/bin/env python3
"""The whole game with real mods (WS2), in a real window, used like a player would: turn mods on, play, save a changed file, make a mistake,
close, and start again. Nothing is a double here: the real pages, the real compiler, the real world file.

It needs the program with the mod compiler beside it (docs/status/ws2-build.patch, for WS1). Without it, it says so and tests nothing.

  whole_test.py --show      also prints the log of the game
  whole_test.py --pictures  also saves what the window showed, in build/mod/test/whole"""
import os
import re
import shutil
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path[:0] = [str(ROOT / 'tools'), str(ROOT / 'scripts')]
import build_pc
import program
import steps

if sys.platform != 'linux':
    print('not tested: needs Linux, the window is on an X server without a monitor')
    sys.exit(0)
if '-DAGON_MODS' not in program.OPTIMISE:
    print('not tested: this program is built without mods (docs/status/ws2-build.patch is not in scripts/ yet)')
    sys.exit(0)
import screenshot

OUT = steps.BUILD / 'mod/test/whole'
FILES = OUT / 'agon'
SHOW = '--show' in sys.argv
GAME = steps.BUILD / 'pc/linux/agon'

# What this mod sees, it writes into the log. {0} is what the test changes later.
WORLD = '''
struct State {{ ticks: i64 = 0, gravity: f64 = 0.0, ball: agon::ShapeId = agon::ShapeId {{ .. }}, from: i64 = 0 }}
fn place() -> agon::Pos {{ return agon::pos(100.0, 500.0, 100.0); }}
fn on_start(s: State&) {{ agon::log("starts with ", s.ticks); s.from = s.ticks; }}
fn on_tick(s: State&, t: agon::Tick) {{
    s.ticks += 1;
    let played = s.ticks - s.from;
    let now = agon::rule("gravity");
    if now != s.gravity {{ s.gravity = now; agon::log("gravity ", now); }}
    if played == 5 {{ agon::log("water boils at ", agon::value(agon::material("water"), "boil_start")); }}
    if played == 6 {{ agon::log("before ", agon::surface(place())); s.ball = agon::build(agon::Shape.Ball {{ radius: 2.0 }}, place(), "iron"); }}
    if played == 20 {{ agon::log("with a ball ", agon::surface(place())); agon::remove(s.ball); }}
    if played == 35 {{ agon::log("without it ", agon::surface(place())); }}
    if s.ticks % 30 == 0 {{ agon::log("{0} ", s.ticks); }}
}}
fn on_message(s: State&, m: agon::Message, t: agon::Tick) {{ agon::log("heard ", str(m.name, " ", m.value)); }}
fn on_stop(s: State&) {{ agon::log("stops at ", s.ticks); }}
'''
# A panel with a button that tells the world something. And the time between two pictures, as a player notices it: the longest of every
# half second.
SCREEN = '''
struct Local { longest: f64 = 0.0, last: f64 = 0.0, told: f64 = 0.0 }
fn on_ui(l: Local&, ui: agon::Ui&, f: agon::Frame) {
    ui.card("Probe") { if ui.button("Tell the world") { agon::send("hello", 42.0); } }
    if l.last > 0.0 && f.seconds - l.last > l.longest { l.longest = f.seconds - l.last; }
    l.last = f.seconds;
    if f.seconds - l.told > 0.5 { agon::log("longest picture ", l.longest * 1000.0); l.longest = 0.0; l.told = f.seconds; }
}
'''
# Bands of light in the sky: a shader hook. {0} is what the test changes later.
SKY = '''void mod_sky(inout Bands b, vec3 dir) {{
    float light = 2.5 * smoothstep(0.2, 1.0, sin(dir.x * 7.0)) * smoothstep(0.02, 0.3, dir.y);
    b[0].w *= 1.0 + {0};
}}
'''
done = 0
notes = []
SLOW = float(os.environ.get('AGON_SLOW', 1))            # on a slow computer: so many times longer waits


def well(what, right, *more):
    global done
    assert right, f'{what}: ' + ' '.join(str(m) for m in more)
    done += 1
    print(f'  {what}', *more, flush=True)


def made():
    """Everything the compiler made so far, with the time when."""
    return {f.name: f.stat().st_mtime_ns for f in (FILES / 'cache/code').rglob('*') if f.is_file()}


def number(line):
    return float(re.search(r'(-?[\d.]+)[^\d]*$', line)[1])


class Play:
    """One start of the game, with its files in this folder."""
    def __init__(self, files=FILES, size=(900, 700)):
        self.files = files
        self.game = screenshot.Game(size, 1.0, files, program=GAME, validate=False)
        self.born, self.code = time.time(), None

    def __enter__(self):
        return self

    def __exit__(self, kind, *_):
        if kind:
            self.picture(f'stopped-{self.files.name}')
        self.close()
        if SHOW or kind:
            print('\n'.join(line for line in self.game.lines if '\t' not in line and 'buttons:' not in line))

    def close(self):                                               # a window can only be closed once
        if self.code is None:
            self.code = self.game.close()
        return self.code

    def picture(self, name):
        if '--pictures' in sys.argv or name.startswith('stopped'):
            w, h, rgb = self.game.shot()
            OUT.mkdir(parents=True, exist_ok=True)                 # a test that only borrows this class has not made it
            (OUT / f'{name}.png').write_bytes(screenshot.png(w, h, rgb))

    def until(self, what, text, seconds=15):
        end = time.time() + seconds * SLOW
        while not (got := what()):
            assert time.time() < end and not self.game.over(), f'waited in vain for {text}; there are {list(self.game.buttons())}'
            time.sleep(0.01)
        return got

    def says(self, text, seconds=15, after=0):
        """The first line of the log with this text, from line number `after` on."""
        def look():
            return next((line for line in self.game.lines[after:] if text in line), '')
        return self.until(look, f'the log line "{text}"', seconds)

    def has(self, start):
        return next((at for name, at in self.game.buttons().items() if name.startswith(start)), None)

    def start(self):
        """From the start page into the world. Its answer: when it was tapped."""
        self.until(lambda: self.has('Start') or self.has('Continue'), 'the start page', 60)
        self.until(lambda: list(self.files.glob('worlds/*.agon')), 'the first world', 30)
        self.until(lambda: any('ask.comp' in line for line in self.game.lines) or time.time() > self.born + 6 * SLOW, 'the shaders', 30)       # taps get lost meanwhile
        gone = lambda: not (self.has('Start') or self.has('Continue'))
        for turn in range(4):                                     # on a computer without a graphics chip one picture can take seconds, and a tap in it gets lost
            begun = time.time()
            self.game.tap('Continue' if self.has('Continue') else 'Start')
            while time.time() < begun + 4 and not gone():
                time.sleep(0.01)
            if gone():
                return begun
            print('  NOTE: the start page did not hear a tap; tapped again')
        raise AssertionError(f'the start page stays; there are {list(self.game.buttons())}')

    def marks(self):
        """Everything that can be tapped now, from top to bottom, also when two have the same name."""
        lines = self.game.lines[:]
        last = max(i for i, line in enumerate(lines) if line.endswith('buttons:'))
        found = [re.search(r'^(?:agon: |[DIWE] )(.*?) \t(-?\d+) (-?\d+)$', line) for line in lines[last + 1:]]
        return sorted(((m[1], int(m[2]), int(m[3])) for m in found if m), key=lambda m: m[2])

    def answer(self, does, most=8):
        """Does something, and waits until other buttons are there. Without a graphics chip a picture of the land takes a second and the first one several:
        who presses a key again meanwhile closes the page that he has just opened."""
        before, begun = self.game.buttons(), time.time()
        does()
        time.sleep(0.4)
        while self.game.buttons() == before and time.time() < begun + most * SLOW:
            time.sleep(0.05)

    def page(self):
        """From wherever we are to the page Mods."""
        for _ in range(6):
            if self.has('Sort: '):
                return
            if self.has('Mods'):
                self.answer(lambda: self.game.tap('Mods'))
            else:
                self.answer(lambda: self.game.key('Escape'))
        raise AssertionError(f'the page Mods does not open; there are {list(self.game.buttons())}')

    def world(self):
        """No page is open: only the world and what mods draw."""
        for _ in range(6):
            if not self.has('x') or not (self.has('Mods') or self.has('Sort: ') or self.has('Back')):
                return
            self.answer(lambda: self.game.key('Escape'))

    def turn_on(self, title, word):
        self.page()
        x, y = self.has('Search')
        self.game.tap(x, y + 16)
        for _ in range(12):
            self.game.key('BackSpace')
        self.game.type(word)
        x, y = self.until(lambda: self.has(title), f'the mod "{title}"')
        time.sleep(0.3)
        x, y = self.has(title)
        self.game.press(x + 150, y)
        time.sleep(0.2)
        begun, line = time.time(), len(self.game.lines)
        self.game.release()
        time.sleep(0.1)                                            # an Escape in the same picture would come first
        return begun, line


def main():
    build_pc.linux()                                               # does nothing when it is fresh
    shutil.rmtree(OUT, ignore_errors=True)
    probe = FILES / 'mods/me.probe'
    probe.mkdir(parents=True)
    (probe / 'world.goose').write_text(WORLD.format('ticks'))
    (probe / 'screen.goose').write_text(SCREEN)
    for name, folder in (('me.small-game', 'small_game'), ('me.world-rules', 'world_rules')):
        shutil.copytree(ROOT / 'mods/sdk/templates' / folder, FILES / 'mods' / name)

    with Play() as p:
        game = p.game
        p.start()
        p.page()
        well('the page Mods opens in the real game, and lists no mistake of the game itself', not p.has('Conflicts'))
        p.picture('page')

        begun, line = p.turn_on('probe', 'probe')
        p.says('me.probe: starts with 0', after=line)
        well('a mod turned on for the first time runs after', True, f'{(time.time() - begun) * 1000:.0f} ms (compiled by agonc)')
        well('it reads the gravity of the world:', number(p.says('me.probe: gravity')) == 9.81, 9.81)
        boils = number(p.says('me.probe: water boils at'))
        if boils == 0:
            notes.append('materials have no names yet: matter::reload does not read the folder matter/ (WS4, step 5d)')
        else:
            well('it reads a value of a material: water boils at', abs(boils - 373.15) < 0.001, f'{boils:.2f} K')
            before, ball, after = (number(p.says(f'me.probe: {t}')) for t in ('before', 'with a ball', 'without it'))
            well('it builds a ball of 2 m, and takes it away: distance to the surface', abs(ball + 2.0) < 0.1 and before == after and before > 0.0, before, ball, after)

        begun, line = p.turn_on('World rules', 'rules')
        rule = p.says('me.probe: gravity', after=line)
        well('a mod with rules changes the running world after', number(rule) == 3.7, f'{(time.time() - begun) * 1000:.0f} ms: gravity', number(rule))
        time.sleep(1.2)
        longest = max(number(x) for x in game.lines[line:] if 'longest picture' in x)
        well('the longest picture while it was turned on:', True, f'{longest:.0f} ms')
        if longest > 300:
            notes.append(f'a picture took {longest:.0f} ms when only rules changed')

        p.turn_on('Small game', 'small')
        p.world()
        at = p.until(lambda: p.has('Tell the world'), 'the button of a mod')
        time.sleep(0.5)
        p.picture('panels')
        rows = p.marks()
        below = [y for name, _, y in rows if name == 'x' and y > at[1]]
        well('two panels of mods do not cover each other: button until, next panel from', below and min(below) - 28 > at[1] + 24, at[1] + 24, min(below) - 28)
        line, begun = len(game.lines), time.time()
        game.tap(*at)
        well('a mod draws its own panel, and its button tells the world:', p.says('me.probe: heard', after=line).endswith('heard hello 42.0'), 'hello 42.0')
        game.move(450, 400)
        time.sleep(0.5)
        if p.has('Begin here'):
            game.tap('Begin here')
            time.sleep(1.5)
            well('the small game begins', not p.has('Begin here'))
        else:
            notes.append('nobody says yet which place is under the mouse (build, WS7): the small game shows its points, but no "Begin here"')

        # A file of a running mod is saved: it goes on with what it remembers.
        line, begun = len(game.lines), time.time()
        (probe / 'world.goose').write_text(WORLD.format('changed'))
        now = number(p.says('me.probe: changed', after=line))
        took = time.time() - begun
        well('a saved file takes effect after', now > 60, f'{took * 1000:.0f} ms (up to 500 of them until it writes), and it remembers: tick {now:.0f}')

        # A mistake: the old code goes on, and the page says where it is.
        line = len(game.lines)
        (probe / 'world.goose').write_text(WORLD.format('broken') + 'fn oops() { let x: i32 = "text"; }\n')
        said = p.says('world.goose line', after=line)
        well('a mistake is named:', 'probe' in said, said.split('agon: ', 1)[-1])
        line = len(game.lines)
        p.says('me.probe: changed', after=line)
        p.page()
        well('the old code goes on, and the page counts', p.until(lambda: p.has('Conflicts and mistakes: 1'), 'the count of mistakes'), '1 mistake')
        (probe / 'world.goose').write_text(WORLD.format('repaired'))
        p.says('me.probe: repaired', after=line)
        p.until(lambda: not p.has('Conflicts'), 'a page without mistakes')
        well('repaired: the page counts none', True)

        # A mod with a shader hook: the player says yes, the engine's shaders are built again with it, and its mistakes are named.
        if (ROOT / 'shaders/mod/sky.glsl').exists():
            (sky := FILES / 'mods/me.aurora/shaders').mkdir(parents=True)
            (sky / 'sky.glsl').write_text(SKY.format('light'))
            time.sleep(0.5)                                        # it is noticed after 0.2 s
            p.turn_on('aurora', 'aurora')
            at = p.until(lambda: p.has('Turn on'), 'the question before graphics code runs')
            p.picture('graphics-question')
            line, begun = len(game.lines), time.time()
            game.tap(*at)
            said = p.says('graphics code of mods', 30, line)
            well('a shader hook is in the picture after', int(re.search(r'(\d+) shaders', said)[1]) > 0, f'{(time.time() - begun) * 1000:.0f} ms:', said.split('agon: ', 1)[-1])
            line = len(game.lines)
            (sky / 'sky.glsl').write_text(SKY.format('lihgt'))
            said = p.says('sky.glsl line', 20, line)
            well('a mistake in a hook is named:', 'there is no lihgt here' in said, said.split('agon: ', 1)[-1])
            line, begun = len(game.lines), time.time()
            (sky / 'sky.glsl').write_text(SKY.format('light * 2.0'))
            p.until(lambda: any(re.search(r'graphics code of mods: [1-9]', x) for x in game.lines[line:]), 'the repaired hook', 30)       # "0 shaders" may still come from the mistake
            well('repaired: the hook is in the picture again after', True, f'{(time.time() - begun) * 1000:.0f} ms')
        else:
            notes.append('no shader of the engine has a hook yet (docs/status/ws2-for-ws6.patch)')
        code = p.close()
        stopped = number(p.says('me.probe: stops at', 1)) if any('stops at' in x for x in game.lines) else -1
        well('the game closes, and the mod heard of it: tick', code == 0 and stopped > 0, f'{stopped:.0f}')

    kept = made()
    with Play() as p:
        begun = p.start()
        again = number(p.says('me.probe: starts with', 30))
        well('started again: the mods are on, and the world remembers: tick', stopped - 2 <= again <= stopped, f'{again:.0f}')
        well('nothing was compiled again:', made() == kept, f'it ran {(time.time() - begun) * 1000:.0f} ms after the tap')
        code = p.close()
        well('and closes again with exit code', code == 0, code)
        well('a start that was closed so soon does not count as a crash', not (FILES / 'cache/starting').exists())
    for note in notes:
        print(f'  NOTE: {note}')
    print(f'the whole game with mods: {done} checks passed' + (f', {len(notes)} notes' if notes else ''))


if __name__ == '__main__':
    main()
