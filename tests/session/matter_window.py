#!/usr/bin/env python3
"""The whole game in a window (WS8): water and sand are poured, a hole is dug, the player taps "Save now", goes on, closes the game, and opens the world again as it was saved.
A small mod does the pouring, because the game has no tool for it yet (src/build), and writes down what lies there in every tenth tick: how much of each material, and a number over every cell.
After opening, the same ticks must have the same numbers as before. Pictures in build/mod/test/matter. Not one of the tests that always run: it takes about two minutes.
tests/session/matter_test.goose compares every single bit of matter; this one goes the way of a player.

  python3 scripts/build_pc.py linux, then python3 tests/session/matter_window.py"""
import re
import shutil
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
sys.path[:0] = [str(ROOT / 'tests/mods'), str(ROOT / 'tools'), str(ROOT / 'scripts')]
import whole_test as whole
import screenshot
import steps

OUT = steps.BUILD / 'mod/test/matter'
WORLD = '''// Two fountains, one of water and one of sand, that meet; in every round a ball of it is taken out. Beside them a block of granite, and a hole in it.
// (Poured matter does not find the ground yet, WS4 knows: it falls through. So the matter that counts here is in the air.)
struct State { begun: i64 = 0, high: f64 = 0.0 }
fn at(s: const State&, x: f64, y: f64, z: f64) -> agon::Pos { return agon::pos(x, s.high + y, z); }
fn on_tick(s: State&, t: agon::Tick) {
    if s.begun == 0 {
        s.begun = t.number;
        s.high = 40.0 - agon::surface(agon::pos(0.0, 40.0, 0.0)) + 6.0;
        agon::build(agon::Shape.Block { size: agon::dir(4.0, 1.0, 4.0), round: 0.0 }, at(s, 0.0, -1.0, 0.0), "granite");
    }
    let n = t.number - s.begun;
    if n % 40 == 0 { agon::pour(at(s, 0.5, 0.6, 0.0), 0.35, "water", 290.0, agon::dir(-0.5, 4.0, 0.0)); }
    if n % 40 == 10 { agon::pour(at(s, -0.5, 0.6, 0.0), 0.35, "sand", 300.0, agon::dir(0.5, 4.0, 0.0)); }
    if n % 40 == 30 { agon::take(at(s, 0.0, 1.4, 0.0), 0.2); }
    if n == 60 { agon::carve(agon::Shape.Ball { radius: 0.6 }, at(s, 2.0, -0.6, 0.0)); agon::log("dug at ", t.number); }
    if t.number % 10 != 0 { return; }
    var water: f64 = 0.0;  var sand: f64 = 0.0;  var h: u64 = 7;
    let is_water = agon::material("water").id;  let is_sand = agon::material("sand").id;
    for x in -14..14 { for y in -14..18 { for z in -10..10 {
        let c = agon::look(at(s, x * 0.125, y * 0.125, z * 0.125));
        if c.solid || c.fill <= 0.0 { continue; }
        if c.material.id == is_water { water += c.fill; }
        if c.material.id == is_sand { sand += c.fill; }
        h = (h ^ (c.fill * 4096.0) as! u64 ^ ((c.temperature * 64.0) as! u64 << 16) ^ (((x + 14) * 1000 + (y + 14) * 30 + z + 10) as u64 << 34)) * 1099511628211;
        h = h ^ (h >> 29);
    } } }
    agon::log("stock ", str(t.number, " water ", water, " sand ", sand, " all ", h));
}
'''


def stocks(play):
    """{tick: (water, sand, number over all cells)}"""
    found = (re.search(r'stock (\d+) water ([\d.e+-]+) sand ([\d.e+-]+) all (\d+)', line) for line in play.game.lines)
    return {int(m[1]): (float(m[2]), float(m[3]), m[4]) for m in found if m}


def picture(play, name):
    (OUT / f'{name}.png').write_bytes(screenshot.png(*play.game.shot()))


def main():
    shutil.rmtree(OUT, ignore_errors=True)
    files = OUT / 'agon'
    mod = files / 'mods/me.pourer'
    mod.mkdir(parents=True)
    (mod / 'mod.json').write_text('{ "name": "Pourer", "author": "WS8", "version": "1.0.0" }')
    (mod / 'world.goose').write_text(WORLD)
    with whole.Play(files, (390, 700)) as p:
        p.start()
        p.turn_on('Pourer', 'pour')
        p.world()
        dug = int(re.search(r'dug at (\d+)', p.says('dug at', 180))[1])
        p.until(lambda: max(stocks(p), default=0) > dug + 20, 'the matter after digging', 60)
        picture(p, '1-dug')
        for _ in range(6):
            if p.has('Save now'):
                break
            p.answer(lambda: p.game.key('Escape'))
        world = next(files.glob('worlds/*.agon'))
        was = world.stat().st_mtime_ns, world.stat().st_size
        p.game.tap('Save now')
        p.until(lambda: (world.stat().st_mtime_ns, world.stat().st_size) != was, 'the saved file', 60)
        time.sleep(1.5)
        copy = OUT / 'saved.agon'
        shutil.copy(world, copy)
        saved = max(stocks(p))
        p.until(lambda: max(stocks(p)) > saved + 60, 'a second more', 120)
        before = stocks(p)
        code = p.close()
        print(f'  water and sand were poured, something was dug at tick {dug}, saved at about tick {saved} ({copy.stat().st_size} bytes), closed with exit code {code}', flush=True)
    shutil.copy(copy, world)                                       # as it was after "Save now": closing has saved once more
    with whole.Play(files, (390, 700)) as p:
        p.start()
        p.until(lambda: len(set(stocks(p)) & set(before)) >= 4, 'the same ticks once more', 180)
        picture(p, '2-opened-again')
        after = stocks(p)
        both = sorted(set(after) & set(before))
        for t in both:
            print(f'  tick {t}: before {before[t][0]:.2f} water {before[t][1]:.2f} sand, opened again {after[t][0]:.2f} and {after[t][1]:.2f}: {"every cell the same" if before[t] == after[t] else "NOT the same"}')
        assert all(before[t] == after[t] for t in both) and before[both[0]][0] > 0 and before[both[0]][1] > 0
        assert not any('dug at' in x for x in p.game.lines), 'the mod began again'
        assert p.close() == 0
    print(f'the matter is the same after opening again, in {len(both)} of {len(both)} compared ticks')


if __name__ == '__main__':
    main()
