// tests/world/thin_test.goose (WS3): a thin door, turned, in its opening, near the eye: no ray may go through it. Where both faces of a wall lie in one page, there is air at both
// ends of the way through its plate: until 2026-12-24 a ray took that for nothing at all, and doors had slits (802 of 7,344 rays).
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";

fn main() {
    assert(gfx::init(true));
    setting::dear = 30.0;                      // so near that a pixel is 4 mm wide
    for n in 0..4 {
        var w = world::World { .. };
        world::create(w, 0, 1);
        fn slab(w: world::World&, id: u32, op: world::EditOp, a: f64, b: f64, c: f64, x: f64, y: f64, z: f64, turn: core::Turn, recipe: u32) {
            let e = world::Edit { op: op, shape: world::EditShape.Block { half: [setting::fixed(a * 16.0), setting::fixed(b * 16.0), setting::fixed(c * 16.0)], r: 0 }, at: setting::place(x, y, z), turn: turn, recipe: recipe, .. };
            world::add(w, core::EditId { id: id }, e);
        }
        let turn = core::Turn { q: [0, 4240, 0, 15826] };
        slab(w, 1, world::EditOp.Add, 6.0, 0.5, 6.0, 0.0, -0.5, -4.0, core::Turn { .. }, 3);
        if n != 1 { slab(w, 2, world::EditOp.Add, 3.0, 1.5, 0.125, 0.0, 1.5, -4.0, core::Turn { .. }, 1);
        slab(w, 3, world::EditOp.Remove, 0.5, 1.0, 0.2, 0.0, 1.0, -4.0, core::Turn { .. }, 0); }
        slab(w, 4, world::EditOp.Add, 0.48, 0.98, if n == 2 { 0.08 } else { 0.04 }, -0.067, 1.0, -4.25, turn, 2);
        if n == 3 { slab(w, 5, world::EditOp.Remove, 0.15, 0.15, 0.1, -0.067, 0.2, -4.25, turn, 0); }
        let at = setting::place(1.6, 1.7, -1.0);
        for s in [6.0, 2.0, 1.0] { setting::compare_rays(["a door in an opening", "a door alone", "a door 16 cm thick", "a door with a hole"][n], w, at, -28.0, -14.0, s, 40); }
    }
    assert(setting::rays_wrong == 0);
}
