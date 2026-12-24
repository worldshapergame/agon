// src/matter/loose.goose (WS4): a loose piece of the world, a block that somebody built, becomes real matter when a hand takes it. From then on the solver says where it lies.
//
// The session does its part already: the command Hold becomes a joint of the kind Hand (acts.joints), and what stands in Late.moved is put into the world (world::set_piece).
//   1 A hand holds a loose piece that is not matter yet: its form is filled with bits of its materials, each with its real weight. The bits get a number of their own.
//   2 In every tick hand.comp adds up where these bits are, how they move and how they turn. Four ticks later the processor reads it, as everything else.
//   3 Middle and turn go to the world as solid::Moved. So the picture, the rays and the bodies of the players find the piece where the solver has it.
//   4 The ground under it: the land as a slab that touches it from below, and what was built within 4 m.
// Everything here is whole numbers from the chip, + - x / and roots: the same on every device.
// Not yet: strokes, rings, flattened and smoothed forms count as nothing; a piece that is taken away or pinned while it is matter stays matter; broken ones stay one piece for the world.
import binary;
import core;
import solid;
import std;
import world;
namespace matter;

let F_LOOSE: i32 = 632;                        // in found[]: layout.glsl
let LOOSE: i32 = 24;                           // words for each
let LOOSE_MOST: i64 = 1024;                    // pieces that are matter. 32 of them are looked at in a tick (HANDS)
let LOOSE_BITS: f64 = 8192.0;                  // of one piece at most; a larger one gets coarser bits
let LOOSE_REACH: f64 = 64.0;                   // cells: so near to a piece what was built counts as its ground
let GROUND_MOST: i64 = 200;                    // solver.goose has room for 256 in all

struct Loose {
    id: u32 = 0, piece: i32 = 0,               // its number in the world, and that of its bits
    size: f64 = 1.0,                           // the scale of the piece
    own: f64[3] = [0.0; 3],                    // its middle, counted from its place, not turned, cells of level 0
    at: f64[3] = [0.0; 3], turn: f64[4] = [0.0, 0.0, 0.0, 1.0], spin: f64[3] = [0.0; 3],        // where the middle is; how it is turned; radians per tick
    heard: i64 = -1,                           // the tick in which this was so
    told_at: f64[3] = [0.0; 3], told_turn: f64[4] = [0.0, 0.0, 0.0, 1.0],                      // what the world was told last
    ground_at: f64[3] = [1.0e12, 0.0, 0.0], ground_tick: i64 = 0,                              // where the ground around it was looked at
}
struct Heard { tick: i64 = 0, piece: i32 = 0, at: f64[3] = [0.0; 3], spin: f64[3] = [0.0; 3] }

fn loose_of(m: const Matter&, id: u32) -> i64 { for i in 0..m.loose.len { if m.loose[i].id == id { return i; } }  return -1; }
// Who else lets pieces fall (world::fall) must leave these out: they have their place from here.
fn movers(m: const Matter&, out: core::PieceId[>..]&) { for &l in m.loose { out.push(core::PieceId { id: l.id }); } }                                   // [session]
fn loose_take(m: Matter&, w: const world::World&, all: const solid::Joint[:]) {
    for j in all {
        if j.kind != solid::JointKind.Hand || j.b.id <= 16 || m.loose.len >= LOOSE_MOST || loose_of(m, j.b.id) >= 0 { continue; }
        let p, there = world::piece(w, j.b);
        if there && p.loose { loose_begin(m, w, j.b.id, p); }
    }
    if m.loose.len > 0 { loose_ground(m, w); }
}

// ── Turning ─────────────────────────────────────────────────────────────────────────────

