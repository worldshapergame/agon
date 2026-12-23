// src/session/stroke.goose (WS8): strokes: from the first touch to one entry of the history.
// Plan: docs/plans/ws8-session-core-and-replay.md §4.
import std;
import core;
import data;
import world;
import solid;
import matter;
import logic;
import binary;
import dictionary;
namespace session;

let MOST_POINTS = 4096;                 // of one stroke
let MOST_STROKES = 4;                   // of one player at once

struct Dab { step: i16[3] = [0; 3], pressure: u8 = 0 }                      // a point of a stroke, as it came
struct Open {                                                               // a stroke under way
    live: bool = false, stroke: u32 = 0, entry: u32 = 0, id: core::EditId = core::EditId { .. }, brush: Stroke = Stroke { .. },
    on: core::PieceId = core::PieceId { .. }, at: core::FinePos = core::FinePos { .. }, sum: i64[3] = [0; 3], count: i32 = 0,
    tip: core::FinePos = core::FinePos { .. },                              // where the newest point lies in the world
}

fn edit_op(a: Act) -> world::EditOp {
    return match a {
        Remove => world::EditOp.Remove, Smooth => world::EditOp.Smooth, Sharpen => world::EditOp.Sharpen, Flatten => world::EditOp.Flatten,
        Grab => world::EditOp.Grab, Paint => world::EditOp.Paint, _ => world::EditOp.Add,
    };
}
fn edit_of(b: const Stroke&, on: core::PieceId, at: core::FinePos, by: core::PlayerId) -> world::Edit {
    return world::Edit {
        op: edit_op(b.act), shape: world::EditShape.Stroke { first: 0, count: 0 }, level: b.level, on: on, at: at,
        turn: along_y(b.along), blend: b.blend, strength: if b.amount == 0 { 65536 } else { b.amount }, recipe: b.recipe, by: by,
    };
}
fn point_of(b: const Stroke&, d: Dab) -> world::StrokePoint {               // the radius follows the pressure
    let r = b.radius as i64 * d.pressure / 261120;                          // 16+16 bits to 1/64 cell, pressure 0 to 255
    return world::StrokePoint { step: d.step, r: if r < 1 { 1 } else { r as! u16 } };
}
fn brush_of(b: const Stroke&, at: core::FinePos, pressure: u8) -> matter::Brush {
    let amount = (b.amount as i64 * pressure / 255) as! i32;
    var o = matter::Brush { at: at, radius: b.radius, level: b.level, recipe: b.recipe, .. };
    match b.act {
        Pour => { o.kind = matter::BrushKind.Pour;  o.amount = amount;  for i in 0..3 { o.move[i] = b.along[i]; } },
        Take => { o.kind = matter::BrushKind.Take;  o.amount = amount; },
        Heat => { o.kind = matter::BrushKind.Heat;  o.heat = amount; },
        Charge => { o.kind = matter::BrushKind.Charge;  o.charge = amount; },
        _ => { o.kind = matter::BrushKind.Push;  o.amount = amount;  for i in 0..3 { o.move[i] = (b.along[i] as i64 * amount >> 14) as! i32; } },
    }
    return o;
}
fn in_world(w: const world::World&, on: core::PieceId, at: core::FinePos) -> core::FinePos {
    if on.id == 0 { return at; }
    let p, there = world::piece(w, on);
    return if there { out_of(p, at) } else { at };
}

