// src/session/undo.goose (WS8): changing the world in steps that can be turned around, and the history of every player.
// Plan: docs/plans/ws8-session-core-and-replay.md §5. A step (`Deed`) writes the step that turns it around, so undo and redo
// are the same function. Big changes are done a part per tick.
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

let MOST_BYTES = 1048576;               // of one piece that is kept for undo
let WORK = 512;                         // small steps of big changes per tick

// One step that changes the world and can be turned around. A list of them, kept as bytes, is what an entry of the history
// needs for undo; doing a list writes the list that turns it around. `extra`: what follows the deed in the bytes. Where the
// thing is that a deed names, says Session.lies.
enum Deed {
    AddShape { id: core::EditId, edit: world::Edit },                       // extra: the points of a stroke
    RemoveShape { id: core::EditId },
    SetShape { id: core::EditId, edit: world::Edit },
    Track { entry: u32, on: bool },                                         // the stroke of an entry: do it, or take it back
    Rebrush { entry: u32, brush: Stroke },
    OnMatter { brush: matter::Brush },
    SetPiece { id: core::PieceId, to: world::Piece },
    AddPiece { id: core::PieceId, to: world::Piece },                       // extra: its content
    RemovePiece { id: core::PieceId },
    Detach { id: core::PieceId, from: core::PieceId, to: world::Piece, keep: bool },   // extra: the cells
    AddPart { id: core::PartId, part: logic::Part },                        // extra: its wires
    RemovePart { id: core::PartId },
    SetPart { id: core::PartId, part: logic::Part },
    Wire { a: logic::Pin, b: logic::Pin, on: bool },
    Knob { part: core::PartId, knob: u8, value: i32 },
    Material { recipe: u32, field: u16, value: f64 },
    Rule { rule: u16, value: f64 },
}

struct Note {                                                               // what belongs to an Entry, for undo
    deeds: i64 = 0, size: i64 = 0,                                          // the list that turns it around, in Session.deeds
    dabs: i64 = 0, count: i32 = 0, id: core::EditId = core::EditId { .. },  // the stroke, in Session.dabs
}
struct Job { slot: u8 = 0, entry: u32 = 0, all: bool = false }              // all: every entry up to this one
struct Wired { a: logic::Pin = logic::Pin { .. }, b: logic::Pin = logic::Pin { .. } }

// ── The history ─────────────────────────────────────────────────────────────────────────

fn entry_index(s: const Session&, slot: u8, id: u32) -> i64 {               // -1: not there (any more)
    if slot > 15 || slot as i64 * MOST_ENTRIES >= s.entries.len { return -1; }
    let base = slot as i64 * MOST_ENTRIES;
    let n = s.seats[slot].entries;
    for i in 0..n { if s.entries[base + n - 1 - i].id == id { return base + n - 1 - i; } }
    return -1;
}
fn drop_entry(s: Session&, slot: u8, at: i64) {
    let base = slot as i64 * MOST_ENTRIES;
    let n = s.seats[slot].entries as i64;
    for i in base + at..base + n - 1 { s.entries[i] = s.entries[i + 1]; s.notes[i] = s.notes[i + 1]; }
    s.seats[slot].entries -= 1;
}
fn is_busy(s: const Session&, slot: u8, id: u32) -> bool {
    for &j in s.jobs { if j.slot == slot && (j.entry == id || (j.all && id <= j.entry)) { return true; } }
    return false;
}
// A new action of a player: what was undone before it is gone for good. -1: no room, because the oldest is still being changed.
fn new_entry(s: Session&, slot: u8, tick: i64, at: core::FinePos, was: f64, first: Command) -> i64 {
    let base = slot as i64 * MOST_ENTRIES;
    while s.entries.len < base + MOST_ENTRIES { s.entries.push(Entry { first: Command.StrokeEnd { stroke: 0 }, .. });  s.notes.push(Note { .. }); }
    let seat .= s.seats[slot];
    while seat.entries > 0 && s.entries[base + seat.entries - 1].undone && !is_busy(s, slot, s.entries[base + seat.entries - 1].id) { seat.entries -= 1; }
    if seat.entries as i64 == MOST_ENTRIES {
        if is_busy(s, slot, s.entries[base].id) { return -1; }
        drop_entry(s, slot, 0);
    }
    let i = base + seat.entries;
    s.entries[i] = Entry { id: seat.next_entry, tick: tick, undone: false, at: at, was: was, first: first };
    s.notes[i] = Note { .. };
    seat.next_entry += 1;
    seat.entries += 1;
    return i;
}

