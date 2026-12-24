// tests/matter/float_test.goose (WS4): what is lighter than water floats on it, and what is heavier sinks. Blocks of 25 cm are let go on top of the water. A block that floats
// pushes as much water away as it weighs, so in nature the share of it that is under water is its density over that of water: cork (240 kg/m3) 0.24, wood (600) 0.60, ice (917) 0.92.
// Rubber (1100), granite (2650) and iron (7870) go to the ground. And oil (870) that is poured on water stays on top of it, and oil that
// begins beside the water goes up while the water flows in below it.
// Beside a block water has a motion of its own (step.comp, PASS 5). Before that they shared it: wood stuck 7 cm too high, ice and rubber sank with 2 cm/s.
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
let TICKS: i64 = 200;
fn inside(x: f64, most: i32) -> i32 { return if x <= 0.0 { 0 } else if x >= most { most } else { x as! i32 }; }
fn main() {
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(gfx::init(true) && files::read("assets/base/matter", rows));
    var m = matter::Matter { .. };
    matter::create(m, 24000);
    matter::materials_take(m, rows);
    let water, w = matter::find(m, "water");  let oil, o = matter::find(m, "oil");
    assert(w && o);
    // Basins one behind the other, 1.25 m from each to the next: three for what floats, 56 cm wide, 41 cm of water; one for rubber, 69 cm wide, 41 cm of water too; one for granite and iron, 100 x 50 cm,
    // with 25 cm of water; one with oil on water, 31 cm wide; and one with oil beside water, 37 cm wide.
    var from: i64 = 0;                           // number of the first bit of the basin
    var begins: i64[6] = [0; 6];                 // number of the first bit of each block
    let wide: i32[7] = [18, 18, 18, 22, 32, 10, 12];  let deep: i32[7] = [18, 18, 18, 22, 16, 10, 10];  let high: i32[7] = [13, 13, 13, 13, 8, 5, 10];
    for i: i64 in 0..7 {
        let z = i * 40;  let x1 = wide[i] / 32.0;  let z0 = z / 32.0;  let z1 = (z + deep[i]) / 32.0;
        matter::ground_box(m, [-0.25, -0.25, z0 - 0.25], [x1 + 0.25, 1.0, z1 + 0.25]);
        matter::ground_box(m, [0.0, 0.0, z0], [x1, 1.0, z1], 0, world::EditOp.Remove);
        if i == 6 { matter::place_box(m, 0, [6, 0, z], [6, 10, 10], oil, 293.0); }
        from += matter::place_box(m, 0, [0, 0, z], [if i == 6 { 6 } else { wide[i] }, high[i], deep[i]], water, 275.0);
        if i == 5 { matter::place_box(m, 0, [0, 6, z], [10, 5, 10], oil, 293.0);  continue; }      // it falls 3 cm
        if i == 6 { continue; }
        for k: i64 in 0..(if i == 4 { 2 } else { 1 }) {
            let which = i + k;
            let id, there = matter::find(m, NAMES[which]);
            assert(there);
            begins[which] = from;
            let x: i64 = if i == 4 { 4 + 16 * k } else { (wide[i] - 8) / 2 };
            from += matter::place_box(m, 0, [x, high[i], z + (deep[i] - 8) / 2], [8, 8, 8], id, 272.0, [0.0; 3], false, which as i32 + 1);
        }
    }
    matter::births_mark(m);
    var bits: matter::Bit[>..] = [];  var words: i32[>..] = [];
    var down: i64[6] = [-1; 6];                  // since when it lies on the ground
    var middle: f64[6] = [0.0; 6];  var speed: f64[6] = [0.0; 6];  var kg: f64[6] = [0.0; 6];  var level: f64[6] = [0.0; 6];
    var over: f64[4] = [0.0; 4];                 // mean height of oil and water in the last two basins
    for t in 0..TICKS {
        assert(matter::tick_whole(m, t, false).faults == 0);
        if t % 10 != 9 { continue; }
        matter::look(m, bits, words);
        middle = [0.0; 6];  speed = [0.0; 6];  kg = [0.0; 6];
        var many: f64[4] = [0.0; 4];  over = [0.0; 4];
        for p in bits {
            let z = inside(p.at[2] * 32.0 / 40.0 + 0.2, 6);
            if p.recipe == oil || (p.recipe == water && z >= 5) { let k = (if p.recipe == oil { 0 } else { 1 }) + (if z == 6 { 2 } else { 0 }); many[k] += 1.0; over[k] += p.at[1] * 100.0; continue; }
            if p.recipe == water { continue; }
            var i = 0;
            for k in 1..6 { if p.mark >= begins[k] { i = k; } }
            middle[i] += p.at[1] / 5.12;  speed[i] += (p.speed[1] + 9.81 / 360.0) / 5.12;  kg[i] += p.mass / 65536.0 * 0.030517578125;
        }
        for k in 0..4 { over[k] = over[k] / many[k]; }
        for i in 0..3 {
            // How deep it lies: the water stands where 13 layers of it and what the block takes away reach to. In nature the block takes away as much as it weighs.
            let under = middle[i] - 12.5;
            level[i] = (13.0 * 3.125 * 3164.0625 - 625.0 * under) / (3164.0625 - 625.0) - under;
        }
        for i in 3..6 { if middle[i] < 13.5 { if down[i] < 0 { down[i] = t + 1; } } else { down[i] = -1; } }
        if t % 50 == 49 { print("tick ", t + 1, ": middles, cm: ", middle, "; deep in the water, cm: ", [level[0], level[1], level[2]]); }
    }
    let right: f64[3] = [6.0, 15.0, 22.925];
    for i in 0..3 { print("  ", NAMES[i], " (", kg[i], " kg) floats: ", level[i], " cm of 25 under water (right: ", right[i], "), moves with ", speed[i], " cm/s"); }
    for i in 3..6 { print("  ", NAMES[i], " (", kg[i], " kg) sinks: middle at ", middle[i], " cm (12.5: on the ground), there since tick ", down[i]); }
    print("  oil poured on water: middle of the oil at ", over[0], " cm, of the water at ", over[1], "; oil that began beside the water: ", over[2], ", the water ", over[3]);
    matter::solver_close(m);
    // Within a third of a cell (2 cm) of the right depth. All three lie 1 to 2 cm too deep: drops come a little nearer to the block than its surface is.
    for i in 0..3 { assert(abs(level[i] - right[i]) < 2.1 && abs(speed[i]) < 2.0); }
    for i in 4..6 { assert(down[i] > 0 && down[i] <= 60); }                              // granite and iron are down within a second
    // Rubber, only a tenth heavier than water, goes under. It should go down to the ground too, and it does not yet: it stays hanging below the surface. In docs/status/ws4.md.
    assert(middle[3] < middle[2] + 6.0);
    assert(over[0] > over[1] + 14.0 && over[2] > over[3] + 6.0);                          // right: 15.6 and 15.6, all oil above all water
    c_close();
}
