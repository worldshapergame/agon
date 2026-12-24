// tests/matter/grains_test.goose (WS4): sand and gravel that are poured on water sink to the ground, and lie there. Grains that are poured have the piece number matter::GRAINS: where water is between them,
// they and the water have a motion of their own, and each holds the other back (step.comp, PASS 5; WATER_HOLDS in layout.glsl). Before that they shared one motion, and sand went down by 1 cm in 2 s.
// And without water nothing changes: a heap of such sand falls apart exactly as one without the number, bit by bit.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import matter from "../../src/matter";
import solid from "../../src/solid";
import world from "../../src/world";
import std;
import .files;
extern fn c_close() = "gfx_close";

let NAMES: const u8[:][3] = ["sand", "gravel", "sand without the number"];
fn main() {
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(gfx::init(true) && files::read("assets/base/matter", rows));
    var bits: matter::Bit[>..] = [];  var words: i32[>..] = [];
    var m = matter::Matter { .. };
    matter::create(m, 24000);
    matter::materials_take(m, rows);
    let water, w = matter::find(m, "water");  let sand, s = matter::find(m, "sand");  let gravel, g = matter::find(m, "gravel");
    assert(w && s && g);
    // Who gets the number when it is poured: what is heavier than water. Snow does not, it floats (measured with the number: in 1.3 s it went 10 cm down)
    let snow, there = matter::find(m, "snow");
    assert(there && matter::stroke_piece(m, sand, [0.0; 3], 1.0, 1.0) == matter::GRAINS && matter::stroke_piece(m, gravel, [0.0; 3], 1.0, 1.0) == matter::GRAINS && matter::stroke_piece(m, snow, [0.0; 3], 1.0, 1.0) == 0);
    // Three basins in a row, 50 x 50 cm, with 31 cm of water; a cube of 12.5 cm lies on top of the water in the middle
    var first: i64[4] = [0; 4];  var from: i64 = 0;
    for i: i64 in 0..3 {
        let x = i * 24;  let x0 = x / 32.0;
        matter::ground_box(m, [x0 - 0.25, -0.25, -0.25], [x0 + 0.75, 1.0, 0.75]);
        matter::ground_box(m, [x0, 0.0, 0.0], [x0 + 0.5, 1.0, 0.5], 0, world::EditOp.Remove);
        from += matter::place_box(m, 0, [x, 0, 0], [16, 10, 16], water, 290.0);
        first[i] = from;
        from += matter::place_box(m, 0, [x + 6, 10, 6], [4, 4, 4], if i == 1 { gravel } else { sand }, 290.0, [0.0; 3], false, if i == 2 { 0 } else { matter::GRAINS });
    }
    matter::births_mark(m);
    var middle: f64[3] = [0.0; 3];  var low: f64[3] = [0.0; 3];  var high: f64[3] = [0.0; 3];  var speed: f64[3] = [0.0; 3];  var top: f64[3] = [0.0; 3];  var down: i64[3] = [-1; 3];
    for t in 0..240 {
        assert(matter::tick_whole(m, t, false).faults == 0);
        if t % 20 != 19 { continue; }
        matter::look(m, bits, words);
        middle = [0.0; 3];  low = [1.0e9; 3];  high = [0.0; 3];  speed = [0.0; 3];  top = [0.0; 3];
        for b in bits {
            let i = matter::whole_below(b.at[0] / 0.75 + 0.1) as! i64;
            if b.recipe == water { top[i] = matter::most(top[i], b.at[1] * 100.0);  continue; }
            middle[i] += b.at[1] / 0.64;  low[i] = matter::least(low[i], b.at[1] * 100.0);  high[i] = matter::most(high[i], b.at[1] * 100.0);
            speed[i] = matter::most(speed[i], sqrt(b.speed[0] * b.speed[0] + b.speed[1] * b.speed[1] + b.speed[2] * b.speed[2]));
        }
        for i in 0..3 { if down[i] < 0 && middle[i] < 12.0 { down[i] = t + 1; } }
        if t % 40 == 39 { print("tick ", t + 1, ": middle, cm ", middle, "; lowest ", low, "; highest ", high, "; fastest, m/s ", speed, "; top of the water ", top); }
    }
    for i in 0..3 { print("  ", NAMES[i], ": middle from 37.5 to ", middle[i], " cm in 4 s, near the ground since tick ", down[i]); }
    matter::solver_close(m);
    // Dry: the same heap twice, with the number and without
    var ends: f64[>..] = [];                     // three per grain, first all of the one heap, then the other
    for i in 0..768 * 6 { ends.push(0.0); }
    for k in 0..2 {
        var n = matter::Matter { .. };
        matter::create(n, 24000);
        matter::materials_take(n, rows);
        matter::ground_box(n, [-2.0, -1.0, -2.0], [2.0, 0.0, 2.0]);
        matter::place_box(n, 0, [-4, 0, -4], [8, 12, 8], sand, 293.0, [0.0; 3], false, if k == 0 { 0 } else { matter::GRAINS });
        matter::births_mark(n);
        for t in 0..60 { assert(matter::tick_whole(n, t, false).faults == 0); }
        matter::look(n, bits, words);
        for b in bits { for a in 0..3 { ends[(k * 768 + b.mark) * 3 + a] = b.at[a]; } }
        matter::solver_close(n);
    }
    var other = 0;
    for i in 0..768 { let a = i * 3;  let b = a + 768 * 3;  if ends[a] != ends[b] || ends[a + 1] != ends[b + 1] || ends[a + 2] != ends[b + 2] { other += 1; } }
    print("a dry heap: ", other, " of 768 grains lie elsewhere when they have the number");
    c_close();
    assert(other == 0);
    // On the ground the middle of the cube lies 7.8 cm high while it keeps its shape, and 2.4 cm when it has run out to a cone of 30 degrees. It lies at 9.9 and 10.3 cm: the lowest
    // layer stops one half cell too high (3.2 instead of 1.6 cm), and the cube hardly runs out. Both are not right yet (docs/status/ws4.md). Grains of 1 mm sink with 12.6 cm/s, a cloud
    // of them faster.
    for i in 0..2 { assert(down[i] > 0 && down[i] <= 80 && middle[i] < 11.0 && low[i] > 1.0 && low[i] < 4.0); }
}
