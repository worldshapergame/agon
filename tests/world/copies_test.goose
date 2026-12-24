// tests/world/copies_test.goose (WS3): a piece as bytes. A copy must be the same thing at another place, with numbers of its own, the same on every device, also after the game
// was closed; taking a piece away and back must not double it; damaged bytes change nothing. Plan: docs/plans/ws3-pieces.md, step 4.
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
let COPY = core::PieceId { id: 78 };
let THIRD = core::PieceId { id: 79 };

fn fill(w: world::World&, seed: i64, about: f64) {             // 40 edits of all kinds, every fifth a stroke, every sixth or so soft
    setting::begin(seed as! u32 * 13 + 5);
    for i in 0..40 {
        var d = setting::Drawn { .. };
        let kind = setting::within(5);
        setting::any_edit(world::Spot { .. }, about * (0.1 + setting::unit()), kind, setting::any_op(true), i % 3 == 0, d);
        d.e.on = THING;
        d.e.by = core::PlayerId { slot: 3 };
        let id = core::EditId { id: (i + 1) as! u32 };
        world::add(w, id, d.e);
        for &q in d.points { world::stroke_point(w, id, q); }
    }
}
fn pose(n: i64, x: i64) -> world::Piece {      // far above the ground, so that nothing but the pieces is near
    return world::Piece { at: core::FinePos { cell: core::CellPos { x: x, y: 900000, z: 12 }, sub: [100, 7, 31000] }, turn: if n % 3 == 0 { core::Turn { .. } } else { setting::any_turn() },
        scale: ([65536, 100000, 32768][n % 3]) as i32, loose: n % 2 == 1, by: core::PlayerId { slot: 5 } };
}
fn value(w: const world::World&, s: world::Spot) -> f32, u32 {
    let f = world::frame_of(s, -3, -3);
    world::ask_in(w, f);
    let p = world::way(f, s);
    let m = world::mixed(w, world::asked, p);
    return m.d, m.recipe;
}
fn shifted(s: world::Spot, x: i64) -> world::Spot { return world::moved(s, [x * 32768, 0, 0]); }
fn edits_on(w: const world::World&, id: core::PieceId) -> i64 { var n = 0;  for &k in w.kept { if k.here && k.edit.on.id == id.id { n += 1; } }  return n; }

