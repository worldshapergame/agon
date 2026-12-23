// tests/matter/cost_test.goose (WS4): what a tick costs: water, fire and solids, each alone and all at once.
// The milliseconds are those of the chip that runs the test. The work is counted exactly and is the same on every chip. From it
// comes a CALCULATION for a phone with Mali-G715: every access to memory in the shaders is counted, with Arm's offline compiler and
// inside loops by hand. The upper figure is for threads that never share a line of memory. The lower one is for neighbours that do.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;

let WATER: u32 = 0;  let WOOD: u32 = 1;  let CHAR: u32 = 2;  let SMOKE: u32 = 3;  let STONE: u32 = 4;  let SAND: u32 = 5;  let RUBBER: u32 = 6;  let BEAM: u32 = 7;
let BUDGET: f64 = 1.5;                         // ms per frame for matter and solids (docs/ARCHITECTURE.md §12)
// Accesses per thread: upper and lower figure
let STEP: f64[2] = [70.1, 45.0];               // step PASS=3 per particle: at a wall; in the open, with the shared lines counted once
let HEAT: f64[2] = [123.0, 80.0];              // the same with heat, once per tick
let ENTER: f64[2] = [51.2, 28.0];              // step PASS=0, once per tick and particle
let CELL: f64[2] = [66.0, 33.0];               // step PASS=1 per cell in use: nine threads, 7.3 each
let ENTRY: f64[2] = [45.0, 5.6];               // and for each particle or image in it: five values for each of nine threads, which read the same ones
let NODE: f64[2] = [32.0, 7.3];                // step PASS=2 per node: 27 cells looked up
let SHARE: f64[2] = [54.0, 54.0];              // and for each cell in use: 27 nodes read two values
let CLOCK: f64 = 890000.0 * 7.0;               // cycles of all cores in a ms

fn scene(m: matter::Matter&, water: bool, fire: bool, solids: bool, small: bool) {
    matter::solver_empty(m);
    m.recipes.clear();  m.shapes.clear();  m.eyes.clear();  m.sources.clear();
    m.recipes_new = true;  m.ground_new = true;
    matter::ground_box(m, [-4.0, -1.0, -4.0], [8.0, 0.0, 12.0]);
    matter::ground_box(m, [-0.5, 0.0, -0.5], [2.5, 1.0, 0.0]);                 // a tray, 2 m x 0.5 m
    matter::ground_box(m, [-0.5, 0.0, 0.5], [2.5, 1.0, 1.0]);
    matter::ground_box(m, [-0.5, 0.0, -0.5], [0.0, 1.0, 1.0]);
    matter::ground_box(m, [2.0, 0.0, -0.5], [2.5, 1.0, 1.0]);
    for name in ["water", "wood", "char", "smoke", "stone", "sand", "rubber", "wood"] { m.recipes.push(matter::test_recipe(name)); }
    var wood: matter::MaterialRecipe& = &m.recipes[WOOD];
    wood.burns_to.push(matter::Share { recipe: CHAR, share: 0.25 });
    wood.burns_to.push(matter::Share { recipe: SMOKE, share: 0.75 });
    m.recipes[BEAM] = matter::MaterialRecipe { name: "beam", rest_density: 625.0, shear_modulus: 60000.0, bulk_modulus: 100000.0, damage_threshold: 0.05, toughness: 10.0, melt_start: 500.0, melt_end: 600.0, boil_start: 9000.0, boil_end: 9000.0 };
    if water {                                 // a pond with a column that falls into it
        matter::place_box(m, 0, [0, 0, 0], [(if small { 15 } else { 64 }) as i32, 4, 16], WATER, 293.0);
        matter::place_box(m, 0, [0, 4, 0], [(if small { 8 } else { 16 }) as i32, if small { 6 } else { 16 }, 16], WATER, 293.0);
    }
    if fire {                                  // two piles of sticks beside glowing stone
        for n in 0..(if small { 1 } else { 2 }) {
            let z = 48 + n * 32;
            matter::place_box(m, 0, [0, 0, z], [4, 6, 8], STONE, 1400.0);
            for k in 0..3 { for j in 0..3 {
                if k == 1 { matter::place_box(m, 0, [4 + j * 5, 2, z], [2, 2, 12], WOOD, 600.0); }
                else { matter::place_box(m, 0, [4, k * 2, z + j * 5], [12, 2, 2], WOOD, 600.0); }
            } }
        }
    }
    if solids {                                // a beam that breaks, rubber and stone that fall, a block of sand
        let n: i32 = if small { 4 } else { 8 };  let c: i32 = if small { 5 } else { 10 };
        matter::place_box(m, 0, [40, 32, 48], [4 as i32, n, n], BEAM, 293.0, [0.0; 3], true);
        matter::place_box(m, 0, [44, 32, 48], [24 as i32, n, n], BEAM, 293.0);
        matter::place_box(m, 0, [40, 20, 70], [c, c, c], RUBBER, 293.0);
        matter::place_box(m, 0, [60, 0, 70], [c, c, c], SAND, 293.0);
        matter::place_box(m, 0, [40, 6, 90], [n, n, n], STONE, 293.0);
    }
}
fn measure(m: matter::Matter&, name: const u8[:], water: bool, fire: bool, solids: bool, ticks: i32, small: bool = false) -> f64 {
    scene(m, water, fire, solids, small);
    var ms: f64[>..] = [];
    var names: u8[..32][>..] = [];
    var pass_ms: f64[>..] = [];
    var sum: f64[8] = [0.0; 8];                // particles, steps, cells, blocks, images, bricks, phone upper and lower
    var most: f64[8] = [0.0; 8];
    var from: i32 = 3;                         // the first ticks wait for shaders
    for t in 0..ticks {
        let start = host::now_ms();
        let work = matter::tick_whole(m, t, false);
        let took = host::now_ms() - start;
        if work.faults != 0 { print("FAULTS ", work.faults, " in tick ", t); assert(false); }
        if t < from { continue; }
        ms.push(took);
        var phone: f64[2] = [0.0; 2];
        for k in 0..2 {
            phone[k] = (work.steps * STEP[k] + work.particles * (HEAT[k] - STEP[k] + ENTER[k]) + work.cells * (CELL[k] + SHARE[k])
                + (work.steps + work.images as f64) * ENTRY[k] + work.blocks * 64.0 * NODE[k]) / CLOCK;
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
    print(name, ": ", mean, " ms per tick here, worst ", worst, " (", ticks - from, " ticks)");
    for n, i in names { print("    ", n, " ", pass_ms[i], " ms"); }
    print("    particles ", sum[0], ", particle steps ", sum[1], ", cells in use ", sum[2], ", blocks of nodes ", sum[3], ", images ", sum[4], ", bricks ", sum[5]);
    print("    calculated for Mali-G715, 7 cores at 890 MHz: between ", sum[7], " and ", sum[6], " ms per tick; worst tick ", most[7], " to ", most[6]);
    return most[6];                            // the upper figure in the worst tick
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
    matter::solver_close(m);
    assert(worst < BUDGET);
}
