// tests/world/moved_test.goose (WS3): a piece with a place, a turn and a size. What it looks like in its own frame must not depend on where it lies, moving it often must
// leave nothing behind, a ray must say which piece it met, a body must walk through its hole and be stopped by the rest, and the picture must show the same.
// Plan: docs/plans/ws3-pieces.md, step 2.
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

let THING = core::PieceId { id: 77 };
let STILL = world::Piece { .. };
fn size_of_(x: f64) -> f64 { return if x < 0.0 { -x } else { x }; }
fn value(w: const world::World&, s: world::Spot, level: i32) -> f64, u32 {      // cells of level 0
    let f = world::frame_of(s, level, level);
    world::ask_in(w, f);
    let p = world::way(f, s);
    let m = world::mixed(w, world::asked, p);
    return clamp(m.d, -4.0, 4.0) * world::cells(level), m.recipe;
}
fn fill(w: world::World&, seed: i64, about: f64) {
    setting::begin(seed as! u32 * 13 + 5);
    for i in 0..40 {
        var d = setting::Drawn { .. };
        let kind = setting::within(5);
        let op = if i % 4 == 1 { world::EditOp.Flatten } else { setting::any_op(true) };
        setting::any_edit(world::Spot { .. }, about * (0.1 + setting::unit()), kind, op, i % 3 == 0, d);
        d.e.on = THING;
        let id = core::EditId { id: (i + 1) as! u32 };
        world::add(w, id, d.e);
        for &q in d.points { world::stroke_point(w, id, q); }
    }
}
fn any_pose(n: i64) -> world::Piece {
    let high = world::fine_of(world::moved(world::Spot { cell: [setting::within(4000000) - 2000000, 900000, setting::within(4000) - 2000], .. }, [setting::within(65536), setting::within(65536), setting::within(65536)]));
    return world::Piece { at: high, turn: if n % 4 == 0 { core::Turn { .. } } else { setting::any_turn() }, scale: ([65536, 65536, 32768, 131072, 100000, 20000][n % 6]) as i32, .. };
}

