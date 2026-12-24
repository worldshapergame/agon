// tests/matter/crowd_test.goose (WS4): far more particles in one cell than belong there. A cell's list is walked once and noted, 24 at most (step.comp, note()); who stands behind
// them is found one by one. The reference scenes never have so many in one cell, so they would not see a mistake there. Here four boxes lie in the same place: 32 in every cell.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
extern fn c_close() = "gfx_close";

// From the solver that walked every list to its end (51b9136f, 24 December 2026), after 1 and after 12 ticks.
let KNOWN: u64[2] = [0x373f979866c5a449, 0x23a041d6ed176833];

fn main() {
    assert(gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    for name in ["water", "stone"] { m.recipes.push(matter::test_recipe(name)); }
    matter::ground_box(m, [-4.0, -1.0, -4.0], [8.0, 0.0, 8.0]);
    for i in 0..4 { matter::place_box(m, 0, [16, 24, 16], [8, 8, 8], 0, 293.0 + 10.0 * i as f32); }
    matter::place_box(m, 0, [16, 40, 16], [8, 4, 8], 1, 293.0);                    // a block of stone comes down on it
    var wrong = 0;
    for t in 0..12 {
        let work = matter::tick_whole(m, t, true);
        assert(work.faults == 0);
        if t != 0 && t != 11 { continue; }
        var text: u8[>..] = [];
        format_uint(text, work.hash, 16, 16, '0');
        let good = work.hash == KNOWN[if t == 0 { 0 } else { 1 }];
        print("after ", t + 1, " ticks: ", text, if good { " as known" } else { " NOT the known one" }, ", ", work.particles, " particles");
        if !good { wrong += 1; }
    }
    matter::solver_close(m);
    assert(wrong == 0);
    c_close();
}
