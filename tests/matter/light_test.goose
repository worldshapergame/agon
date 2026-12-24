// tests/matter/light_test.goose (WS4): how bright it is where a sensor sits: sun, sky, what glows, lamps, what surfaces send back, and what stands before it.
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
// Three rooms of 4 x 3 x 4 m without a window, and a lamp of 1,000 lumen in each. The surfaces are ground of the color that is given; in the middle of
// the second a wall of matter. Lamps in the open, at night.
fn color(gray: u8) -> u8[4] { return [gray, gray, gray, 255]; }
fn lamps(mixed: bool, first: i32[>..]&) {
    let acts = matter::Acts { .. };
    var out: i32[>..] = [];
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    for g in [250 as u8, 40, 188] { var r = matter::test_recipe("stone");  r.color = color(g);  m.recipes.push(r); }                  // white, coal, light gray
    var r = m.rules;
    r.day_start = 0.0;  r.day_length = 0.0;    // midnight
    matter::set_rules(m, r);
    for k: i32 in 0..4 {                       // white, coal, white with a wall in it, white without a lamp
        let x = k * 6.0;  let what: u32 = if k == 1 { 1 } else { 0 };
        matter::ground_box(m, [x, 0.0, 0.0], [x + 5.0, 4.0, 5.0], what);
        matter::ground_box(m, [x + 0.5, 0.5, 0.5], [x + 4.5, 3.5, 4.5], what, world::EditOp.Remove);
    }
    matter::place_box(m, 1, [232, 8, 8], [2, 32, 64], 1, 293.0);                   // the wall: coal, 12 cm thick, 2 m high, from one side to the other, at x 14.5 m
    if mixed { matter::births_mix(m); }
    let L = matter::Sensing.Light;
    for k: i32 in 0..3 { matter::lamp_set(m, matter::Lamp { id: 10 + k as! u32, at: place(k * 6.0 + 1.5, 1.5, 2.5), lumens: 1000.0 }); }
    matter::lamp_set(m, matter::Lamp { id: 5, at: place(-20.0, 3.0, 0.0), lumens: 1000.0 });                                       // in the open
    matter::lamp_set(m, matter::Lamp { id: 6, at: place(-260.0, 3.0, 0.0), lumens: 1000.0, way: [-1.0, 0.0, 0.0], wide: 60.0 });    // a cone, far off
    let all: matter::Sense[12] = [
        matter::Sense { id: 1, at: place(-19.0, 3.0, 0.0), what: L, reach: cells(0.05) },     // 1, 2, 4 m from the lamp
        matter::Sense { id: 2, at: place(-18.0, 3.0, 0.0), what: L, reach: cells(0.05) },
        matter::Sense { id: 3, at: place(-16.0, 3.0, 0.0), what: L, reach: cells(0.05) },
        matter::Sense { id: 4, at: place(-262.0, 3.0, 0.0), what: L, reach: cells(0.05) },     // in the cone, 2 m from the lamp
        matter::Sense { id: 5, at: place(-260.0, 3.0, 2.0), what: L, reach: cells(0.05) },     // beside it
        matter::Sense { id: 6, at: place(3.5, 1.5, 2.5), what: L, reach: cells(0.05) },       // in the white room, 2 m from the lamp
        matter::Sense { id: 7, at: place(9.5, 1.5, 2.5), what: L, reach: cells(0.05) },       // in the dark one
        matter::Sense { id: 8, at: place(15.5, 1.5, 2.5), what: L, reach: cells(0.05) },      // behind the wall
        matter::Sense { id: 9, at: place(21.5, 1.5, 2.5), what: L, reach: cells(0.05) },      // in the room without a lamp
        matter::Sense { id: 10, at: place(-22.0, 3.0, 0.0), what: matter::Sensing.Fill, reach: cells(0.3) },
        matter::Sense { id: 11, at: place(13.3, 1.5, 2.5), what: L, reach: cells(0.05) },     // before the wall, 20 cm from the lamp
        matter::Sense { id: 12, at: place(5.5, 1.5, 2.5), what: L, reach: cells(0.05) },      // in the ground between two rooms
    ];
    for t: i64 in 0..10 { go(m, t, all, acts, out); }
    if first.len > 0 { for i in 0..12 { assert(out[i] == first[i]); }  print("  lamps, in another order of the particles: the same to the last bit"); }
    else {
        for x in out { first.push(x); }
        let one: f64 = 1000.0 / 12.566370614359172;                                      // candela
        let cone: f64 = 1000.0 / (6.283185307179586 * (1.0 - 0.8660254037844387)) / 4.0;
        print("a lamp of 1000 lumen in the open, in lux: at 1 m ", out[0] / 256.0, " (right: ", one, "), 2 m ", out[1] / 256.0, " (", one / 4.0, "), 4 m ", out[2] / 256.0, " (", one / 16.0, ")");
        print("  the same in a cone of 60 degrees, at 2 m ", out[3] / 256.0, " (", cone, "), beside the cone ", out[4] / 256.0);
        // One bounce, added up on another way over 160,000 directions: 19.89 + 7.87 and 19.89 + 0.16; behind the wall 2.66
        print("  in a closed room, at 2 m: white walls ", out[5] / 256.0, " (27.76), walls of coal ", out[6] / 256.0, " (20.06); behind a wall in the white room ", out[7] / 256.0, " (2.66), before it ", out[10] / 256.0, "; white room without a lamp ", out[8] / 256.0, "; in the ground ", out[11] / 256.0);
        for i in 0..3 { let right = one / [1.0, 4.0, 16.0][i];  assert(abs(out[i] / 256.0 - right) < 0.01 * right + 0.01); }
        assert(abs(out[3] / 256.0 - cone) < 0.01 * cone && out[4] == 0 && out[8] == 0 && out[11] == 0);
        assert(abs(out[5] / 256.0 - 27.76) < 1.2 && abs(out[6] / 256.0 - 20.06) < 0.3 && abs(out[7] / 256.0 - 2.66) < 1.0);          // the wall is loose matter and still settles
        // The lamp is moved, put out, removed; then it is as dark as in the room without one
        matter::lamp_set(m, matter::Lamp { id: 10, at: place(2.5, 1.5, 2.5), lumens: 500.0 });
        for t: i64 in 10..16 { go(m, t, all, acts, out); }
        print("  moved to 1 m and half as strong: ", out[5] / 256.0);
        matter::lamp_remove(m, 10);  matter::lamp_set(m, matter::Lamp { id: 11, at: place(7.5, 1.5, 2.5) });
        for t: i64 in 16..22 { go(m, t, all, acts, out); }
        assert(out[5] == 0 && out[6] == 0 && abs(out[7] / 256.0 - 2.66) < 1.0);
        // A saved world keeps its lamps
        var saved: u8[>..] = [];
        while !matter::write(m, saved) { gfx::flush(); }
        for t: i64 in 22..28 { go(m, t, all, acts, out); }
        var on: i32[>..] = [];
        for x in out { on.push(x); }
        var n = matter::Matter { .. };
        matter::create(n, 10000);
        assert(matter::read(n, saved) && n.lamps.len == m.lamps.len);
        for t: i64 in 22..28 { go(n, t, all, acts, out); }
        for i in 0..12 { assert(out[i] == on[i]); }
        print("  read again from saved bytes: the same");
        matter::solver_close(n);
    }
    matter::solver_close(m);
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
        matter::ground_box(m, [14.0, 0.0, -2.0], [16.2, 2.2, 2.0]);  matter::ground_box(m, [14.0, 0.2, -1.8], [16.0, 2.0, 1.8], 0, world::EditOp.Remove);       // a closed room next door
        for g in [250 as u8, 40] { var w = matter::test_recipe("stone");  w.color = color(g);  m.recipes.push(w); }
        matter::ground_box(m, [30.0, 0.0, -10.0], [36.0, 4.0, -9.0], 3);  matter::ground_box(m, [45.0, 0.0, -10.0], [51.0, 4.0, -9.0], 4);    // two walls in the sun, white and coal
        matter::place_box(m, 0, [384, 8, 0], [8, 8, 8], 0, 1500.0);                   // in it a stone of 25 cm at 1500 K, at x 12 m
        matter::place_box(m, 0, [404, 8, 32], [10, 24, 4], 0, 293.0);                 // a cold pillar beside it, behind which it is darker
        matter::place_box(m, 0, [0, 0, 0], [32, 4, 32], 0, 293.0);                    // a plate of stone on the ground in the open, at x 0, 12 cm thick,
        matter::place_box(m, 0, [128, 0, 0], [32, 4, 32], 2, 293.0);                  // and one of glass, at x 4 m
        if mixed { matter::births_mix(m); }
        let L = matter::Sensing.Light;
        let all: matter::Sense[11] = [
            matter::Sense { id: 1, at: place(-3.0, 0.5, -3.0), what: L, reach: cells(0.05) },                       // open ground
            matter::Sense { id: 2, at: place(0.5, 0.4, 0.2), what: L, reach: cells(0.05) },                         // above the stone plate
            matter::Sense { id: 3, at: place(0.5, -0.5, 0.5), what: L, reach: cells(0.05) },                        // in the ground
            matter::Sense { id: 4, at: place(11.0, 1.0, -1.0), what: L, reach: cells(0.05) },                       // in the cave, the hot stone in sight
            matter::Sense { id: 5, at: place(11.0, 1.0, 1.0), what: L, reach: cells(0.05) },                        // the same distance, on the other side
            matter::Sense { id: 6, at: place(13.03, 0.5, 2.0 - 0.6), what: L, reach: cells(0.05) },                 // behind the pillar
            matter::Sense { id: 7, at: place(11.0, 1.0, -1.0), what: matter::Sensing.Fill, reach: cells(0.3) },     // another kind between them
            matter::Sense { id: 8, at: place(12.6, 0.6, 1.4), what: L, reach: cells(0.05) },                        // beside the pillar
            matter::Sense { id: 9, at: place(33.0, 0.5, -8.0), what: L, reach: cells(0.05) },                       // 1 m before the white wall
            matter::Sense { id: 10, at: place(48.0, 0.5, -8.0), what: L, reach: cells(0.05) },                      // and before the one of coal
            matter::Sense { id: 11, at: place(15.0, 1.0, 0.0), what: L, reach: cells(0.05) },                       // in the room next door
        ];
        for t: i64 in 0..12 { go(m, t, all, acts, out); }
        if !mixed {
            for x in out { first.push(x); }
            print("light, noon, in lux: open ground ", out[0] / 256.0, ", above a plate ", out[1] / 256.0, ", in the ground ", out[2] / 256.0);
            print("  in a closed cave with a stone of 25 cm at 1500 K: ", out[3] / 256.0, " at 1.5 m, the other side ", out[4] / 256.0, "; behind a pillar ", out[5] / 256.0, ", beside it ", out[7] / 256.0, "; next door ", out[10] / 256.0);
            // Behind the pillar only what comes back from walls and roof, 21.6 % of what falls on them: added up on another way over 90,000 directions 21.6 lux
            assert(out[5] / 256.0 > 12.0 && out[5] / 256.0 < 32.0 && out[10] == 0);
            // A black block of 25 cm at 1500 K glows with 7,773 cd/m2, times 0.95. From 1.51 m away it shows 0.03 to 0.05 sr, as it is turned: 230 to 370 lux
            let sun, sky = matter::daylight(matter::sun_way(m, 8)[1]);
            assert(abs(out[0] / 256.0 - (sun + sky)) < 0.05 * (sun + sky) && abs(out[1] / 256.0 - (sun + sky)) < 0.08 * (sun + sky) && out[2] == 0);
            assert(out[3] / 256.0 > 150.0 && out[3] / 256.0 < 500.0 && abs(out[3] - out[4]) < 0.3 * out[3] && out[5] < out[7] / 3 && out[7] > 0);
            // Such a wall takes 0.337 of the sky's light from a flat surface; the sun stands 60 degrees high, straight before it, and lights it with one half.
            // Each of the 96 directions is all wall or all sky; at the upper edge of this wall that makes 0.246 out of 0.337
            for i in 0..2 {
                let right = sun + sky * (1.0 - 0.337) + [0.9556, 0.0199][i] * 0.337 * 0.5 * (sun + sky);
                print("  1 m before a ", ["white", "black"][i], " wall in the sun: ", out[8 + i] / 256.0, " (right: ", right, ")");
                assert(abs(out[8 + i] / 256.0 - right) < 0.05 * right);
            }
        } else { for i in 0..11 { assert(out[i] == first[i]); }  print("  in another order of the particles: the same to the last bit"); }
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
    first.clear();
    for mixed in [false, true] { lamps(mixed, first); }
    c_close();                                 // or a shader that is still being built in the background is cut off
}
