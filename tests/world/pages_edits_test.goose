// tests/world/pages_edits_test.goose (WS3): do ready pages tell the truth where there are edits? As world/pages: random edits of all kinds, from things
// of a centimetre to things of kilometres.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";

fn main() {
    assert(gfx::init(true));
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
        setting::look_and_check(name, w, world::fine_of(world::moved(middle, [(about * 3.0 * 32768.0) as! i64, (about * 1.5 * 32768.0) as! i64, (about * 4.0 * 32768.0) as! i64])), -36.9, -16.0);
    }
    print(setting::pages_wrong, " places wrong");
    assert(setting::pages_wrong == 0);
}