fn turned_with(q: f64[4], v: f64[3]) -> f64[3] {                   // q: length 1
    let t: f64[3] = [2.0 * (q[1] * v[2] - q[2] * v[1]), 2.0 * (q[2] * v[0] - q[0] * v[2]), 2.0 * (q[0] * v[1] - q[1] * v[0])];
    return [v[0] + q[3] * t[0] + (q[1] * t[2] - q[2] * t[1]), v[1] + q[3] * t[1] + (q[2] * t[0] - q[0] * t[2]), v[2] + q[3] * t[2] + (q[0] * t[1] - q[1] * t[0])];
}
fn after_turn(a: f64[4], b: f64[4]) -> f64[4] {                    // first b, then a
    let q: f64[4] = [
        a[3] * b[0] + b[3] * a[0] + (a[1] * b[2] - a[2] * b[1]), a[3] * b[1] + b[3] * a[1] + (a[2] * b[0] - a[0] * b[2]),
        a[3] * b[2] + b[3] * a[2] + (a[0] * b[1] - a[1] * b[0]), a[3] * b[3] - (a[0] * b[0] + a[1] * b[1] + a[2] * b[2])];
    return length_1(q);
}
fn length_1(q: f64[4]) -> f64[4] {
    let long = q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3];
    if long < 1.0e-12 { return [0.0, 0.0, 0.0, 1.0]; }
    let one = 1.0 / sqrt(long);
    return [q[0] * one, q[1] * one, q[2] * one, q[3] * one];
}
fn turn_of(t: core::Turn) -> f64[4] { let q: f64[4] = [t.q[0], t.q[1], t.q[2], t.q[3]];  return length_1(q); }
fn as_turn(q: f64[4]) -> core::Turn { return core::Turn { q: [half_up(q[0] * 16384.0) as! i16, half_up(q[1] * 16384.0) as! i16, half_up(q[2] * 16384.0) as! i16, half_up(q[3] * 16384.0) as! i16] }; }
fn as_fine(p: f64[3]) -> core::FinePos {
    var o = core::FinePos { .. };
    var cell: i64[3] = [0; 3];
    for a in 0..3 { let all = whole_below(p[a] * 32768.0 + 0.5) as! i64;  cell[a] = all >> 15;  o.sub[a] = (all & 32767) as! i16; }
    o.cell = core::CellPos { x: cell[0], y: cell[1], z: cell[2] };
    return o;
}

// ── From a form to bits ─────────────────────────────────────────────────────────────────

