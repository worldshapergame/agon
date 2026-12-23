// tests/world/pages_test.goose (WS3): do ready pages tell the truth? Views ask for pages on all levels; then random places in them are compared
// with the exact world: no matter in what is called free, no air in what is called solid, at the corners of cells the same distance.
// How: `check_pages` in setting/through.goose and shaders/world/check/pages.comp. docs/plans/ws3-pages.md §6.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";

var wrong: i64 = 0;
fn look_and_check(name: const u8[:], w: world::World&, at: core::FinePos, turn: f64, tilt: f64) {
    let c = setting::eye(at, turn, tilt, 60.0, 112, 72);
    var seen = setting::Seen { .. };
    let v = setting::view_of(at, c, 700);
    setting::show(w, v, c, 14, seen);
    print("  ", name, ":");
    wrong += setting::check_pages(w, setting::next(), 1500, false);
}

fn main() {
    assert(gfx::init(true));
    var only: u8[>..] = [];
    let _ = env("AGON_ONLY", only);            // "land", "all" (every kind of layer) or "edits": two can run side by side
    if only.len == 0 || only == "land" {
        var styles: setting::Named[>..] = [];
        setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
        var w = world::World { .. };
        setting::name_all(w);
        setting::open(w, styles[0], 5);
        let ground = setting::ground_at(w, 0, 0, -2) / 16.0;
        for i in 0..4 { look_and_check(["hills, 3 cm above the ground", "hills, 1.7 m", "hills, 80 m", "hills, 3 km"][i], w, setting::place(0.0, ground + [0.03, 1.7, 80.0, 3000.0][i], 0.0), 70.0 * i, -12.0); }
    }
    if only.len == 0 || only == "all" {
        var w = world::World { .. };
        setting::land(w);
        let ground = setting::ground_at(w, 0, 0, -2) / 16.0;
        for i in 0..3 { look_and_check(["every kind of layer, 20 cm above the ground", "every kind of layer, 15 m", "every kind of layer, 1 km"][i], w, setting::place(0.0, ground + [0.2, 15.0, 1000.0][i], 0.0), 100.0 * i, -15.0); }
    }
    if only.len == 0 || only == "edits" {
        for n in 0..5 {
            setting::begin((n + 31) as u32);
            var w = world::World { .. };
            world::create(w, 0, 1);
            let about = [0.2, 3.0, 40.0, 900.0, 30000.0][n];           // cells of 1/16 m
            let middle = world::moved(world::Spot { .. }, [0, (about * 32768.0) as! i64, 0]);
            for i in 0..60 {
                var one = setting::Drawn { .. };
                setting::any_edit(middle, about * (0.02 + setting::unit()), setting::within(5), setting::any_op(true), i % 3 == 0, one);
                setting::put(w, core::EditId { id: (i + 1) as u32 }, one);
            }
            var name: u8[..48] = "edits of about ";
            name.append(["1 cm", "20 cm", "2.5 m", "56 m", "1.9 km"][n]);
            look_and_check(name, w, world::fine_of(world::moved(middle, [(about * 3.0 * 32768.0) as! i64, (about * 1.5 * 32768.0) as! i64, (about * 4.0 * 32768.0) as! i64])), -36.9, -16.0);
        }
    }
    print(wrong, " places wrong");
    assert(wrong == 0);
}
