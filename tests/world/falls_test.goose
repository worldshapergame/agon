// tests/world/falls_test.goose (WS3): loose pieces that nothing holds. A door that leans falls over and lies flat, a ball rolls down a slope and comes to rest, a crate falls on a crate,
// a door that is pinned stays, and what sleeps wakes when the ground under it goes. Two worlds do the same must give the same bits, also when one of them was written and read in between.
// Plan: docs/plans/ws3-pieces.md, step 4.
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

let DOOR = core::PieceId { id: 101 };  let BALL = core::PieceId { id: 102 };  let CRATE = core::PieceId { id: 103 };  let UPPER = core::PieceId { id: 104 };
let PINNED = core::PieceId { id: 105 };  let RING = core::PieceId { id: 106 };
let NOBODY = core::PieceId { .. };
var next: u32 = 1;
fn add(w: world::World&, op: world::EditOp, shape: world::EditShape, x: f64, y: f64, z: f64, turn: core::Turn, on: core::PieceId, recipe: u32) -> core::EditId {
    let e = world::Edit { op: op, shape: shape, on: on, at: setting::place(x, y, z), turn: turn, recipe: recipe, .. };
    let id = core::EditId { id: next };
    next += 1;
    world::add(w, id, e);
    return id;
}
fn slab(a: f64, b: f64, c: f64, r: f64) -> world::EditShape { return world::EditShape.Block { half: [setting::fixed(a * 16.0), setting::fixed(b * 16.0), setting::fixed(c * 16.0)], r: setting::fixed(r * 16.0) }; }
fn put(w: world::World&, id: core::PieceId, x: f64, y: f64, z: f64, turn: core::Turn, loose: bool) { let p = world::Piece { at: setting::place(x, y, z), turn: turn, loose: loose, .. };  world::add_piece(w, id, p, []); }

fn build(w: world::World&) -> core::EditId {
    next = 1;
    world::create(w, 0, 1);
    let none = core::Turn { .. };
    add(w, world::EditOp.Add, slab(8.0, 0.5, 8.0, 0.0), 0.0, -0.5, -6.0, none, NOBODY, 3);
    add(w, world::EditOp.Add, slab(1.5, 0.1, 1.0, 0.0), 3.2, 0.7, -6.0, core::Turn { q: [0, 0, 2845, 16135] }, NOBODY, 1);       // a slope of 20 degrees
    let shelf = add(w, world::EditOp.Add, slab(0.5, 0.05, 0.5, 0.0), -3.0, 1.0, -5.0, none, NOBODY, 1);                           // a shelf
    put(w, DOOR, 0.0, 0.05, -5.0, core::Turn { q: [1428, 0, 0, 16322] }, true);                                                      // it leans by 10 degrees
    add(w, world::EditOp.Add, slab(0.48, 0.98, 0.04, 0.0), 0.5, 1.0, 0.0, none, DOOR, 2);
    add(w, world::EditOp.Remove, slab(0.15, 0.15, 0.1, 0.0), 0.5, 0.2, 0.0, none, DOOR, 0);
    add(w, world::EditOp.Add, world::EditShape.Ball { r: setting::fixed(0.8) }, 0.9, 1.0, 0.06, none, DOOR, 4);
    put(w, BALL, 4.0, 1.6, -6.0, none, true);
    add(w, world::EditOp.Add, world::EditShape.Ball { r: setting::fixed(4.0) }, 0.0, 0.0, 0.0, none, BALL, 5);
    put(w, CRATE, -3.0, 1.6, -5.0, core::Turn { q: [0, 1000, 0, 16353] }, true);
    add(w, world::EditOp.Add, slab(0.3, 0.3, 0.3, 0.03), 0.0, 0.0, 0.0, none, CRATE, 6);
    put(w, UPPER, -2.95, 2.6, -5.02, none, true);
    add(w, world::EditOp.Add, slab(0.2, 0.2, 0.2, 0.02), 0.0, 0.0, 0.0, none, UPPER, 7);
    put(w, PINNED, -1.6, 0.5, -7.0, core::Turn { q: [1428, 0, 0, 16322] }, false);
    add(w, world::EditOp.Add, slab(0.48, 0.98, 0.04, 0.0), 0.5, 1.0, 0.0, none, PINNED, 2);
    put(w, RING, 1.8, 1.4, -4.0, core::Turn { q: [0, 0, 11585, 11585] }, true);                                                      // a wheel that stands
    add(w, world::EditOp.Add, world::EditShape.Ring { r: setting::fixed(6.0), t: setting::fixed(1.6) }, 0.0, 0.0, 0.0, none, RING, 8);
    return shelf;
}
fn middle(w: const world::World&, id: core::PieceId, x: f64, y: f64, z: f64) -> session::Way { let p, there = world::piece(w, id);  assert(there);  let a = session::away(session::out_of(p, setting::place(x, y, z)));  return session::Way { x: a.x * 0.0625, y: a.y * 0.0625, z: a.z * 0.0625 }; }
fn say(w: const world::World&, name: const u8[:], id: core::PieceId, x: f64, y: f64, z: f64) {
    let a = middle(w, id, x, y, z);
    let up = session::turned(session::unit(turn_of(w, id)), session::Way { x: 0.0, y: 1.0, z: 0.0 });
    print("     ", name, ": middle at ", a.x, " ", a.y, " ", a.z, " m, its own up points ", up.x, " ", up.y, " ", up.z, ", calm for ", w.pieces[world::lying(w, id)].calm);
}
fn turn_of(w: const world::World&, id: core::PieceId) -> core::Turn { let p, there = world::piece(w, id);  return p.turn; }
fn deepest(w: const world::World&, id: core::PieceId) -> f64 {                // of its marks in anything else, metres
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
    let at = setting::place(0.4, 2.6, 0.8);
    let c = setting::eye(at, 0.0, -20.0, 70.0, 640, 360);
    let v = setting::view_of(at, c, 900);
    var seen = setting::Seen { .. };
    setting::show(w, v, c, 14, seen);
    assert(host::png_write(name, seen.rgba, 640, 360));
}

