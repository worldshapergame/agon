// tests/world/rays_test.goose (WS3): rays through pages against exact rays: the landscape from five heights, and thin things that stand on it.
// How two rays are compared: setting/rays.goose.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";
import os;

// A thing of a size in metres: its level is chosen so that its numbers are exact.
fn thing(w: world::World&, id: i64, shape: i64, x: f64, y: f64, z: f64, a: f64, b: f64, recipe: u32) {
    var level: i64 = 0;
    while setting::power(level) * 2.5 > a * 16.0 && level > -15 { level -= 1; }
    while setting::power(level) * 40.0 < a * 16.0 { level += 1; }
    let s = 16.0 / setting::power(level);
    var e = world::Edit { level: level as i8, at: setting::place(x, y, z), recipe: recipe, .. };
    if shape == 0 { e.shape = world::EditShape.Ball { r: setting::fixed(a * s) }; }
    if shape == 1 { e.shape = world::EditShape.Tube { r: setting::fixed(a * s), half_len: setting::fixed(b * s) }; }
    if shape == 2 { e.shape = world::EditShape.Block { half: [setting::fixed(b * s), setting::fixed(b * s), setting::fixed(a * s)], r: 0 }; }
    world::add(w, core::EditId { id: id as! u32 }, e);
}

fn main() {
    assert(gfx::init(true));
    var styles: setting::Named[>..] = [];
    setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
    var only: u8[>..] = [];
    let _ = env("AGON_ONLY", only);            // "poles": only what has this in its name
    {
        var w = world::World { .. };
        setting::name_all(w);
        setting::open(w, styles[0], 1);
        let ground = setting::ground_at(w, 0, 0, -2) / 16.0;
        if only == "ditch" { setting::compare_rays("land, a ditch from 60 m", w, setting::place(0.0, ground + 60.0, 0.0), 43.5, -24.0, 1.0, 40); }
        if only.len == 0 || only == "land" {
            setting::compare_rays("land, from 1.7 m", w, setting::place(0.0, ground + 1.7, 0.0), 40.0, -8.0, 1.0, 25);
            setting::compare_rays("land, along a crest", w, setting::place(0.0, ground + 1.7, 0.0), 58.0, 9.0, 1.0, 25);
            setting::compare_rays("land, from 60 m", w, setting::place(0.0, ground + 60.0, 0.0), 40.0, -14.0, 1.0, 25);
            setting::compare_rays("land, a ditch from 60 m", w, setting::place(0.0, ground + 60.0, 0.0), 43.5, -24.0, 1.0, 40);
            setting::compare_rays("land, from 2 km", w, setting::place(0.0, ground + 2000.0, 0.0), 40.0, -30.0, 1.0, 25);
            setting::compare_rays("land, from 5 km to the horizon", w, setting::place(0.0, ground + 5000.0, 0.0), 40.0, 0.0, 1.0, 25);
            setting::compare_rays("land, from 5 cm", w, setting::place(0.0, ground + 0.05, 0.0), 200.0, -20.0, 1.0, 25);
        }
        // Thin things on the ground: poles, balls and plates, from two pixels to large, and their shadows.
        if only.len == 0 || only == "poles" {
            for i in 0..60 {
                let far = 6.0 + 1.2 * i;
                let side = (setting::unit() - 0.5) * far * 0.34;
                let x = 0.6427876 * far + 0.7660444 * side;            // in front of an eye that looks 40 degrees from north
                let z = -0.7660444 * far + 0.6427876 * side;
                let y = setting::ground_at(w, (x * 16.0) as! i64, (z * 16.0) as! i64, -2) / 16.0;
                let thin = far * 0.00214 * (3.0 + 5.0 * setting::unit());                            // half of it: so many pixels
                thing(w, i + 1, i % 3, x, y + 1.0, z, thin, if i % 3 == 2 { 0.4 } else { 1.0 }, 13 + (i % 4) as u32);
            }
            setting::compare_rays("poles, balls and plates", w, setting::place(0.0, ground + 1.7, 0.0), 40.0, -3.0, 1.0, 25);
            setting::compare_rays("the same from above", w, setting::place(0.0, ground + 30.0, 0.0), 40.0, -40.0, 1.0, 25);
        }
    }
    print(if setting::rays_wrong == 0 { "all rays are right" } else { "WRONG" });
    assert(setting::rays_wrong == 0);
}
