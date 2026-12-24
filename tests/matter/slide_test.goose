// tests/matter/slide_test.goose (WS4): solids rub on the ground. Blocks of 25 cm lie on the ground and are pushed at 2 m/s. Friction must stop them.
// Each stops after about speed x speed / (2 x friction x 9.81), the friction being the tangent of its friction angle; ice slides much farther than all others.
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

let NAMES: const u8[:][6] = ["iron", "granite", "wood", "rubber", "glass", "ice"];

fn main() {
    var rows: data::Row<matter::MaterialRecipe>[>..] = [];
    assert(gfx::init(true) && files::read("assets/base/matter", rows));
    var m = matter::Matter { .. };
    matter::create(m, 20000);
    matter::materials_take(m, rows);
    matter::ground_box(m, [-1.0, -1.0, -1.0], [7.0, 0.0, 7.0]);
    for i: i64 in 0..6 {
        let id, there = matter::find(m, NAMES[i]);
        assert(there && matter::place_box(m, 0, [0, 0, i * 32], [8, 8, 8], id, if i == 5 { 250.0 } else { 293.0 }, [2.0, 0.0, 0.0]) == 512);
    }
    matter::births_mark(m);
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    var way: f64[6] = [0.0; 6];  var speed: f64[6] = [0.0; 6];
    for t: i64 in 0..150 {
        assert(matter::tick_whole(m, t, false).faults == 0);
        if t % 30 != 29 { continue; }
        matter::look(m, bits, words);
        way = [0.0; 6];  speed = [0.0; 6];
        for p in bits { let k = p.mark / 512;  way[k] += p.at[0] / 512.0;  speed[k] += p.speed[0] / 512.0; }
        print("tick ", t + 1);
        for i in 0..6 { print("    ", NAMES[i], ": slid ", way[i] - 0.125, " m, speed ", speed[i], " m/s"); }
    }
    for i in 0..6 {
        let id, there = matter::find(m, NAMES[i]);
        let angle = m.recipes[id].friction_angle as f64 * 3.14159265358979 / 180.0;
        let right = 4.0 / (2.0 * 9.81 * sin(angle) / cos(angle));      // what a textbook says for 2 m/s
        print("    ", NAMES[i], ": slid ", way[i] - 0.125, " m, a textbook says ", right);
        assert(there && abs(speed[i]) < 0.01);
        if i == 1 { assert(way[i] - 0.125 > 0.1 && way[i] - 0.125 < right); }       // granite holds so well that the block tips forward and back: that takes part of its motion too
        else { assert(abs(way[i] - 0.125 - right) < 0.05 * right); }
    }
    matter::solver_close(m);
    c_close();                                 // or a shader that is still being built in the background is cut off
}
