// tests/world/again_test.goose (WS3): build a door, close the game, open it again. The real session with the real world and a real file: the door must be there, lie as it lay,
// stop a body, let it through when it stands open, look the same, and both worlds must go on alike. Damaged files are refused, files from before the pieces are still read.
// Plan: docs/plans/ws3-pieces.md, step 3.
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
import binary;
import os;
import vec;

var d = data::Store { .. };
var w = world::World { .. };    var m = matter::Matter { .. };    var c = logic::Circuit { .. };    var s = session::Session { .. };
var w2 = world::World { .. };   var m2 = matter::Matter { .. };   var c2 = logic::Circuit { .. };   var s2 = session::Session { .. };
var signals: logic::Signal[>..] = [];
let FILE = "door.agon";
let COPY = "door2.agon";                       // a file belongs to one session
let NOBODY = core::PieceId { .. };
let AJAR = core::Turn { q: [0, 4240, 0, 15826] };
let OPEN = core::Turn { q: [0, 11585, 0, 11585] };

var session_drops = false;                     // does run_tick let loose pieces fall? Then the test must not do it once more
var fell: core::PieceId[>..] = [];
fn tick(s: session::Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&) {
    let t = s.tick;
    s.due = 1;
    for i in 0..1000 { if session::open_tick(s, w, m) { break; } }
    session::run_tick(s, w, m, c, signals);
    if !session_drops { fell.clear();  world::fall(w, fell, []); }                  // until run_tick calls it (docs/status/ws3.md, request to WS8)
    signals.clear();
    assert(s.tick == t + 1);
}
fn clear(file: const u8[:]) { for end in ["", ".old", ".part"] { let old = str(file, end);  if file_exists(old) { delete_file(old); } } }
fn slab(s: session::Session&, op: world::EditOp, a: f64, b: f64, c: f64, x: f64, y: f64, z: f64, on: core::PieceId, recipe: u32) -> core::EditId {
    let e = world::Edit { op: op, shape: world::EditShape.Block { half: [setting::fixed(a * 16.0), setting::fixed(b * 16.0), setting::fixed(c * 16.0)], r: 0 }, on: on, at: setting::place(x, y, z), recipe: recipe, .. };
    let id = core::EditId { id: session::reserve(s) };
    session::submit_world(s, session::Command.AddShape { id: id, edit: e }, 0);
    return id;
}
fn walk(w: const world::World&) -> f64 {       // how far a body comes that walks at the door
    let moves = player::Moves { climbs: false, .. };
    var b = player::Walker { .. };
    player::put(b, setting::place(0.05, 0.02, -2.0));
    var z = 0.0;
    for i in 0..420 { player::move(b, w, moves, player::Wish { ahead: 1.0, .. }, 0.0, false, 1.0 / 60.0);  z = b.base.z * 0.0625 + b.at.z;  if z < -5.6 { break; } }
    return z;
}
fn matter_near(w: const world::World&) -> u64 {
    setting::begin(99);
    var h: u64 = 5;
    for i in 0..20000 { h = hash_combine(h, ::hash(world::distance(w, world::fine_of(setting::near(world::spot_of(setting::place(0.0, 1.0, -4.0)), 20.0, 20.0, 20.0))))); }
    return h;
}
fn picture(w: world::World&, name: const u8[:], out: setting::Seen&) {
    let at = setting::place(1.6, 1.7, -1.0);
    let c = setting::eye(at, -28.0, -14.0, 60.0, 480, 270);
    let v = setting::view_of(at, c, 900);
    setting::show(w, v, c, 20, out);
    assert(host::png_write(name, out.rgba, 480, 270));
}

