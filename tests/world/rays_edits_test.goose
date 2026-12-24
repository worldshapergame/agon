// tests/world/rays_edits_test.goose (WS3): rays through pages against exact rays: random edits of all kinds, from things of a centimetre to
// things of kilometres. How two rays are compared: setting/rays.goose.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";

fn main() {
    assert(gfx::init(true));
    // Random edits of all kinds, on flat ground, from things of a centimetre to things of kilometres.
    {
        for n in 0..5 {
            setting::begin((n + 11) as u32);
            var w = world::World { .. };
            world::create(w, 0, 1);
            let about = [0.2, 3.0, 40.0, 900.0, 30000.0][n];           // cells of 1/16 m
            let middle = world::moved(world::Spot { .. }, [0, (about * 32768.0) as! i64, 0]);
            for i in 0..50 {
                var one = setting::Drawn { .. };
                setting::any_edit(middle, about * (0.05 + setting::unit()), setting::within(5), setting::any_op(false), false, one);
                setting::put(w, core::EditId { id: (i + 1) as u32 }, one);
            }
            var name: u8[..48] = "edits of about ";
            name.append(["1 cm", "20 cm", "2.5 m", "56 m", "1.9 km"][n]);
            setting::compare_rays(name, w, world::fine_of(world::moved(middle, [(about * 4.0 * 32768.0) as! i64, (about * 2.0 * 32768.0) as! i64, (about * 5.0 * 32768.0) as! i64])), -38.7, -17.0, 3.0, 25);
        }
    }
    print(if setting::rays_wrong == 0 { "all rays are right" } else { "WRONG" });
    assert(setting::rays_wrong == 0);
}
