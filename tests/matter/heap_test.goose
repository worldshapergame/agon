// tests/matter/heap_test.goose (WS4): how steep a heap of sand stands, dry and under water. In nature it is the same angle, 30 to 35 degrees for sand: water between the grains carries part of
// their weight, but its pressure does not press them together (Terzaghi: only the effective stress rubs). The heap is only a few cells high, so its flank is no line. The angle is that of the
// cone whose stone lies as high and as far out in the mean: a cone of height H and radius R has its middle at H / 4, and its stone lies R / 2 from the axis: tan = 2 x middle / mean distance.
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
let STILL: f64 = 0.02724;                      // m/s: what lies still carries the weight of the next step in its speed, 9.81 / 360

struct Heap { angle: f64 = 0.0, top: f64 = 0.0, low: f64 = 1000.0, middle: f64 = 0.0, wide: f64 = 0.0, fast: f64 = 0.0, count: i64 = 0 }
fn heap(bits: const matter::Bit[:], sand: u32) -> Heap {
    var h = Heap { .. };
    var out_ = 0.0;                            // how far from the axis in the mean, cm
    for b in bits {
        if b.recipe != sand { continue; }
        let x = (b.at[0] - 0.5) * 100.0;  let z = (b.at[2] - 0.5) * 100.0;  let y = b.at[1] * 100.0;
        let r = sqrt(x * x + z * z);
        h.count += 1;  h.middle += y;  out_ += r;  h.top = matter::most(h.top, y);  h.low = matter::least(h.low, y);  h.wide = matter::most(h.wide, r);
        h.fast = matter::most(h.fast, sqrt(b.speed[0] * b.speed[0] + b.speed[1] * b.speed[1] + b.speed[2] * b.speed[2]));
    }
    h.middle = h.middle / h.count;
    h.angle = atan(2.0 * h.middle / (out_ / h.count)) * 57.29578;
    return h;
}
fn main() {
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(gfx::init(true) && files::read("assets/base/matter", rows));
    var bits: matter::Bit[>..] = [];  var words: i32[>..] = [];
    var ends: Heap[2] = [Heap { .. }; 2];  var still: bool[2] = [false; 2];
    for kind: i64 in 0..2 {                    // 0: dry, 1: under water
        var m = matter::Matter { .. };
        matter::create(m, 40000);
        matter::materials_take(m, rows);
        let water, w = matter::find(m, "water");  let sand, s = matter::find(m, "sand");
        assert(w && s);
        matter::ground_box(m, [-0.25, -0.25, -0.25], [1.25, 1.25, 1.25]);
        matter::ground_box(m, [0.0, 0.0, 0.0], [1.0, 1.25, 1.0], 0, world::EditOp.Remove);
        // 22 kg of sand, a column 25 x 25 x 22 cm. Under water: 31 cm of it all around
        matter::place_box(m, 0, [12, 0, 12], [8, 7, 8], sand, 290.0, [0.0; 3], false, matter::GRAINS);
        if kind == 1 {
            matter::place_box(m, 0, [0, 0, 0], [12, 10, 32], water, 290.0);  matter::place_box(m, 0, [20, 0, 0], [12, 10, 32], water, 290.0);
            matter::place_box(m, 0, [12, 0, 0], [8, 10, 12], water, 290.0);  matter::place_box(m, 0, [12, 0, 20], [8, 10, 12], water, 290.0);
            matter::place_box(m, 0, [12, 7, 12], [8, 3, 8], water, 290.0);
        }
        matter::births_mark(m);
        for t in 0..900 {                      // until it lies still
            assert(matter::tick_whole(m, t, false).faults == 0);
            if t % 60 != 59 { continue; }
            matter::look(m, bits, words);
            let h = heap(bits, sand);  ends[kind] = h;
            print(if kind == 0 { "dry" } else { "under water" }, ", ", (t + 1) / 60, " s: angle ", h.angle, " degrees, top ", h.top, ", lowest ", h.low, ", middle ", h.middle, " cm, farthest ", h.wide, " cm, fastest ", h.fast, " m/s, ", h.count, " bits");
            if h.fast < STILL { still[kind] = true;  break; }
        }
        matter::solver_close(m);
    }
    // Measured: 36.7 degrees dry after 5 s, 38.3 under water after 8 s. Before (0.0.28) it stood still under water at 49.7 degrees, its lowest layer 1.7 cm above the ground, and bits lay up to 34 cm away.
    // A heap this small, a few cells high, stands a little steeper than a large one.
    for h, i in ends { assert(still[i] && h.count == 448 && h.angle > 30.0 && h.angle < 40.0 && h.low < 1.0); }
    assert(abs(ends[0].angle - ends[1].angle) < 3.0);
    c_close();
}
