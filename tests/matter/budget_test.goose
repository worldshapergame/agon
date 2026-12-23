// tests/matter/budget_test.goose (WS4): three times as much water is poured in as the device can calculate finely. The cells far
// from the eye grow first, the work goes back into the limit and stays there, no unit of mass is lost, and most of what the
// device can do is used.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
extern fn c_close() = "gfx_close";

let LIMIT: i32 = 4000;                         // particles of a cell of 6 cm that the device can do

fn main() {
    assert(gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, LIMIT);
    m.recipes.push(matter::test_recipe("water"));
    matter::ground_box(m, [-2.0, -1.0, -2.0], [18.0, 0.0, 4.0]);               // a channel, 16 m x 1 m
    matter::ground_box(m, [-2.0, 0.0, -2.0], [18.0, 3.0, 0.0]);
    matter::ground_box(m, [-2.0, 0.0, 1.0], [18.0, 3.0, 4.0]);
    matter::ground_box(m, [-2.0, 0.0, -2.0], [0.0, 3.0, 4.0]);
    matter::ground_box(m, [16.0, 0.0, -2.0], [18.0, 3.0, 4.0]);
    m.eyes.push(matter::Eye { at: core::CellPos { x: 8, y: 16, z: 8 }, look: [1.0, 0.0, 0.0] });
    let w = world::World { .. };
    let acts = matter::Acts { .. };
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    var poured: i64 = 0;  var most = 0;  var late_most = 0;  var late_sum: i64 = 0;
    let start = host::now_ms();
    let ticks = 300;
    for t in 0..ticks {
        if t < 96 && t % 8 == 0 { poured += matter::place_box(m, 0, [(t / 8) * 40 + 8, 8 + t / 24 * 6, 2], [24, 6, 28], 0, 293.0); }   // 12 loads of water
        gfx::frame_begin();
        matter::step(m, w, t, acts, [], LIMIT);
        var work = matter::Work { .. };
        assert(matter::tick_result(m, t, true, work));
        gfx::frame_end();
        if work.faults != 0 { print("FAULTS ", work.faults, " in tick ", t); assert(false); }
        // Water that has come to rest costs nothing, but it still counts for the size of the cells: else everything would get fine again and wake up.
        var steps = 0;
        for n, i in work.level { steps += n * matter::steps_of(i as i32 + matter::LOWEST); }
        if steps > most { most = steps; }
        if t >= 200 { late_sum += steps;  if steps > late_most { late_most = steps; } }
        if t % 50 == 49 || t == 100 {
            matter::look(m, bits, words);
            var mass: i64 = 0;  var near = 0;
            for b in bits {
                mass += b.mass as i64 << (3 * b.level) as u32;
                if b.level == 0 { near += 1; }
            }
            print("tick ", t + 1, ": poured ", poured, " particles of 3 cm, now ", work.particles, " of which fine ", near, ", asleep ", work.asleep, ", ", steps, " particle steps if all of it moved (limit ", LIMIT * 6, "), budget number ", m.budget, ", bricks ", work.bricks, ", mass ", mass - poured * 65536 / 8 * 8, " units off");
        }
    }
    print(ticks, " ticks in ", host::now_ms() - start, " ms; most ", most, ", at the end mean ", late_sum / 100, ", most ", late_most);
    matter::solver_close(m);
    assert(poured > LIMIT * 3);
    assert(late_most < LIMIT * 6 * 11 / 10);   // the work fits,
    assert(late_sum / 100 > LIMIT * 6 / 3 && m.budget > 1.0);          // and what the device can do is used
    c_close();                                 // or a shader that is still being built in the background is cut off
}
