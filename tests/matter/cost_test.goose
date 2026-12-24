// tests/matter/cost_test.goose (WS4): what a tick costs: water, fire and solids, each alone and all at once.
// TWO KINDS OF MILLISECONDS. "here": real time of the chip that runs the test. "phone": a CALCULATION for a Mali-G715 with 7 cores, not a
// measurement. The work is counted exactly in every tick and is the same on every chip. What each piece of it costs there:
//  - arithmetic: cycles from Arm's offline compiler (malioc 8.8) for the shaders as they are built, loops times how often they really run.
//    16 threads always run together: where their lists are not equally long, all of them wait for the longest (counted: 1.35 times as many rounds)
//  - memory: how many different lines of 64 bytes 16 threads side by side touch; one line, one cycle of a core. Counted by the running solver
//    itself in ticks 16 to 35 of the scenes "at once" (a copy of the shaders that notes every address)
//  - of the two, the slower one of each pass counts: a core does both at the same time
//  - what does not fit into the registers waits in slow memory, 172 to 264 bytes per thread. Lower figure: four threads share a line of it; upper: none does
//  - and the waits between the passes: an assumption
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
extern fn c_close() = "gfx_close";

let BUDGET: f64 = 1.5;                         // ms per frame for matter and solids (docs/ARCHITECTURE.md §12)
// Cycles of a core, lower and upper figure. In brackets: arithmetic; memory; bytes in slow memory
let ENTER: f64 = 15.1;                         // step PASS=0, once per tick and particle (9.5; 15.0; 0)
let STEP: f64[2] = [28.4, 49.1];               // step PASS=3 per particle and step (25.6; 18.1; 216). A bit of glass: up to 2.8 more, it looks for blows
let HEAT: f64[2] = [37.7, 64.5];               // the first step of a tick, which also carries heat (33.0; 25.3; 284)
let CELL: f64 = 23.4;                          // step PASS=1, arithmetic: per cell in use, three threads
let ENTRY: f64 = 15.4;                         // and for each particle or image in it, with the waiting for the longest list
let CELL_LINES: f64[2] = [40.6, 104.3];       // the same pass, memory: per cell, with 228 bytes per thread in slow memory
let ENTRY_LINES: f64 = 5.5;                    // and for each particle or image
let WARM: f64[2] = [1.4, 8.1];                 // step PASS=4, once per tick: per cell and per particle or image in it
let NODE: f64 = 28.3;                          // step PASS=2 per node that somebody reads (23.3; 28.3 in the mean of the six steps; 0), counted as if solids with numbers were near
let AROUND: f64 = 8.4;                         // everything around the steps, per particle: marking, sorting, joining, counting (memory)
let TELL: f64 = 1.5;                           // feel PASS=5 per particle, for probe: about 6 in every fourth tick (memory)
let WAITS: f64 = 0.3;                          // ms for about 27 waits between passes: an assumption, 0.01 ms each. Six more, 0.06 ms, once solids have numbers (PASS=5): not here
let CLOCK: f64 = 890000.0 * 7.0;               // cycles of all cores in a ms

fn measure(m: matter::Matter&, name: const u8[:], water: bool, fire: bool, solids: bool, ticks: i32, small: bool = false) -> f64 {
    matter::cost_build(m, water, fire, solids, small);
    var ms: f64[>..] = [];
    var names: u8[..32][>..] = [];
    var pass_ms: f64[>..] = [];
    var sum: f64[8] = [0.0; 8];                // particles, steps, cells, blocks, images, bricks, phone lower and upper
    var most: f64[8] = [0.0; 8];
    var nodes = 0.0;
    var from: i32 = 3;                         // the first ticks wait for shaders
    for t in 0..ticks {
        let start = host::now_ms();
        let work = matter::tick_whole(m, t, false);
        let took = host::now_ms() - start;
        if work.faults != 0 { print("FAULTS ", work.faults, " in tick ", t); assert(false); }
        if t < from { continue; }
        ms.push(took);
        nodes += work.nodes as f64 / (ticks - from);
        var phone: f64[2] = [0.0; 2];
        for k in 0..2 {
            let entries = work.steps + work.images as f64;
            let cells = matter::most(work.cells * CELL + entries * ENTRY, work.cells * CELL_LINES[k] + entries * ENTRY_LINES);
            phone[k] = (work.particles * (ENTER + HEAT[k] + AROUND + TELL) + (work.steps - work.particles) * STEP[k] + cells
                + (work.cells * WARM[0] + entries * WARM[1]) / 6.0 + work.nodes * NODE) / CLOCK + WAITS;
        }
        let now: f64[8] = [work.particles, work.steps, work.cells, work.blocks, work.images, work.bricks, phone[0], phone[1]];
        for x, i in now { sum[i] += x / (ticks - from);  most[i] = matter::most(most[i], x); }
        var times: gfx::PassTime[>..] = [];
        gfx::times(times);
        for one in times {
            var at: i64 = -1;
            for n, i in names { if n == one.name { at = i; } }
            if at < 0 { at = names.len;  names.push(one.name);  pass_ms.push(0.0); }
            pass_ms[at] += one.ms / (ticks - from);
        }
    }
    var mean: f64 = 0.0;  var worst: f64 = 0.0;
    for x in ms { mean += x / ms.len;  worst = matter::most(worst, x); }
    ms.sort();
    print(name, ": here ", mean, " ms per tick in the mean, ", ms[ms.len / 2], " in the middle, best ", ms[0], ", worst ", worst, " (real, ", ticks - from, " ticks)");
    for n, i in names { print("    ", n, " ", pass_ms[i], " ms"); }
    print("    particles ", sum[0], ", particle steps ", sum[1], ", cells in use ", sum[2], ", blocks of nodes ", sum[3], " with threads for nodes ", nodes, ", images ", sum[4], ", bricks ", sum[5]);
    print("    phone (calculated, Mali-G715, 7 cores at 890 MHz): ", sum[6], " to ", sum[7], " ms per tick, worst tick ", most[6], " to ", most[7],
        "; so ", ((BUDGET - WAITS) / (most[7] - WAITS) * sum[0]) as! i64, " particles like these surely fit into ", BUDGET, " ms");
    return most[7];                            // the upper figure in the worst tick
}
fn main() {
    assert(gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    var driver: u8[>..] = [];
    gfx::driver(driver);
    print("driver: ", driver);
    measure(m, "water alone", true, false, false, 60);
    measure(m, "fire alone", false, true, false, 60);
    measure(m, "solids alone", false, false, true, 60);
    measure(m, "water, fire and solids at once", true, true, true, 120);
    let worst = measure(m, "water, fire and solids at once, as much as surely fits on a phone", true, true, true, 120, true);
    matter::cost_start(m);                     // the same once more as the page "Check this phone" measures it: eight ticks at a time
    var best = 1000000.0;  var sum = 0.0;  var faults: u32 = 0;
    for k in 1..9 {
        let start = host::now_ms();
        let work = matter::cost_run(m, k * 8, 8);
        let ms = (host::now_ms() - start) / 8.0;
        faults = faults | work.faults;  sum += ms / 8.0;  best = matter::least(best, ms);
    }
    print("eight ticks at a time: ", sum, " ms per tick here, best ", best);
    assert(faults == 0);
    for scene in 0..matter::SCENES { assert(matter::check_in(m, scene, 40, false).hash == matter::check_known(scene)); }
    matter::solver_close(m);
    assert(worst < BUDGET);
    c_close();                                 // or a shader that is still being built in the background is cut off
}
