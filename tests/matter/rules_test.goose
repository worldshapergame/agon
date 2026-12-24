// tests/matter/rules_test.goose (WS4): the rule world.heat_speed. One number for all of heat: warming, burning and cooling follow it
// alike. And the file mods/agon.base/rules/world.json says the same as the defaults in the code (once WS2's data layer is there).
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import world from "../../src/world";
import data from "../../src/data";
import solid from "../../src/solid";
import matter from "../../src/matter";
import std;
extern fn c_close() = "gfx_close";

fn cooled(speed: f64) -> f64 {                 // by how many kelvin a glowing block of stone cools in eight ticks
    var m = matter::Matter { .. };
    matter::create(m, 1000);
    m.recipes.push(matter::test_recipe("stone"));
    matter::set_rules(m, matter::Rules { heat_speed: speed });
    matter::ground_box(m, [-2.0, -1.0, -2.0], [3.0, 0.0, 3.0]);
    matter::place_box(m, 0, [0, 0, 0], [6, 6, 6], 0, 900.0);
    for t in 0..8 { assert(matter::tick_whole(m, t, false).faults == 0); }
    var bits: matter::Bit[>..] = [];
    var words: i32[>..] = [];
    matter::look(m, bits, words);
    var sum = 0.0;
    for b in bits { sum += (900.0 - b.kelvin) / bits.len; }
    matter::solver_close(m);
    return sum;
}
fn main() {
    let usual = matter::Rules { .. };
    // Everything about heat, and nothing else, grows with the number
    var all: matter::MaterialRecipe[>..] = [];
    for name in ["wood", "char", "smoke", "water"] { all.push(matter::test_recipe(name)); }
    all[0].burns_to.push(matter::Share { recipe: 1, share: 0.25 });
    for &r in all {
        let once = matter::resolve(all, r, 0, usual.heat_speed);
        let twice = matter::resolve(all, r, 0, usual.heat_speed * 2.0);
        for x, i in once {
            let heat = i == 20 || i == 23 || i == 24 || i == 28 || i == 31;               // exchange | flame | burning up | glow | loss to the air
            if heat && r.boil_start > 0.0 { assert(abs(twice[i] - x * 2.0) <= abs(x) * 0.00001 || (i == 20 && r.name == "water")); }
            else if !heat { assert(twice[i] == x || (twice[i] != twice[i] && x != x)); }
        }
    }
    assert(gfx::init(true));
    let slow = cooled(usual.heat_speed / 10.0);
    let here = cooled(usual.heat_speed);
    let fast = cooled(usual.heat_speed * 2.0);
    print("a glowing stone cools in 8 ticks by ", slow, " K at heat_speed ", usual.heat_speed / 10.0, ", by ", here, " K at ", usual.heat_speed, ", by ", fast, " K at ", usual.heat_speed * 2.0);
    assert(here / slow > 8.0 && here / slow < 10.5 && fast / here > 1.7 && fast / here < 2.1);

    var d = data::Store { .. };
    let alone = [data::Source { id: "agon.base", version: "0.0.3", dir: "assets/base" }];
    if data::open(d, alone, "") && data::version(d, "rules") > 0 {
        var m = matter::Matter { .. };
        m.rules = matter::Rules { gravity: 1.0, air_temperature: 1.0, heat_speed: 1.0 };
        matter::reload(m, d);
        var said = usual;
        said.sea_level = 0.0;                  // what the file says; its zero is the water level of the terrain, which only the world knows
        assert(m.rules == said);
    }
    else { print("the data layer is only a stand-in here: mods/agon.base/rules/world.json was not read"); }
    c_close();                                 // or a shader that is still being built in the background is cut off
}