// Deeds as bytes: deed, extra, then the length of both, so that a list is walked from its end: the newest first.
fn write_deed(out: u8[>..]&, d: Deed, extra: const u8[:] = "") {
    let at = out.len;
    put(out, d);
    out.append(extra);
    binary::write_u32le(out, (out.len - at) as! u32);
}

// ── Doing deeds ─────────────────────────────────────────────────────────────────────────

struct Hand { slot: u8 = 255, step: i32 = 0 }                               // whose deed it is; how far a long one came

// Does one deed and writes the one that turns it around. False: not finished, go on with it in the next tick.
fn do_deed(s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, h: Hand&, d: const Deed&, extra: const u8[:], out: u8[>..]&) -> bool {
    match d {
        AddShape x => {
            if h.step == 0 { come(s, w, in_world(w, x.edit.on, x.edit.at));  world::add(w, x.id, x.edit);  lies_at(s, x.id.id, in_world(w, x.edit.on, x.edit.at), h.slot < 16); }
            if !add_points(s, w, h, x.id, extra) { return false; }
            write_deed(out, Deed.RemoveShape { id: x.id });
        },
        RemoveShape x => {
            reach(s, w, x.id.id);
            let old, there = world::edit(w, x.id);
            if there {
                var points: u8[>..] = [];
                match old.shape { Stroke => { points_of(s, x.id, points); }, _ => {} }
                world::remove(w, x.id);
                s.lies.remove(x.id.id);
                write_deed(out, Deed.AddShape { id: x.id, edit: old }, points);
            }
        },
        SetShape x => {
            reach(s, w, x.id.id);
            let old, there = world::edit(w, x.id);
            if there { come(s, w, in_world(w, x.edit.on, x.edit.at));  world::set(w, x.id, x.edit);  lies_at(s, x.id.id, in_world(w, x.edit.on, x.edit.at), h.slot < 16);  write_deed(out, Deed.SetShape { id: x.id, edit: old }); }
        },
        Track x => {
            let i = entry_index(s, h.slot, x.entry);
            if i < 0 { return true; }
            reach(s, w, s.notes[i].id.id);
            if !x.on && h.step == 0 && !is_there(s, w, i) { return true; }        // somebody else removed it, so there is nothing to bring back later
            if !track(s, w, h, i, x.on) { return false; }
            write_deed(out, Deed.Track { entry: x.entry, on: !x.on });
        },
        Rebrush x => { return rebrush(s, w, h, x, out); },
        OnMatter x => {
            let other, can = opposite(x.brush);
            on_the_matter(s, x.brush);
            if can { write_deed(out, Deed.OnMatter { brush: other }); }
        },
        SetPiece x => {
            reach(s, w, x.id.id);
            let old, there = world::piece(w, x.id);
            if there { come(s, w, x.to.at);  world::set_piece(w, x.id, x.to);  lies_at(s, x.id.id, x.to.at, h.slot < 16);  write_deed(out, Deed.SetPiece { id: x.id, to: old }); }
        },
        AddPiece x => { come(s, w, x.to.at);  if world::add_piece(w, x.id, x.to, extra) { lies_at(s, x.id.id, x.to.at, h.slot < 16);  write_deed(out, Deed.RemovePiece { id: x.id }); } },
        RemovePiece x => {
            reach(s, w, x.id.id);
            let old, there = world::piece(w, x.id);
            if there {
                var content: u8[>..] = [];
                world::piece_file(w, x.id, content);
                world::remove_piece(w, x.id);
                s.lies.remove(x.id.id);
                if content.len <= MOST_BYTES { write_deed(out, Deed.AddPiece { id: x.id, to: old }, content); }
            }
        },
        Detach x => {
            var cells: world::PickedBrick[>..] = [];
            var r = binary::reader(extra);
            while r.pos < extra.len { var b = world::PickedBrick { .. };  if !get(r, b) { break; }  cells.push(b);  if x.from.id == 0 { come(s, w, corner(b)); } }
            come(s, w, x.to.at);
            world::detach(w, x.id, cells, x.from, x.keep);
            world::set_piece(w, x.id, x.to);
            lies_at(s, x.id.id, x.to.at, h.slot < 16);
            // There is no way yet to put the cells back into what they came from: the piece goes back to its old place.
            if x.keep { write_deed(out, Deed.RemovePiece { id: x.id }); }
            else { write_deed(out, Deed.SetPiece { id: x.id, to: home(w, x.from, x.to.by) }); }
        },
        AddPart x => {
            logic::place(c, x.id, x.part);
            var r = binary::reader(extra);
            while r.pos < extra.len {
                var wire = Wired { .. };
                if !get(r, wire) { break; }
                connect(s, c, wire, true);
            }
            write_deed(out, Deed.RemovePart { id: x.id });
        },
        RemovePart x => {
            let old, there = logic::part(c, x.id);
            if there {
                var wires: u8[>..] = [];
                for &wire in s.wires { if wire.a.part.id == x.id.id || wire.b.part.id == x.id.id { put(wires, wire); } }
                s.wires.retain() { it.a.part.id != x.id.id && it.b.part.id != x.id.id };
                logic::remove(c, x.id);
                write_deed(out, Deed.AddPart { id: x.id, part: old }, wires);
            }
        },
        SetPart x => {
            let old, there = logic::part(c, x.id);
            if there { logic::place(c, x.id, x.part);  write_deed(out, Deed.SetPart { id: x.id, part: old }); }
        },
        Wire x => { if connect(s, c, Wired { a: x.a, b: x.b }, x.on) { write_deed(out, Deed.Wire { a: x.a, b: x.b, on: !x.on }); } },
        Knob x => {
            let old, there = logic::part(c, x.part);
            if there && x.knob < 8 {
                logic::set_knob(c, x.part, x.knob, x.value);
                write_deed(out, Deed.Knob { part: x.part, knob: x.knob, value: old.knobs[x.knob] });
            }
        },
        Material x => {
            let old = data::get(matter::recipe(m, x.recipe), x.field);
            matter::set_value(m, x.recipe, x.field, x.value);
            write_deed(out, Deed.Material { recipe: x.recipe, field: x.field, value: old });
        },
        Rule x => {
            if x.rule >= rule_count() as! u16 { return true; }
            let old = s.rules[x.rule];
            s.rules[x.rule] = rule_fitted(x.rule, x.value);
            write_deed(out, Deed.Rule { rule: x.rule, value: old });
        },
    }
    return true;
}
fn home(w: const world::World&, from: core::PieceId, by: core::PlayerId) -> world::Piece {      // where cells that were cut out of a piece have been
    let p, there = world::piece(w, from);
    return if there && from.id != 0 { world::Piece { at: p.at, turn: p.turn, scale: p.scale, loose: false, by: by } } else { world::Piece { by: by, .. } };
}