fn main() {
    assert(gfx::init(true));
    var bad = 0;

    // 1. A copy beside the thing: the same bits everywhere; and in a world that has never seen the thing.
    var places = 0;  var inside = 0;  var wrong = 0;  var bytes = 0;  var most = 0.0;
    for n in 0..9 {
        let about = [6.0, 40.0][n % 2];
        let far: i64 = 4096;
        var w = world::World { .. };  world::create(w, 0, 1);
        var other = world::World { .. };  world::create(other, 0, 1);
        setting::begin(n as! u32 + 50);
        let here = pose(n, 0);
        var there = here;
        there.at.cell.x += far;
        world::add_piece(w, THING, here, []);
        fill(w, n, about);
        var content: u8[>..] = [];
        world::piece_file(w, THING, content);
        bytes += content.len;
        let from = host::now_ms();
        assert(world::add_piece(w, COPY, there, content) && world::add_piece(other, COPY, here, content));
        most = max(most, (host::now_ms() - from) * 0.5);
        var again: u8[>..] = [];
        world::piece_file(w, COPY, again);
        if again != content || edits_on(w, COPY) != edits_on(w, THING) || edits_on(w, THING) != 40 { bad += 1;  print("   thing ", n, ": the copy of the copy is another one"); }
        for &k in w.kept { if k.here && k.edit.on.id == COPY.id && (k.id.id < 0xc0000000 || k.edit.by.slot != 5) { bad += 1; } }
        setting::begin(n as! u32 + 900);
        for i in 0..4000 {
            let q = world::spot_of(session::out_of(here, world::fine_of(setting::near(world::Spot { .. }, about * 1.8, about * 1.4, about * 1.8))));
            let a, ra = value(w, q);
            let b, rb = value(w, shifted(q, far));
            let c, rc = value(other, q);
            if a < 4.0 && a > -4.0 { places += 1; }
            if a < 0.0 { inside += 1; }
            if a != b || a != c || ra != rb || ra != rc { wrong += 1;  if wrong < 6 { print("   thing ", n, " place ", i, ": ", a, " of ", ra, ", the copy ", b, " of ", rb, ", alone ", c, " of ", rc); } }
        }
    }
    print(places, " places near the surface of nine things of 40 edits, ", inside, " in them: ", wrong, " differ in the copies; ", bytes / 9, " bytes for a thing, ", most, " ms to put one down at most");
    if wrong != 0 || inside < 500 || places < 3000 { bad += 1; }

    // 2. Another device, the file of the world, and one more copy after that: the same numbers.
    var w = world::World { .. };  world::create(w, 0, 1);
    let p1 = pose(1, 0);  let p2 = pose(2, -5000);  let p3 = pose(3, 5000);  let p4 = pose(0, 90000);
    world::add_piece(w, THING, p1, []);
    fill(w, 4, 20.0);
    var content: u8[>..] = [];
    world::piece_file(w, THING, content);
    world::add_piece(w, COPY, p3, content);
    var file: u8[>..] = [];
    world::write(w, [], file);
    var next = world::World { .. };  world::create(next, 0, 1);
    assert(world::read(next, file));
    let h1 = world::hash(w) == world::hash(next);
    world::add_piece(w, THIRD, p2, content);
    world::add_piece(next, THIRD, p2, content);
    let h2 = world::hash(w) == world::hash(next) && edits_on(next, THIRD) == 40;
    print("read from a file: ", if h1 { "the same number" } else { "ANOTHER number" }, "; one more copy in both: ", if h2 { "the same number" } else { "ANOTHER number" });
    if !h1 || !h2 { bad += 1; }

    // 3. Taken away and brought back with its content, as undo does it: nothing twice, the same number, also when the file was read in between.
    let before = world::hash(w);
    let lay, is = world::piece(w, COPY);
    assert(is);
    var kept: u8[>..] = [];
    world::piece_file(w, COPY, kept);
    world::remove_piece(w, COPY);
    file.clear();
    world::write(w, [], file);
    assert(world::read(next, file) && world::hash(next) == world::hash(w));
    let gone = world::hash(w) != before;
    assert(world::add_piece(w, COPY, lay, kept) && world::add_piece(next, COPY, lay, kept));
    let back = gone && world::hash(w) == before && world::hash(next) == before && edits_on(w, COPY) == 40;
    print("taken away and brought back: ", if back { "as before" } else { "NOT as before" });
    if !back { bad += 1; }

    // 4. Changing the copy leaves the thing alone.
    var some = core::EditId { .. };
    for &k in w.kept { if k.here && k.edit.on.id == COPY.id { some = k.id;  break; } }
    var first: u8[>..] = [];
    world::remove(w, some);
    world::piece_file(w, THING, first);
    if first != content || edits_on(w, COPY) != 39 { bad += 1;  print("the thing changed with its copy"); }

    // 5. Damaged bytes: refused and nothing has changed, or read as something else, but never half.
    var refused = 0;  var read = 0;
    let quiet = world::hash(next);
    for i in 0..content.len * 2 {
        if i % 7 != 0 && i > 200 { continue; }
        var hurt: u8[>..] = [];
        hurt.append(content);
        if i < content.len { hurt[i] = hurt[i] ^ (1 + i % 255) as! u8; } else { hurt.resize(i - content.len, 0); }
        if hurt.len == 0 { continue; }
        let id = core::PieceId { id: 1000 + i as! u32 };
        if world::add_piece(next, id, p4, hurt) { read += 1;  world::remove_piece(next, id); }
        else { refused += 1;  let p, there = world::piece(next, id);  if there || edits_on(next, id) != 0 { bad += 1; } }
    }
    print(refused, " damaged ones refused, ", read, " read as something else");
    if refused < 200 { bad += 1; }
    if bad != 0 { print(bad, " things are wrong"); }
    assert(bad == 0);
}