fn loose_begin(m: Matter&, w: const world::World&, id: u32, p: const world::Piece&) {
    var forms: world::Edit[>..] = [];
    loose_forms(w, id, forms);
    var lo: f64[3] = [1.0e12; 3];  var hi: f64[3] = [-1.0e12; 3];
    for &e in forms {
        if e.op != world::EditOp.Add { continue; }
        let at = fine_place(e.at);  let by = half_of(e);
        for a in 0..3 { lo[a] = least(lo[a], at[a] - by[a]);  hi[a] = most(hi[a], at[a] + by[a]); }
    }
    if lo[0] > hi[0] { return; }
    var l = Loose { id: id, size: (if p.scale < 1 { 1 } else { p.scale }) / 65536.0, turn: turn_of(p.turn) };
    var long: f64[3] = [0.0; 3];
    for a in 0..3 { long[a] = (hi[a] - lo[a]) * l.size; }
    // The size of the bits: at least four of them across its thinnest side, and no more than there is room for
    var level: i32 = 0;
    let thin = least(long[0], least(long[1], long[2]));
    while level > LOWEST && thin < cell_of_level(level) * 32.0 * 0.999 { level -= 1; }
    var count: i64[3] = [0; 3];  var h: f64 = 0.0;
    for go in 0..LEVELS {
        h = cell_of_level(level) * 8.0;                            // the distance between two bits, cells of level 0
        for a in 0..3 { count[a] = most(whole_below(long[a] / h + 0.5), 1.0) as! i64; }
        if count[0] as f64 * count[1] as f64 * count[2] as f64 <= LOOSE_BITS || level >= LOWEST + LEVELS - 1 { break; }
        level += 1;
    }
    var fits: f64 = 1.0;                       // what is lost or won by whole bits is put into their weight: the weight of the piece is right
    for a in 0..3 { fits = fits * (long[a] / (count[a] * h)); }
    let base = fine_place(p.at);
    l.piece = next_piece(m);
    var some: i64 = 0;  var key = core::RegionKey { level: level as! i8 };  var slot: i32 = -1;
    let wide = cell_of_level(level) * 16.0;    // one cell, in cells of level 0
    for i in 0..count[0] { for j in 0..count[1] { for k in 0..count[2] {
        let n: i64[3] = [i, j, k];
        var v: f64[3] = [0.0; 3];  var here: f64[3] = [0.0; 3];
        for a in 0..3 { v[a] = (lo[a] + hi[a]) * 0.5 * l.size + (n[a] as f64 - (count[a] - 1) as f64 * 0.5) * h;  here[a] = v[a] / l.size; }
        let inside, recipe = shapes_in(forms, here);
        if !inside || recipe as i64 >= m.recipes.len { continue; }
        let r .= m.recipes[recipe];
        let by = turned_with(l.turn, v);
        var x: i32[3] = [0; 3];  var region: i64[3] = [0; 3];
        for a in 0..3 { let c = (base[a] + by[a]) / wide;  region[a] = whole_below(c / 256.0) as! i64;  x[a] = half_up((c - region[a] * 256.0) * CELL_UNITS);  l.own[a] += v[a]; }
        some += 1;
        let mine = core::RegionKey { x: region[0], y: region[1], z: region[2], level: level as! i8 };
        if slot < 0 || !same_region(mine, key) {
            key = mine;
            slot = area_need(m, key, m.now + 120);
            area_around(m, key, 0x7ffffff, 0xff, m.now + 120);
            if level < LOWEST + LEVELS - 1 { area_around(m, area_up(key), 0x7ffffff, 0, m.now + 120); }
        }
        let flaw = if r.damage_threshold > 0.0 { (core::rand(m.seed, id, core::CellPos { x: i, y: j, z: k }, 0x666c6177) & 2047) as i32 } else { 0 };
        let extra = if r.anisotropy > 0.0 && r.stretch_limit <= 0.0 { fibre_of(r.fiber_dir) } else { 0 };
        m.births.append([x[0], x[1], x[2], ONE,   0, 0, 0, half_up(usual_heat(r, m.rules.air_temperature) * 256.0),   0, 0, 0, 0,   0, 0, 0, 0,   0, 0, 0, 0,   ONE, ONE, ONE, 0,
            half_up(r.rest_density as f64 / 1000.0 * 65536.0 * fits), slot << 16 | (recipe as! i32) | piece_bits(l.piece), flaw | 22 << 16, extra]);
    } } }
    if some == 0 { return; }
    m.pieces = l.piece;
    for a in 0..3 { l.own[a] = l.own[a] / some; }
    let by = turned_with(l.turn, l.own);
    for a in 0..3 { l.at[a] = base[a] + by[a]; }
    l.told_at = l.at;  l.told_turn = l.turn;
    m.loose.push(l);
    m.changed = m.now;
}
fn half_of(e: const world::Edit&) -> f64[3] {                      // of the box around it, cells of level 0
    let unit = cell_of_level(e.level) * 16.0 / 65536.0;
    var by: f64[3] = [0.0; 3];
    match e.shape {
        Ball b => { for a in 0..3 { by[a] = b.r * unit; } },
        Block b => { for a in 0..3 { by[a] = b.half[a] * unit; } },
        Tube b => { by = [b.r * unit, (b.half_len + b.r as f64) * unit, b.r * unit]; },
        _ => {},
    }
    if e.turn.q[0] == 0 && e.turn.q[1] == 0 && e.turn.q[2] == 0 { return by; }
    let q = turn_of(e.turn);
    let x = turned_with(q, [by[0], 0.0, 0.0]);  let y = turned_with(q, [0.0, by[1], 0.0]);  let z = turned_with(q, [0.0, 0.0, by[2]]);
    return [abs(x[0]) + abs(y[0]) + abs(z[0]), abs(x[1]) + abs(y[1]) + abs(z[1]), abs(x[2]) + abs(y[2]) + abs(z[2])];
}

