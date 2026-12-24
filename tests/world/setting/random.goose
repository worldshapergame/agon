// tests/world/setting/random.goose (WS3): random numbers that are the same in every run, and random edits of every kind.
import core;
import world;
namespace setting;

var state: u32 = 1;
fn begin(seed: u32) { state = seed; }
fn next() -> u32 { state += 0x9e3779b9; return core::calm(state); }
fn unit() -> f64 { return next() / 4294967296.0; }                     // 0 to 1
fn swing() -> f64 { return unit() * 2.0 - 1.0; }                       // -1 to 1
fn within(n: i64) -> i64 { return (((next() as u64 << 32) | next()) % (n as! u64)) as i64; }
fn power(n: i64) -> f64 { return if n >= 0 { (1 << n) } else { 1.0 / ((1 << -n)) }; }
fn fixed(x: f64) -> i32 { return core::whole(x * 65536.0, 2147483647.0) as i32; }

fn any_turn() -> core::Turn {
    return core::Turn { q: [(swing() * 16384.0) as! i16, (swing() * 16384.0) as! i16, (swing() * 16384.0) as! i16, (swing() * 16384.0) as! i16] };
}
// A place at random, up to so many cells of level 0 away.
fn near(middle: world::Spot, x: f64, y: f64, z: f64) -> world::Spot {
    return world::moved(middle, [(swing() * x * 32768.0) as! i64, (swing() * y * 32768.0) as! i64, (swing() * z * 32768.0) as! i64]);
}
fn any_place(far: i64) -> world::Spot {
    return world::Spot { cell: [within(2 * far) - far, 0, within(2 * far) - far], sub: [within(32768) as i32, within(32768) as i32, within(32768) as i32] };
}

struct Drawn { e: world::Edit = world::Edit { .. }, points: world::StrokePoint[..40] = [], works: f64 = 0.0 }

// One edit of about this size (cells of level 0), somewhere near a place. kind: ball, block, tube, ring, stroke.
fn any_edit(middle: world::Spot, about: f64, kind: i64, op: world::EditOp, soft: bool, out: Drawn&) {
    var level: i64 = 0;
    while power(level) * 40.0 < about { level += 1; }
    while power(level) * 2.5 > about && level > -15 { level -= 1; }
    let s = about / power(level);
    var e = world::Edit { op: op, level: level as i8, turn: any_turn(), recipe: (1 + within(1000)) as u32, .. };
    e.at = world::fine_of(near(middle, about * 1.2, about * 0.8, about * 1.2));
    if soft { e.blend = fixed(s * unit() * 0.7); }
    e.strength = if within(2) == 0 { 65536 } else { (unit() * 65536.0) as! i32 };
    out.points.clear();
    if kind == 0 { e.shape = world::EditShape.Ball { r: fixed(s * (0.3 + unit())) }; }
    if kind == 1 {
        let half = [fixed(s * (0.2 + unit())), fixed(s * (0.2 + unit())), fixed(s * (0.2 + unit()))];
        e.shape = world::EditShape.Block { half: half, r: if within(2) == 0 { 0 } else { fixed(s * 0.15 * unit()) } };
    }
    if kind == 2 { let r = fixed(s * (0.15 + unit() * 0.5)); e.shape = world::EditShape.Tube { r: r, half_len: r + fixed(s * unit()) }; }
    if kind == 3 { e.shape = world::EditShape.Ring { r: fixed(s * (0.6 + unit())), t: fixed(s * (0.1 + 0.3 * unit())) }; }
    if kind == 4 {
        e.shape = world::EditShape.Stroke { first: 0, count: 0 };
        for i in 0..1 + within(40) {
            var q = world::StrokePoint { r: (s * (0.1 + 0.25 * unit()) * 64.0 + 1.0) as! u16, .. };
            for k in 0..3 { q.step[k] = (swing() * s * 0.4 * 1024.0) as! i16; }
            out.points.push(q);
        }
    }
    out.e = e;
}
fn any_op(soft: bool) -> world::EditOp {
    let ops = [world::EditOp.Add, world::EditOp.Add, world::EditOp.Remove, world::EditOp.Paint, if soft { world::EditOp.Flatten } else { world::EditOp.Remove }];
    return ops[within(5)];
}
var pieces: i64 = 0;                           // above 0: edits belong to the ground or to one of so many pieces, which `open_pieces` has made
fn piece_(k: i64) -> core::PieceId { return core::PieceId { id: if k == 0 { 0 } else { (100 - k) as! u32 } }; }
fn open_pieces(w: world::World&) { for k in 1..pieces + 1 { let still = world::Piece { .. };  world::add_piece(w, piece_(k), still, []); } }
fn put(w: world::World&, id: core::EditId, one: const Drawn&) {        // into the world, as a finger would draw it
    var e = one.e;
    if pieces > 0 { e.on = piece_(within(pieces + 1)); }
    world::add(w, id, e);
    for &q in one.points { world::stroke_point(w, id, q); }
}
