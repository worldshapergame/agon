// tests/sandbox/full_test.goose (sandbox): a tray that is nearly full, and somebody goes on with the largest brush until no more goes in. Nothing may run out in the solver, the number of particles stays where it
// should, and the screen says why nothing comes any more. After "Clear" everything is as before.
import core from "../../src/core";   import host from "../../src/host";   import gfx from "../../src/gfx";
import data from "../../src/data";   import world from "../../src/world";   import solid from "../../src/solid";   import matter from "../../src/matter";
import sandbox from "../../src/sandbox";
import finger;
import std;
extern fn c_close() = "gfx_close";

fn main() {
    finger::start();
    finger::press(sandbox::Act.Clear);  finger::press(sandbox::Act.Size);  assert(finger::s.size == 2);
    sandbox::lay(sandbox::stuff, 0.0, 0.0, 0.0, 24.0, 7.0, 18.0, "water");          // nearly full at once: a finger would need a minute for it
    finger::frames(6);
    print("before: ", sandbox::stuff.last.particles, " particles");
    var lumps = 0;
    while finger::s.full <= 0.0 && lumps < 6 {
        finger::choose(if lumps % 3 == 0 { "Granite" } else if lumps % 3 == 1 { "Rubber" } else { "Ice" });
        finger::stroke(4.0 + (lumps % 5) * 4.0, 3.5, 4.0 + (lumps % 5) * 4.0, 14.5, 12);
        lumps += 1;
        assert(sandbox::stuff.last.faults == 0);
    }
    finger::frames(12);
    let l = sandbox::stuff.last;
    print("full after ", lumps, " strokes: ", l.particles, " particles, bricks ", l.bricks, ", faults ", l.faults, ", solids so far ", sandbox::stuff.pieces);
    finger::picture("full.png");
    assert(l.faults == 0 && l.particles > 15000 && l.particles < sandbox::MOST_MATTER + 3000);
    finger::press(sandbox::Act.Clear);  finger::frames(10);
    assert(sandbox::stuff.last.particles == 0 && sandbox::stuff.last.faults == 0);
    finger::choose("Water");  finger::stroke(14.0, 9.0, 18.0, 9.0, 20);
    assert(finger::many("water") > 100 && finger::s.full <= 0.0);
    c_close();
}