fn ::main() {
    assert(gfx::init(true));
    clear(FILE);
    assert(session::open(s, w, m, c, d, FILE, true));
    tick(s, w, m, c);
    session::set_role(s, session::Role.Host);
    var bad = 0;

    // 1. A wall with an opening, and a door in it: a slab, a hole for the cat, a knob, a line painted by hand. It stands ajar.
    slab(s, world::EditOp.Add, 6.0, 0.5, 6.0, 0.0, -0.5, -4.0, NOBODY, 3);
    slab(s, world::EditOp.Add, 3.0, 1.5, 0.125, 0.0, 1.5, -4.0, NOBODY, 1);
    slab(s, world::EditOp.Remove, 0.5, 1.0, 0.2, 0.0, 1.0, -4.0, NOBODY, 0);
    var file: u8[>..] = [];
    session::piece_wrap([], [], s, c, file);
    let empty = session::learn(s, file);
    let shut = world::Piece { at: setting::place(-0.5, 0.0, -4.0), .. };
    session::submit(s, session::Command.PlacePiece { id: NOBODY, file: empty, to: shut });         // the session finds a number for it
    tick(s, w, m, c);
    var door = NOBODY;
    for &p in w.pieces { if p.id > 16 { door.id = p.id; } }
    let leaf = slab(s, world::EditOp.Add, 0.48, 0.98, 0.04, 0.5, 1.0, 0.0, door, 2);
    slab(s, world::EditOp.Remove, 0.15, 0.15, 0.1, 0.5, 0.2, 0.0, door, 0);
    slab(s, world::EditOp.Add, 0.03, 0.03, 0.09, 0.9, 1.0, 0.0, door, 4);
    tick(s, w, m, c);
    let brush = session::Stroke { act: session::Act.Add, recipe: 5, level: -2, radius: setting::fixed(1.5), blend: 0, amount: 65536, along: [0, 0, 16384], .. };
    session::submit(s, session::Command.StrokeStart { stroke: 1, brush: brush, on: door, at: setting::place(0.2, 1.5, 0.04) });
    for i in 0..30 { session::submit(s, session::Command.StrokePoint { stroke: 1, step: [8000, if i % 2 == 0 { 6000 } else { -6000 }, 0], pressure: 200 });  if i % 6 == 0 { tick(s, w, m, c); } }
    session::submit(s, session::Command.StrokeEnd { stroke: 1 });
    tick(s, w, m, c);
    session::submit(s, session::Command.SetPiece { id: door, to: world::Piece { at: shut.at, turn: AJAR, .. } });
    for i in 0..30 { tick(s, w, m, c); }
    let lies, is = world::piece(w, door);
    print("built: ", w.kept.len, " edits, the door is piece ", door.id, if is { "" } else { " and NOT there" }, "; ", s.crowd.len, " player");
    assert(is && lies.turn.q == AJAR.q);

    // 2. Close and open again: another session, another world, only the file.
    session::save(s, w, m, c);
    assert(s.trouble.len == 0);
    var bytes: u8[>..] = [];
    clear(COPY);
    assert(read_file(FILE, bytes) && write_file(COPY, bytes));
    let from = host::now_ms();
    assert(session::open(s2, w2, m2, c2, d, COPY, false));
    let took = host::now_ms() - from;
    let again, there = world::piece(w2, door);
    let e, whole = world::edit(w2, leaf);
    let f, first = world::edit(w, leaf);
    let same = there && whole && first && world::same_edit(e, f) && again == lies && world::hash(w2) == world::hash(w) && matter_near(w2) == matter_near(w);
    print("opened again in ", took, " ms, a file of ", bytes.len, " bytes: the door is ", if there { "there" } else { "GONE" }, ", ", if same { "the same number of the world, the same matter at 20000 places" } else { "but NOT the same" });
    if !same { bad += 1; }

    // 3. It is a door: it stops a body as it stands, and a ray says which piece it is.
    let ahead = float3 { 0.0, 0.0, -1.0 };
    let z1 = walk(w);  let z2 = walk(w2);
    let h, hit = world::ray_from(w2, setting::place(-0.2, 1.1, -2.0), ahead, 5.0);
    print("ajar: a body comes to z = ", z1, " and ", z2, "; a ray meets piece ", h.on.id, " after ", h.t, " m");
    if z1 != z2 || z2 < -4.5 || !hit || h.on.id != door.id { bad += 1; }
    // The first picture of a world has not all fine pages yet. So the one from before is taken twice, and the second one counts.
    var a = setting::Seen { .. };  var b = setting::Seen { .. };  var z = setting::Seen { .. };
    picture(w, "first.png", z);
    picture(w2, "after.png", b);
    picture(w, "before.png", a);
    picture(w2, "after.png", b);
    fn unlike(a: const setting::Seen&, b: const setting::Seen&, name: const u8[:]) -> i64 {
        var other: i64 = 0;  var seen: i64 = 0;  var most: i64 = 0;
        for i in 0..a.far.len {
            var by: i64 = 0;
            for k in 0..3 { let one = a.rgba[i * 4 + k] as i64 - b.rgba[i * 4 + k];  by = max(by, if one < 0 { -one } else { one }); }
            if by > 0 { other += 1; }
            if by > 6 { seen += 1; }           // of 255 steps of brightness
            most = max(most, by);
        }
        print(name, ": ", other, " of ", a.far.len, " pixels are not the same to the bit, ", seen, " by more than 6 of 255, at most by ", most);
        return seen;
    }
    unlike(z, a, "the picture of the same world twice");
    if unlike(a, b, "the picture before and after") > a.far.len / 200 { bad += 1; }

    // 4. Both go on: the door opens wide, is taken away, and comes back when that is undone.
    session::set_role(s2, session::Role.Guest);
    var differ = 0;
    fn follow(differ: int&) {
        tick(s, w, m, c);
        let bytes, there = session::packed(s, s.tick);
        assert(there);
        var one: u8[>..] = [];
        one.append(bytes);
        assert(session::take_packed(s2, s.tick, one));
        tick(s2, w2, m2, c2);
        if world::hash(w2) != world::hash(w) { differ += 1; }
    }
    session::submit(s, session::Command.SetPiece { id: door, to: world::Piece { at: shut.at, turn: OPEN, .. } });
    for i in 0..10 { follow(differ); }
    let wide = walk(w2);
    session::submit(s, session::Command.RemovePiece { id: door });
    for i in 0..10 { follow(differ); }
    let gone, still = world::piece(w2, door);
    let past = session::history(s, s.me);
    session::submit(s, session::Command.Undo { whose: s.me, entry: past[past.len - 1].id });
    for i in 0..10 { follow(differ); }
    let back, home = world::piece(w2, door);
    let r, meets = world::ray_from(w2, setting::place(-0.48, 1.1, -2.0), ahead, 5.0);
    print("open: a body comes to z = ", wide, "; taken away: ", if still { "STILL there" } else { "gone" }, "; undone: ", if home && meets && r.on.id == door.id { "there again" } else { "NOT there" }, "; ", differ, " of 30 ticks differ");
    if wide > -5.6 || still || !home || !meets || r.on.id != door.id || differ > 0 { bad += 1; }

    // 4a. The door copied: a file, as the session wraps it for others, and put down again beside the wall. Another piece, the same thing, on both devices.
    var content: u8[>..] = [];
    world::piece_file(w, door, content);
    file.clear();
    session::piece_wrap(content, [], s, c, file);
    let known = session::learn(s, file);
    assert(known != 0 && session::learn(s2, file) == known);
    session::submit(s, session::Command.PlacePiece { id: NOBODY, file: known, to: world::Piece { at: setting::place(3.5, 0.0, -4.0), turn: AJAR, .. } });
    for i in 0..10 { follow(differ); }
    var twin = NOBODY;
    for &p in w2.pieces { if p.id > 16 && p.id != door.id { twin.id = p.id; } }
    var same_: u8[>..] = [];
    world::piece_file(w2, twin, same_);
    let t, met = world::ray_from(w2, setting::place(3.8, 1.1, -2.0), ahead, 5.0);
    print("copied: a file of ", file.len, " bytes; the second door is piece ", twin.id, ", ", if same_ == content { "the same thing" } else { "ANOTHER thing" }, "; a ray meets piece ", t.on.id, " after ", t.t, " m; ", differ, " ticks differ");
    if twin.id == 0 || content.len == 0 || same_ != content || !met || t.on.id != twin.id || differ > 0 { bad += 1; }

    {
        let at = setting::place(2.4, 1.7, 0.6);
        let eye = setting::eye(at, 0.0, -6.0, 60.0, 480, 270);
        let v = setting::view_of(at, eye, 900);
        setting::show(w2, v, eye, 20, b);
        assert(host::png_write("twins.png", b.rgba, 480, 270));
    }

    // 4b. The door comes loose while it leans: it falls. The game is closed while it falls, and opened again: it goes on falling, just as it would have.
    session::submit(s, session::Command.SetPiece { id: door, to: world::Piece { at: setting::place(-0.5, 0.1, -2.5), turn: core::Turn { q: [1428, 0, 0, 16322] }, loose: true, .. } });
    session_drops = true;
    follow(differ);
    session_drops = w.pieces[world::lying(w, door)].p.at != setting::place(-0.5, 0.1, -2.5);
    print("run_tick lets pieces fall: ", if session_drops { "yes" } else { "no, so the test does it" });
    for i in 0..44 { follow(differ); }
    let half, falls = world::piece(w, door);
    session::save(s, w, m, c);
    assert(s.trouble.len == 0);
    clear(COPY);
    bytes.clear();
    assert(read_file(FILE, bytes) && write_file(COPY, bytes));
    assert(session::open(s2, w2, m2, c2, d, COPY, false));
    session::set_role(s2, session::Role.Guest);
    let mid, still_falls = world::piece(w2, door);
    let speed = w2.pieces[world::lying(w2, door)].go[1] * 60.0 / 65536.0 * 0.0625;
    for i in 0..600 { follow(differ); }
    let end, lies_there = world::piece(w, door);
    let flat = session::turned(session::unit(end.turn), session::Way { x: 0.0, y: 0.0, z: 1.0 });
    let high = session::away(session::out_of(end, setting::place(0.5, 1.0, 0.0))).y * 0.0625;
    print("loose: closed while it falls at ", speed, " m/s; opened again: ", if mid == half && still_falls { "the same place" } else { "ANOTHER place" }, "; at the end its middle is ", high, " m high, its face points ", flat.y, " up; ", differ, " of 675 ticks differ");
    if mid != half || differ > 0 || !lies_there || high > 0.15 || flat.y * flat.y < 0.98 || w.pieces[world::lying(w, door)].calm < world::CALM { bad += 1; }
    picture(w, "fallen.png", a);

    // 5. Bytes that are damaged: every one of them changed, and cut off everywhere. Either the world says no and is as it was, or it reads something and goes on.
    var good: u8[>..] = [];
    world::write(w, [], good);
    var x = world::World { .. };
    world::create(x, 0, 1);
    assert(world::read(x, good));
    let number = world::hash(x);
    var refused = 0;  var taken = 0;  var hurt = 0;
    for i in 0..good.len {
        if !world::read(x, good[..i]) { if world::hash(x) != number { hurt += 1; } } else if i > 0 { assert(world::read(x, good)); }
        for v in [255] {
            var one = copy(good);
            one[i] = one[i] ^ v as! u8;
            if world::read(x, one) { taken += 1;  assert(world::read(x, good));  if world::hash(x) != number { hurt += 1;  if hurt < 5 { print("   byte ", i, ": not the same any more"); } } } else { refused += 1;  if world::hash(x) != number { hurt += 1; } }
        }
    }
    print(good.len, " bytes, each cut off there and damaged: ", refused, " refused, ", taken, " read as something else, ", hurt, " times the world was hurt");
    if hurt > 0 { bad += 1; }

    // 6. A file from before: the same bytes without the list of pieces. The edits on the door wait for it.
    var rest: u8[>..] = [];
    let only = [core::RegionKey { level: world::REST, .. }];
    world::write(w, only, rest);
    var old: u8[>..] = [];
    var reader = binary::reader(rest);
    var ok = true;
    world::get_u8(reader, ok);  world::get_key(reader, ok);
    let head = reader.pos;
    binary::read_u32le(reader);
    world::get_n(reader, ok);
    let n = world::get_n(reader, ok);
    for i in 0..n { world::get_key(reader, ok);  binary::read_u64le(reader); }
    let till = reader.pos;
    world::get_u32(reader, ok);                // how many edits came with a piece
    var p = world::Parcel { .. };
    assert(ok && world::look_at_pieces(reader, p) && p.pieces.len == w.pieces.len);
    old.push(1);
    old.append(rest[1..head]);
    binary::write_u32le(old, (till - head - 4 + rest.len - reader.pos) as! u32);
    old.append(rest[head + 4..till]);
    old.append(rest[reader.pos..]);
    var y = world::World { .. };
    world::create(y, 0, 1);
    let reads = world::read(y, old);
    let none, lone = world::piece(y, door);
    let of, kept = world::edit(y, leaf);
    print("a file from before the pieces: ", if reads { "read" } else { "REFUSED" }, ", its edits are ", if kept { "there" } else { "GONE" }, ", ", y.pieces.len, " pieces");
    if !reads || lone || !kept { bad += 1; }
    clear(FILE);
    clear(COPY);
    print(if bad == 0 { "the door is still there" } else { "WRONG" });
    assert(bad == 0);
}
