// tests/world/flush_test.goose (WS3): a door that was cut out of a wall, also with a cut exactly as thick as the wall. Nothing may be left in the
// opening: no ray is stopped, `distance` tells the full room, and the picture shows what lies behind it.
// Plan: docs/plans/ws3-exact-edits-terrain-regions.md §11.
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
        for z in [-3.0, -3.5, -3.8, -3.875, -3.9, -4.0] {
            let told = world::distance(w, setting::place(0.0, 1.2, z)) / 1048576.0;
            // The nearest is the edge of the door, or in the middle of the wall its side. 1 m is the most that is told right.
            let before = if z > -3.875 { z + 3.875 } else { 0.0 };
            let real = sqrt(0.25 + before * before);
            print("   in the doorway, z = ", z, ": ", told, " m to something solid, really ", real);
            assert(told > (if real < 1.0 { real } else { 1.0 }) - 0.004 && told < real + 0.003);
        }
        var stopped = 0;
        for i in 0..400 {
            setting::begin(i as! u32);
            let from = setting::place(setting::swing() * 0.4, 1.0 + setting::swing() * 0.8, -1.0 - setting::unit());
            let h, hit = world::ray_from(w, from, float3 { (setting::swing() * 0.02) as f32, (setting::swing() * 0.02) as f32, -1.0 }, 4.0);
            if hit { stopped += 1; }
        }
        print("   rays through the doorway that are stopped: ", stopped, " of 400");
        assert(stopped == 0);
        let at = setting::place(0.7, 1.6, 0.0);
        let c = setting::eye(at, 0.0, -4.0, 70.0, 480, 270);
        let v = setting::view_of(at, c, 0);
        var seen = setting::Seen { .. };
        setting::show(w, v, c, 10, seen);
        var name: u8[..48] = "";
        format(name, "door", (more * 100.0) as! i64, ".png");
        assert(host::png_write(name, seen.rgba, 480, 270));
        // Through the opening one sees the sky and the ground behind it, never the wall.
        var walls: i64 = 0;
        for y in 112..192 { for x in 188..228 {
            if seen.far[y * 480 + x] >= 0.0 && seen.recipe[y * 480 + x] == 1.0 { walls += 1; }
        } }
        print("   pixels of the opening that show the wall: ", walls, " of 3200");
        assert(walls == 0 && seen.recipe[150 * 480 + 100] == 1.0);              // beside it there is the wall
    }
}
