// tests/matter/light_test.goose (WS4): how bright it is where a sensor sits: sun, sky, what glows, and what stands before it.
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
fn main() {
    assert(gfx::init(true));
    let acts = matter::Acts { .. };
    var out: i32[>..] = [];
    var first: i32[>..] = [];
    for mixed in [false, true] {
        var m = matter::Matter { .. };
        matter::create(m, 10000);
        for name in ["stone", "water", "glass"] { m.recipes.push(matter::test_recipe(name)); }
        m.recipes[2].tags = "brittle clear";
        var r = m.rules;
        r.day_start = 0.5;  r.day_length = 0.0;  r.heat_speed = 1.0;                 // noon stays; hot things stay hot
        matter::set_rules(m, r);
        matter::ground_box(m, [-20.0, -1.0, -20.0], [60.0, 0.0, 20.0]);
        matter::ground_box(m, [10.0, 0.0, -2.0], [14.0, 0.2, 2.0]);  matter::ground_box(m, [10.0, 2.0, -2.0], [14.0, 2.2, 2.0]);         // a cave: floor, roof
        matter::ground_box(m, [10.0, 0.0, -2.0], [10.2, 2.2, 2.0]);  matter::ground_box(m, [13.8, 0.0, -2.0], [14.0, 2.2, 2.0]);         // and four walls
        matter::ground_box(m, [10.0, 0.0, -2.0], [14.0, 2.2, -1.8]);  matter::ground_box(m, [10.0, 0.0, 1.8], [14.0, 2.2, 2.0]);
        matter::place_box(m, 0, [384, 8, 0], [8, 8, 8], 0, 1500.0);                   // in it a stone of 25 cm at 1500 K, at x 12 m
        matter::place_box(m, 0, [404, 8, 32], [10, 24, 4], 0, 293.0);                 // a cold pillar beside it, behind which it is darker
        matter::place_box(m, 0, [0, 0, 0], [32, 4, 32], 0, 293.0);                    // a plate of stone on the ground in the open, at x 0, 12 cm thick,
        matter::place_box(m, 0, [128, 0, 0], [32, 4, 32], 2, 293.0);                  // and one of glass, at x 4 m
        if mixed { matter::births_mix(m); }
        let L = matter::Sensing.Light;
        let all: matter::Sense[8] = [
            matter::Sense { id: 1, at: place(-3.0, 0.5, -3.0), what: L, reach: cells(0.05) },                       // open ground
            matter::Sense { id: 2, at: place(0.5, 0.4, 0.2), what: L, reach: cells(0.05) },                         // above the stone plate
            matter::Sense { id: 3, at: place(0.5, -0.5, 0.5), what: L, reach: cells(0.05) },                        // in the ground
            matter::Sense { id: 4, at: place(11.0, 1.0, -1.0), what: L, reach: cells(0.05) },                       // in the cave, the hot stone in sight
            matter::Sense { id: 5, at: place(11.0, 1.0, 1.0), what: L, reach: cells(0.05) },                        // the same distance, on the other side
            matter::Sense { id: 6, at: place(13.03, 0.5, 2.0 - 0.6), what: L, reach: cells(0.05) },                 // behind the pillar
            matter::Sense { id: 7, at: place(11.0, 1.0, -1.0), what: matter::Sensing.Fill, reach: cells(0.3) },     // another kind between them
            matter::Sense { id: 8, at: place(12.6, 0.6, 1.4), what: L, reach: cells(0.05) },                        // beside the pillar
        ];
        for t: i64 in 0..12 { go(m, t, all, acts, out); }
        if !mixed {
            for x in out { first.push(x); }
            print("light, noon, in lux: open ground ", out[0] / 256.0, ", above a plate ", out[1] / 256.0, ", in the ground ", out[2] / 256.0);
            print("  in a closed cave with a stone of 25 cm at 1500 K: ", out[3] / 256.0, " at 1.5 m, the other side ", out[4] / 256.0, "; behind a pillar ", out[5] / 256.0, ", beside it ", out[7] / 256.0);
            // A black block of 25 cm at 1500 K glows with 7,773 cd/m2, times 0.95. From 1.51 m away it shows 0.03 to 0.05 sr, as it is turned: 230 to 370 lux
            let sun, sky = matter::daylight(matter::sun_way(m, 8)[1]);
            assert(abs(out[0] / 256.0 - (sun + sky)) < 0.05 * (sun + sky) && abs(out[1] / 256.0 - (sun + sky)) < 0.08 * (sun + sky) && out[2] == 0);
            assert(out[3] / 256.0 > 150.0 && out[3] / 256.0 < 500.0 && abs(out[3] - out[4]) < 0.3 * out[3] && out[5] < out[7] / 3 && out[7] > 0);
        } else { for i in 0..8 { assert(out[i] == first[i]); }  print("  in another order of the particles: the same to the last bit"); }
        // under glass, and under stone: pits are dug below the two plates
        if !mixed {
            matter::ground_box(m, [0.1, -0.4, 0.1], [0.9, 0.2, 0.9], 0, world::EditOp.Remove);  matter::ground_box(m, [4.1, -0.4, 0.1], [4.9, 0.2, 0.9], 0, world::EditOp.Remove);
            let under: matter::Sense[2] = [matter::Sense { id: 1, at: place(0.5, -0.2, 0.3), what: L, reach: cells(0.05) }, matter::Sense { id: 2, at: place(4.5, -0.2, 0.3), what: L, reach: cells(0.05) }];
            for t: i64 in 12..20 { go(m, t, under, acts, out); }
            print("  in a pit below the plate of stone ", out[0] / 256.0, " lux, below the one of glass ", out[1] / 256.0);
            assert(out[0] / 256.0 < 0.03 * out[1] / 256.0 && out[1] / 256.0 > 50000.0);
            // The day goes on. Here it lasts five seconds
            var q = m.rules;
            q.day_length = 5.0;  q.day_start = 0.0;
            matter::set_rules(m, q);
            let sensor: matter::Sense[1] = [matter::Sense { id: 1, at: place(-3.0, 0.5, -3.0), what: L, reach: cells(0.05) }];
            var most_light: f64 = 0.0;  var at_most: i64 = 0;  var night: i32 = 0;
            for t: i64 in 20..320 {
                go(m, t, sensor, acts, out);
                if t < 25 { continue; }
                let of = (t - 4) % 300;        // 300 ticks are a day, tick 0 is midnight
                if out[0] / 256.0 > most_light { most_light = out[0] / 256.0;  at_most = of; }
                if of == 0 { night = out[0]; }
                if of % 25 == 0 { print("    ", of * 24.0 / 300.0, " o'clock: ", out[0] / 256.0, " lux"); }
            }
            assert(night == 0 && abs(at_most - 150.0) < 3.0 && most_light > 90000.0 && most_light < 140000.0);
        }
        matter::solver_close(m);
    }
    c_close();                                 // or a shader that is still being built in the background is cut off
}