fn main() {
    assert(gfx::init(true));
    var bad: i64 = 0;
    // 1. The same thing lying somewhere, turned, larger or smaller: every place of it has the same value.
    var places: i64 = 0;  var inside: i64 = 0;  var wrong: i64 = 0;  var kinds: i64 = 0;  var most = 0.0;  var rims: i64 = 0;
    for n in 0..12 {
        let about = [6.0, 40.0][n % 2];
        var own = world::World { .. };          // here it lies in the frame of the world
        world::create(own, 0, 1);
        var w = world::World { .. };
        world::create(w, 0, 1);
        setting::begin(n as! u32 + 50);
        let pose = any_pose(n);
        let high_ = world::Piece { at: core::FinePos { cell: core::CellPos { x: 0, y: 900000, z: 0 }, .. }, .. };
        world::add_piece(own, THING, high_, []);
        if n % 3 != 0 { world::add_piece(w, THING, pose, []); }
        fill(own, n, about);
        fill(w, n, about);
        if n % 3 == 0 { world::add_piece(w, THING, pose, []); }        // the edits were there before their piece
        let scale = pose.scale / 65536.0;
        setting::begin(n as! u32 + 900);
        for i in 0..1500 {
            let q = world::fine_of(setting::near(world::Spot { .. }, about * 1.8, about * 1.4, about * 1.8));
            let a, ra = value(own, world::spot_of(session::out_of(high_, q)), -3);
            let there = session::out_of(pose, q);
            let back = world::into_piece(pose, world::spot_of(there));
            let off = size_of_(session::away(back).x - session::away(q).x) + size_of_(session::away(back).y - session::away(q).y) + size_of_(session::away(back).z - session::away(q).z);
            if off > 0.0005 / scale { bad += 1;  if bad < 4 { print("   into the frame of the piece: ", off, " cells beside it"); } }
            let b, rb = value(w, world::spot_of(there), ([-3, -3, -4, -2, -2, -5][n % 6]) as i32);           // cells as large as those of the thing, as near as it goes: what is thinner than half a cell looks thicker
            if size_of_(a) >= 0.24 || size_of_(b) >= 0.24 { if a * b < 0.0 { wrong += 1;  if wrong < 6 { print("   thing ", n, " place ", i, ": ", a, " is ", b / scale); } }  continue; }        // farther away both say only: far
            places += 1;
            if a < 0.0 { inside += 1; }
            var d = size_of_(b / scale - a);
            if d > 0.02 {                      // at the rim of a brush the value jumps: then the same value must be there not more than 1.3 mm beside it
                var low = a;  var high = a;
                for k in 0..6 {
                    var by: i64[3] = [0; 3];
                    by[k / 2] = if k & 1 == 0 { 655 } else { -655 };
                    let beside, kind = value(own, world::moved(world::spot_of(session::out_of(high_, q)), by), -3);
                    low = min(low, beside);  high = max(high, beside);
                }
                if b / scale < low { d = low - b / scale; } else if b / scale > high { d = b / scale - high; } else { d = 0.0;  rims += 1; }
            }
            if d > most { most = d; }
            if d > 0.02 { wrong += 1;  if wrong < 6 { print("   thing ", n, " place ", i, ", size ", scale, ": ", a, " is ", b / scale); } }
            else if ra != rb && a < -0.02 { kinds += 1; }
        }
    }
    print(places, " places near the surface of things, ", inside, " in them: ", wrong, " wrong, at most ", most * 62.5, " mm beside it, ", kinds, " of another material; ", rims, " at a rim, where the value jumps");
    // 2. Moved a thousand times: the same bits as put down there at once, and no memory more.
    {
        var w = world::World { .. };  world::create(w, 0, 1);
        var once = world::World { .. };  world::create(once, 0, 1);
        world::add_piece(w, THING, STILL, []);
        fill(w, 4, 20.0);
        setting::begin(77);
        var pose = any_pose(5);
        var after: i64 = 0;
        let from = host::now_ms();
        for i in 0..300 { pose = any_pose(i);  world::set_piece(w, THING, pose);  if i == 100 { after = w.mem.len; } }
        let took = (host::now_ms() - from) / 300.0;
        let words = w.mem.len;
        world::add_piece(once, THING, pose, []);
        fill(once, 4, 20.0);
        var differ: i64 = 0;  var near: i64 = 0;
        setting::begin(5);
        for i in 0..4000 {
            let s = world::spot_of(session::out_of(pose, world::fine_of(setting::near(world::Spot { .. }, 36.0, 28.0, 36.0))));
            let a, ra = value(w, s, -1);
            let b, rb = value(once, s, -1);
            if a != b || ra != rb { differ += 1; }
            if size_of_(a) < 1.9 { near += 1; }
        }
        print("moved 300 times: ", took, " ms each for 40 edits; ", differ, " of 4000 places differ from putting it down once, ", near, " near a surface; memory ", after, " words after 100, ", words, " after all");
        if differ > 0 || words > after + after / 20 { bad += 1; }                     // what the table of places needs changes a little; one lost copy of the thing would be 1500 words
        for i in 0..40 {
            let id = core::EditId { id: (i + 1) as! u32 };
            var a: world::StrokePoint[>..] = [];  var b: world::StrokePoint[>..] = [];
            let x, xt = world::edit(w, id);
            let y, yt = world::edit(once, id);
            world::stroke(w, id, a);  world::stroke(once, id, b);
            if !xt || !yt || !world::same_edit(x, y) || a.len != b.len { bad += 1;  print("   edit ", i + 1, " changed"); }
            for k in 0..a.len { if a[k] != b[k] { bad += 1; } }
        }
        world::remove_piece(w, THING);
        var left: i64 = 0;
        setting::begin(5);
        for i in 0..2000 { let v, r = value(w, world::spot_of(session::out_of(pose, world::fine_of(setting::near(world::Spot { .. }, 36.0, 28.0, 36.0)))), -1);  if v < 1.9 { left += 1; } }
        let p, there = world::piece(w, THING);
        print("taken away: ", left, " of 2000 places still have something; the world says it is there: ", there);
        if left > 0 || there { bad += 1; }
        world::add_piece(w, THING, pose, []);
        differ = 0;
        setting::begin(5);
        for i in 0..2000 { let s = world::spot_of(session::out_of(pose, world::fine_of(setting::near(world::Spot { .. }, 36.0, 28.0, 36.0))));  let a, ra = value(w, s, -1);  let b, rb = value(once, s, -1);  if a != b || ra != rb { differ += 1; } }
        print("brought back: ", differ, " of 2000 places differ");
        if differ > 0 { bad += 1; }
    }
    // 3. A door with a cat flap, turned by 90 and by 30 degrees in its opening.
    var w = world::World { .. };
    world::create(w, 0, 1);
    fn slab(w: world::World&, id: u32, op: world::EditOp, a: f64, b: f64, c: f64, x: f64, y: f64, z: f64, on: core::PieceId, recipe: u32) {
        let e = world::Edit { op: op, shape: world::EditShape.Block { half: [setting::fixed(a * 16.0), setting::fixed(b * 16.0), setting::fixed(c * 16.0)], r: 0 }, on: on, at: setting::place(x, y, z), recipe: recipe, .. };
        world::add(w, core::EditId { id: id }, e);
    }
    slab(w, 1, world::EditOp.Add, 6.0, 0.5, 6.0, 0.0, -0.5, -4.0, core::PieceId { .. }, 3);
    slab(w, 2, world::EditOp.Add, 3.0, 1.5, 0.125, 0.0, 1.5, -4.0, core::PieceId { .. }, 1);
    slab(w, 3, world::EditOp.Remove, 0.5, 1.0, 0.2, 0.0, 1.0, -4.0, core::PieceId { .. }, 0);
    slab(w, 4, world::EditOp.Add, 0.48, 0.98, 0.04, 0.5, 1.0, 0.0, THING, 2);          // it turns around its edge
    slab(w, 5, world::EditOp.Remove, 0.15, 0.15, 0.1, 0.5, 0.2, 0.0, THING, 0);        // the flap: through the door only
    let shut = world::Piece { at: setting::place(-0.5, 0.0, -4.0), .. };
    world::add_piece(w, THING, shut, []);
    let m = player::Moves { climbs: false, .. };
    let NAMES: u8[..20][3] = ["shut", "open by 90", "open by 30"];
    for n in 0..3 {
        let turn = [core::Turn { .. }, core::Turn { q: [0, 11585, 0, 11585] }, core::Turn { q: [0, 4240, 0, 15826] }][n];
        let pose = world::Piece { at: shut.at, turn: turn, .. };
        world::set_piece(w, THING, pose);
        var b = player::Walker { .. };
        player::put(b, setting::place(0.05, 0.02, -2.0));
        var z = 0.0;
        for i in 0..420 { player::move(b, w, m, player::Wish { ahead: 1.0, .. }, 0.0, false, 1.0 / 60.0);  z = b.base.z * 0.0625 + b.at.z;  if z < -5.6 { break; } }
        let through = z < -5.6;
        // A ray at the middle of the door, from 1.5 m in front of it, and one through the flap.
        let face = session::turned(session::unit(turn), session::Way { x: 0.0, y: 0.0, z: 1.0 });
        let d = float3 { -face.x as! f32, -face.y as! f32, -face.z as! f32 };
        let from = session::out_of(pose, setting::place(0.5, 1.0, 1.5));
        let h, hit = world::ray_from(w, from, d, 5.0);
        let own = session::away(h.at);
        let low = session::out_of(pose, setting::place(0.5, 0.2, 1.5));
        let f, flap = world::ray_from(w, low, d, 1.9);
        print("  the door ", NAMES[n], ": a body ", if through { "walks through" } else { "is stopped" }, " at z = ", z, "; a ray meets piece ", h.on.id, " edit ", h.edit.id, " after ", h.t, " m, in its own frame at ", own.x * 0.0625, " ", own.y * 0.0625, " ", own.z * 0.0625, "; through the flap ", if flap { "no" } else { "yes" });
        if through != (n == 1) || !hit || h.on.id != 77 || h.edit.id != 4 || h.recipe != 2 || size_of_(h.t - 1.46) > 0.002 || size_of_(own.x * 0.0625 - 0.5) > 0.002 || size_of_(own.y * 0.0625 - 1.0) > 0.002 || size_of_(own.z * 0.0625 - 0.04) > 0.002 || flap { bad += 1;  print("   WRONG"); }
        var name: u8[..48] = "the door ";
        name.append(NAMES[n]);
        setting::compare_rays(name, w, setting::place(1.6, 1.7, -1.0), -28.0, -14.0, 2.0, 25);
        let at = setting::place(1.6, 1.7, -1.0);
        let c = setting::eye(at, -28.0, -14.0, 60.0, 480, 270);
        let v = setting::view_of(at, c, 900);
        var seen = setting::Seen { .. };
        setting::show(w, v, c, 20, seen);
        assert(host::png_write(["shut.png", "open90.png", "open30.png"][n], seen.rgba, 480, 270));
        // The same door as a part of the ground.
        var g = world::World { .. };
        world::create(g, 0, 1);
        for i in 1..6 {
            let id = core::EditId { id: i as! u32 };
            var e, there = world::edit(w, id);
            if e.on.id != 0 { e.at = session::out_of(pose, e.at);  e.turn = pose.turn;  e.on = core::PieceId { .. }; }
            world::add(g, id, e);
        }
        setting::compare_rays("the same as ground", g, setting::place(1.6, 1.7, -1.0), -28.0, -14.0, 2.0, 25);
    }
    print(if bad == 0 && wrong == 0 && kinds == 0 && setting::rays_wrong == 0 { "pieces lie right" } else { "WRONG" });
    assert(bad == 0 && wrong == 0 && kinds == 0 && setting::rays_wrong == 0);
}
