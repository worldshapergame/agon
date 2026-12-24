// tests/matter/feel_test.goose (WS4): sensors and events, four ticks after their tick, and the same when particles come in another order.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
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
var sum: u64 = 0;                              // of everything that `late` said, in its order
fn mix(x: i64) { sum = (sum ^ x as! u64) * 1099511628211;  sum = sum ^ (sum >> 31); }
var hits = 0;  var broke = 0;  var fires = 0;  var melts = 0;  var boils = 0;  var first_hit: i64 = -1;  var strongest: f64 = 0.0;  var most_in_tick = 0;
fn go(m: matter::Matter&, tick: i64, senses: const matter::Sense[:], out: i32[>..]&) {
    let w = world::World { .. };
    let acts = matter::Acts { .. };
    var late = matter::Late { .. };
    gfx::frame_begin();
    while !matter::late(m, tick, late) { gfx::flush(); }
    matter::step(m, w, tick, acts, senses, 10000);
    gfx::frame_end();
    out.clear();
    for r in late.readings { out.push(r.value);  mix(r.id);  mix(r.value); }
    if late.events.len > most_in_tick { most_in_tick = late.events.len as! i32; }
    for e in late.events {
        match e {
            Hit h => { hits += 1;  if first_hit < 0 { first_hit = tick - 4; }  strongest = matter::most(strongest, h.force);  mix(h.at.x);  mix(h.at.y);  mix(h.at.z);  mix(h.recipe);  mix(h.force as! i64); },
            Broke b => { broke += 1;  mix(b.at.x);  mix(b.at.y);  mix(b.at.z);  mix((b.size * 1000.0) as! i64); },
            Fire f => { fires += 1;  mix(f.at.x);  mix(f.at.y);  mix(f.at.z);  mix(f.recipe); },
            Phase p => { if p.now == 2 { boils += 1; } else if p.was == 0 { melts += 1; }  mix(p.at.x);  mix(p.at.y);  mix(p.at.z);  mix(p.was);  mix(p.now); },
        }
    }
}
fn zero() { sum = 0;  hits = 0;  broke = 0;  fires = 0;  melts = 0;  boils = 0;  first_hit = -1;  strongest = 0.0;  most_in_tick = 0; }

