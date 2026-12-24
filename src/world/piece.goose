// src/world/piece.goose (WS3): things with a place, a turn and a size of their own: a door, a cart, a table.
// The edits of a piece count in its own frame. Here they are put into the world, in whole numbers, once for every time the piece is put down. So a piece that rests
// costs no more than the same edits on the ground, and both halves of the world need to know nothing but which entries belong together (`over` in shape.goose).
// A place p of the piece lies in the world at   at + turn x (scale x p),   the same rule as in src/session/frame.goose. Only + - x / : the same on every device.
// Plan: docs/plans/ws3-pieces.md §3.
import core;
import .index;
import .memory;
import .number;
import .region;
import .shape;
namespace world;

struct Lying {
    id: u32 = 0, there: bool = false, p: Piece = Piece { .. },                   // there: false: it was taken away, but it keeps its number for when it comes back
    go: i32[3] = [0; 3], spin: i32[3] = [0; 3],                                  // of a loose one: on its way, for every tick: 1/65536 cell; how it turns: 1/2^24 of a radian around the axes of the world
    calm: i32 = 0,                                                               // so many ticks it hardly moved
    body: i64 = 0,                                                               // what it is like (fall.goose): place in `bodies` + 1; 0: nobody asked yet; -1: there is nothing in it
}
struct Own { p: StrokePoint = StrokePoint { .. }, next: i64 = 0 }               // a point of a stroke in the frame of its piece; next: place in this list + 1, 0: the last one

fn lying(w: const World&, id: core::PieceId) -> i64 { for i in 0..w.pieces.len { if w.pieces[i].id == id.id { return i; } } return -1; }
fn lay_piece(w: World&, id: core::PieceId, p: const Piece&) -> bool {
    if id.id == 0 { return false; }
    let i = lying(w, id);
    let new = Lying { id: id.id, there: true, p: p, body: if i < 0 { 0 } else { w.pieces[i].body }, .. };
    count_piece(w, if i < 0 { 0 } else { number_of(w.pieces[i]) }, number_of(new));
    if i < 0 { w.pieces.push(new);  put(w, AT_PIECES, w.pieces.len as! u32); }
    else {
        let old = w.pieces[i];
        w.pieces[i] = new;
        if old.there && old.p.at == p.at && old.p.turn == p.turn && old.p.scale == p.scale { return true; }        // it only fell asleep, or belongs to somebody else
    }
    lay_edits(w, id);
    return true;
}
fn restless(w: World&, i: i64, l: const Lying&) {      // how it moves, without moving it
    let old = number_of(w.pieces[i]);
    w.pieces[i].go = l.go;  w.pieces[i].spin = l.spin;  w.pieces[i].calm = l.calm;
    count_piece(w, old, number_of(w.pieces[i]));
}
fn take_piece(w: World&, id: core::PieceId) {
    let i = lying(w, id);
    if i < 0 || !w.pieces[i].there { return; }
    count_piece(w, number_of(w.pieces[i]), 0);
    w.pieces[i].there = false;
    lay_edits(w, id);
}
fn count_piece(w: World&, old: u64, new: u64) { if old != new { count_sum(w, region_of(w, core::RegionKey { level: REST, .. }), new - old); } }        // the number of the world follows
fn belong(w: World&, slot: i64, on: core::PieceId) {
    let i = if on.id == 0 { -1 } else { lying(w, on) };
    w.kept[slot].group = (i + 1) as! u32;
    w.kept[slot].seen = on.id == 0 || i >= 0 && w.pieces[i].there;
}
// All edits of a piece again, because it lies somewhere else. They are found among the edits of all pieces.
fn lay_edits(w: World&, id: core::PieceId) {
    let rest = region_known(w, core::RegionKey { level: REST, .. });
    if rest < 0 { return; }
    var s = w.regions[rest].first as i64;
    while s >= 0 {
        if w.kept[s].here && w.kept[s].edit.on.id == id.id {
            take_entries_out(w, s);
            belong(w, s, id);
            if is_stroke(w.kept[s].edit) { stroke_again(w, s); } else { drop_entries(w, s);  fresh_shape(w, s); }
            put_entries_in(w, s);
        }
        s = w.kept[s].after;
    }
}