// One wire is known by its two ends, in either order. False: nothing changed.
fn connect(s: Session&, c: logic::Circuit&, wire: Wired, on: bool) -> bool {
    fn same(a: logic::Pin, b: logic::Pin) -> bool { return a.part.id == b.part.id && a.pin == b.pin; }
    let at = s.wires.find_index() { (same(it.a, wire.a) && same(it.b, wire.b)) || (same(it.a, wire.b) && same(it.b, wire.a)) };
    if on == (at >= 0) { return false; }
    let a, first = logic::part(c, wire.a.part);
    let b, second = logic::part(c, wire.b.part);
    if on && (!first || !second) { return false; }
    logic::connect(c, wire.a, wire.b, 0, on);
    if on { s.wires.push(wire); } else { s.wires.remove_at(at); }
    return true;
}

fn opposite(b: const matter::Brush&) -> matter::Brush, bool {               // false: this cannot be taken back
    var o = copy(b);
    match b.kind {
        Pour => { o.kind = matter::BrushKind.Take;  return o, true; },
        Take => { o.kind = matter::BrushKind.Pour;  return o, b.recipe != 0; },
        Heat => { o.heat = -b.heat;  return o, true; },
        Charge => { o.charge = -b.charge;  return o, true; },
        _ => {},
    }
    return o, false;
}
fn on_the_matter(s: Session&, b: matter::Brush) {
    s.left -= 1;
    if s.brushes.len < 4096 { s.brushes.push(b); }                    // they wait while the world stands still
}