// The whole stroke of an entry again, or taken back. False: not finished.
fn track(s: Session&, w: world::World&, h: Hand&, i: i64, on: bool) -> bool {
    let note = s.notes[i];
    match s.entries[i].first {
        StrokeStart x => {
            if !on_matter(x.brush.act) {
                if !on { world::remove(w, note.id);  s.lies.remove(note.id.id);  return true; }
                if h.step == 0 { come(s, w, in_world(w, x.on, x.at));  let e = edit_of(x.brush, x.on, x.at, core::PlayerId { slot: h.slot });  world::add(w, note.id, e);  lies_at(s, note.id.id, in_world(w, x.on, x.at), true); }
                while h.step < note.count {
                    if s.left <= 0 { return false; }
                    let p = point_of(x.brush, s.dabs[note.dabs + h.step]);
                    world::stroke_point(w, note.id, p);
                    h.step += 1;
                    s.left -= 1;
                }
                return true;
            }
            // Brushes on matter, at the places relative to the piece. `sum` starts again for each part of a long stroke.
            var sum: i64[3] = [0; 3];
            for k in 0..h.step { for j in 0..3 { sum[j] += s.dabs[note.dabs + k].step[j]; } }
            while h.step < note.count {
                if s.left <= 0 { return false; }
                let dab = s.dabs[note.dabs + h.step];
                for j in 0..3 { sum[j] += dab.step[j]; }
                let brush = brush_of(x.brush, in_world(w, x.on, stepped(x.at, sum, x.brush.level)), dab.pressure);
                let other, can = opposite(brush);
                if on { on_the_matter(s, brush); } else if can { on_the_matter(s, other); } else { s.left -= 1; }
                h.step += 1;
            }
        },
        _ => {},
    }
    return true;
}
// Other values for an earlier stroke: what the old ones did is taken back, then it is done again. `step` counts both ways.
fn rebrush(s: Session&, w: world::World&, h: Hand&, x: Deed.Rebrush, out: u8[>..]&) -> bool {
    let i = entry_index(s, h.slot, x.entry);
    if i < 0 { return true; }
    reach(s, w, s.notes[i].id.id);
    match s.entries[i].first {
        StrokeStart old => {
            let count = s.notes[i].count;
            if !s.entries[i].undone && (h.step > 0 || is_there(s, w, i)) {
                if h.step <= count {                                        // first way: back
                    if h.step < count || count == 0 { if !track(s, w, h, i, false) { return false; } }
                    h.step = count + 1;
                }
                if h.step == count + 1 { change_brush(s, i, x.brush); }
                var again = Hand { slot: h.slot, step: h.step - count - 1 };
                let ready = track(s, w, again, i, true);
                h.step = again.step + count + 1;
                if h.step == count + 1 { h.step = count + 2; }              // never change the brush twice
                if !ready { return false; }
            } else { change_brush(s, i, x.brush); }
            write_deed(out, Deed.Rebrush { entry: x.entry, brush: old.brush });
        },
        _ => {},
    }
    return true;
}
// Is what the stroke of this entry made still in the world? Matter is always there.
fn is_there(s: const Session&, w: const world::World&, i: i64) -> bool {
    if s.notes[i].id.id == 0 { return true; }
    let e, there = world::edit(w, s.notes[i].id);
    return there;
}
fn change_brush(s: Session&, i: i64, brush: Stroke) {
    match s.entries[i].first {
        StrokeStart x => { s.entries[i].first = Command.StrokeStart { stroke: x.stroke, brush: brush, on: x.on, at: x.at }; },
        _ => {},
    }
}
fn points_of(s: const Session&, id: core::EditId, out: u8[>..]&) {          // the points of a stroke somebody made, if they are still known
    for slot in 0..16 {
        let base = slot * MOST_ENTRIES;
        for i in base..base + s.seats[slot].entries {
            if s.notes[i].id.id != id.id || s.notes[i].count == 0 { continue; }
            match s.entries[i].first {
                StrokeStart x => { for k in 0..s.notes[i].count { let p = point_of(x.brush, s.dabs[s.notes[i].dabs + k]);  put(out, p); } },
                _ => {},
            }
            return;
        }
    }
}
fn add_points(s: Session&, w: world::World&, h: Hand&, id: core::EditId, points: const u8[:]) -> bool {
    var r = binary::reader(points);
    var n: i32 = 0;
    while r.pos < points.len {
        var p = world::StrokePoint { .. };
        if !get(r, p) { break; }
        n += 1;
        if n <= h.step { continue; }
        if s.left <= 0 { return false; }
        world::stroke_point(w, id, p);
        h.step += 1;
        s.left -= 1;
    }
    return true;
}

