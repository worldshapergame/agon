// tests/world/doors_test.goose (WS3): a real body walks through openings that were cut in every way, also with a cut exactly as thick as the wall.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import logic from "../../src/logic";
import matter from "../../src/matter";
import session from "../../src/session";
import solid from "../../src/solid";
import ui from "../../src/ui";
import player from "../../src/player";
import world from "../../src/world";
import setting from "./setting";
import vec;

fn put(w: world::World&, id: u32, op: world::EditOp, shape: world::EditShape, x: f64, y: f64, z: f64, turn: core::Turn) {
    let e = world::Edit { op: op, shape: shape, at: setting::place(x, y, z), recipe: 1, turn: turn, .. };
    world::add(w, core::EditId { id: id }, e);
}
fn slab(a: f64, b: f64, c: f64) -> world::EditShape { return world::EditShape.Block { half: [setting::fixed(a * 16.0), setting::fixed(b * 16.0), setting::fixed(c * 16.0)], r: 0 }; }
let NONE = core::Turn { .. };
let NAMES: u8[..40][9] = ["a block, flush", "a block that sticks out", "a tube, flush", "a ball", "two blocks side by side", "a stroke 1 m wide", "a turned wall, flush", "two walls, one cut", "forty balls"];
fn build(w: world::World&, n: i64) {
    let turn = if n == 6 { core::Turn { q: [0, 5000, 0, 15000] } } else { NONE };
    world::create(w, 0, 1);
    put(w, 90, world::EditOp.Add, slab(6.0, 0.5, 6.0), 0.0, -0.5, -4.0, NONE);          // the floor
    put(w, 1, world::EditOp.Add, slab(3.0, 1.5, 0.125), 0.0, 1.5, -4.0, turn);
    if n == 7 { put(w, 2, world::EditOp.Add, slab(3.0, 1.5, 0.125), 0.0, 1.5, -4.6, NONE); }
    if n == 0 || n == 6 { put(w, 3, world::EditOp.Remove, slab(0.5, 1.0, 0.125), 0.0, 1.0, -4.0, turn); }
    if n == 1 { put(w, 3, world::EditOp.Remove, slab(0.5, 1.0, 0.175), 0.0, 1.0, -4.0, NONE); }
    if n == 2 { put(w, 3, world::EditOp.Remove, world::EditShape.Tube { r: setting::fixed(16.0), half_len: setting::fixed(24.0) }, 0.0, 1.0, -4.0, core::Turn { q: [11585, 0, 0, 11585] }); }
    if n == 3 { put(w, 3, world::EditOp.Remove, world::EditShape.Ball { r: setting::fixed(17.0) }, 0.0, 1.0, -4.0, NONE); }
    if n == 4 { put(w, 3, world::EditOp.Remove, slab(0.25, 1.0, 0.125), -0.25, 1.0, -4.0, NONE); put(w, 4, world::EditOp.Remove, slab(0.25, 1.0, 0.125), 0.25, 1.0, -4.0, NONE); }
    if n == 5 {
        put(w, 3, world::EditOp.Remove, world::EditShape.Stroke { first: 0, count: 0 }, 0.0, 0.2, -4.0, NONE);
        for i in 0..8 { let q = world::StrokePoint { step: [(if i == 0 { 0 } else { 300 }) as! i16, (if i == 0 { 0 } else { 3000 }) as! i16, 0], r: 512 }; world::stroke_point(w, core::EditId { id: 3 }, q); }
    }
    if n == 7 { put(w, 3, world::EditOp.Remove, slab(0.5, 1.0, 0.425), 0.0, 1.0, -4.3, NONE); }
    if n == 8 { setting::begin(5); for i in 0..40 { put(w, (3 + i) as u32, world::EditOp.Remove, world::EditShape.Ball { r: setting::fixed(4.0 + setting::unit() * 4.0) }, setting::swing() * 0.6, 1.0 + setting::swing() * 0.8, -4.0 + setting::swing() * 0.1, NONE); } }
}

fn main() {
    var wrong: i64 = 0;
    let m = player::Moves { climbs: false, .. };
    for n in 0..9 {
        var w = world::World { .. };
        build(w, n);
        for aside in [0.0, 0.12, -0.3] {
            var b = player::Walker { .. };
            player::put(b, setting::place(aside, 0.02, -2.0));
            let base = b.base.z;
            var frames: i64 = 0;
            var all = 0.0;
            var worst = 0.0;
            var z = 0.0;
            for i in 0..420 {
                let from = host::now_ms();
                player::move(b, w, m, player::Wish { ahead: 1.0, .. }, 0.0, false, 1.0 / 60.0);
                let took = host::now_ms() - from;
                all += took;
                frames += 1;
                if took > worst { worst = took; }
                z = b.base.z * 0.0625 + b.at.z;
                if z < -5.6 { break; }
            }
            let through = z < -5.6;
            print("  ", NAMES[n], ", ", aside, " m beside its middle: ", if through { "through" } else { "STOPPED" }, " at z = ", z, " after ", frames, " frames; ", all / frames, " ms a frame, at most ", worst);
            if !through { wrong += 1; }
        }
    }
    print(wrong, " times stopped");
    assert(wrong == 0);
}