// ── Big changes, a part per tick ────────────────────────────────────────────────────────

fn add_job(s: Session&, slot: u8, entry: u32, all: bool = false) -> bool {
    if s.jobs.len == s.jobs.cap { return false; }
    s.jobs.push(Job { slot: slot, entry: entry, all: all });
    return true;
}
// Turns entries around, the oldest job first, until the work of this tick is done. The list of the entry is walked from its end;
// what turns it around again gathers in `fresh`.
fn work(s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&) {
    while s.jobs.len > 0 && s.left > 0 {
        let job = s.jobs[0];
        if !s.busy {
            var id = job.entry;
            if job.all {                                                    // the newest one that is still done
                id = 0;
                let base = job.slot as i64 * MOST_ENTRIES;
                for i in base..base + s.seats[job.slot].entries { if !s.entries[i].undone && s.entries[i].id <= job.entry { id = s.entries[i].id; } }
            }
            let i = entry_index(s, job.slot, id);
            if i < 0 { s.jobs.remove_at(0);  continue; }
            if job.all { s.entries[i].undone = true; }
            s.busy = true;
            s.doing = id;
            s.rest = s.notes[i].size;
            s.step = 0;
            s.fresh.clear();
        }
        let i = entry_index(s, job.slot, s.doing);
        if i < 0 { s.busy = false;  s.jobs.remove_at(0);  continue; }
        let list = s.deeds[s.notes[i].deeds..s.notes[i].deeds + s.notes[i].size];
        while s.rest > 4 {
            if s.left <= 0 { return; }
            let size, whole = binary::read_u32le(list, s.rest - 4);
            let start = s.rest - 4 - size;
            if !whole || start < 0 { s.rest = 0;  break; }
            var r = binary::reader(list[start..s.rest - 4]);
            var d: Deed = Deed.RemoveShape { id: core::EditId { .. } };
            if !get(r, d) { s.rest = 0;  break; }
            var h = Hand { slot: job.slot, step: s.step };
            let finished = do_deed(s, w, m, c, h, d, list[start + r.pos..s.rest - 4], s.fresh);
            s.step = h.step;
            if !finished { return; }
            s.step = 0;
            s.rest = start;
            s.left -= 1;
        }
        s.notes[i].deeds = s.deeds.len;
        s.notes[i].size = s.fresh.len;
        s.deeds.append(s.fresh);
        s.fresh.clear();
        s.busy = false;
        if !job.all { s.jobs.remove_at(0); }
    }
}

// Where a thing lies that undo lists or selections name: nobody may be near it when it is needed again (far.goose). `new`: name it from now on.
fn lies_at(s: Session&, id: u32, at: core::FinePos, new: bool) { if new || contains(s.lies, id) { s.lies.insert(id, at); } }
// What no list names any more is forgotten. The same at every tick on every device: orders look it up, too.
fn forget_places(s: Session&) {
    if s.lies.count <= 2 * s.lies_kept + 4096 { return; }
    var ids: u32[>..] = [];
    for &p in s.picks { if p.kind == SHAPE || p.kind == PIECE { ids.push(p.id); } }
    for slot in 0..16 {
        for &k in s.seats[slot].strokes { if k.live { ids.push(k.id.id); } }
        for i in slot * MOST_ENTRIES..slot * MOST_ENTRIES + s.seats[slot].entries {
            ids.push(s.notes[i].id.id);
            let list = s.deeds[s.notes[i].deeds..s.notes[i].deeds + s.notes[i].size];
            var p = list.len;
            while p > 4 {
                let size, whole = binary::read_u32le(list, p - 4);
                let start = p - 4 - size;
                if !whole || start < 0 { break; }
                var r = binary::reader(list[start..p - 4]);
                var d: Deed = Deed.RemoveShape { id: core::EditId { .. } };
                if !get(r, d) { break; }
                match d {
                    RemoveShape x => { ids.push(x.id.id); }, SetShape x => { ids.push(x.id.id); }, SetPiece x => { ids.push(x.id.id); }, RemovePiece x => { ids.push(x.id.id); },
                    _ => {},
                }
                p = start;
            }
        }
    }
    var left = dictionary<u32, core::FinePos> {};
    for id in ids { let at = ::get(s.lies, id);  if at { left.insert(id, at); } }
    s.lies.clear();
    for id in ids { let at = ::get(left, id);  if at { s.lies.insert(id, at); } }
    s.lies_kept = s.lies.count;
}
// Undo data that no entry needs any more is squeezed out, once it is more than what is needed. Order and content of the
// lists stay, so this may happen at any time and is no part of the exact state.
fn tidy_up(s: Session&) {
    if s.busy { return; }
    var live = 0;
    var points = 0;
    for slot in 0..16 { for i in slot * MOST_ENTRIES..slot * MOST_ENTRIES + s.seats[slot].entries { live += s.notes[i].size;  points += s.notes[i].count; } }
    if s.deeds.len > 2 * live + 65536 {
        var all: i64[>..] = [];
        for slot in 0..16 { for i in slot * MOST_ENTRIES..slot * MOST_ENTRIES + s.seats[slot].entries { all.push(i); } }
        sort(all) { a, b => s.notes[a].deeds < s.notes[b].deeds };
        var to = 0;
        for i in all {
            let from = s.notes[i].deeds;
            let n = s.notes[i].size;
            for k in 0..n { s.deeds[to + k] = s.deeds[from + k]; }
            s.notes[i].deeds = to;
            to += n;
        }
        s.deeds.resize(to);
    }
    if s.dabs.len > 2 * points + 65536 {
        var all: i64[>..] = [];
        for slot in 0..16 { for i in slot * MOST_ENTRIES..slot * MOST_ENTRIES + s.seats[slot].entries { all.push(i); } }
        sort(all) { a, b => s.notes[a].dabs < s.notes[b].dabs };
        var to = 0;
        for i in all {
            let from = s.notes[i].dabs;
            let n = s.notes[i].count;
            for k in 0..n { s.dabs[to + k] = s.dabs[from + k]; }
            s.notes[i].dabs = to;
            to += n;
        }
        s.dabs.resize(to);
    }
}

