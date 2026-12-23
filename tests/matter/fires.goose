// tests/matter/fires.goose (WS4): the places of fire_test.goose and wet_test.goose.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
namespace fires;

let WATER: u32 = 0;  let WOOD: u32 = 1;  let CHAR: u32 = 2;  let SMOKE: u32 = 3;  let STONE: u32 = 4;  let SAND: u32 = 5;
struct Place { char_150: i32 = 0, mean_150: f64 = 0.0, was_burning: i32 = 0, name: u8[..40] = "", z: i64 = 0, char: i32 = 0, wood: i32 = 0, hot: i32 = 0, most_hot: i32 = 0, warm: f64 = 0.0, hottest: f64 = 0.0, gas: i32 = 0, first: i32 = -1, last_hot: i32 = -1 }

fn run(which: const i64[:], ticks: i32, all: Place[>..]&) {
    assert(gfx::init(true));
    var m = matter::Matter { .. };
    matter::create(m, 10000);
    matter::ground_box(m, [-4.0, -1.0, -4.0], [8.0, 0.0, 20.0]);
    matter::ground_box(m, [0.0, 0.0, -1.0], [0.5, 0.75, 13.75]);              // trays, so that water stays where it was poured
    matter::ground_box(m, [1.875, 0.0, -1.0], [2.5, 0.75, 13.75]);
    for i in 0..8 { matter::ground_box(m, [0.0, 0.0, i * 2.0 - 1.0], [2.5, 0.75, i * 2.0 - 0.625]); }
    for i in [3, 6] {                          // tight ones for the boards that get the water, and for their twins that stay dry
        let tray = i * 2.0;
        matter::ground_box(m, [0.5, 0.0, tray - 0.75], [0.9375, 0.75, tray + 1.25]);
        matter::ground_box(m, [1.5625, 0.0, tray - 0.75], [1.875, 0.75, tray + 1.25]);
        matter::ground_box(m, [0.5, 0.0, tray - 0.75], [1.875, 0.75, tray - 0.0625]);
        matter::ground_box(m, [0.5, 0.0, tray + 0.4375], [1.875, 0.75, tray + 1.25]);
    }
    for name in ["water", "wood", "char", "smoke", "stone", "sand"] { m.recipes.push(matter::test_recipe(name)); }
    var wood: matter::MaterialRecipe& = &m.recipes[WOOD];
    wood.burns_to.push(matter::Share { recipe: CHAR, share: 0.25 });
    wood.burns_to.push(matter::Share { recipe: SMOKE, share: 0.75 });
    let names: u8[..40][7] = ["burns", "no heat", "no air: buried in sand", "water after 150 ticks", "no fuel: stone", "water boils", "the same without water"];
    for i in which { all.push(Place { name: names[i], z: i * 64 }); }
    for p in all {
        let i = p.z / 64;
        if i == 2 {                            // sand all around, 4 half cells thick, on top as well
            matter::place_box(m, 0, [28, 0, p.z - 4], [4, 12, 16], SAND, 293.0);
            matter::place_box(m, 0, [44, 0, p.z - 4], [4, 12, 16], SAND, 293.0);
            matter::place_box(m, 0, [32, 0, p.z - 4], [12, 12, 4], SAND, 293.0);
            matter::place_box(m, 0, [32, 0, p.z + 8], [12, 12, 4], SAND, 293.0);
            matter::place_box(m, 0, [32, 8, p.z], [12, 4, 8], SAND, 293.0);
        }
        if i == 2 { matter::place_box(m, 0, [36, 0, p.z], [8, 8, 8], WOOD, 293.0); }
        else if i == 3 || i == 6 {                       // boards that cover the floor of the tray; half of them glow already
            matter::place_box(m, 0, [30, 0, p.z - 2], [8, 2, 16], WOOD, 1000.0);
            matter::place_box(m, 0, [38, 0, p.z - 2], [12, 2, 16], WOOD, 293.0);
        }
        else if i < 5 {                        // a pile of sticks, 6 cm thick, laid crosswise
            for k in 0..3 { for j in 0..3 {
                if k == 1 { matter::place_box(m, 0, [36 + j * 5, 2, p.z], [2, 2, 12], if i == 4 { STONE } else { WOOD }, 293.0); }
                else { matter::place_box(m, 0, [36, k * 2, p.z + j * 5], [12, 2, 2], if i == 4 { STONE } else { WOOD }, 293.0); }
            } }
        }
        if i != 1 && i != 3 && i < 5 { matter::place_box(m, 0, [32, 0, p.z], [4, 6, 8], STONE, 1400.0); }
        if i == 5 { matter::place_box(m, 0, [32, 0, p.z], [12, 4, 12], STONE, 1400.0);  matter::place_box(m, 0, [32, 4, p.z], [12, 4, 12], WATER, 353.0); }
    }
    let start = host::now_ms();
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    var whole: i64 = 0;
    for t in 0..ticks {
        if t == 150 && which[0] == 3 { matter::place_box(m, 0, [30, 6, 3 * 64 - 2], [20, 5, 16], WATER, 293.0); }
        let work = matter::tick_whole(m, t, false);
        if work.faults != 0 { print("FAULTS ", work.faults, " in tick ", t); assert(false); }
        if t % 30 != 29 && t != 0 { continue; }
        matter::look(m, bits, words);
        var mass: i64 = 0;
        for b in bits { mass += b.mass; }
        let gone = matter::air_mass(m, 0);
        mass += gone;
        if t == 0 { whole = mass; }
        let watered = t == 179 && which[0] == 3;
        if watered { whole = mass; }           // with the water that came
        assert(mass == whole);                 // to the unit: particles and what became air
        for &p in all {
            p.char = 0;  p.wood = 0;  p.hot = 0;  p.warm = 0.0;  p.hottest = 0.0;  p.gas = 0;
            for b in bits {
                let z = b.at[2] * 32.0 - p.z;
                if z < -20.0 || z > 44.0 { continue; }
                if b.recipe == CHAR { p.char += 1; }
                if b.recipe == SMOKE || (b.recipe == WATER && b.kelvin > 373.5) { p.gas += 1; }
                if b.recipe == WOOD { p.wood += 1;  p.warm += b.kelvin;  if b.kelvin > 573.0 { p.hot += 1; } p.hottest = matter::most(p.hottest, b.kelvin); }
                if p.z == 320 && b.recipe == WATER && b.kelvin <= 373.5 { p.wood += 1;  p.warm += b.kelvin;  p.hottest = matter::most(p.hottest, b.kelvin); }
            }
            if p.hot > 0 { if p.first < 0 { p.first = t as i32; } p.last_hot = t as i32; }
            if p.hot > p.most_hot { p.most_hot = p.hot; }
        }
        if t == 149 { for &p in all { p.char_150 = p.char;  p.was_burning = p.hot;  p.mean_150 = p.warm / matter::most(p.wood, 1.0); } }
        if t % 150 == 149 {
            print("tick ", t + 1, " particles ", bits.len, " mass ", mass, " of it in the air ", gone, if mass == whole { " equal" } else { " DIFFERENT" }, " born ", work.born, " bricks ", work.bricks, " fastest ", work.fast[6] * 22.5, " m/s");
            for p in all { print("    ", p.name, ": wood ", p.wood, " (", if p.wood > 0 { p.warm / p.wood } else { 0.0 }, " K, hottest ", p.hottest, "), burning ", p.hot, " most ", p.most_hot, ", char ", p.char, ", gas ", p.gas, ", burned from tick ", p.first, " to ", p.last_hot); }
        }
    }
    print(ticks, " ticks in ", host::now_ms() - start, " ms");
    matter::solver_close(m);
}
