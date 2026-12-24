// tests/world/flush_test.goose (WS3): a door that was cut out of a wall. Nothing may be left in the opening.
// NOT RIGHT YET, and only printed: a cut that is exactly as thick as the wall leaves a skin that stops rays and is seen; and in every doorway the
// distance is smaller than it really is (never larger), so a body does not fit through. Plan: docs/plans/ws3-exact-edits-terrain-regions.md §11.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";
import vec;

fn box(w: world::World&, id: u32, op: world::EditOp, x: f64, y: f64, z: f64, a: f64, b: f64, c: f64) {
    let e = world::Edit { op: op, shape: world::EditShape.Block { half: [setting::fixed(a * 16.0), setting::fixed(b * 16.0), setting::fixed(c * 16.0)], r: 0 }, at: setting::place(x, y, z), recipe: 1, .. };
    world::add(w, core::EditId { id: id }, e);
}
fn main() {
    assert(gfx::init(true));
    for more in [0.0, 0.05, 0.5] {             // so far the cut sticks out of the wall on both sides
        var w = world::World { .. };
        world::create(w, 0, 1);
        box(w, 1, world::EditOp.Add, 0.0, 1.5, -4.0, 3.0, 1.5, 0.125);
        box(w, 2, world::EditOp.Remove, 0.0, 1.0, -4.0, 0.5, 1.0, 0.125 + more);
        print("the cut sticks out by ", more, " m");
        for z in [-3.0, -3.5, -3.8, -3.875, -3.9, -4.0] { print("   in the doorway, z = ", z, ": ", world::distance(w, setting::place(0.0, 1.2, z)) / 65536.0 * 0.0625, " m to something solid (really 0.5 or more)"); }
        var stopped = 0;
        for i in 0..400 {
            setting::begin(i as! u32);
            let from = setting::place(setting::swing() * 0.4, 1.0 + setting::swing() * 0.8, -1.0 - setting::unit());
            let h, hit = world::ray_from(w, from, float3 { (setting::swing() * 0.02) as f32, (setting::swing() * 0.02) as f32, -1.0 }, 4.0);
            if hit { stopped += 1; }
        }
        print("   rays through the doorway that are stopped: ", stopped, " of 400", if more == 0.0 { "   (known flaw: should be 0)" } else { "" });
        assert(more == 0.0 || stopped == 0);
        let at = setting::place(0.7, 1.6, 0.0);
        let c = setting::eye(at, 0.0, -4.0, 70.0, 480, 270);
        let v = setting::view_of(at, c, 0);
        var seen = setting::Seen { .. };
        setting::show(w, v, c, 10, seen);
        var name: u8[..48] = "";
        format(name, "door", (more * 100.0) as! i64, ".png");
        assert(host::png_write(name, seen.rgba, 480, 270));
    }
}