fn stroke_start(s: Session&, w: world::World&, o: const Order&, x: Command.StrokeStart) -> Answer {
    let slot = o.from.slot;
    if slot > 15 { return Answer.Right; }                                   // world code has shapes and brushes of its own
    let piece, there = world::piece(w, x.on);
    if x.on.id != 0 && (!there || x.on.id <= 16) { return Answer.Gone; }
    if x.brush.act == Act.Heat && abs(x.brush.amount as f64) / 256.0 > s.rules[HOTTEST] { return Answer.Limit; }
    let seat .= s.seats[slot];
    var free = -1;
    var oldest = 0;
    for i in 0..MOST_STROKES {
        if !seat.strokes[i].live { if free < 0 { free = i; } continue; }
        if seat.strokes[i].stroke == x.stroke { return Answer.Gone; }       // this number is taken
        if seat.strokes[i].entry < seat.strokes[oldest].entry { oldest = i; }
    }
    if free < 0 { stroke_end(s, slot, oldest);  free = oldest; }
    let e = new_entry(s, slot, o.tick, in_world(w, x.on, x.at), 0.0, o.command);
    if e < 0 { return Answer.Limit; }
    seat.strokes[free] = Open { live: true, stroke: x.stroke, entry: s.entries[e].id, brush: x.brush, on: x.on, at: x.at, tip: in_world(w, x.on, x.at), .. };
    if !on_matter(x.brush.act) {
        let id = core::EditId { id: next_id(s) };
        seat.strokes[free].id = id;
        let edit = edit_of(x.brush, x.on, x.at, o.from);
        come(s, w, in_world(w, x.on, x.at));
        world::add(w, id, edit);
        lies_at(s, id.id, in_world(w, x.on, x.at), true);
        s.notes[e].id = id;
    }
    return Answer.Done;
}
fn open_stroke(s: const Session&, slot: u8, stroke: u32) -> i64 {
    if slot < 16 { for i in 0..MOST_STROKES { if s.seats[slot].strokes[i].live && s.seats[slot].strokes[i].stroke == stroke { return i; } } }
    return -1;
}
fn stroke_point(s: Session&, w: world::World&, o: const Order&, x: Command.StrokePoint) -> Answer {
    let i = open_stroke(s, o.from.slot, x.stroke);
    if i < 0 { return Answer.Gone; }
    let k .= s.seats[o.from.slot].strokes[i];
    if k.count as i64 >= MOST_POINTS { return Answer.Limit; }
    let track = (o.from.slot as i64 * MOST_STROKES + i) * MOST_POINTS;      // every stroke under way has a place of its own
    while s.tracks.len < track + MOST_POINTS { s.tracks.push(Dab { .. }); }
    let dab = Dab { step: x.step, pressure: x.pressure };
    s.tracks[track + k.count] = dab;
    k.count += 1;
    for j in 0..3 { k.sum[j] += x.step[j]; }
    k.tip = in_world(w, k.on, stepped(k.at, k.sum, k.brush.level));
    if on_matter(k.brush.act) { on_the_matter(s, brush_of(k.brush, k.tip, x.pressure)); }
    else { let p = point_of(k.brush, dab);  reach(s, w, k.id.id);  world::stroke_point(w, k.id, p); }
    return Answer.Done;
}
// The stroke becomes one entry that can be undone. A stroke without any point was a tap: one point with full pressure.
fn stroke_end(s: Session&, slot: u8, i: i64) {
    let k .= s.seats[slot].strokes[i];
    k.live = false;
    let e = entry_index(s, slot, k.entry);
    if e < 0 { return; }
    let track = (slot as i64 * MOST_STROKES + i) * MOST_POINTS;
    s.notes[e].dabs = s.dabs.len;
    s.notes[e].count = k.count;
    for n in 0..k.count { s.dabs.push(s.tracks[track + n]); }
    s.notes[e].deeds = s.deeds.len;
    write_deed(s.deeds, Deed.Track { entry: k.entry, on: false });
    s.notes[e].size = s.deeds.len - s.notes[e].deeds;
}
fn end_strokes(s: Session&, slot: u8) { for i in 0..MOST_STROKES { if s.seats[slot].strokes[i].live { stroke_end(s, slot, i); } } }