fn feelings(mixed: bool, others: bool) -> u64 {
    zero();
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    for name in ["water", "stone", "rubber"] { m.recipes.push(matter::test_recipe(name)); }
    matter::ground_box(m, [-4.0, -1.0, -4.0], [8.0, 0.0, 8.0]);
    matter::ground_box(m, [-0.5, 0.0, -0.5], [1.5, 2.0, 0.0]);  matter::ground_box(m, [-0.5, 0.0, 0.5], [1.5, 2.0, 1.0]);
    matter::ground_box(m, [-0.5, 0.0, -0.5], [0.0, 2.0, 1.0]);  matter::ground_box(m, [0.5, 0.0, -0.5], [1.5, 2.0, 1.0]);
    matter::place_box(m, 0, [0, 0, 0], [16, 32, 16], 0, 300.0);                      // a shaft of water, 1 m deep
    matter::place_box(m, 0, [64, 0, 0], [4, 4, 32], 1, 400.0);                       // a bar of stone, 1 m long, 400 K
    matter::place_box(m, 0, [64, 0, 64], [4, 4, 16], 1, 400.0);  matter::place_box(m, 0, [64, 0, 84], [4, 4, 12], 1, 400.0);     // another one with a gap of 12 cm
    if mixed { matter::births_mix(m); }
    let S = matter::Sensing.Heat;
    let end = place(2.0625, 0.0625, 0.95);  let end2 = place(2.0625, 0.0625, 2.95);
    let all: matter::Sense[10] = [
        matter::Sense { id: 10, at: place(2.0625, 0.0625, 0.5), what: S, reach: cells(0.1) },
        matter::Sense { id: 11, at: place(5.0, 3.0, 5.0), what: S, reach: cells(0.5) },
        matter::Sense { id: 12, at: place(0.25, 0.5, 0.25), what: matter::Sensing.Fill, reach: cells(0.2) },
        matter::Sense { id: 13, at: place(0.25, 1.0, 0.25), what: matter::Sensing.Fill, reach: cells(0.2) },
        matter::Sense { id: 14, at: place(0.25, 0.1, 0.25), what: matter::Sensing.Pressure, reach: cells(0.1) },
        matter::Sense { id: 15, at: place(2.0625, 0.625, 0.5), what: matter::Sensing.Near, reach: cells(1.0) },
        matter::Sense { id: 16, at: place(2.0625, 0.0625, 0.05), to: end, what: matter::Sensing.Whole, reach: cells(0.08) },
        matter::Sense { id: 17, at: place(2.0625, 0.0625, 2.05), to: end2, what: matter::Sensing.Whole, reach: cells(0.08) },
        matter::Sense { id: 18, at: place(0.25, 0.5, 0.25), what: matter::Sensing.Light, reach: cells(0.2) },
        matter::Sense { id: 19, at: place(0.25, 0.85, 0.25), what: matter::Sensing.Pressure, reach: cells(0.1) },
    ];
    let none: matter::Sense[..1] = [];
    var out: i32[>..] = [];
    go(m, 0, if others { all[..] } else { none[..] }, out);
    let start = m.now;
    var asleep: i32 = 0;
    for t: i64 in 1..150 {
        go(m, t, if others { all[..] } else { none[..] }, out);
        if others && t < 4 { assert(out.len == 0); }
        if others && t >= 4 { assert(out.len == 10); }
        if t == 149 {
            asleep = m.last.asleep;
            if others && !mixed { print("  tick ", t, ", ", asleep, " of ", m.last.particles, " asleep: heat ", out[0] / 256.0, " K, of the air ", out[1] / 256.0, " K; fill ", out[2] / 65536.0, ", at the surface ", out[3] / 65536.0, "; pressure ", out[4], " Pa 90 cm deep, ", out[9], " Pa 15 cm deep; near ", out[5] / 65536.0, "; whole ", out[6] / 65536, ", with a gap ", out[7] / 65536, "; light in the water, which has no tag that says it is clear, ", out[8] / 256.0, " lux"); }
        }
    }
    if others {
        assert(abs(out[0] / 256.0 - 400.0) < 6.0 && out[1] == (293.15 * 256.0 + 0.5) as! i32 && abs(out[2] / 65536.0 - 1.0) < 0.12 && abs(out[3] / 65536.0 - 0.5) < 0.12);
        assert(abs(out[4] - 1000.0 * 9.81 * 0.88) < 1500.0 && abs(out[9] - 1000.0 * 9.81 * 0.13) < 1200.0);
        assert(abs(out[5] / 65536.0 - 0.5) < 0.05 && out[6] == 65536 && out[7] == 0 && out[8] >= 0 && out[8] < 256);           // light: tests/matter/light_test.goose
    }
    let h, ok = matter::hash(m, 145);
    assert(ok);
    matter::solver_close(m);
    return if others { sum } else { h };
}
fn story(mixed: bool) -> u64 {                 // water falls into a tray, glass shatters, wood burns, ice melts
    zero();
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    matter::scene_build(m, 1);
    m.recipes.push(matter::test_recipe("water"));
    m.recipes.push(matter::test_recipe("rubber"));
    m.recipes[7].melt_start = 270.0;  m.recipes[7].melt_end = 274.0;  m.recipes[7].conductivity = 50.0;
    matter::place_box(m, 0, [60, 40, 0], [12, 12, 12], 6, 293.0);                    // falls 1.25 m: 5 m/s, after half a second
    matter::place_box(m, 0, [90, 0, 0], [8, 8, 8], 7, 268.0);                        // something like ice
    matter::place_box(m, 0, [98, 0, 0], [8, 8, 8], 4, 700.0);                        // beside a hot stone
    if mixed { matter::births_mix(m); }
    let none: matter::Sense[..1] = [];
    var out: i32[>..] = [];
    for t in 0..100 { go(m, t, none, out); }
    print(if mixed { "in another order: " } else { "events of 100 ticks: " }, hits, " hits (the first in tick ", first_hit, ", the strongest ", strongest, " N), ", broke, " broke, ", fires, " fires, ", melts, " melted, ", boils, " boiled; at most ", most_in_tick, " in one tick");
    matter::solver_close(m);
    return sum;
}
fn main() {
    assert(gfx::init(true));
    // A sensor in a world without matter feels the air
    var none = matter::Matter { .. };
    var out: i32[>..] = [];
    for t in 0..6 { go(none, t, [matter::Sense { id: 1, at: place(0.0, 0.0, 0.0), what: matter::Sensing.Heat, reach: 65536 }], out); }
    assert(out.len == 1 && out[0] == (293.15 * 256.0 + 0.5) as! i32);
    // and what sleeps is noticed too, while the solver itself does nothing
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    m.recipes.push(matter::test_recipe("stone"));
    matter::ground_box(m, [-4.0, -1.0, -4.0], [8.0, 0.0, 8.0]);
    matter::place_box(m, 0, [0, 0, 0], [8, 8, 8], 0, 290.0);
    let two_senses: matter::Sense[2] = [matter::Sense { id: 1, at: place(0.125, 0.125, 0.125), what: matter::Sensing.Fill, reach: cells(0.12) }, matter::Sense { id: 2, at: place(0.125, 0.125, 0.125), what: matter::Sensing.Heat, reach: cells(0.12) }];
    for t: i64 in 0..200 { go(m, t, two_senses, out); }
    let ran = m.runs;
    for t: i64 in 200..230 { go(m, t, two_senses, out); }
    print("a stone that rests: ", m.awake, " of ", m.last.particles, " particles awake; ", m.runs - ran, " of 30 ticks were calculated; fill ", out[0] / 65536.0, ", heat ", out[1] / 256.0, " K");
    assert(m.awake == 0 && m.last.particles == 512 && m.runs == ran && out.len == 2 && out[0] > 55000 && abs(out[1] / 256.0 - 290.0) < 2.0);
    matter::solver_close(m);
    let one = feelings(false, true);
    let two = feelings(true, true);
    let h = feelings(false, false);
    let h2 = feelings(true, false);
    print("sensors: in another order of particles ", if one == two { "every answer is the same" } else { "OTHER answers" });
    assert(one == two && h == h2);
    let a = story(false);
    assert(hits > 5 && broke > 0 && fires > 0 && melts > 0 && boils > 0);
    let b = story(true);
    assert(a == b);
    c_close();                                 // or a shader that is still being built in the background is cut off
}
