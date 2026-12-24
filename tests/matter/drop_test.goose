// tests/matter/drop_test.goose (WS4): a few drops alone on a slope of 1 in 5, in cells of 50 cm. They run down, never up: at a wall, between two walls,
// and where the wall and the slope touch without a gap (the search for walls once took that seam for a surface, and drops climbed inside the slope).
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
extern fn c_close() = "gfx_close";
fn main() {
    assert(gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    m.recipes.push(matter::test_recipe("water"));
    m.budget = 9.6;
    matter::ground_box(m, [4.98, -10.703, -10.0], [44.98, -0.703, 2.0]);              // the beach of the bay
    m.shapes[m.shapes.len - 1].turn = core::Turn { q: [0, 0, 1615, 16304] };
    matter::ground_box(m, [-20.0, -10.0, -10.0], [60.0, 8.0, 0.0]);                    // walls on both sides, 2 m apart, as in the bay
    matter::ground_box(m, [20.0, -10.0, 2.0], [60.0, 6.0, 14.0]);
    // x = 32 m: the ground stands at 0.8 m there. Half cells of 25 cm
    matter::place_box(m, 3, [136, 5, 0], [1, 1, 1], 0, 293.0);                         // at the one wall
    matter::place_box(m, 3, [120, 3, 7], [1, 1, 1], 0, 293.0);                         // at the other
    matter::place_box(m, 3, [148, 7, 3], [1, 1, 2], 0, 293.0);                         // in the middle
    matter::place_box(m, 3, [108, 2, 0], [2, 1, 8], 0, 293.0);                         // from wall to wall
    matter::births_mark(m);
    let of: i32[5] = [0, 1, 2, 4, 20];
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    var was: f64[4] = [100.0; 4];
    for t in 0..600 {
        let work = matter::tick_whole(m, t, false);
        if t % 30 != 29 && t != 5 { continue; }
        matter::look(m, bits, words);
        print("tick ", t + 1, " awake ", work.awake);
        for k in 0..4 {
            var x: f64 = 0.0;  var h: f64 = 0.0;  var n = 0;  var v: f64 = 0.0;  var top: f64 = -99.0;
            for b in bits { if b.mark >= of[k] && b.mark < of[k + 1] { n += 1;  x += b.at[0];  h += b.at[1] - (b.at[0] - 28.0) * 0.2;  v += b.speed[0];  top = matter::most(top, b.at[0]); } }
            print("   ", k, ": ", n, " at x ", x / n, " highest ", top, ", ", h / n * 100.0, " cm above the ground, ", v / n * 100.0, " cm/s along x");
            assert(n == of[k + 1] - of[k] && (t < 89 || top < was[k] + 0.01));       // all are there. They fall, spread a little, and from then on the highest never climbs
            assert(t < 119 || v / n < -0.2);                                          // and none gets stuck: 20 cm/s and more after two seconds
            was[k] = top;
        }
    }
    matter::solver_close(m);
    c_close();
}
