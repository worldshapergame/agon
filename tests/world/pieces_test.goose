// tests/world/pieces_test.goose (WS3): the ground and every piece have a sum of their own, and the smallest value is the world. Checked against
// worlds that hold only the ground, or only the ground and one piece. Plan: docs/plans/ws3-pieces.md, step 1.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";
import vec;

fn at(w: const world::World&, s: const world::Spot&, level: i32) -> world::Mix {
    let f = world::frame_of(s, level, level);
    world::ask_in(w, f);
    let p = world::way(f, s);
    return world::mixed(w, world::asked, p);
}
fn slab(x: f64, y: f64, z: f64, a: f64, b: f64, c: f64, op: world::EditOp, on: i64, recipe: u32) -> world::Edit {
    return world::Edit { op: op, shape: world::EditShape.Block { half: [setting::fixed(a * 16.0), setting::fixed(b * 16.0), setting::fixed(c * 16.0)], r: 0 }, on: setting::piece_(on), at: setting::place(x, y, z), recipe: recipe, .. };
}
fn add(w: world::World&, id: u32, e: world::Edit) { world::add(w, core::EditId { id: id }, e); }

fn main() {
    var wrong: i64 = 0;   var kinds: i64 = 0;   var places: i64 = 0;   var inside: i64 = 0;
    var values: f32[>..] = [];   var recipes: u32[>..] = [];
    for seed in 0..12 {
        setting::pieces = 3;
        let about = [0.5, 6.0, 80.0][seed % 3];
        let middle = world::moved(world::Spot { .. }, [0, (about * 32768.0) as! i64, 0]);
        values.clear();  recipes.clear();
        for n in 0..5 {                        // everything; only the ground; the ground and piece 1, 2, 3
            var w = world::World { .. };
            world::create(w, 0, 1);
            setting::open_pieces(w);
            setting::begin(seed as! u32 * 7 + 3);
            for i in 0..60 {
                var d = setting::Drawn { .. };
                setting::any_edit(middle, about * (0.05 + setting::unit()), setting::within(5), setting::any_op(true), i % 3 == 0, d);
                let k = setting::within(4);
                if n != 0 && k != 0 && n != k + 1 { continue; }
                d.e.on = setting::piece_(k);
                let id = core::EditId { id: (i + 1) as! u32 };
                world::add(w, id, d.e);
                for &q in d.points { world::stroke_point(w, id, q); }
            }
            setting::begin(seed as! u32 + 1000);
            for i in 0..1700 {
                let s = setting::near(middle, about * 1.8, about * 1.4, about * 1.8);
                let m = at(w, s, ([-6, -3, 1][seed % 3] + setting::within(3)) as i32);
                values.push(clamp(m.d, -4.0, 4.0));  recipes.push(m.recipe);
            }
        }
        for i in 0..1700 {
            var d = values[1700 + i];  var kind = recipes[1700 + i];
            for n in 2..5 { let x = values[n * 1700 + i];  let r = recipes[n * 1700 + i];  if x < d || x == d && r < kind { d = x;  kind = r; } }
            places += 1;
            if values[i] < 0.0 { inside += 1; }
            if values[i] != d { wrong += 1;  if wrong < 6 { print("   seed ", seed, " place ", i, ": ", values[i], " is ", d); } }
            else if d < 4.0 && d > -4.0 && recipes[i] != kind { kinds += 1;  if kinds < 6 { print("   seed ", seed, " place ", i, ": recipe ", recipes[i], " is ", kind, " at ", d); } }
        }
    }
    print(places, " places, ", inside, " in matter: ", wrong, " values wrong, ", kinds, " recipes wrong");
    // A door of wood in an opening of a wall: the hole in the wall does not cut the door, and the hole in the door does not cut the wall behind it.
    var w = world::World { .. };
    world::create(w, 0, 1);
    setting::pieces = 1;
    setting::open_pieces(w);
    add(w, 1, slab(0.0, 1.5, 0.0, 3.0, 1.5, 0.125, world::EditOp.Add, 0, 1));
    add(w, 2, slab(0.0, 1.0, 0.0, 0.5, 1.0, 0.125, world::EditOp.Add, 1, 2));          // the door is there before the opening
    add(w, 3, slab(0.0, 1.0, 0.0, 0.5, 1.0, 0.2, world::EditOp.Remove, 0, 0));
    add(w, 4, slab(0.0, 1.5, 0.0, 2.0, 0.2, 0.3, world::EditOp.Remove, 1, 0));         // a wide window, only in the door
    fn kind(w: const world::World&, x: f64, y: f64) -> u32 { let s = world::spot_of(setting::place(x, y, 0.0));  let m = at(w, s, -2);  return if m.d < 0.0 { m.recipe } else { 0 }; }
    print("door ", kind(w, 0.0, 0.5), ", its window ", kind(w, 0.0, 1.5), ", the wall beside it ", kind(w, 1.0, 1.5), ", the wall ", kind(w, 1.0, 0.5));
    assert(kind(w, 0.0, 0.5) == 2 && kind(w, 0.0, 1.5) == 0 && kind(w, 1.0, 1.5) == 1 && kind(w, 1.0, 0.5) == 1);
    let room = world::distance(w, setting::place(0.0, 1.0, 0.5)) / 65536.0 / 16.0;
    print("half a metre before the middle of the door there are ", room, " m (0.375 are right)");
    let h, hit = world::ray_from(w, setting::place(0.0, 0.5, 2.0), float3 { 0.0, 0.0, -1.0 }, 9.0);
    print("a ray meets the door after ", h.t, " m, edit ", h.edit.id, ", recipe ", h.recipe);
    assert(size_of_(room - 0.375) < 0.004 && hit && size_of_(h.t - 1.875) < 0.002 && h.edit.id == 2 && h.recipe == 2);
    assert(wrong == 0 && kinds == 0);
}
fn size_of_(x: f64) -> f64 { return if x < 0.0 { -x } else { x }; }
