// tests/matter/wake_test.goose (WS4): sleeping matter wakes when it should, and then goes on as if it had never slept.
// 1. Water in cells of two sizes sleeps. The eye goes to the other end: there it becomes fine, here coarse. The same once more so that
//    nobody leaves the list of particles, but is only held (rest_test.goose): the same hashes.
// 2. A wave runs into a bay that sleeps, as fast and as high as into one that never may.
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

// Water in two sizes of cells. Once it sleeps, the eye goes to the other end: there it gets fine now, and here coarse.
fn sizes(m: matter::Matter&, name: const u8[:], hashes: u64[>..]&) {
    m.recipes.push(matter::test_recipe("water"));
    matter::ground_box(m, [-2.0, -2.0, -2.0], [10.0, 0.0, 3.0]);
    matter::ground_box(m, [-2.0, -2.0, -2.0], [0.0, 3.0, 3.0]);  matter::ground_box(m, [8.0, -2.0, -2.0], [10.0, 3.0, 3.0]);
    matter::ground_box(m, [-2.0, -2.0, -2.0], [10.0, 3.0, 0.0]);  matter::ground_box(m, [-2.0, -2.0, 0.75], [10.0, 3.0, 3.0]);
    m.finest = 2.0;
    m.eyes.push(matter::Eye { at: core::CellPos { x: -186, y: 6, z: 6 }, look: [1.0, 0.0, 0.0] });
    matter::place_box(m, 1, [0, 0, 0], [80, 12, 12], 0, 293.0);
    matter::place_box(m, 2, [40, 0, 0], [24, 6, 6], 0, 293.0);
    var line: u8[>..] = [];
    var fine: i32[2] = [0; 2];                 // fine particles in the left quarter
    for t: i64 in 0..360 {
        if t == 170 { m.eyes[0] = matter::Eye { at: core::CellPos { x: 314, y: 6, z: 6 }, look: [-1.0, 0.0, 0.0] }; }
        let work = matter::tick_whole(m, t, t % 10 == 9);
        if work.faults != 0 { print("FAULTS ", work.faults, " in tick ", t); assert(false); }
        if t % 10 == 9 { hashes.push(work.hash);  if t % 30 == 9 { line.append(str(" ", t, ": ", work.awake, "/", work.held, "/", work.asleep)); } }
        if t != 169 && t != 359 { continue; }
        var bits: matter::Bit[>..] = [];  var words: i32[>..] = [];
        matter::look(m, bits, words);
        var mass: i64 = 0;
        for b in bits { mass += b.mass as i64 << (3 * (b.level - 1)) as u32;  if b.at[0] < 2.0 && b.level == 1 { fine[t / 359] += 1; } }
        print("    tick ", t, ": ", work.particles, " particles, ", work.awake, " awake, mass ", mass - 128 * 12 * 12 * 65536, " units off");
        assert(abs(mass - 128 * 12 * 12 * 65536) < 64 && work.awake == 0);              // what does not divide by eight waits in an account
    }
    print(name, ", awake/held/asleep:", line, "; fine ones at the left end ", fine[0], ", later ", fine[1]);
    assert(fine[0] > 1500 && fine[1] == 0);
}
// A block of water falls into the bay at the open end. Its wave runs to the cliff. Does it care that the water sleeps?
fn wave(m: matter::Matter&, name: const u8[:], rests: bool) -> f64, i64 {
    bay::build(m);
    m.rests = rests;
    var bits: matter::Bit[>..] = [];
    var least = 1 << 20;  var arrives: i64 = -1;  var high = -9.0;  var before = 0.0;  var ms = 0.0;
    for t: i64 in 0..320 {
        if t == 170 { matter::place_box(m, bay::LEVEL, [32, 4, 0], [8, 8, 16], 0, 288.0); }
        let start = host::now_ms();
        let work = matter::tick_whole(m, t, false);
        ms += (host::now_ms() - start) / 320.0;
        assert(work.faults == 0);
        if t < 169 { continue; }
        if work.awake < least { least = work.awake; }
        if t % 5 != 4 { continue; }
        let s = bay::look(m, bits);
        if t == 169 { before = s.high; }
        if s.high > high { high = s.high; }
        if arrives < 0 && s.high > before + 0.25 { arrives = t - 170; }
    }
    print(name, ": ", ms, " ms per tick; fewest awake ", least, "; the wave rises at the cliff after ", arrives, " ticks, up to ", high, " m");
    return high, arrives;
}
fn main() {
    assert(gfx::init(true));
    var one: u64[>..] = [];  var two: u64[>..] = [];
    for k in 0..2 {
        var p = matter::Matter { .. };
        matter::create(p, 10000);
        p.sleeps = k == 0;
        sizes(p, if k == 0 { "two sizes" } else { "two sizes, held only" }, if k == 0 { &one } else { &two });
        matter::solver_close(p);
    }
    for h, i in one { if h != two[i] { print("tick ", i * 10 + 9, ": ", h, " ", two[i]); } }
    assert(one == two);
    var p = matter::Matter { .. };
    matter::create(p, 10000);
    let high, arrives = wave(p, "wave into sleeping water", true);
    matter::solver_close(p);
    var q = matter::Matter { .. };
    matter::create(q, 10000);
    let high2, arrives2 = wave(q, "wave, nothing may rest", false);
    matter::solver_close(q);
    assert(arrives > 0 && abs(arrives - arrives2) <= 5 && abs(high - high2) < 0.25);
    c_close();                                 // or a shader that is still being built in the background is cut off
}
