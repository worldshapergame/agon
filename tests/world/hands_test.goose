// tests/world/hands_test.goose (WS3): carrying. A crate is lifted, carried, pressed against a wall and let go; a board hangs from one hand and lies level in two; the same bits
// in three worlds, one of which is written and read while the crate is in the air. Plan: docs/plans/ws3-pieces.md §7.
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

let CRATE = core::PieceId { id: 21 };
let BOARD = core::PieceId { id: 22 };
let NOBODY = core::PieceId { .. };
let TOP = [0.0, 0.3, 0.0];                     // where the crate is held, in metres from its middle
var next: u32 = 1;
fn slab(w: world::World&, a: f64, b: f64, c: f64, x: f64, y: f64, z: f64, on: core::PieceId, recipe: u32) {
    let e = world::Edit { op: world::EditOp.Add, shape: world::EditShape.Block { half: [setting::fixed(a * 16.0), setting::fixed(b * 16.0), setting::fixed(c * 16.0)], r: 0 }, on: on, at: setting::place(x, y, z), recipe: recipe, .. };
    let id = core::EditId { id: next };
    next += 1;
    world::add(w, id, e);
}
fn build(w: world::World&) {
    next = 1;
    world::create(w, 0, 1);
    slab(w, 8.0, 0.5, 8.0, 0.0, -0.5, -6.0, NOBODY, 3);
    slab(w, 0.1, 1.5, 2.0, 2.0, 1.5, -5.0, NOBODY, 1);                         // a wall: its near face is at x = 1.9
    let p = world::Piece { at: setting::place(-2.0, 0.3, -5.0), loose: true, .. };
    world::add_piece(w, CRATE, p, []);
    slab(w, 0.3, 0.3, 0.3, 0.0, 0.0, 0.0, CRATE, 6);
    let q = world::Piece { at: setting::place(-2.0, 0.05, -7.0), loose: true, .. };
    world::add_piece(w, BOARD, q, []);
    slab(w, 1.0, 0.04, 0.15, 0.0, 0.0, 0.0, BOARD, 2);
}
fn at_of(w: const world::World&, id: core::PieceId, x: f64, y: f64, z: f64) -> f64[3] {
    let p, there = world::piece(w, id);
    assert(there);
    let a = session::away(session::out_of(p, setting::place(x, y, z)));
    return [a.x * 0.0625, a.y * 0.0625, a.z * 0.0625];
}
fn apart(a: f64[3], b: f64[3]) -> f64 { return world::length_of([a[0] - b[0], a[1] - b[1], a[2] - b[2]]); }
fn deepest(w: const world::World&, id: core::PieceId) -> f64 {                 // of its marks in anything else, metres
    let i = world::lying(w, id);
    let b = w.bodies[w.pieces[i].body - 1];
    let p = w.pieces[i].p;
    let axes = world::axes_of(p.turn);
    var most = -1.0;
    for k in b.first..b.first + b.count {
        let s = world::moved(world::spot_of(p.at), world::steps32(world::turned_by(axes, world::sum_of(b.middle, w.marks[k].p))));
        most = max(most, w.marks[k].r - world::firm_but(w, s, 1, -4, (i + 1) as! u32) * 2.0);
    }
    return most * 0.0625;
}
fn picture(w: world::World&, name: const u8[:]) {
    let at = setting::place(-0.2, 1.7, -0.6);
    let c = setting::eye(at, 0.0, -10.0, 70.0, 640, 360);
    let v = setting::view_of(at, c, 900);
    var seen = setting::Seen { .. };
    setting::show(w, v, c, 14, seen);
    assert(host::png_write(name, seen.rgba, 640, 360));
}

