// tests/matter/float_test.goose (WS4): what is lighter than water floats on it, and what is heavier sinks. Blocks of 25 cm are let go on top of the water. A block that
// floats pushes as much water away as it weighs, so in nature the share of it that is under water is its density over that of water: cork 0.24, wood 0.60, ice 0.92. Rubber (1100 kg/m3),
// granite (2650) and iron (7870) go to the ground. And oil (870) lies on top: it begins below the water here, and has to come up by itself.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
import .files;
extern fn c_close() = "gfx_close";

let NAMES: const u8[:][6] = ["cork", "wood", "ice", "rubber", "granite", "iron"];
let TICKS: i64 = 150;
fn inside(x: f64, most: i32) -> i32 { return if x <= 0.0 { 0 } else if x >= most { most } else { x as! i32 }; }
fn main() {
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(gfx::init(true) && files::read("assets/base/matter", rows));
    var m = matter::Matter { .. };
    matter::create(m, 24000);
    matter::materials_take(m, rows);
    let water, w = matter::find(m, "water");  let oil, o = matter::find(m, "oil");
    assert(w && o);
    // Basins one behind the other, 1.25 m from each to the next: three for what floats, 56 cm wide, 41 cm of water; one for the three that sink, 125 x 50 cm, 25 cm of water; and one for the oil, 31 cm wide.
    var from: i64 = 0;                           // number of the first bit of the basin
    var begins: i64[6] = [0; 6];                 // number of the first bit of each block
    for i: i64 in 0..5 {
        let z = i * 40;  let wide: i64 = if i < 3 { 18 } else if i == 3 { 40 } else { 10 };  let deep: i64 = if i < 3 { 18 } else if i == 3 { 16 } else { 10 };
        let x1 = wide / 32.0;  let z0 = z / 32.0;  let z1 = (z + deep) / 32.0;
        matter::ground_box(m, [-0.25, -0.25, z0 - 0.25], [x1 + 0.25, 1.0, z1 + 0.25]);
        matter::ground_box(m, [0.0, 0.0, z0], [x1, 1.0, z1], 0, world::EditOp.Remove);
        if i == 4 {
            let half: i32[3] = [5, 10, 10];
            matter::place_box(m, 0, [0, 0, z], half, oil, 293.0);           // side by side with the water at first: the lighter one has to end on top
            matter::place_box(m, 0, [5, 0, z], half, water, 293.0);
            continue;
        }
        let high: i32 = if i < 3 { 13 } else { 8 };
        from += matter::place_box(m, 0, [0, 0, z], [wide as! i32, high, deep as! i32], water, 275.0);
        for k: i64 in 0..(if i < 3 { 1 } else { 3 }) {
            let which = i + k;
            let id, there = matter::find(m, NAMES[which]);
            assert(there);
            begins[which] = from;
            from += matter::place_box(m, 0, [if i < 3 { 5 } else { 2 + 14 * k }, high, z + (if i < 3 { 5 } else { 4 })], [8, 8, 8], id, 272.0, [0.0; 3], false, which as i32 + 1);
        }
    }
    matter::births_mark(m);
    var bits: matter::Bit[>..] = [];  var words: i32[>..] = [];
    var middle: f64[6] = [0.0; 6];  var speed: f64[6] = [0.0; 6];  var kg: f64[6] = [0.0; 6];  var level: f64[6] = [0.0; 6];
    var over: f64[2] = [0.0; 2];                 // mean height of oil and water in the last basin
    for t in 0..TICKS {
        assert(matter::tick_whole(m, t, false).faults == 0);
        if t % 30 != 29 { continue; }
        matter::look(m, bits, words);
        middle = [0.0; 6];  speed = [0.0; 6];  kg = [0.0; 6];
        var many: f64[2] = [0.0; 2];  over = [0.0; 2];
        for p in bits {
            let z = inside(p.at[2] * 32.0 / 40.0 + 0.2, 4);
            if p.recipe == oil || (p.recipe == water && z == 4) { let k = if p.recipe == oil { 0 } else { 1 }; many[k] += 1.0; over[k] += p.at[1] * 100.0; continue; }
            if p.recipe == water { continue; }
            var i = 0;
            for k in 1..6 { if p.mark >= begins[k] { i = k; } }
            middle[i] += p.at[1] / 5.12;  speed[i] += (p.speed[1] + 9.81 / 360.0) / 5.12;  kg[i] += p.mass / 65536.0 * 0.030517578125;
        }
        for k in 0..2 { over[k] = over[k] / many[k]; }
        for i in 0..3 {
            // How deep it lies: the water stands where 13 layers of it and what the block takes away reach to. In nature the block takes away as much as it weighs.
            let under = middle[i] - 12.5;
            level[i] = (13.0 * 3.125 * 3164.0625 - 625.0 * under) / (3164.0625 - 625.0) - under;
        }
        print("tick ", t + 1, ": middles, cm: ", middle, " speeds, cm/s: ", speed, " deep in the water, cm: ", [level[0], level[1], level[2]], " oil ", over[0], " water ", over[1]);
    }
    print("kg ", kg, " right depths, cm: 6.0 15.0 22.9");
    matter::solver_close(m);
    c_close();
}
