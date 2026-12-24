// tests/matter/metal_test.goose (WS4): iron and copper ring when they fall, they do not crack: from 6 cm, 1 m and 5 m. Stone beside them does.
// Many blows after each other are the hard part: the solver's errors must not add up to a crack.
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
    matter::ground_box(m, [-4.0, -1.0, -4.0], [12.0, 0.0, 12.0]);
    // as in mods/agon.base/matter/things.json
    var iron = matter::MaterialRecipe { name: "iron", rest_density: 7870.0, shear_modulus: 8.2e10, bulk_modulus: 1.7e11, yield_stress: 2.5e8, damage_threshold: 0.25, toughness: 60000.0, fatigue: 0.02, friction_angle: 30.0, melt_start: 1800.0, melt_end: 1811.0, boil_start: 3134.0, boil_end: 3134.0 };
    var copper = iron;
    copper.name = "copper";  copper.rest_density = 8960.0;  copper.shear_modulus = 4.8e10;  copper.bulk_modulus = 1.4e11;  copper.yield_stress = 7.0e7;  copper.damage_threshold = 0.45;
    m.recipes.push(iron);  m.recipes.push(copper);
    m.recipes.push(matter::MaterialRecipe { name: "stone", rest_density: 2600.0, shear_modulus: 2.0e10, bulk_modulus: 4.0e10, damage_threshold: 0.0002, toughness: 150.0, friction_angle: 45.0, grain: 0.1, melt_start: 1500.0, melt_end: 1600.0, boil_start: 9000.0, boil_end: 9000.0 });
    let high: i64[3] = [2, 32, 160];           // half cells: 6 cm, 1 m, 5 m
    for k: i64 in 0..3 { for h: i64 in 0..3 { matter::place_box(m, 0, [h * 32, high[h], k * 32], [8, 8, 8], k as! u32, 293.0); } }
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    matter::births_mark(m);
    var volume: f64 = 0.0;
    let start = host::now_ms();
    for t in 0..180 {
        matter::tick_whole(m, t, false);
        if t % 12 != 11 { continue; }
        matter::look(m, bits, words);
        for b in bits { if b.recipe < 2 { volume = matter::most(volume, b.volume); } }
    }
    print("180 ticks in ", host::now_ms() - start, " ms; the largest volume that a bit of metal ever believed to have: ", volume);
    for k in 0..3 { for h in 0..3 {
        var cracked = 0;  var part: f64 = 0.0;  var top: f64 = 0.0;  var low: f64 = 99.0;  var x: f64[2] = [99.0, -99.0];
        for b in bits { if b.mark / 512 == k * 3 + h {
            if b.damage > 0.99 { cracked += 1; }
            part += b.damage / 512.0;  top = matter::most(top, b.at[1]);  low = matter::least(low, b.at[1]);  x[0] = matter::least(x[0], b.at[0]);  x[1] = matter::most(x[1], b.at[0]);
        } }
        print("  ", m.recipes[k].name, " from ", high[h] * 3.125, " cm: cracked ", cracked, " of 512, mean damage ", part, ", ", (x[1] - x[0]) * 100.0 + 3.1, " cm wide and ", (top - low) * 100.0 + 3.1, " cm high (was 25)");
        if k < 2 { assert(cracked == 0 && part < 0.05); }
        if k == 2 && h == 2 { assert(cracked > 256); }
    } }
    matter::solver_close(m);
    c_close();                                 // or a shader that is still being built in the background is cut off
}