fn main() {
    assert(gfx::init(true));
    var bad = 0;
    var w = world::World { .. };
    let shelf = build(w);
    for id in [DOOR, BALL, CRATE, UPPER, RING] {
        let from = host::now_ms();
        world::weigh(w, world::lying(w, id));
        let b = w.bodies[w.pieces[world::lying(w, id)].body - 1];
        print("piece ", id.id, ": middle ", b.middle[0], " ", b.middle[1], " ", b.middle[2], ", ", b.count, " marks, reaches ", b.wide, " cells, turns with ", b.ease[0], " ", b.ease[4], " ", b.ease[8], "; found in ", host::now_ms() - from, " ms");
        w.pieces[world::lying(w, id)].body = 0;
    }
    picture(w, "falls0.png");
    var other = world::World { .. };
    build(other);
    var third = world::World { .. };
    world::create(third, 0, 1);
    var differ = 0;  var most = 0.0;  var all = 0.0;  var busy = 0;
    var moved: core::PieceId[>..] = [];
    var bytes: u8[>..] = [];
    for t in 1..901 {
        let from = host::now_ms();
        moved.clear();
        world::fall(w, moved, []);
        let took = host::now_ms() - from;
        if moved.len > 0 { busy += 1;  all += took;  most = max(most, took); }
        moved.clear();
        world::fall(other, moved, []);
        if world::hash(other) != world::hash(w) { differ += 1; }
        if t == 40 { world::write(w, [], bytes);  assert(world::read(third, bytes)); }                 // somebody who joins while everything falls
        if t > 40 { world::fall(third, moved, []); }
        if t >= 40 && world::hash(third) != world::hash(w) { differ += 1; }
        if t == 30 { picture(w, "falls1.png"); }
        if t == 60 { picture(w, "falls2.png"); }
        if t == 60 || t == 900 {
            print("  after ", t / 60.0, " s:");
            say(w, "door", DOOR, 0.5, 1.0, 0.0);  say(w, "ball", BALL, 0.0, 0.0, 0.0);  say(w, "crate", CRATE, 0.0, 0.0, 0.0);  say(w, "upper crate", UPPER, 0.0, 0.0, 0.0);  say(w, "wheel", RING, 0.0, 0.0, 0.0);
        }
    }
    picture(w, "falls3.png");
    print("900 ticks in three worlds: ", differ, " times not the same bits; ", busy, " ticks in which something moved, ", all / max(busy, 1), " ms each, at most ", most);
    if differ > 0 { bad += 1; }
    for id in [DOOR, BALL, CRATE, UPPER, RING] { let deep = deepest(w, id);  let i = world::lying(w, id);  print("     piece ", id.id, " is ", deep * 1000.0, " mm in something else", if w.pieces[i].calm < world::CALM { ", and NOT at rest" } else { ", at rest" });  if deep > 0.003 || deep < -0.003 || w.pieces[i].calm < world::CALM { bad += 1; } }
    let door = middle(w, DOOR, 0.5, 1.0, 0.0);
    if door.y > 0.09 || door.y < 0.03 { bad += 1;  print("   the door does not lie flat"); }
    let ball = middle(w, BALL, 0.0, 0.0, 0.0);
    if ball.y < 0.245 || ball.y > 0.255 || ball.x > 1.8 { bad += 1;  print("   the ball did not roll down"); }
    let crate = middle(w, CRATE, 0.0, 0.0, 0.0);  let upper = middle(w, UPPER, 0.0, 0.0, 0.0);
    if crate.y < 1.345 || crate.y > 1.355 || upper.y < 1.845 || upper.y > 1.855 { bad += 1;  print("   the crates do not stand on the shelf"); }
    let p, there = world::piece(w, PINNED);
    if p.at != setting::place(-1.6, 0.5, -7.0) { bad += 1;  print("   the pinned door moved"); }
    // The shelf goes: both crates wake and fall.
    world::remove(w, shelf);
    for t in 0..600 { moved.clear();  world::fall(w, moved, []); }
    let low = middle(w, CRATE, 0.0, 0.0, 0.0);  let on = middle(w, UPPER, 0.0, 0.0, 0.0);
    print("without the shelf: the crates are at ", low.y, " and ", on.y, " m");
    if low.y > 0.35 || on.y > 0.9 { bad += 1; }
    let from = host::now_ms();
    for t in 0..1000 { moved.clear();  world::fall(w, moved, []);  if moved.len > 0 { bad += 1; } }
    print("asleep: ", (host::now_ms() - from) / 1000.0, " ms per tick");
    picture(w, "falls4.png");
    print(if bad == 0 { "pieces fall right" } else { "WRONG" });
    assert(bad == 0);
}
