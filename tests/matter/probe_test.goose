// tests/matter/probe_test.goose (WS4): what is at a place (probe), a few ticks old, the same on every device.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import data from "../../src/data";
import solid from "../../src/solid";
import world from "../../src/world";
import matter from "../../src/matter";
import std;
extern fn c_close() = "gfx_close";

fn place(x: f64, y: f64, z: f64) -> core::FinePos {                // metres
    var p = core::FinePos { .. };
    let all: f64[3] = [x * 16.0, y * 16.0, z * 16.0];
    var cell: i64[3] = [0; 3];
    for a in 0..3 { cell[a] = matter::whole_below(all[a]) as! i64;  p.sub[a] = ((all[a] - cell[a]) * 32768.0) as! i16; }
    p.cell = core::CellPos { x: cell[0], y: cell[1], z: cell[2] };
    return p;
}
fn cells(r: f64) -> i32 { return (r * 16.0 * 65536.0) as! i32; }
fn look(m: const matter::Matter&, x: f64, y: f64, z: f64) -> matter::Sample { let w = world::World { .. };  return matter::probe(m, w, place(x, y, z).cell); }
fn go(m: matter::Matter&, tick: i64, senses: const matter::Sense[:], acts: const matter::Acts&, out: i32[>..]&) {
    let w = world::World { .. };
    var late = matter::Late { .. };
    gfx::frame_begin();
    while !matter::late(m, tick, late) { gfx::flush(); }
    matter::step(m, w, tick, acts, senses, 10000);
    gfx::frame_end();
    out.clear();
    for r in late.readings { out.push(r.value); }
}
var sum: u64 = 0;
fn mix(x: i64) { sum = (sum ^ x as! u64) * 1099511628211;  sum = sum ^ (sum >> 31); }
fn all_of(m: const matter::Matter&) -> u64 {   // every second cell of the scene in each direction
    sum = 0;
    let w = world::World { .. };
    for i: i64 in 0..42 { for j: i64 in 0..34 { for k: i64 in 0..18 {
        let x = i * 2 - 10;  let y = j * 2 - 2;  let z = k * 2 - 10;
        let s = matter::probe(m, w, core::CellPos { x: x, y: y, z: z });
        mix(s.recipe);  mix(if s.solid { 1 } else { 0 });  mix((s.temperature * 256.0) as! i64);  mix((s.fill * 65536.0) as! i64);  mix((s.pressure * 16.0) as! i64);
        mix((s.speed.x * 4096.0) as! i64);  mix((s.speed.y * 4096.0) as! i64);  mix((s.speed.z * 4096.0) as! i64);
    } } }
    return sum;
}
fn scene(m: matter::Matter&, mixed: bool) {
    matter::create(m, 10000);
    for name in ["water", "stone", "sand"] { m.recipes.push(matter::test_recipe(name)); }
    matter::ground_box(m, [-4.0, -1.0, -4.0], [8.0, 0.0, 8.0], 1);
    matter::ground_box(m, [-0.5, 0.0, -0.5], [1.5, 2.0, 0.0], 1);  matter::ground_box(m, [-0.5, 0.0, 0.5], [1.5, 2.0, 1.0], 1);
    matter::ground_box(m, [-0.5, 0.0, -0.5], [0.0, 2.0, 1.0], 1);  matter::ground_box(m, [0.5, 0.0, -0.5], [1.5, 2.0, 1.0], 1);
    matter::place_box(m, 0, [0, 0, 0], [16, 32, 16], 0, 300.0);                      // a shaft of water, 1 m deep
    matter::place_box(m, 0, [64, 0, 0], [8, 8, 8], 1, 400.0);                        // a stone of 25 cm, 400 K
    matter::place_box(m, 0, [64, 60, 32], [8, 8, 8], 2, 293.0);                      // sand that falls from 1.9 m
    matter::place_box(m, 1, [48, 0, 0], [4, 4, 4], 1, 350.0);                        // a stone in cells of 12 cm, at x 3 m
    matter::place_box(m, -2, [320, 0, 0], [8, 8, 8], 1, 330.0);                      // a stone in cells of 1.5 cm, at x 2.5 m
    if mixed { matter::births_mix(m); }
}
fn say(what: const u8[:], s: const matter::Sample&) {
    print("  ", what, ": recipe ", s.recipe, if s.solid { ", solid, " } else { ", " }, s.temperature, " K, full ", s.fill, ", ", s.pressure, " Pa, ", s.speed.x, " ", s.speed.y, " ", s.speed.z, " m/s");
}
fn probes() {
    let none: matter::Sense[..1] = [];
    let acts = matter::Acts { .. };
    var out: i32[>..] = [];
    var m = matter::Matter { .. };
    var o = matter::Matter { .. };             // the same in another order of the particles
    var c = matter::Matter { .. };             // begins in the middle, from saved bytes
    scene(m, false);
    scene(o, true);
    assert(look(m, 0.25, 0.5, 0.25).fill == 0.0);
    var saved: u8[>..] = [];
    var from: i64 = -1;
    var compared = 0;
    var fastest: f64 = 0.0;
    for t: i64 in 0..150 {
        go(m, t, none, acts, out);  go(o, t, none, acts, out);
        if from >= 0 { go(c, t, none, acts, out); }
        if t >= 4 { let a, _ = matter::hash(m, t - 4);  let b, _ = matter::hash(o, t - 4);  if a != b { print("the solver itself differs in tick ", t - 4);  assert(false); } }
        if t == 5 { assert(m.mirror_tick == -1); }
        if t >= 7 { assert(m.mirror_tick <= t - 4 && m.mirror_tick >= t - 8); }                          // step(t) has been: 4 to 7 ticks when the next one asks
        if t == 30 {                           // half a second: it falls at 9.81 x t, of a tick a few ticks ago
            let right = -9.81 * (m.mirror_tick + 1) / 60.0;
            let y = 1.875 + 0.125 - 0.5 * 9.81 * (m.mirror_tick + 1) * (m.mirror_tick + 1) / 3600.0;
            let s = look(m, 2.125, y, 1.125);
            say("falling sand", s);
            print("    right: ", right, " m/s");
            assert(s.recipe == 2 && abs(s.speed.y - right) < 0.02 && abs(s.speed.x) < 0.1);
        }
        if t % 30 == 14 || (from >= 0 && t < from + 10) {
            let h = all_of(m);
            if h != all_of(o) {                // where?
                let w = world::World { .. };
                var bad = 0;
                for x: i64 in -10..76 { for y: i64 in -2..68 { for z: i64 in -10..28 {
                    let a = matter::probe(m, w, core::CellPos { x: x, y: y, z: z });  let b = matter::probe(o, w, core::CellPos { x: x, y: y, z: z });
                    if a != b { bad += 1;  if bad < 6 { print("OTHER in tick ", t, " (copies ", m.mirror_tick, ", ", o.mirror_tick, ", ", m.mirror_rows.len / 4, ", ", o.mirror_rows.len / 4, ") at ", x, " ", y, " ", z);  say("one", a);  say("other", b); } }
                } } }
                print(bad, " places differ");
                assert(false);
            }
            if from >= 0 { assert(h == all_of(c)); }
            compared += 1;
        }
        if t == 60 {
            while !matter::write(m, saved) { gfx::flush(); }
            assert(matter::read(c, saved));
            from = t;
            assert(all_of(c) == all_of(m));
        }
    }
    print("compared in ", compared, " ticks, 25,704 cells each: another order of the particles and a world read from ", saved.len, " bytes say the same");
    let deep = look(m, 0.25, 0.1, 0.25);  let high = look(m, 0.25, 0.85, 0.25);  let air = look(m, 0.25, 1.5, 0.25);  let stone = look(m, 2.125, 0.125, 0.125);
    let coarse = look(m, 3.1, 0.1, 0.1);  let fine = look(m, 2.53, 0.03, 0.03);  let ground = look(m, 5.0, -0.5, 5.0);  let heap = look(m, 2.125, 0.03, 1.125);
    say("water, 90 cm deep", deep);  say("water, 15 cm deep", high);  say("air above it", air);  say("stone", stone);  say("stone, cells of 12 cm", coarse);  say("stone, cells of 1.5 cm", fine);  say("ground", ground);  say("heap of sand", heap);
    assert(deep.recipe == 0 && !deep.solid && abs(deep.temperature - 300.0) < 3.0 && deep.fill > 0.6 && abs(deep.pressure - 8800.0) < 1500.0 && abs(high.pressure - 1470.0) < 1200.0);
    assert(air.fill == 0.0 && !air.solid && air.temperature == 293.15 as f32 && air.pressure == 0.0);
    assert(stone.recipe == 1 && stone.solid && abs(stone.temperature - 400.0) < 8.0 && stone.fill > 0.6 && abs(stone.speed.y) < 0.004 && abs(deep.speed.y) < 0.02);
    assert(coarse.recipe == 1 && coarse.solid && abs(coarse.temperature - 350.0) < 8.0 && coarse.fill > 0.6 && fine.recipe == 1 && fine.solid && fine.fill > 0.6);
    assert(ground.solid && ground.fill == 1.0 && ground.recipe == 1 && heap.recipe == 2);
    // where everything rests nothing is calculated, and it still answers
    var q = matter::Matter { .. };
    matter::create(q, 10000);
    q.recipes.push(matter::test_recipe("stone"));
    matter::ground_box(q, [-4.0, -1.0, -4.0], [8.0, 0.0, 8.0], 0);
    matter::place_box(q, 0, [64, 0, 0], [8, 8, 8], 0, 293.15);
    for t: i64 in 0..150 { go(q, t, none, acts, out); }
    let ran = q.runs;
    for t: i64 in 150..180 { go(q, t, none, acts, out); }
    let s = look(q, 2.125, 0.125, 0.125);
    print("at rest: ", q.awake, " awake, ", q.runs - ran, " of 30 ticks calculated; the stone: ", s.temperature, " K, full ", s.fill);
    assert(q.runs == ran && s.recipe == 0 && s.solid && s.fill > 0.6);
    matter::solver_close(q);
    var i = 0;
    var x: f64 = 0.0;
    let start = host::now_ms();
    while i < 100000 { x += look(m, 2.125, 0.125 + (i % 7) * 0.0625, 0.125).fill;  i += 1; }
    print("one probe takes ", (host::now_ms() - start) * 1000.0 / 100000.0, " millionths of a second here (", x, ")");
    let again = host::now_ms();
    for k in 0..100 { matter::mirror_index(m); }
    print("putting ", m.mirror_rows.len / 4, " particles in order for it takes ", (host::now_ms() - again) / 100.0, " ms here, once in four ticks");
    matter::solver_close(m);  matter::solver_close(o);  matter::solver_close(c);
}
fn main() {
    assert(gfx::init(true));
    probes();
    c_close();                                 // or a shader that is still being built in the background is cut off
}
