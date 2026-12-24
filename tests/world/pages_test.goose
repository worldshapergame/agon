// tests/world/pages_test.goose (WS3): do ready pages tell the truth? Views ask for pages on all levels; then random places in them are compared
// with the exact world: no matter in what is called free, no air in what is called solid, at the corners of cells the same distance.
// How: `check_pages` in setting/through.goose and shaders/world/check/pages.comp. docs/plans/ws3-pages.md §6.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";

fn main() {
    assert(gfx::init(true));
    var only: u8[>..] = [];
    let _ = env("AGON_ONLY", only);            // "land" or "all" (every kind of layer): two can run side by side
    if only.len == 0 || only == "land" {
        var styles: setting::Named[>..] = [];
        setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
        var w = world::World { .. };
        setting::name_all(w);
        setting::open(w, styles[0], 5);
        let ground = setting::ground_at(w, 0, 0, -2) / 16.0;
        for i in 0..4 { setting::look_and_check(["hills, 3 cm above the ground", "hills, 1.7 m", "hills, 80 m", "hills, 3 km"][i], w, setting::place(0.0, ground + [0.03, 1.7, 80.0, 3000.0][i], 0.0), 70.0 * i, -12.0); }
    }
    if only.len == 0 || only == "all" {
        var w = world::World { .. };
        setting::land(w);
        let ground = setting::ground_at(w, 0, 0, -2) / 16.0;
        for i in 0..3 { setting::look_and_check(["every kind of layer, 20 cm above the ground", "every kind of layer, 15 m", "every kind of layer, 1 km"][i], w, setting::place(0.0, ground + [0.2, 15.0, 1000.0][i], 0.0), 100.0 * i, -15.0); }
    }
    print(setting::pages_wrong, " places wrong");
    assert(setting::pages_wrong == 0);
}