// ── Where it is: what the chip added up (hand.comp PASS=1) ──────────────────────────────

fn loose_grip(l: const Loose&, on: f64[3]) -> f64[3] {             // a place on the piece, as the world counts it, from the middle of its bits
    return turned_with(l.turn, [on[0] * l.size - l.own[0], on[1] * l.size - l.own[1], on[2] * l.size - l.own[2]]);
}
fn signed_word(bytes: const u8[:], i: i64) -> f64 { return (word(bytes, i) as! i32) as f64; }
fn loose_read(m: Matter&, tick: i64, found: const u8[:]) {
    if m.loose.len == 0 { return; }
    for k in 0..HANDS {
        let b = F_LOOSE as i64 + k * LOOSE;
        let piece = word(found, b) as! i32;  let n = word(found, b + 1) as f64;
        if piece == 0 || n < 1.0 { continue; }
        var h = Heard { tick: tick, piece: piece };
        var a: f64[3] = [0.0; 3];  var v: f64[3] = [0.0; 3];
        for i in 0..3 {
            a[i] = signed_word(found, b + 3 + i) / (256.0 * n);  v[i] = signed_word(found, b + 6 + i) / (32768.0 * n);
            h.at[i] = a[i] + binary::f32_of_bits(word(found, b + 18 + i)) as f64 + [m.origin.x, m.origin.y, m.origin.z][i];
        }
        if word(found, b + 2) == 0 {           // how fast it turns: its turning, over how heavy it is to turn
            let turns: f64[3] = [signed_word(found, b + 9) / 1024.0 - n * (a[1] * v[2] - a[2] * v[1]), signed_word(found, b + 10) / 1024.0 - n * (a[2] * v[0] - a[0] * v[2]),
                signed_word(found, b + 11) / 1024.0 - n * (a[0] * v[1] - a[1] * v[0])];
            let xx = signed_word(found, b + 12) / 16.0 - n * a[0] * a[0];  let yy = signed_word(found, b + 13) / 16.0 - n * a[1] * a[1];  let zz = signed_word(found, b + 14) / 16.0 - n * a[2] * a[2];
            let xy = n * a[0] * a[1] - signed_word(found, b + 15) / 16.0;  let xz = n * a[0] * a[2] - signed_word(found, b + 16) / 16.0;  let yz = n * a[1] * a[2] - signed_word(found, b + 17) / 16.0;
            let p = yy + zz;  let q = xx + zz;  let r = xx + yy;
            let c0 = q * r - yz * yz;  let c1 = xz * yz - xy * r;  let c2 = xy * yz - xz * q;
            let all = p * c0 + xy * c1 + xz * c2;
            if all > 1.0e-6 {
                let d1 = p * r - xz * xz;  let d2 = xy * xz - p * yz;  let e2 = p * q - xy * xy;
                h.spin = [(c0 * turns[0] + c1 * turns[1] + c2 * turns[2]) / all * STEPS, (c1 * turns[0] + d1 * turns[1] + d2 * turns[2]) / all * STEPS, (c2 * turns[0] + d2 * turns[1] + e2 * turns[2]) / all * STEPS];
            }
        }
        m.heard.push(h);
    }
}
fn loose_follow(m: Matter&, tick: i64) {       // every device in the same tick, however early it knows
    if m.heard.len == 0 { return; }
    var stay: Heard[>..] = [];
    for h in m.heard {
        if h.tick > tick { stay.push(h);  continue; }
        for &l in m.loose {
            if l.piece != h.piece { continue; }
            // From one tick to the next it turned as fast as in the middle between the two
            var by = h.spin;
            if l.heard == h.tick - 1 { for a in 0..3 { by[a] = (l.spin[a] + h.spin[a]) * 0.5; } }
            let w2 = by[0] * by[0] + by[1] * by[1] + by[2] * by[2];
            if l.heard >= 0 && w2 > 1.0e-14 && w2 < 4.0 {
                let k = 0.5 * (1.0 + w2 / 12.0);
                l.turn = after_turn(length_1([by[0] * k, by[1] * k, by[2] * k, 1.0]), l.turn);
            }
            l.at = h.at;  l.spin = h.spin;  l.heard = h.tick;
        }
    }
    m.heard = copy(stay);
}
fn loose_tell(m: Matter&, out: Late&) {        // only what moved by more than 0.2 mm, or turned by more than 0.01 degrees
    for &l in m.loose {
        if l.heard < 0 { continue; }
        var moved = false;
        for a in 0..3 { moved = moved || abs(l.at[a] - l.told_at[a]) > 0.0032; }
        for a in 0..4 { moved = moved || abs(l.turn[a] - l.told_turn[a]) > 0.0000873; }
        if !moved { continue; }
        l.told_at = l.at;  l.told_turn = l.turn;
        let by = turned_with(l.turn, l.own);
        out.moved.push(solid::Moved { id: core::PieceId { id: l.id }, at: as_fine([l.at[0] - by[0], l.at[1] - by[1], l.at[2] - by[2]]), turn: as_turn(l.turn) });
    }
}

