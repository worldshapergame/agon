// tests/matter/reference_test.goose (WS4): small scenes with known hashes.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;

fn water() -> matter::MaterialRecipe { return matter::MaterialRecipe { name: "water", rest_density: 1000.0, viscosity: 0.001 }; }
fn rubber() -> matter::MaterialRecipe {
    return matter::MaterialRecipe { name: "rubber", rest_density: 625.0, shear_modulus: 60000.0, bulk_modulus: 100000.0, melt_start: 600.0, melt_end: 650.0, boil_start: 5000.0, boil_end: 5000.0 };
}
fn sand() -> matter::MaterialRecipe {
    return matter::MaterialRecipe { name: "sand", rest_density: 1600.0, shear_modulus: 1.0e7, bulk_modulus: 2.0e7, friction_angle: 34.0, melt_start: 1900.0, melt_end: 2000.0, boil_start: 5000.0, boil_end: 5000.0 };
}

fn main() {
    assert(gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    m.recipes.push(water()); m.recipes.push(rubber()); m.recipes.push(sand());
    // a box of 2 m, open above, its lower corner in the middle of nowhere
    matter::ground_box(m, [-1.0, -1.0, -1.0], [3.0, 0.0, 3.0]);
    matter::ground_box(m, [-1.0, -1.0, -1.0], [0.0, 3.0, 3.0]);
    matter::ground_box(m, [2.0, -1.0, -1.0], [3.0, 3.0, 3.0]);
    matter::ground_box(m, [-1.0, -1.0, -1.0], [3.0, 3.0, 0.0]);
    matter::ground_box(m, [-1.0, -1.0, 2.0], [3.0, 3.0, 3.0]);
    matter::place_box(m, 0, [0, 0, 0], [16, 32, 64], 0, 293.0);
    matter::place_box(m, 0, [30, 0, 20], [16, 16, 16], 2, 293.0);
    matter::place_box(m, 0, [30, 40, 20], [12, 12, 12], 1, 293.0);
    var w = world::World { .. };
    var acts = matter::Acts { .. };
    let ticks = 60;
    let start = host::now_ms();
    for t in 0..ticks {
        gfx::frame_begin();
        m.now = t;
        matter::tick_run(m, t, true);
        if t % 10 == 9 || t < 3 {
            var bits: matter::Bit[>..] = [];
            var words: i32[>..] = [];
            matter::look(m, bits, words);
            var work = matter::Work { .. };
            assert(matter::tick_result(m, t, true, work));
            var top: f64 = 0.0; var fast: f64 = 0.0; var low: f64 = 100.0; var jam: f64 = 0.0; var n = 0; var mass: i64 = 0;
            for b in bits {
                if b.recipe == 0 { top += b.at[1]; jam += b.volume; n += 1; }
                mass += b.mass;
                for a in 0..3 { if b.at[a] < low { low = b.at[a]; } if abs(b.speed[a]) > fast { fast = abs(b.speed[a]); } }
            }
            var text: u8[>..] = [];
            format_uint(text, work.hash, 16, 16, '0');
            print("tick ", t + 1, " hash ", text, " particles ", bits.len, " mass ", mass, " water level ", 2.0 * top / n, " m, squeezed ", jam / n, ", lowest ", low, ", fastest ", fast, " m/s, bricks ", work.bricks, " cells ", work.cells, " blocks ", work.blocks, " images ", work.images, " faults ", work.faults);
        } else {
            var work = matter::Work { .. };
            assert(matter::tick_result(m, t, true, work));
        }
        gfx::frame_end();
    }
    print(ticks, " ticks in ", host::now_ms() - start, " ms");
    matter::solver_close(m);
}