// ── From the frame of the piece into the world ──────────────────────────────────────────

fn turned_by(axes: const f64[9]&, v: f64[3]) -> f64[3] {        // axes: where the three axes of the piece point in the world
    return [(v[0] * axes[0] + v[1] * axes[3]) + v[2] * axes[6], (v[0] * axes[1] + v[1] * axes[4]) + v[2] * axes[7], (v[0] * axes[2] + v[1] * axes[5]) + v[2] * axes[8]];
}
fn whole64(v: f64) -> i64 { return if v != v { 0 } else if v > 4.0e18 { 4000000000000000000 } else if v < -4.0e18 { -4000000000000000000 } else { floor(v + 0.5) as! i64 }; }
fn rests(p: const Piece&) -> bool { return p.scale == 65536 && p.turn.q[0] == 0 && p.turn.q[1] == 0 && p.turn.q[2] == 0; }        // neither turned nor larger or smaller

struct Laid { edit: Edit = Edit { .. }, axes: f64[9] = [0.0; 9], part: f64 = 1.0, still: bool = true, turn: f64[9] = [0.0; 9] }        // an edit as it lies in the world; part: its sizes, in cells of its new level
// The size of a piece goes into the level as far as it can: so no size becomes larger than the numbers hold. The steps of a stroke need one level more: a turned one can be longer.
fn laid(w: const World&, slot: i64) -> Laid {
    var l = Laid { edit: w.kept[slot].edit, .. };
    l.axes = axes_of(l.edit.turn);
    let i = w.kept[slot].group as i64 - 1;
    if i < 0 { return l; }
    let p = w.pieces[i].p;
    let from = spot_of(l.edit.at);
    if rests(p) {
        let sub: i64[3] = [p.at.sub[0], p.at.sub[1], p.at.sub[2]];
        l.edit.at = fine_of(moved(Spot { cell: [wrapping(from.cell[0], p.at.cell.x), wrapping(from.cell[1], p.at.cell.y), wrapping(from.cell[2], p.at.cell.z)], sub: from.sub }, sub));
        return l;
    }
    l.still = false;
    l.turn = axes_of(p.turn);
    let scale = (if p.scale < 1 { 1 } else { p.scale }) / 65536.0;
    var v: f64[3] = [0.0; 3];
    for k in 0..3 { v[k] = (from.cell[k] * 32768.0 + from.sub[k]) * scale; }
    let by = turned_by(l.turn, v);
    l.edit.at = fine_of(moved(spot_of(p.at), [whole64(by[0]), whole64(by[1]), whole64(by[2])]));
    let own = l.axes;
    for r in 0..3 { let a = turned_by(l.turn, [own[r * 3], own[r * 3 + 1], own[r * 3 + 2]]);  for k in 0..3 { l.axes[r * 3 + k] = a[k]; } }
    var level = l.edit.level as i32;
    var part = scale;
    while part > 1.0 && level < COARSEST { part = part * 0.5;  level += 1; }
    while part <= 0.5 && level > FINEST { part = part * 2.0;  level -= 1; }
    if is_stroke(l.edit) && level < COARSEST { part = part * 0.5;  level += 1; }
    l.part = part;
    l.edit.level = level as! i8;
    l.edit.blend = size_by(l.edit.blend, part);
    l.edit.shape = match l.edit.shape {
        Ball s => EditShape.Ball { r: size_by(s.r, part) },
        Block s => EditShape.Block { half: [size_by(s.half[0], part), size_by(s.half[1], part), size_by(s.half[2], part)], r: size_by(s.r, part) },
        Tube s => EditShape.Tube { r: size_by(s.r, part), half_len: size_by(s.half_len, part) },
        Ring s => EditShape.Ring { r: size_by(s.r, part), t: size_by(s.t, part) },
        Stroke s => EditShape.Stroke { first: s.first, count: s.count },
    };
    return l;
}
fn size_by(size: i32, part: f64) -> i32 { return core::whole(size * part, 2147483647.0) as i32; }
fn into_piece(p: const Piece&, at: Spot) -> core::FinePos {            // a place of the world in the frame of a piece
    let a = spot_of(p.at);
    var d: i64[3] = [0; 3];
    for k in 0..3 { d[k] = wrapping(at.cell[k], 0 - a.cell[k]) * 32768 + (at.sub[k] - a.sub[k]); }
    if rests(p) { return fine_of(moved(Spot { .. }, d)); }
    let axes = axes_of(p.turn);
    let scale = 65536.0 / (if p.scale < 1 { 1 } else { p.scale });
    var by: i64[3] = [0; 3];
    for k in 0..3 { by[k] = whole64(((d[0] * axes[k * 3] + d[1] * axes[k * 3 + 1]) + d[2] * axes[k * 3 + 2]) * scale); }
    return fine_of(moved(Spot { .. }, by));
}