// ── What it lies on ─────────────────────────────────────────────────────────────────────

fn loose_ground(m: Matter&, w: const world::World&) {
    var again = false;
    for &l in m.loose {
        var far: f64 = 0.0;
        for a in 0..3 { far = most(far, abs(l.at[a] - l.ground_at[a])); }
        if far > 4.0 || (m.now >= l.ground_tick + 30 && l.heard >= m.now - 30) { again = true;  l.ground_at = l.at;  l.ground_tick = m.now; }
    }
    if !again { return; }
    var all: world::Edit[>..] = [];
    for &l in m.loose {
        if all.len >= GROUND_MOST { break; }
        if m.land { break; }                   // the world itself is the ground (land.goose)
        let e = land_under(w, l.at);
        var known = false;
        for &o in all { known = known || world::same_edit(o, e); }
        if !known { all.push(e); }
    }
    loose_built(m, w, all);
    let first = m.shapes.len - m.shapes_near;
    var same = m.shapes_near == all.len;
    if same { for i in 0..all.len { same = same && world::same_edit(m.shapes[first + i], all[i]); } }
    if same { return; }
    while m.shapes.len > first { m.shapes.pop(); }
    for &e in all { m.shapes.push(e); }
    m.shapes_near = all.len;
    m.recipes_new = true;  m.ground_new = true;
    for &l in m.loose { stir(m, [l.at[0] - 24.0, l.at[1] - 24.0, l.at[2] - 24.0], [l.at[0] + 24.0, l.at[1] + 24.0, l.at[2] + 24.0]); }
}
// The land as a slab of 8 m that touches it from below, right under the piece. On a slope it lies as steep as the land there.
fn land_under(w: const world::World&, at: f64[3]) -> world::Edit {
    var high: f64 = 0.0;  var x: f64 = 0.0;  var z: f64 = 0.0;
    if w.ready {
        let f = world::Frame { at: world::spot_of(as_fine([at[0], 0.0, at[2]])), level: 0, detail: 0 };
        let c = world::below(w, f);
        high = c.high;  x = c.x;  z = c.z;
    }
    let one = 1.0 / sqrt(x * x + z * z + 1.0);
    let n: f64[3] = [-x * one, one, -z * one];
    var ground: f64[3] = [at[0], high, at[2]];
    if x == 0.0 && z == 0.0 { ground = [whole_below(at[0] / 32.0) * 32.0 + 16.0, high, whole_below(at[2] / 32.0) * 32.0 + 16.0]; }        // on flat land the slab stays the same while the piece moves
    var e = world::Edit { op: world::EditOp.Add, shape: world::EditShape.Block { half: [64 * 65536, 32 * 65536, 64 * 65536], r: 0 } };
    e.at = as_fine([ground[0] - 32.0 * n[0], ground[1] - 32.0 * n[1], ground[2] - 32.0 * n[2]]);
    e.turn = as_turn(length_1([n[2], 0.0, -n[0], 1.0 + n[1]]));
    if w.ready { let s = world::spot_of(as_fine([ground[0], ground[1] - 1.0, ground[2]]));  let d, recipe = world::look(w, s, 0, 0);  if (recipe as i64) < 4096 { e.recipe = recipe; } }
    return e;
}
// These two read the list of edits of the world itself. docs/status/ws4.md asks WS3 for a function that does it.
fn loose_forms(w: const world::World&, id: u32, out: world::Edit[>..]&) {                    // the edits of a piece in its own frame, in their order
    var which: i64[>..] = [];
    for i in 0..w.kept.len { let k .= w.kept[i];  if k.here && !k.shown && k.edit.on.id == id && plain(k.edit) { which.push(i); } }
    sort(which) { a, b => w.kept[a].order < w.kept[b].order };
    for i in which { out.push(w.kept[i].edit); }
}
fn loose_built(m: const Matter&, w: const world::World&, out: world::Edit[>..]&) {           // what was built near a piece that is matter: on the ground, and on pieces that are not matter
    var which: i64[>..] = [];
    for i in 0..w.kept.len {
        let k .= w.kept[i];
        if !k.here || k.shown || !k.seen || !plain(k.edit) || loose_of(m, k.edit.on.id) >= 0 { continue; }
        let e = lies_there(w, k.edit);
        let at = fine_place(e.at);  let by = half_of(e);
        var near = false;
        for &l in m.loose { near = near || (abs(at[0] - l.at[0]) < by[0] + LOOSE_REACH && abs(at[1] - l.at[1]) < by[1] + LOOSE_REACH && abs(at[2] - l.at[2]) < by[2] + LOOSE_REACH); }
        if near { which.push(i); }
    }
    sort(which) { a, b => w.kept[a].order < w.kept[b].order };
    for i in which { if out.len < GROUND_MOST { out.push(lies_there(w, w.kept[i].edit)); } }
}
fn plain(e: const world::Edit&) -> bool {
    if e.op != world::EditOp.Add && e.op != world::EditOp.Remove { return false; }
    return match e.shape { Ball b => true, Block b => true, Tube b => true, _ => false };
}
fn lies_there(w: const world::World&, e: const world::Edit&) -> world::Edit {                // an edit of a piece as it lies in the world
    var o = e;
    if e.on.id == 0 { return o; }
    let p, there = world::piece(w, e.on);
    let size = p.scale / 65536.0;
    let q = turn_of(p.turn);
    let base = fine_place(p.at);  let own = fine_place(e.at);
    let by = turned_with(q, [own[0] * size, own[1] * size, own[2] * size]);
    o.at = as_fine([base[0] + by[0], base[1] + by[1], base[2] + by[2]]);
    o.turn = as_turn(after_turn(q, turn_of(e.turn)));
    o.shape = match e.shape {
        Ball b => world::EditShape.Ball { r: half_up(b.r * size) },
        Block b => world::EditShape.Block { half: [half_up(b.half[0] * size), half_up(b.half[1] * size), half_up(b.half[2] * size)], r: half_up(b.r * size) },
        Tube b => world::EditShape.Tube { r: half_up(b.r * size), half_len: half_up(b.half_len * size) },
        _ => e.shape,
    };
    return o;
}