fn main() {
    assert(gfx::init(true));
    var bad = 0;
    var w = world::World { .. };      build(w);
    var other = world::World { .. };  build(other);
    var third = world::World { .. };  world::create(third, 0, 1);
    var differ = 0;  var ticks = 0;  var deep = 0.0;  var late = 0.0;  var all = 0.0;
    var bytes: u8[>..] = [];
    var moved: core::PieceId[>..] = [];
    fn step(hands: const world::Hand[:]) {
        ticks += 1;
        let from = host::now_ms();
        moved.clear();
        world::fall(w, moved, hands);
        all += host::now_ms() - from;
        moved.clear();  world::fall(other, moved, hands);
        if ticks > 150 { moved.clear();  world::fall(third, moved, hands); }
        if world::hash(other) != world::hash(w) || ticks > 150 && world::hash(third) != world::hash(w) { differ += 1; }
        if ticks == 150 { world::write(w, [], bytes);  assert(world::read(third, bytes)); }
        for id in [CRATE, BOARD] { if w.pieces[world::lying(w, id)].body > 0 { deep = max(deep, deepest(w, id)); } }
    }
    let grip = setting::place(TOP[0], TOP[1], TOP[2]);

    // 1. Lifted, and carried to the wall at a walk (1.4 m/s): it follows, and hangs below the hand.
    var hand = [-2.0, 0.6, -5.0];
    for t in 0..60 { step([]); }
    for t in 0..60 { hand[1] = 0.6 + min(t / 40.0, 1.0) * 1.0;  step([world::Hand { id: CRATE, grip: grip, to: setting::place(hand[0], hand[1], hand[2]) }]); }
    let up = at_of(w, CRATE, TOP[0], TOP[1], TOP[2]);
    for t in 0..90 { hand[0] += 1.4 / 60.0;  step([world::Hand { id: CRATE, grip: grip, to: setting::place(hand[0], hand[1], hand[2]) }]);  late = max(late, apart(at_of(w, CRATE, TOP[0], TOP[1], TOP[2]), hand)); }
    picture(w, "hands1.png");
    print("lifted: the grip is ", apart(up, [-2.0, 1.6, -5.0]) * 1000.0, " mm from the hand; carried at 1.4 m/s: at most ", late * 100.0, " cm behind");
    if apart(up, [-2.0, 1.6, -5.0]) > 0.01 || late > 0.15 { bad += 1; }

    // 2. The hand goes through the wall. The crate must not.
    for t in 0..120 { hand[0] = min(hand[0] + 0.05, 4.0);  step([world::Hand { id: CRATE, grip: grip, to: setting::place(hand[0], hand[1], hand[2]) }]); }
    let at_wall = at_of(w, CRATE, 0.0, 0.0, 0.0);
    print("the hand is at x = ", hand[0], ", behind the wall; the middle of the crate stays at ", at_wall[0], " (the wall begins at 1.9)");
    if at_wall[0] > 1.62 || at_wall[0] < 1.3 { bad += 1; }
    picture(w, "hands2.png");

    // 3. The hand opens: it falls and rests on the floor. Also after it was held still for two seconds.
    for t in 0..120 { hand[0] = 0.5;  hand[1] = 1.6;  step([world::Hand { id: CRATE, grip: grip, to: setting::place(hand[0], hand[1], hand[2]) }]); }
    let still = at_of(w, CRATE, 0.0, 0.0, 0.0);
    for t in 0..300 { step([]); }
    let low = at_of(w, CRATE, 0.0, 0.0, 0.0);
    print("held still at ", still[1], " m, let go: it lies at ", low[1], " m, calm for ", w.pieces[world::lying(w, CRATE)].calm);
    if still[1] < 1.2 || low[1] < 0.295 || low[1] > 0.31 || w.pieces[world::lying(w, CRATE)].calm < world::CALM { bad += 1; }

    // 4. A board of 2 m: held at one end it hangs down, with a hand at each end it lies level.
    let left = setting::place(-0.95, 0.0, 0.0);  let right = setting::place(0.95, 0.0, 0.0);
    for t in 0..300 { step([world::Hand { id: BOARD, grip: left, to: setting::place(-1.5, 0.1 + min(t / 60.0, 1.0) * 2.4, -5.5) }]); }
    let a = at_of(w, BOARD, -0.95, 0.0, 0.0);  let b = at_of(w, BOARD, 0.95, 0.0, 0.0);
    picture(w, "hands3.png");
    print("a board in one hand: held at ", a[1], " m, its other end at ", b[1], " m");
    if a[1] < 2.45 || b[1] > a[1] - 1.8 { bad += 1; }
    for t in 0..300 { step([world::Hand { id: BOARD, grip: left, to: setting::place(-1.5, 1.2, -5.5) }, world::Hand { id: BOARD, grip: right, to: setting::place(0.4, 1.2, -5.5) }]); }
    let c = at_of(w, BOARD, -0.95, 0.0, 0.0);  let d = at_of(w, BOARD, 0.95, 0.0, 0.0);
    picture(w, "hands4.png");
    print("in two hands: its ends at ", c[1], " and ", d[1], " m");
    if c[1] < 1.17 || d[1] < 1.17 || c[1] > 1.21 || d[1] > 1.21 { bad += 1; }

    print(ticks, " ticks in three worlds: ", differ, " times not the same bits; at most ", deep * 1000.0, " mm deep in something; ", all / ticks, " ms per tick");
    if differ > 0 || deep > 0.002 { bad += 1; }
    print(if bad == 0 { "hands carry right" } else { "WRONG" });
    assert(bad == 0);
}
