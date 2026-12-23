// lab: not committed
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;

fn run(name: const u8[:], sides: u32, ticks: i64, poured: bool, slope: bool = false) {
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    m.recipes.push(matter::test_recipe("water"));
    m.budget = 9.6;
    m.rules.sea_level = 0.0;
    let left: f64 = if sides != 0 { -20.0 } else { 0.0 };
    matter::ground_box(m, [-20.0, -10.0, -10.0], [60.0, -4.0, 14.0]);
    matter::ground_box(m, [-20.0, -10.0, -10.0], [60.0, 8.0, 0.0]);
    matter::ground_box(m, [-20.0, -10.0, 4.0], [60.0, 8.0, 14.0]);
    matter::ground_box(m, [8.0, -10.0, -10.0], [60.0, 8.0, 14.0]);
    if sides == 0 { matter::ground_box(m, [-20.0, -10.0, -10.0], [0.0, 8.0, 14.0]); }
    if slope {
        matter::ground_box(m, [-3.02, -10.703, -10.0], [36.98, -0.703, 14.0]);
        m.shapes[m.shapes.len - 1].turn = core::Turn { q: [0, 0, 1615, 16304] };
    }
    if poured { matter::place_box(m, 3, [0, -16, 0], [32, 16, 16], 0, 288.0); }
    else { assert(matter::sea_window(m, 3, [0, -8, 0], [16, 12, 8], sides) == 0); }
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    print(name);
    for t in 0..ticks {
        let work = matter::tick_whole(m, t, false);
        if work.faults != 0 { print("FAULTS ", work.faults, " in tick ", t); assert(false); }
        if t != 1 && t != 3 && t != 9 && t != ticks / 2 && t != ticks - 1 { continue; }
        matter::look(m, bits, words);
        var n: f64[8] = [0.0; 8];  var j: f64[8] = [0.0; 8];  var y: f64[8] = [0.0; 8];  var v: f64[8] = [0.0; 8];
        for b in bits {
            let k = clamp((-b.at[1] * 2.0) as! i32, 0, 7);
            n[k] += 1.0;  j[k] += b.volume;  y[k] += b.at[1];
            v[k] += sqrt(b.speed[0] * b.speed[0] + (b.speed[1] + 9.81 / 60.0) * (b.speed[1] + 9.81 / 60.0) + b.speed[2] * b.speed[2]);
        }
        var line: u8[>..] = [];
        for k in 0..8 {
            let deep = -y[k] / n[k] * 2.0;
            let push = 3.0 * (n[k] / j[k] - 1.0);
            line.append(str("  | ", (push / (4.0 * 0.00545 * deep) * 100.0) as! i64, " % ", (v[k] / n[k] * 100.0) as! i64, " cm/s ", n[k] as! i64));
        }
        print("  tick ", t + 1, " push/formula, speed, particles per cell of depth:", line);
    }
    matter::solver_close(m);
}
fn layers(sides: u32, ticks: i64) {
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    m.recipes.push(matter::test_recipe("water"));
    m.budget = 9.6;
    m.rules.sea_level = 0.0;
    matter::ground_box(m, [-20.0, -10.0, -10.0], [60.0, -4.0, 14.0]);
    matter::ground_box(m, [-20.0, -10.0, -10.0], [60.0, 8.0, 0.0]);
    matter::ground_box(m, [-20.0, -10.0, 4.0], [60.0, 8.0, 14.0]);
    matter::ground_box(m, [8.0, -10.0, -10.0], [60.0, 8.0, 14.0]);
    matter::ground_box(m, [-20.0, -10.0, -10.0], [0.0, 8.0, 14.0]);
    assert(matter::sea_window(m, 3, [0, -8, 0], [16, 12, 8], sides) == 0);
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    for t in 0..ticks {
        matter::tick_whole(m, t, false);
        matter::look(m, bits, words);
        for inner in 0..2 {
            var n: f64[16] = [0.0; 16];  var v: f64[16] = [0.0; 16];  var j: f64[16] = [0.0; 16];  var side: f64[16] = [0.0; 16];
            for b in bits {
                let middle = b.at[0] > 2.0 && b.at[0] < 6.0 && b.at[2] > 1.4 && b.at[2] < 2.6;
                if middle != (inner == 0) { continue; }
                let k = clamp((-b.at[1] * 4.0) as! i32, 0, 15);
                n[k] += 1.0;  v[k] += b.speed[1] + 9.81 / 60.0 * b.volume;  j[k] += b.volume;  side[k] += abs(b.speed[0]) + abs(b.speed[2]);
            }
            var line: u8[>..] = [];
            for k in 0..16 { line.append(str(" ", (v[k] / n[k] * 1000.0) as! i64, "/", (side[k] / n[k] * 1000.0) as! i64)); }
            print(if inner == 0 { "  middle " } else { "  rim    " }, "tick ", t + 1, " up mm/s / sideways, from the top:", line);
        }
    }
    matter::solver_close(m);
}
fn main() {
    assert(gfx::init(true));
    run("one side open", 1, 60, false);
    run("one side open, sloping ground", 1, 240, false, true);
}
