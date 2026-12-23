// src/session/far.goose (WS8): regions that nobody is near leave the memory after a tick and come back before one.
// Plan: docs/plans/ws8-saves.md §4.
//
// Commands look things up in the world, so at every tick the same regions must be in it on every device. Therefore everything
// that the world lets go leaves at once, and what a command reaches (an undo far away, a selection that was left behind) is brought
// at that moment, by the command itself: `come` and `reach`. A guest that does not have the whole world yet looks ahead before each
// tick and waits for what is missing; net asks for it first.
import std;
import core;
import data;
import world;
import solid;
import matter;
import logic;
import binary;
import os;
import dictionary;
namespace session;

let STASH: i64 = 8388608;               // more bytes than this waiting for the next save: it comes early
let BRING_SECONDS = 0.003;              // of one frame, for reading what comes near; at least one region

// ── Where a place lies ──────────────────────────────────────────────────────────────────

fn region_at(at: core::FinePos, level: i8) -> core::RegionKey {              // a region has 256 cells of its level on each side
    let n = 8 + level;
    fn along(cell: i64, sub: i16, n: i64) -> i64 { return if n >= 0 { cell >> n } else { (cell as! u64 << -n) as! i64 + (sub as i64 >> (15 + n)) }; }
    return core::RegionKey { x: along(at.cell.x, at.sub[0], n), y: along(at.cell.y, at.sub[1], n), z: along(at.cell.z, at.sub[2], n), level: level };
}
fn level_bit(level: i8) -> u64 { return if level >= -15 && level <= 31 { 1 << (level + 16) } else { 0 }; }        // the levels there are regions of
fn corner(b: const world::PickedBrick&) -> core::FinePos {                   // of a brick, whose place counts in cells of its level
    let n = b.level;
    if n >= 0 { return core::FinePos { cell: core::CellPos { x: b.at.x << n, y: b.at.y << n, z: b.at.z << n }, .. }; }
    let rest = (1 << -n) - 1;
    return core::FinePos { cell: core::CellPos { x: b.at.x >> -n, y: b.at.y >> -n, z: b.at.z >> -n }, sub: [((b.at.x & rest) << (15 + n)) as! i16, ((b.at.y & rest) << (15 + n)) as! i16, ((b.at.z & rest) << (15 + n)) as! i16] };
}
// This place is needed now: what lies there comes into the world, on every device at the same moment.
fn come(s: Session&, w: world::World&, at: core::FinePos) {
    if s.far == 0 { return; }
    for level: i8 in -15..32 {
        if s.levels & level_bit(level) == 0 { continue; }
        let i = section_index(s, "world", region_at(at, level));
        if i < 0 || !s.sections[i].away || bring(s, w, i) { continue; }
        // A guest that does not have it and could not know. The next check value will differ, and the host sends what is right.
        var bytes: u8[>..] = [];
        untouched(w, s.sections[i].key, bytes);
        world::read(w, bytes);
        set_away(s, i, false);
    }
}
fn reach(s: Session&, w: world::World&, id: u32) {                          // the same for a thing that undo lists or selections name
    if s.far == 0 { return; }
    let at = ::get(s.lies, id);
    if at { let place = copy(at);  come(s, w, place); }
}

// ── What the orders of a tick reach ─────────────────────────────────────────────────────

