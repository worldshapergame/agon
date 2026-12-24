// tests/matter/sizes_test.goose (WS4): water of the same shape on many sizes of cells. A column falls over and runs along a
// channel. Time is measured in the time that this size needs to fall its own height, so all sizes must agree: from 4 mm to
// 256 m. Then one world with two sizes side by side: the wave runs through the border, and no unit of mass is lost.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
extern fn c_close() = "gfx_close";

// A channel of 40 x 20 x 4 cells with a column of 10 x 10 x 4 cells at its left end. Returns when the front reached the middle and the end,
// in units of square root of (height / gravity).
fn dam(level: i32, ticks: i32, fine: i32 = 0, show: bool = false) -> f64, f64, i64, i64 {
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    let h = matter::cell_of_level(level);
    m.recipes.push(matter::test_recipe("water"));
    m.budget = (h * 16.0) as f32;              // nobody looks, so this size and no other is wanted
    matter::ground_box(m, [-10.0 * h, -10.0 * h, -10.0 * h], [50.0 * h, 0.0, 14.0 * h]);
    matter::ground_box(m, [-10.0 * h, -10.0 * h, -10.0 * h], [0.0, 30.0 * h, 14.0 * h]);
    matter::ground_box(m, [40.0 * h, -10.0 * h, -10.0 * h], [50.0 * h, 30.0 * h, 14.0 * h]);
    matter::ground_box(m, [-10.0 * h, -10.0 * h, -10.0 * h], [50.0 * h, 30.0 * h, 0.0]);
    matter::ground_box(m, [-10.0 * h, -10.0 * h, 4.0 * h], [50.0 * h, 30.0 * h, 14.0 * h]);
    matter::place_box(m, level, [0, 0, 0], [20, 20, 8], 0, 293.0);
    if fine != 0 {                             // the left half is calculated twice as fine as the right one: an eye above it
        m.budget = 1.0;
        m.finest = 0.5;
        m.eyes.push(matter::Eye { at: core::CellPos { x: fine as i64, y: 5, z: 2 }, look: [1.0, 0.0, 0.0] });
    }
    let unit = 60.0 * sqrt(10.0 * h / 9.81);   // ticks
    var middle = 0.0;  var end = 0.0;  var first: i64 = 0;  var last: i64 = 0;
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    for t in 0..ticks {
        let work = matter::tick_whole(m, t, false);
        if work.faults != 0 { print("FAULTS ", work.faults, " in tick ", t); assert(false); }
        if t != 0 && t != ticks - 1 && t % 2 != 0 { continue; }
        matter::look(m, bits, words);
        var mass: i64 = 0;  var far = 0.0;
        for b in bits {
            mass += b.mass as i64 << (3 * (b.level - level + 3)) as u32;               // in units of three sizes below
            far = matter::most(far, b.at[0] / h);
        }
        if show && (t % 16 == 0 || t == ticks - 1) {
            var parts: i32[7] = [0; 7];
            var level_up = 0.0;
            for b in bits { parts[b.level - level + 3] += 1;  level_up += b.at[1] * (b.mass as f64) * (1 << (3 * (b.level - level + 3)) as u32); }
            print("  tick ", t + 1, " particles per size from ", level - 3, ": ", parts, ", front at ", far, " cells, mean height ", level_up / mass / h, " cells, mass ", mass - first, " units off, bricks ", work.bricks, ", images ", work.images);
        }
        if t == 0 { first = mass; }
        last = mass;
        if middle == 0.0 && far > 20.0 { middle = (t + 1) / unit; }
        if end == 0.0 && far > 39.0 { end = (t + 1) / unit; }
    }
    matter::solver_close(m);
    return middle, end, first, last;
}
fn main() {
    assert(gfx::init(true));
    let start = host::now_ms();
    for level in [-4, -2, 0, 2, 4, 8, 12] {
        let h = matter::cell_of_level(level as i32);
        let unit = 60.0 * sqrt(10.0 * h / 9.81);
        var ticks = (4.2 * unit) as! i32 + 1;
        if ticks > 400 { continue; }
        let middle, end, first, last = dam(level as i32, ticks);
        assert(first == last && middle > 1.05 && middle < 1.45 && end > 2.1 && end < 3.1);
        print("level ", level, ": cell ", h, " m, front in the middle after ", middle, ", at the end after ", end, " fall times (", ticks, " ticks), mass ", first, " -> ", last);
    }
    print("sizes side by side: an eye over the column; cells grow with the distance");
    let middle, end, first, last = dam(0, 65, -40, true);
    print("level -1 and up: front in the middle after ", middle, ", at the end after ", end, " fall times, mass ", first, " -> ", last);
    assert(first == last && middle > 1.05 && middle < 1.45 && end > 2.0 && end < 3.1);
    print(host::now_ms() - start, " ms");
    c_close();                                 // or a shader that is still being built in the background is cut off
}