// A command that is one deed. For a player it becomes an entry of the history; `first` is what the entry says it was.
fn once(s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, o: const Order&, at: core::FinePos, was: f64, first: Command, d: Deed, extra: const u8[:] = "") -> Answer {
    var h = Hand { slot: o.from.slot, .. };
    if o.from.slot > 15 {
        s.fresh_world.clear();
        do_deed(s, w, m, c, h, d, extra, s.fresh_world);
        return Answer.Done;
    }
    let e = new_entry(s, o.from.slot, o.tick, at, was, first);
    if e < 0 { return Answer.Limit; }
    let start = s.deeds.len;
    do_deed(s, w, m, c, h, d, extra, s.deeds);
    s.notes[e].deeds = start;
    s.notes[e].size = s.deeds.len - start;
    return Answer.Done;
}
// A command that is a list of deeds, given in the order in which they are to be done.
fn many(s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, o: const Order&, at: core::FinePos, first: Command, list: const u8[:]) -> Answer {
    // Lists are walked from their end, so this one is written the other way round.
    var ends: i64[>..] = [];
    var backwards: u8[>..] = [];
    var p = list.len;
    while p > 4 { ends.push(p);  let size, ok = binary::read_u32le(list, p - 4);  p = p - 4 - size; }
    if o.from.slot > 15 {
        var h = Hand { .. };
        for k in 0..ends.len {
            let end = ends[ends.len - 1 - k];
            let size, ok = binary::read_u32le(list, end - 4);
            var r = binary::reader(list[end - 4 - size..end - 4]);
            var d: Deed = Deed.RemoveShape { id: core::EditId { .. } };
            if get(r, d) { s.fresh_world.clear();  h.step = 0;  s.left += 1;  do_deed(s, w, m, c, h, d, list[end - 4 - size + r.pos..end - 4], s.fresh_world); }
        }
        return Answer.Done;
    }
    for end in ends { let size, ok = binary::read_u32le(list, end - 4);  backwards.append(list[end - 4 - size..end]); }
    if s.jobs.len == s.jobs.cap { return Answer.Limit; }
    let e = new_entry(s, o.from.slot, o.tick, at, 0.0, first);
    if e < 0 { return Answer.Limit; }
    s.notes[e].deeds = s.deeds.len;
    s.notes[e].size = backwards.len;
    s.deeds.append(backwards);
    add_job(s, o.from.slot, s.entries[e].id);
    work(s, w, m, c);
    return Answer.Done;
}
