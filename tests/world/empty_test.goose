// tests/world/empty_test.goose (WS3): a world that nobody opened, because its file is damaged or no world was chosen yet. Every function has to answer:
// the app shows its pages in front of such a world. Then the same one is opened, and works.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";
import vec;

fn ask_all(w: world::World&, there: bool) {
    let at = setting::place(1.0, 2.0, 3.0);
    let id = core::EditId { id: 77 };
    let d = world::distance(w, at);
    let far = world::sdf(w, float3 { 0.0, 1.0, 0.0 });
    let h, met = world::ray_from(w, at, float3 { 0.0, -1.0, 0.0 }, 100.0);
    let h2, met2 = world::raycast(w, float3 { 0.0, 1.0, 0.0 }, float3 { 0.0, -1.0, 0.0 }, 100.0);
    let e, any = world::edit(w, id);
    let p, piece = world::piece(w, core::PieceId { id: 3 });
    assert(!any && !piece);
    world::remove(w, id);
    world::set(w, id, e);
    let point = world::StrokePoint { .. };
    world::stroke_point(w, id, point);
    var bricks: world::PickedBrick[>..] = [];
    world::connected(w, core::PieceId { .. }, at, true, 8, bricks);
    var bytes: u8[>..] = [];
    var states: world::RegionState[>..] = [];
    world::regions(w, states);
    world::write(w, [], bytes);
    let _ = world::hash(w);
    let _ = world::changed(w);
    assert(world::begin_tick(w, 1));
    print(if there { "opened" } else { "not opened" }, ": ", d / 65536.0 / 16.0, " m above the ground, ", far, ", a ray down: ", met, " ", h.t, ", ", met2, " ", h2.t);
    if there { assert(met && h.t > 1.99 && h.t < 2.01 && d > 0); }
}

fn main() {
    assert(gfx::init(true));
    var w = world::World { .. };
    ask_all(w, false);
    let c = setting::eye(setting::place(0.0, 1.7, 0.0), 0.0, -10.0, 60.0, 96, 54);
    let v = setting::view_of(setting::place(0.0, 1.7, 0.0), c, 0);
    var seen = setting::Seen { .. };
    var fresh = world::World { .. };           // a frame before anything else was asked
    setting::show(fresh, v, c, 6, seen);
    let down = seen.far[seen.far.len - 1];
    print("a picture of it: the ground is ", down, " m away at the lower edge");
    assert(down > 2.0 && down < 4.0);
    world::create(w, 0, 5);
    ask_all(w, true);
    let one = world::Edit { shape: world::EditShape.Ball { r: 16 * 65536 }, level: 0, at: setting::place(0.0, 0.0, -6.0), recipe: 1, .. };
    world::add(w, core::EditId { id: 1 }, one);
    setting::show(w, v, c, 6, seen);
    print("opened, with a ball in front: ", seen.far[27 * 96 + 48], " m");
    assert(seen.far[27 * 96 + 48] < 6.0 && seen.recipe[27 * 96 + 48] == 1.0);
    print("answers");
}