fn lying(s: Session&, id: u32, out: core::FinePos[>..]&) { let at = ::get(s.lies, id);  if at { out.push(at); } }      // where the session knows it to be
fn deed_places(s: Session&, w: const world::World&, d: const Deed&, extra: const u8[:], out: core::FinePos[>..]&) {
    match d {
        AddShape x => { out.push(in_world(w, x.edit.on, x.edit.at)); },
        RemoveShape x => { lying(s, x.id.id, out); },
        SetShape x => { lying(s, x.id.id, out);  out.push(in_world(w, x.edit.on, x.edit.at)); },
        SetPiece x => { lying(s, x.id.id, out);  out.push(x.to.at); },
        AddPiece x => { out.push(x.to.at); },
        RemovePiece x => { lying(s, x.id.id, out); },
        Detach x => {
            out.push(x.to.at);
            if x.from.id != 0 { return; }
            var r = binary::reader(extra);
            while r.pos < extra.len { var b = world::PickedBrick { .. };  if !get(r, b) { break; }  out.push(corner(b)); }
        },
        _ => {},                                                            // strokes: entry_places; parts and rules are always there
    }
}
// What turning an entry around will touch, from `rest` backwards, as far as the work of one tick reaches.
fn entry_places(s: Session&, w: const world::World&, i: i64, rest: i64, left: i32&, out: core::FinePos[>..]&) {
    out.push(s.entries[i].at);
    lying(s, s.notes[i].id.id, out);
    let list = s.deeds[s.notes[i].deeds..s.notes[i].deeds + s.notes[i].size];
    var p = rest;
    while p > 4 && left > 0 {
        let size, whole = binary::read_u32le(list, p - 4);
        let start = p - 4 - size;
        if !whole || start < 0 { break; }
        var r = binary::reader(list[start..p - 4]);
        var d: Deed = Deed.RemoveShape { id: core::EditId { .. } };
        if !get(r, d) { break; }
        deed_places(s, w, d, list[start + r.pos..p - 4], out);
        p = start;
        left -= 1;
    }
}
fn job_places(s: Session&, w: const world::World&, slot: u8, entry: u32, all: bool, left: i32&, out: core::FinePos[>..]&) {
    if slot > 15 || slot as i64 * MOST_ENTRIES >= s.entries.len { return; }
    let base = slot as i64 * MOST_ENTRIES;
    let n = s.seats[slot].entries as i64;
    for k in 0..n {                                                         // the newest first, as `work` does it
        let i = base + n - 1 - k;
        if left <= 0 { return; }
        if if all { s.entries[i].id <= entry && !s.entries[i].undone } else { s.entries[i].id == entry } { entry_places(s, w, i, s.notes[i].size, left, out); }
    }
}
fn places(s: Session&, w: const world::World&, list: const Order[:], t: i64, out: core::FinePos[>..]&) {
    var left: i32 = WORK;
    for &j, k in s.jobs {
        if k == 0 && s.busy { let i = entry_index(s, j.slot, s.doing);  if i >= 0 { entry_places(s, w, i, s.rest, left, out); } }
        if k > 0 || !s.busy || j.all { job_places(s, w, j.slot, j.entry, j.all, left, out); }
    }
    for &o in list {
        if o.tick != t { continue; }
        left = max(left, 1);
        match o.command {
            StrokeStart x => { out.push(in_world(w, x.on, x.at)); },
            StrokePoint x => { let i = open_stroke(s, o.from.slot, x.stroke);  if i >= 0 { lying(s, s.seats[o.from.slot].strokes[i].id.id, out); } },
            StrokeEnd x => { let i = open_stroke(s, o.from.slot, x.stroke);  if i >= 0 { lying(s, s.seats[o.from.slot].strokes[i].id.id, out); } },
            ChangeEntry x => { let i = entry_index(s, o.from.slot, x.entry);  if i >= 0 { out.push(s.entries[i].at);  lying(s, s.notes[i].id.id, out); } },
            AddShape x => { out.push(in_world(w, x.edit.on, x.edit.at)); },
            SetShape x => { lying(s, x.id.id, out);  out.push(in_world(w, x.edit.on, x.edit.at)); },
            RemoveShape x => { lying(s, x.id.id, out); },
            Pick x => { match x.what { Connected y => { out.push(in_world(w, y.on, y.at)); }, _ => {} } },
            MovePicked x => { picked_places(s, w, o.from.slot, x.group, x.to, true, out); },
            RemovePicked x => { picked_places(s, w, o.from.slot, x.group, world::Piece { .. }, false, out); },
            PlacePiece x => { out.push(x.to.at); },
            SetPiece x => { lying(s, x.id.id, out);  out.push(x.to.at); },
            RemovePiece x => { lying(s, x.id.id, out); },
            PlacePart x => { out.push(in_world(w, x.part.on, x.part.at)); },
            Undo x => { job_places(s, w, x.whose.slot, if x.entry == 0 { 0xffffffff } else { x.entry }, x.entry == 0, left, out); },
            Redo x => { job_places(s, w, x.whose.slot, x.entry, false, left, out); },
            _ => {},
        }
    }
}
fn picked_places(s: Session&, w: const world::World&, who: u8, group: u32, to: world::Piece, moved: bool, out: core::FinePos[>..]&) {
    for &p in s.picks {
        if p.who != who || p.group != group || p.kind == PART { continue; }
        var at = core::FinePos { .. };
        if p.kind == CELLS { at = if p.on.id != 0 { in_world(w, p.on, corner(p.brick)) } else { corner(p.brick) }; }
        else { let known = ::get(s.lies, p.id);  if !known { continue; }  at = known; }
        out.push(at);
        if moved { out.push(if p.kind == CELLS { to.at } else { out_of(to, at) }); }
    }
}

// ── Coming and going ────────────────────────────────────────────────────────────────────