// ── Strokes on a piece ──────────────────────────────────────────────────────────────────
// Their entries hold the points as they lie in the world. The points as they were drawn are kept beside them, only here, not on the chip. Every point is turned as its
// whole way from the place of the edit, not step by step: then rounding does not add up.

fn keep_own(w: World&, slot: i64, p: const StrokePoint&) {
    var at = w.own_spare;
    if at != 0 { w.own_spare = w.own[at - 1].next;  w.own[at - 1] = Own { p: p, .. }; } else { w.own.push(Own { p: p, .. });  at = w.own.len; }
    let last = w.kept[slot].own_last;
    if last != 0 { w.own[last - 1].next = at; } else { w.kept[slot].own_first = at; }
    w.kept[slot].own_last = at;
}
fn drop_own(w: World&, slot: i64) {
    let last = w.kept[slot].own_last;
    if last != 0 { w.own[last - 1].next = w.own_spare;  w.own_spare = w.kept[slot].own_first; }
    w.kept[slot].own_first = 0;
    w.kept[slot].own_last = 0;
    w.kept[slot].own_end = [0; 3];
}
fn own_points(w: const World&, slot: i64, out: StrokePoint[>..]&) { var at = w.kept[slot].own_first;  while at != 0 { out.push(w.own[at - 1].p);  at = w.own[at - 1].next; } }
fn laid_point(l: const Laid&, own_end: i64[3]&, end: const i64[3]&, p: const StrokePoint&) -> StrokePoint {            // own_end: where the point before lies in the piece; end: in the world
    for k in 0..3 { own_end[k] += p.step[k]; }
    if l.still { return p; }
    let to = turned_by(l.turn, [own_end[0] * l.part, own_end[1] * l.part, own_end[2] * l.part]);
    var q = StrokePoint { r: core::whole(p.r * l.part, 65535.0) as! u16, .. };
    for k in 0..3 { q.step[k] = clamp(whole64(to[k]) - end[k], -32767, 32767) as i16; }
    return q;
}
fn stroke_again(w: World&, slot: i64) {        // the entries of a stroke on a piece, from its own points
    var own: StrokePoint[>..] = [];
    own_points(w, slot, own);
    w.kept[slot].widest = widest_of(own);
    let l = laid(w, slot);
    var own_end: i64[3] = [0; 3];
    var end: i64[3] = [0; 3];
    for i in 0..own.len {
        own[i] = laid_point(l, own_end, end, own[i]);
        for k in 0..3 { end[k] += own[i].step[k]; }
    }
    drop_entries(w, slot);
    w.kept[slot].own_end = own_end;
    chunks(w, slot, own);
}
