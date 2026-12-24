// tests/matter/bay.goose (WS4): a bay for the tests of the sea: 40 m long, 4 m wide, 4 m deep, cells of 50 cm. The left end (x = 0) is open
// to the endless sea. In one half of the width the ground rises to a beach from x = 8 m on (1 in 5, the shore is at 28 m), in the other
// half a cliff stands at x = 20 m.
import core from "../../src/core";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
namespace bay;

let LEVEL: i32 = 3;
struct State {                                 // of the water, at one moment
    mass: i64 = 0, gave: i64 = 0, took: i64 = 0, air: i64 = 0,                        // units
    level: f64 = 0.0 /* m, mean surface where it is deep */, uneven: f64 = 0.0 /* m, mean difference from that */, speed: f64 = 0.0 /* m/s, mean */,
    land: f64 = 0.0 /* m3 above the shore line on the beach */, shore: f64 = 0.0 /* m, farthest water on the beach */, high: f64 = 0.0 /* m, highest drop at the cliff */,
    count: i32 = 0,
}
fn build(m: matter::Matter&) {
    m.recipes.push(matter::test_recipe("water"));
    m.recipes.push(matter::test_recipe("sand"));                                      // the ground: what holds back the water at its bed is the size of its grains
    m.recipes[m.recipes.len - 1].grain = 0.001;
    m.budget = 9.6;                            // nobody looks: cells of 50 cm and no others are wanted
    m.rules.sea_level = 0.0;
    matter::ground_box(m, [-20.0, -10.0, -10.0], [60.0, -4.0, 14.0], 1);
    matter::ground_box(m, [-20.0, -10.0, -10.0], [60.0, 8.0, 0.0], 1);
    matter::ground_box(m, [-20.0, -10.0, 4.0], [60.0, 8.0, 14.0], 1);
    matter::ground_box(m, [40.0, -10.0, -10.0], [60.0, 8.0, 14.0], 1);
    matter::ground_box(m, [20.0, -10.0, 2.0], [60.0, 6.0, 14.0], 1);
    matter::ground_box(m, [4.98, -10.703, -10.0], [44.98, -0.703, 2.0], 1);              // the beach: a slab, turned by 11.3 degrees
    m.shapes[m.shapes.len - 1].turn = core::Turn { q: [0, 0, 1615, 16304] };
    assert(matter::sea_window(m, LEVEL, [0, -8, 0], [80, 16, 8], 1) == 0);
}
fn look(m: matter::Matter&, bits: matter::Bit[>..]&) -> State {
    var words: i32[>..] = [];
    matter::look(m, bits, words);
    var s = State { .. };
    let gave, took = matter::sea_account(m, LEVEL);
    s.gave = gave;  s.took = took;
    for l: i32 in 0..5 { s.air += matter::air_mass(m, l) << (3 * l) as u32 >> 9; }
    var top: f64[32 * 8] = [-9.0; 256];
    for b in bits {
        s.mass += b.mass as i64 << (3 * b.level) as u32 >> 9;                         // in units of this level
        s.count += 1;
        s.speed += sqrt(b.speed[0] * b.speed[0] + (b.speed[1] + 9.81 / 60.0) * (b.speed[1] + 9.81 / 60.0) + b.speed[2] * b.speed[2]);
        let x = clamp((b.at[0] * 2.0) as! i32, 0, 79);
        let z = clamp((b.at[2] * 2.0) as! i32, 0, 7);
        if x < 32 && b.at[1] > top[x * 8 + z] { top[x * 8 + z] = b.at[1]; }
        if b.at[2] < 2.0 && b.at[1] > 0.0 && b.at[0] > 28.0 { s.land += b.mass / 65536.0 / 64.0; }
        if b.at[2] < 2.0 { s.shore = matter::most(s.shore, b.at[0]); }
        if b.at[2] > 2.0 && b.at[0] > 16.0 { s.high = matter::most(s.high, b.at[1]); }
    }
    s.speed = s.speed / matter::most(s.count, 1.0);
    for t in top { s.level += (t + 0.125) / 256.0; }
    for t in top { s.uneven += abs(t + 0.125 - s.level) / 256.0; }
    return s;
}