fn set_away(s: Session&, i: i64, away: bool) {
    if s.sections[i].away == away { return; }
    s.sections[i].away = away;
    s.far += if away { 1 } else { -1 };
}
fn drop_stash(s: Session&, i: i64) { if s.sections[i].mem >= 0 { s.stashed -= s.sections[i].mem_size;  s.sections[i].mem = -1; } }
fn count_regions(s: Session&) {                                             // after the list of sections came from a file
    s.far = 0;
    s.levels = 0;
    for &x in s.sections { if x.name == "world" { if x.away { s.far += 1; }  s.levels = s.levels | level_bit(x.key.level); } }
}
// After a tick: what nobody is near leaves the world. If the file does not have it like this, the next save writes it.
fn put_away(s: Session&, w: world::World&) {
    loop {
        var bytes: u8[>..] = [];
        let key, any = world::let_go(w, bytes);
        if !any { break; }
        let sum = ::hash(bytes);
        var i = section_index(s, "world", key);
        if i < 0 { let new = Section { name: "world", key: key, .. };  i = put_in(s.sections, s.homes, new);  s.levels = s.levels | level_bit(key.level); }
        drop_stash(s, i);
        // While a save is under way, the file is about to get another state of it.
        if s.saving || s.sections[i].at < 16 || s.sections[i].sum != sum || s.sections[i].plain != bytes.len {
            s.sections[i].mem = s.stash.len;
            s.sections[i].mem_size = bytes.len;
            s.sections[i].mem_sum = sum;
            s.stash.append(bytes);
            s.stashed += bytes.len;
            s.touched = true;
        }
        set_away(s, i, true);
    }
    if s.stash.len < 2 * s.stashed + 1048576 { return; }
    var all: u8[>..] = [];                                                  // what is not needed any more is squeezed out
    for &x in s.sections { if x.mem >= 0 { let from = all.len;  all.append(s.stash[x.mem..x.mem + x.mem_size]);  x.mem = from; } }
    s.stash.clear();
    s.stash.append(all);
}
// Back into the world. False: this guest has not got it yet.
fn bring(s: Session&, w: world::World&, i: i64) -> bool {
    let x = s.sections[i];
    var bytes: u8[>..] = [];
    if x.mem >= 0 { bytes.append(s.stash[x.mem..x.mem + x.mem_size]);  drop_stash(s, i); }
    else if x.at < 16 && s.role == Role.Guest { return false; }
    else if x.at < 16 || !read_section(s.file, s.held, x, bytes) { older_region(s, w, x, bytes); }
    if !world::read(w, bytes) { bytes.clear();  untouched(w, x.key, bytes);  world::read(w, bytes); }
    set_away(s, i, false);
    return true;
}
fn untouched(w: const world::World&, key: core::RegionKey, out: u8[>..]&) { let one = [key];  world::write(w, one, out); }      // a region that is not in memory is written as if nobody had been there
// Before a tick: what comes near. How many came.
fn bring_near(s: Session&, w: world::World&) -> i32 {
    var keys: core::RegionKey[>..] = [];
    world::wanted(w, keys);
    s.missing.clear();
    if keys.len == 0 { return 0; }
    let from = time();
    var n: i32 = 0;
    for k in keys {
        if n > 0 && time() - from > BRING_SECONDS { break; }
        let i = section_index(s, "world", k);
        if i < 0 || !s.sections[i].away {                                   // the world asks for something no file has: a damaged table
            var bytes: u8[>..] = [];
            untouched(w, k, bytes);
            if world::read(w, bytes) { n += 1; }
            continue;
        }
        if bring(s, w, i) { n += 1; } else { s.missing.push(k); }
    }
    return n;
}
// Guest: has everything arrived that the orders of tick t reach?
fn has_places(s: Session&, w: const world::World&, t: i64) -> bool {
    if s.far == 0 { return true; }
    var at: core::FinePos[>..] = [];
    places(s, w, s.ahead, t, at);
    var all = true;
    for p in at {
        for level: i8 in -15..32 {
            if s.levels & level_bit(level) == 0 { continue; }
            let i = section_index(s, "world", region_at(p, level));
            if i >= 0 && s.sections[i].away && s.sections[i].at < 16 && s.sections[i].mem < 0 { s.missing.push(s.sections[i].key);  all = false; }
        }
    }
    return all;
}
// Its record is damaged or was never there: an older one, or as if nobody had been there.
fn older_region(s: Session&, w: const world::World&, bad: Section, out: u8[>..]&) {
    s.lost += 1;
    say_trouble(s, str("The file of this world is damaged. Places that had to be taken from an older save: ", s.lost, "."));
    var at = s.newest;
    for k in 0..256 {
        if at < 0 { break; }
        var i = Index { .. };
        var points: Point[>..<] = [];
        var sections: Section[>..<] = [];
        var table = dictionary<Spot, i64> {};
        if !load_index(s.file, s.held, at, i, points, sections, table) { break; }
        let old = find(sections, table, "world", bad.key);
        if old >= 0 && sections[old].at != bad.at && sections[old].at >= 16 && read_section(s.file, s.held, sections[old], out) { return; }
        at = i.before;
    }
    out.clear();
    untouched(w, bad.key, out);
}
