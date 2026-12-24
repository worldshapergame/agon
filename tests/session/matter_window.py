#!/usr/bin/env python3
"""The whole game in a window (WS8): water and sand are poured, a hole is dug, the player taps "Save now" while it flies, closes the game, opens the world again, and saves once more a little later.
Then tests/session/matter_look.goose opens the first file, lets the same ticks pass and compares it with the second one: every bit of loose matter has to be the same, its place, speed, heat, weight and material.
A small mod does the pouring, because the game has no tool for it yet (src/build). Pictures in build/mod/test/matter. Not one of the tests that always run: it opens two windows and takes about a minute.

  python3 tests/session/matter_window.py"""
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path[:0] = [str(ROOT / 'tests/mods'), str(ROOT / 'tools'), str(ROOT / 'scripts')]
import contracts
import fetch_toolchain
import screenshot
import steps
import test
import whole_test as whole

OUT = steps.BUILD / 'mod/test/matter'
WORLD = '''// A block of granite with a hole in it, and beside it two balls of water and two of sand that are thrown up and meet in the air. A piece is taken out of them.
// (Poured matter does not find the ground yet, WS4 knows: it falls through. So it is thrown, and the world is saved while it flies.)
struct State { begun: i64 = 0, high: f64 = 0.0 }
fn at(s: const State&, x: f64, y: f64, z: f64) -> agon::Pos { return agon::pos(x, s.high + y, z); }
fn on_tick(s: State&, t: agon::Tick) {
    if s.begun == 0 {
        s.begun = t.number;
        s.high = 40.0 - agon::surface(agon::pos(0.0, 40.0, 0.0)) + 6.0;
        agon::build(agon::Shape.Block { size: agon::dir(4.0, 1.0, 4.0), round: 0.0 }, at(s, 0.0, -1.0, 0.0), "granite");
    }
    let n = t.number - s.begun;
    if n == 20 { agon::carve(agon::Shape.Ball { radius: 0.6 }, at(s, 2.0, -0.6, 0.0)); agon::log("dug at ", t.number); }
    if n == 100 || n == 120 { agon::pour(at(s, 0.6, 1.0, 0.0), 0.2, "water", 290.0, agon::dir(-1.0, 6.0, 0.0)); agon::pour(at(s, -0.6, 1.0, 0.0), 0.2, "sand", 300.0, agon::dir(1.0, 6.0, 0.0)); agon::log("poured at ", t.number); }
    if n == 124 { agon::take(at(s, -0.5, 1.4, 0.0), 0.12); }
}
'''


def picture(play, name):
    (OUT / f'{name}.png').write_bytes(screenshot.png(*play.game.shot()))


def saves(play, files):
    """Taps "Save now" and waits for the file. The answer: the file."""
    world = next(files.glob('worlds/*.agon'))
    for _ in range(6):
        if play.has('Save now'):
            break
        play.answer(lambda: play.game.key('Escape'))
    was = (world.stat().st_mtime_ns, world.stat().st_size)
    play.game.tap('Save now')
    play.until(lambda: (world.stat().st_mtime_ns, world.stat().st_size) != was, 'the saved file', 60)
    time.sleep(0.3)
    return world


def main():
    with fetch_toolchain.heavy():
        contracts.tree()
        look = test.compile_goose(ROOT / 'tests/session/matter_look.goose', test.OUT / 'session-matter_look', test.prepare())
    shutil.rmtree(OUT, ignore_errors=True)
    files, run = OUT / 'agon', OUT / 'run'
    run.mkdir(parents=True)
    (OUT / 'assets').symlink_to(steps.BUILD / 'assets')
    mod = files / 'mods/me.pourer'
    mod.mkdir(parents=True)
    (mod / 'mod.json').write_text('{ "name": "Pourer", "author": "WS8", "version": "1.0.0" }')
    (mod / 'world.goose').write_text(WORLD)
    with whole.Play(files, (390, 700)) as p:
        p.start()
        p.turn_on('Pourer', 'pour')
        p.world()
        p.until(lambda: sum('poured at' in x for x in p.game.lines) == 2, 'both balls', 180)
        world = saves(p, files)
        picture(p, '1-saved')
        shutil.copy(world, run / 'a.agon')
        ticks = re.findall(r'(dug|poured) at (\d+)', '\n'.join(p.game.lines))
        print(f'  {ticks}; "Save now": {world.stat().st_size} bytes; closed with exit code {p.close()}', flush=True)
    shutil.copy(run / 'a.agon', world)                             # as it was after "Save now": closing has saved once more
    with whole.Play(files, (390, 700)) as p:
        p.start()
        time.sleep(1)
        shutil.copy(saves(p, files), run / 'b.agon')
        picture(p, '2-opened-again')
        assert not any('dug at' in x or 'poured at' in x for x in p.game.lines), 'the mod began again'
        assert p.close() == 0
    done = subprocess.run([str(look)], cwd=run, env=test.environment(OUT / 'files'), capture_output=True, text=True, errors='replace', timeout=300)
    print('\n'.join('  ' + x for x in (done.stdout + done.stderr).splitlines() if not x.startswith('agon:') or 'error' in x.lower()))
    assert done.returncode == 0 and 'every bit is the same' in done.stdout
    print('the matter is the same after opening again')


if __name__ == '__main__':
    main()
