// tests/matter/rest_test.goose (WS4): matter that does not move costs nothing, and nobody can tell the difference afterwards.
// 1. Two scenes at rest, one of cells of 6 cm and the bay of 50 cm (bay.goose): work and time per tick before and after everything fell asleep.
// 2. What wakes it: a stone that falls in, a wall that is taken away. Then it goes on as matter does. The same story runs as it is; with
//    the particles in another order; and so that nobody leaves the list of particles, but is only held. All have the same hash all the way.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import bay;
import std;
extern fn c_close() = "gfx_close";

fn still_life(m: matter::Matter&, wide: i32) { // a basin of water, a tray of sand, a cube of rubber and one of stone. wide: of the water, in half cells
    for name in ["water", "sand", "rubber", "stone"] { m.recipes.push(matter::test_recipe(name)); }
    let z = wide * 0.03125;
    matter::ground_box(m, [-3.0, -1.0, -3.0], [4.0, 0.0, 5.0]);
    matter::ground_box(m, [-0.125, 0.0, -0.125], [0.0, 1.0, z + 0.125]);  matter::ground_box(m, [1.0, 0.0, -0.125], [1.125, 1.0, z + 0.125]);
    matter::ground_box(m, [-0.125, 0.0, -0.125], [1.125, 1.0, 0.0]);  matter::ground_box(m, [-0.125, 0.0, z], [1.125, 1.0, z + 0.125]);
    matter::ground_box(m, [0.0, 0.0, 2.0], [0.25, 0.5, 3.0]);  matter::ground_box(m, [0.75, 0.0, 2.0], [1.0, 0.5, 3.0]);
    matter::ground_box(m, [0.0, 0.0, 2.0], [1.0, 0.5, 2.25]);  matter::ground_box(m, [0.0, 0.0, 2.75], [1.0, 0.5, 3.0]);
    var water: i32[3] = [32, 8, wide];
    matter::place_box(m, 0, [0, 0, 0], water, 0, 293.0);
    matter::place_box(m, 0, [10, 0, 74], [12, 12, 12], 1, 293.0);
    matter::place_box(m, 0, [48, 0, 64], [8, 8, 8], 2, 293.0);
    matter::place_box(m, 0, [64, 0, 64], [8, 8, 8], 3, 293.0);
}
struct Mean { ms: f64 = 0.0, work: matter::Work = matter::Work { .. } }
fn mean_of(m: matter::Matter&, from: i64, ticks: i64) -> Mean {
    var one = Mean { .. };
    for t in from..from + ticks {
        let start = host::now_ms();
        one.work = matter::tick_whole(m, t, false);
        one.ms += (host::now_ms() - start) / ticks;
        assert(one.work.faults == 0);
    }
    return one;
}
fn tell(name: const u8[:], when: const u8[:], one: const Mean&) {
    let w .= one.work;
    print(name, ", ", when, ": ", one.ms, " ms per tick here; of ", w.particles, " particles ", w.awake, " awake, ", w.held, " held, ", w.asleep, " skipped; cells in use ", w.cells, ", images ", w.images);
}
fn falls_asleep(m: matter::Matter&, name: const u8[:], before: i64) {
    m.rests = false;
    mean_of(m, 0, before);
    let one = mean_of(m, before, 20);
    tell(name, "nothing may rest", one);
    m.rests = true;
    var t = before + 20;
    var asleep: i32 = 0;
    while asleep < one.work.particles && t < before + 500 { asleep = matter::tick_whole(m, t, false).asleep;  t += 1; }
    print("    all of it sleeps after ", (t - before - 20) / 60.0, " s more");
    let two = mean_of(m, t, 60);
    tell(name, "as it is now", two);
    assert(two.work.asleep == one.work.particles && two.work.steps == 0 && two.work.cells == 0 && two.ms < one.ms * 0.05);
}
fn mass_of(m: matter::Matter&, recipe: u32) -> i64, f64 {          // units, and the share of them outside of the basin
    var bits: matter::Bit[>..] = [];  var words: i32[>..] = [];
    matter::look(m, bits, words);
    var all: i64 = 0;  var out: i64 = 0;
    for b in bits { if b.recipe == recipe { all += b.mass as i64 << (3 * b.level) as u32;  if b.at[0] > 1.125 { out += b.mass as i64 << (3 * b.level) as u32; } } }
    return all, out as f64 / matter::most(all, 1.0);
}
// The story: it falls asleep; a stone falls into the water; one wall of the basin goes away.
fn story(m: matter::Matter&, name: const u8[:], mixed: bool, hashes: u64[>..]&) {
    still_life(m, 12);
    if mixed { matter::births_mix(m); }
    var line: u8[>..] = [];
    var had: i64 = 0;
    var least = 0;
    for t: i64 in 0..340 {
        if t == 180 {
            matter::place_box(m, 0, [12, 24, 4], [4, 4, 4], 3, 293.0);
            if mixed { matter::births_mix(m); }
        }
        if t == 240 { matter::ground_box(m, [1.0, 0.0, 0.0], [1.125, 1.0, 0.375], 0, world::EditOp.Remove); }
        let work = matter::tick_whole(m, t, t % 10 == 9);
        if work.faults != 0 { print("FAULTS ", work.faults, " in tick ", t, ", particles ", work.particles, ", awake ", work.awake, ", bricks ", work.bricks); assert(false); }
        if t % 10 == 9 { hashes.push(work.hash);  if t % 30 == 29 { line.append(str(" ", t, ": ", work.awake, "/", work.held, "/", work.asleep)); } }
        if t == 179 { let all, out = mass_of(m, 0);  had = all;  assert(out == 0.0);  if m.rests && m.sleeps { assert(work.asleep == work.particles); } }
        if t == 230 { assert(work.awake > 1000 && work.awake < work.particles); }        // the water, but not what stands far from it
    }
    let all, out = mass_of(m, 0);
    print(name, ", awake/held/asleep:", line);
    print("    water ", had, " units before, ", all, " after; ", out * 100.0, " % of it ran out of the basin in 1.7 s");
    assert(all == had && out > 0.3);
}
fn main() {
    assert(gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    still_life(m, 32);
    matter::place_box(m, 0, [8, 10, 8], [8, 8, 8], 0, 293.0);     // and a little that falls in
    falls_asleep(m, "still life, cells of 6 cm", 40);
    matter::solver_close(m);
    var n = matter::Matter { .. };
    matter::create(n, 10000);
    bay::build(n);
    falls_asleep(n, "bay, cells of 50 cm", 40);
    var bits: matter::Bit[>..] = [];
    let s = bay::look(n, bits);
    print("    bay: surface at ", s.level * 100.0, " cm, uneven by ", s.uneven * 100.0, " cm");
    assert(s.mass + s.air == s.gave - s.took && abs(s.level) < 0.03);
    matter::solver_close(n);
    var one: u64[>..] = [];  var two: u64[>..] = [];  var three: u64[>..] = [];
    for k in 0..3 {
        var p = matter::Matter { .. };
        matter::create(p, 10000);
        p.sleeps = k != 2;
        story(p, if k == 0 { "story" } else if k == 1 { "in another order" } else { "held only" }, k == 1, if k == 0 { &one } else if k == 1 { &two } else { &three });
        matter::solver_close(p);
    }
    for h, i in one { if h != two[i] || h != three[i] { print("tick ", i * 10 + 9, ": ", h, " ", two[i], " ", three[i]); } }
    assert(one == two && one == three);
    c_close();                                 // or a shader that is still being built in the background is cut off
}
