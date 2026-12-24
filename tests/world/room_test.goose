// tests/world/room_test.goose (WS3): how much room `distance` tells in and around openings, against a slow search that knows nothing of edits:
// it asks the value of the world in small steps in all directions. What is told may never be more than there is.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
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
    put(w, 1, world::EditOp.Add, slab(3.0, 1.5, 0.125), 0.0, 1.5, -4.0, turn);
    if n == 7 { put(w, 2, world::EditOp.Add, slab(3.0, 1.5, 0.125), 0.0, 1.5, -4.6, NONE); }
    if n == 0 || n == 6 { put(w, 3, world::EditOp.Remove, slab(0.5, 1.0, 0.125), 0.0, 1.0, -4.0, turn); }
    if n == 1 { put(w, 3, world::EditOp.Remove, slab(0.5, 1.0, 0.175), 0.0, 1.0, -4.0, NONE); }
    if n == 2 { put(w, 3, world::EditOp.Remove, world::EditShape.Tube { r: setting::fixed(8.0), half_len: setting::fixed(16.0) }, 0.0, 1.0, -4.0, core::Turn { q: [11585, 0, 0, 11585] }); }
    if n == 3 { put(w, 3, world::EditOp.Remove, world::EditShape.Ball { r: setting::fixed(10.0) }, 0.0, 1.0, -4.0, NONE); }
    if n == 4 { put(w, 3, world::EditOp.Remove, slab(0.25, 1.0, 0.125), -0.25, 1.0, -4.0, NONE); put(w, 4, world::EditOp.Remove, slab(0.25, 1.0, 0.125), 0.25, 1.0, -4.0, NONE); }
    if n == 5 {
        put(w, 3, world::EditOp.Remove, world::EditShape.Stroke { first: 0, count: 0 }, 0.0, 0.2, -4.0, NONE);
        for i in 0..8 { let q = world::StrokePoint { step: [(if i == 0 { 0 } else { 300 }) as! i16, (if i == 0 { 0 } else { 3000 }) as! i16, 0], r: 512 }; world::stroke_point(w, core::EditId { id: 3 }, q); }
    }
    if n == 7 { put(w, 3, world::EditOp.Remove, slab(0.5, 1.0, 0.425), 0.0, 1.0, -4.3, NONE); }
    if n == 8 { setting::begin(5); for i in 0..40 { put(w, (3 + i) as u32, world::EditOp.Remove, world::EditShape.Ball { r: setting::fixed(4.0 + setting::unit() * 4.0) }, setting::swing() * 0.6, 1.0 + setting::swing() * 0.8, -4.0 + setting::swing() * 0.1, NONE); } }
}
fn solid(w: const world::World&, x: f64, y: f64, z: f64) -> bool { let d, recipe = world::at_level(w, setting::place(x, y, z), 0); return d < -200; }
// The nearest solid place, by looking only: many directions in steps of 1 cm, then closer and closer around the best one. In metres, 1 at most.
fn by_looking(w: const world::World&, x: f64, y: f64, z: f64) -> f64 {
    var best = 1.0;
    var way = [0.0, 1.0, 0.0];
    for i in 0..3000 {
        var a = [setting::swing(), setting::swing(), setting::swing()];
        let near = if i < 1200 { 0.0 } else { 0.3 / (1.0 + (i - 1200) * 0.03) };
        if near > 0.0 { for k in 0..3 { a[k] = way[k] + a[k] * near; } }
        let long = sqrt(a[0] * a[0] + a[1] * a[1] + a[2] * a[2]);
        if long < 0.01 || near == 0.0 && long > 1.0 { continue; }
        for k in 0..3 { a[k] = a[k] / long; }
        var t = if near > 0.0 { best - 0.05 } else { 0.005 };
        if t < 0.0 { t = 0.0; }
        while t < best {
            if solid(w, x + a[0] * t, y + a[1] * t, z + a[2] * t) { best = t; way = a; break; }
            t += if near > 0.0 { 0.0025 } else { 0.01 };
        }
    }
    return best;
}
fn main() {
    var wrong: i64 = 0;
    for n in 0..9 {
        var w = world::World { .. };
        build(w, n);
        var most = 0.0;                        // told more than there is
        var least = 0.0;                       // told less
        var ns: i64 = 0;
        var boxes_: i64 = 0;
        var slowest: i64 = 0;
        var count: i64 = 0;
        setting::begin((n + 100) as! u32);
        for i in 0..24 {
            let x = setting::swing() * 0.55;
            let y = 1.0 + setting::swing() * 0.9;
            let z = -4.0 + setting::swing() * (if i % 2 == 0 { 0.15 } else { 0.8 });
            if solid(w, x, y, z) { continue; }
            let looked = by_looking(w, x, y, z);
            let from = host::now_ms();
            let told = world::distance(w, setting::place(x, y, z)) / 1048576.0;
            let took = ((host::now_ms() - from) * 1000000.0) as! i64;
            count += 1;
            ns += took;
            boxes_ += world::room.asked;
            if world::room.asked > slowest { slowest = world::room.asked; }
            let of = if told > 1.0 { 1.0 } else { told };
            if of - looked > most { most = of - looked; }
            if looked - of > least { least = looked - of; if looked - of > 0.02 { print("      at ", x, " ", y, " ", z, ": told ", told, " m, by looking ", looked, " m; boxes ", world::room.asked); } }
        }
        print("  ", NAMES[n], ": ", count, " places; told too much by ", most * 1000.0, " mm at most, too little by ", least * 1000.0, " mm; ", ns / count / 1000, " us each, boxes ", boxes_ / count, ", most ", slowest);
        if most > 0.004 || least > (if n == 8 { 0.08 } else { 0.04 }) { wrong += 1; }          // in a tangle the search may give up, and then says less
        var stopped: i64 = 0;
        for i in 0..100 {
            let from = setting::place(setting::swing() * 0.2, 1.0 + setting::swing() * 0.2, -2.0 - setting::unit());
            let h, hit = world::ray_from(w, from, float3 { (setting::swing() * 0.02) as f32, (setting::swing() * 0.02) as f32, -1.0 }, 4.0);
            if hit { stopped += 1; }
        }
        print("      rays through its middle that are stopped: ", stopped, " of 100");
        if stopped > 0 { wrong += 1; }
    }
    print(wrong, " openings wrong");
    assert(wrong == 0);
}
