// src/session/save.goose (WS8): what a snapshot is made of; autosave, opening, save points, going back, recordings.
// Plan: docs/plans/ws8-saves.md. How it lies in the file: store.goose.
//
// All sections of a save are taken at one tick, in one frame, and only what changed. Then one block per frame is squeezed and
// written, while the game goes on.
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

let SAVE_MS = 60000.0;                  // between two autosaves
let POINT_SECONDS = 300;                // between two automatic save points
let POINTS_LAST = 3600;                 // seconds that they stay
let REST: i8 = 127;                     // the level of the region of everything that belongs to no region
let NOWHERE = core::RegionKey { .. };   // the key of sections that are no regions
let REST_KEY = core::RegionKey { level: REST, .. };

struct Pending { name: u8[..56] = "", key: core::RegionKey = core::RegionKey { .. }, hash: u64 = 0, from: i64 = 0, size: i64 = 0 }     // waits in Session.raw
struct Kept { name: u8[..56] = "", from: i64 = 0, size: i64 = 0, stamp: i64 = 0 }                      // a section of somebody else, in Session.kept_bytes
struct About { name: u8[..48] = "", tick: i64 = 0, saved: i64 = 0, bytes: i64 = 0, mods: u64 = 0, things: i64 = 0 }      // for the list of worlds; saved: seconds since 1970

fn trouble(s: const Session&) -> const u8[:] { return s.trouble[..]; }                 // what went wrong with the file, in words; "": nothing
fn say_trouble(s: Session&, text: const u8[:]) { s.trouble = text[..min(text.len, 160)]; }

// ── The session's own section: everything in Session that is part of the exact state ────

fn put(out: u8[>..]&, v: const Open[4]&) { for &x in v { put(out, x); } }
fn get(r: binary::Reader&, v: Open[4]&) -> bool { for &x in v { if !get(r, x) { return false; } } return true; }
fn put(out: u8[>..]&, v: const core::FinePos[16]&) { for &x in v { put(out, x); } }
fn get(r: binary::Reader&, v: core::FinePos[16]&) -> bool { for &x in v { if !get(r, x) { return false; } } return true; }

fn put_session(out: u8[>..]&, s: Session&) {
    out.push(PACKED);
    put(out, s.tick);  put(out, s.seed);  put(out, s.style);  put(out, s.mods);  put(out, s.host);  put(out, s.run);  put(out, s.next_id);  put(out, s.next_world);
    put(out, s.start);  put(out, s.mix);  put(out, s.ran);  put(out, s.world_seq);  put(out, s.age);
    put_whole(out, rule_count() as! u64);
    for i in 0..rule_count() { var name: u8[>..] = [];  rule_name(i, name);  put_text(out, name);  put(out, s.rules[i]); }
    put_whole(out, s.crowd.len as! u64);
    for &p in s.crowd { put(out, p); }
    for &seat, slot in s.seats {
        put(out, seat);
        for i in slot * MOST_ENTRIES..slot * MOST_ENTRIES + seat.entries {
            put(out, s.entries[i]);
            let n .= s.notes[i];
            put_text(out, s.deeds[n.deeds..n.deeds + n.size]);
            put(out, n.id);
            put_whole(out, n.count as! u64);
            for k in 0..n.count { put(out, s.dabs[n.dabs + k]); }
        }
        for i in 0..MOST_STROKES { if seat.strokes[i].live { for k in 0..seat.strokes[i].count { put(out, s.tracks[(slot * MOST_STROKES + i) * MOST_POINTS + k]); } } }
    }
    put_whole(out, s.picks.len as! u64);
    for &p in s.picks { put(out, p); }
    put_whole(out, s.wires.len as! u64);
    for &x in s.wires { put(out, x); }
    put_whole(out, s.brushes.len as! u64);
    for &b in s.brushes { put(out, b); }
    put_whole(out, s.jobs.len as! u64);
    for &j in s.jobs { put(out, j); }
    put(out, s.busy);  put(out, s.doing);  put(out, s.rest);  put(out, s.step);
    put_text(out, s.fresh);
    put(out, s.trail);
    var ids: u32[>..] = [];
    each(s.lies) { id, at => ids.push(id); };
    sort(ids);
    put(out, s.lies_kept);
    put_whole(out, ids.len as! u64);
    for id in ids { let at = ::get(s.lies, id);  if at { put(out, id);  put(out, at); } }
}
// The counterpart. A file may come from anybody: false if anything is out of range, so that nothing later has to ask again.
fn get_session(r: binary::Reader&, s: Session&) -> bool {
    let form, ok = binary::read_u8(r);
    if !ok || form != PACKED { return false; }
    if !(get(r, s.tick) && get(r, s.seed) && get(r, s.style) && get(r, s.mods) && get(r, s.host) && get(r, s.run) && get(r, s.next_id) && get(r, s.next_world)) { return false; }
    if !(get(r, s.start) && get(r, s.mix) && get(r, s.ran) && get(r, s.world_seq) && get(r, s.age)) { return false; }
    if s.tick < 0 || s.tick > 1 << 60 || !sane(s.start) || s.next_id < FIRST_ID || s.next_id >= FIRST_WORLD || s.next_world < FIRST_WORLD { return false; }
    let rules, a = get_whole(r);
    if !a || rules > 1024 { return false; }
    for i in 0..rules as! i64 {
        let name, b = get_text(r, 64);
        var value = 0.0;
        if !b || !get(r, value) { return false; }
        let k = rule_index(name);
        if k >= 0 { s.rules[k] = rule_fitted(k, value); }
    }
    let people, c = get_whole(r);
    if !c || people > 16 { return false; }
    for i in 0..people as! i64 {
        var p = Person { .. };
        if !get(r, p) || p.who.slot > 15 || !sane(p.at) || (s.crowd.len > 0 && s.crowd[s.crowd.len - 1].who.slot >= p.who.slot) { return false; }
        s.crowd.push(p);
    }
    for slot in 0..16 {
        var seat = Seat { .. };
        if !get(r, seat) || seat.entries < 0 || seat.entries as i64 > MOST_ENTRIES || !sane(seat.grip) || !sane(seat.to) { return false; }
        s.seats[slot] = seat;
        let base = slot * MOST_ENTRIES;
        while seat.entries > 0 && s.entries.len < base + MOST_ENTRIES { s.entries.push(Entry { first: Command.StrokeEnd { stroke: 0 }, .. });  s.notes.push(Note { .. }); }
        var last: u32 = 0;
        for i in base..base + seat.entries {
            var e = Entry { first: Command.StrokeEnd { stroke: 0 }, .. };
            if !get(r, e) || !fits(e.first) || !sane(e.at) || e.id <= last || e.id >= seat.next_entry { return false; }
            last = e.id;
            var n = Note { deeds: s.deeds.len, dabs: s.dabs.len, .. };
            let deeds, d = get_text(r, 1 << 28);
            if !d || !get(r, n.id) { return false; }
            if !sane_deeds(deeds) { return false; }
            s.deeds.append(deeds);
            n.size = deeds.len;
            let count, f = get_whole(r);
            if !f || count > MOST_POINTS { return false; }
            n.count = count as! i32;
            for k in 0..n.count { var b = Dab { .. };  if !get(r, b) { return false; }  s.dabs.push(b); }
            s.entries[i] = e;
            s.notes[i] = n;
        }
        for i in 0..MOST_STROKES {
            let k .= seat.strokes[i];
            if !k.live { continue; }
            if k.count < 0 || k.count as i64 > MOST_POINTS || !sane(k.at) || !sane(k.tip) || !sane(k.brush) { return false; }
            let track = (slot * MOST_STROKES + i) * MOST_POINTS;
            while s.tracks.len < track + MOST_POINTS { s.tracks.push(Dab { .. }); }
            for j in 0..k.count { if !get(r, s.tracks[track + j]) { return false; } }
        }
    }
    let picks, g = get_whole(r);
    if !g || picks > 16 * MOST_PICKED as! u64 + 16 * MOST_BOX as! u64 { return false; }
    for i in 0..picks as! i64 { var p = Picked { .. };  if !get(r, p) || p.kind > PART || p.who > 15 || !sane(p.brick.at) || !sane_level(p.brick.level) { return false; }  s.picks.push(p); }
    let wires, h = get_whole(r);
    if !h || wires > 10000000 { return false; }
    for i in 0..wires as! i64 { var x = Wired { .. };  if !get(r, x) { return false; }  s.wires.push(x); }
    let brushes, k = get_whole(r);
    if !k || brushes > 4096 { return false; }
    for i in 0..brushes as! i64 { var b = matter::Brush { .. };  if !get(r, b) || !sane(b) { return false; }  s.brushes.push(b); }
    let jobs, l = get_whole(r);
    if !l || jobs > s.jobs.cap as! u64 { return false; }
    for i in 0..jobs as! i64 { var j = Job { .. };  if !get(r, j) || j.slot > 15 { return false; }  s.jobs.push(j); }
    if !(get(r, s.busy) && get(r, s.doing) && get(r, s.rest) && get(r, s.step)) { return false; }
    let fresh, n = get_text(r, 1 << 28);
    if !n || !get(r, s.trail) { return false; }
    if !sane_deeds(fresh) { return false; }
    s.fresh.append(fresh);
    if s.busy {
        let i = if s.jobs.len > 0 { entry_index(s, s.jobs[0].slot, s.doing) } else { -1 };
        if i < 0 || s.rest < 0 || s.rest > s.notes[i].size || s.step < 0 { return false; }
    }
    if !get(r, s.lies_kept) || s.lies_kept < 0 { return false; }
    let named, q = get_whole(r);
    if !q || named > 100000000 { return false; }
    for i in 0..named as! i64 { var id: u32 = 0;  var at = core::FinePos { .. };  if !get(r, id) || !get(r, at) || !sane(at) { return false; }  s.lies.insert(id, at); }
    return true;
}

// An undo list, walked from its end as `work` does it: every deed whole and in range.
fn sane_deeds(list: const u8[:]) -> bool {
    var p = list.len;
    while p > 0 {
        let size, whole = binary::read_u32le(list, p - 4);
        let start = p - 4 - size;
        if !whole || start < 0 { return false; }
        var r = binary::reader(list[start..p - 4]);
        var d: Deed = Deed.RemoveShape { id: core::EditId { .. } };
        if !get(r, d) { return false; }
        let fine = match d {
            AddShape x => sane(x.edit), SetShape x => sane(x.edit), Rebrush x => sane(x.brush), OnMatter x => sane(x.brush),
            SetPiece x => sane(x.to), AddPiece x => sane(x.to), Detach x => sane(x.to), AddPart x => sane(x.part.at) && sane(x.part.turn),
            SetPart x => sane(x.part.at) && sane(x.part.turn), Knob x => x.knob < 8, Material x => x.value - x.value == 0.0, Rule x => x.value - x.value == 0.0, _ => true,
        };
        if !fine { return false; }
        match d {
            Detach x => { while r.pos < p - 4 - start { var b = world::PickedBrick { .. };  if !get(r, b) || !sane(b.at) || !sane_level(b.level) { return false; } } },
            _ => {},
        }
        p = start;
    }
    return true;
}

// ── Saving ──────────────────────────────────────────────────────────────────────────────

fn add_pending(s: Session&, name: const u8[:], from: i64) {                             // what was added to `raw` since `from`; not if the file has the same bytes
    let i = section_index(s, name, NOWHERE);
    if i >= 0 && s.sections[i].plain == s.raw.len - from && s.sections[i].sum == ::hash(s.raw[from..]) { s.raw.resize(from);  return; }
    s.pending.push(Pending { name: name, from: from, size: s.raw.len - from, .. });
}
// Takes the state of this tick: copies of bytes, nothing is written yet.
fn capture(s: Session&, w: const world::World&, m: matter::Matter&, c: const logic::Circuit&, name: const u8[:]) {
    s.raw.clear();
    s.pending.clear();
    s.saving = true;
    s.matter_here = false;
    s.save_tick = s.tick;
    s.save_name = name[..min(name.len, 48)];
    s.at_pending = 0;
    s.at_byte = 0;
    s.touched = false;
    put_session(s.raw, s);
    add_pending(s, "session", 0);
    var from = s.raw.len;
    logic::write(c, s.raw);
    add_pending(s, "logic", from);
    // Regions with another hash than the file knows. One that is not in the world is new only if it waits in the stash.
    var states: world::RegionState[>..] = [];
    world::regions(w, states);
    var seen: bool[>..] = [];
    seen.resize(s.sections.len, false);
    for &r in states {
        let i = section_index(s, "world", r.key);
        from = s.raw.len;
        if i >= 0 {
            seen[i] = true;
            let x .= s.sections[i];
            if x.away && x.mem < 0 { continue; }
            if x.away { s.raw.append(s.stash[x.mem..x.mem + x.mem_size]); }
            else if x.hash == r.hash && x.at >= 16 && r.key.level != REST { continue; }
        }
        if s.raw.len == from { let one = [r.key];  world::write(w, one, s.raw); }
        s.pending.push(Pending { name: "world", key: r.key, hash: r.hash, from: from, size: s.raw.len - from });
    }
    for k in 0..seen.len {                                                              // regions that are as if nobody had been there
        let i = seen.len - 1 - k;
        if s.sections[i].name == "world" && !seen[i] { s.gone.push(Where { name: "world", key: s.sections[i].key });  drop_stash(s, i);  set_away(s, i, false);  take_out(s.sections, s.homes, i); }
    }
    for &p in s.pieces {
        var piece: u8[..56] = [];
        format(piece, "piece:", p.hash);
        if section_index(s, piece, NOWHERE) >= 0 { continue; }
        s.pending.push(Pending { name: piece, from: s.raw.len, size: p.size, .. });
        s.raw.append(s.contents[p.at..p.at + p.size]);
    }
    for &k in s.keeps {
        from = s.raw.len;
        s.raw.append(s.kept_bytes[k.from..k.from + k.size]);
        add_pending(s, k.name, from);
    }
    take_matter(s, m);                                                                  // the chip is asked in this tick; its answer comes later
}
fn take_matter(s: Session&, m: matter::Matter&) {
    let from = s.raw.len;
    if !s.matter_here && matter::write(m, s.raw) { s.matter_here = true;  add_pending(s, "matter", from); }
}
// One block of the save under way. True: it is over, well or not.
fn save_some(s: Session&, m: matter::Matter&) -> bool {
    if !s.saving { return true; }
    take_matter(s, m);
    if s.end < 0 && !find_end(s) { return save_over(s, false); }
    if s.at_pending < s.pending.len {
        let p = s.pending[s.at_pending];
        if s.at_byte == 0 { s.record_at = s.end; }
        var out: u8[>..] = [];
        put_block(out, s.raw[p.from + s.at_byte..p.from + min(s.at_byte + BLOCK_BYTES, p.size)]);
        if !append_bytes(s, out) { return save_over(s, false); }
        s.at_byte += BLOCK_BYTES;
        if s.at_byte < p.size { return false; }
        let sum = ::hash(s.raw[p.from..p.from + p.size]);
        let i = note_section(s, Section { name: p.name, key: p.key, hash: p.hash, sum: sum, at: s.record_at, size: s.end - s.record_at, plain: p.size, fresh: true, .. });
        if s.sections[i].mem >= 0 && s.sections[i].mem_sum == sum && s.sections[i].mem_size == p.size { drop_stash(s, i); }      // what lay there is in the file now
        if p.name == "world" { s.levels = s.levels | level_bit(p.key.level); }
        s.at_pending += 1;
        s.at_byte = 0;
        return false;
    }
    if !s.matter_here { return false; }                                                 // still on its way from the chip
    return save_over(s, write_index(s, s.save_name, s.save_tick));
}
fn save_over(s: Session&, well: bool) -> bool {
    s.saving = false;
    s.raw.clear();
    s.pending.clear();
    if well {
        s.trouble.clear();
        // Automatic points older than an hour are forgotten; a point with the same name takes the place of the old one.
        let now = seconds();
        s.points.retain() { it.name.len == 0 || it.name[0] != '@' || it.time > now - POINTS_LAST };
        let last = s.points.len - 1;
        if s.save_name.len > 0 && last >= 0 { let own = s.points[last];  s.points.retain() { it.name != own.name || it.at == own.at }; }
        if s.was_old { delete_file(str(s.file, ".old"));  s.was_old = false; }
    } else {
        s.touched = true;
        say_trouble(s, "This world cannot be saved: the disk is full or the file is locked. The last good save is kept.");
    }
    return true;
}
// Finishes the save under way at once.
fn finish_save(s: Session&, m: matter::Matter&) {
    var waited = 0;
    while !save_some(s, m) {
        if s.matter_here || s.at_pending < s.pending.len { continue; }
        waited += 1;
        if waited > 2000 { save_over(s, false);  say_trouble(s, "The newest changes could not be saved: the graphics chip gave no answer.");  return; }
        sleep_ms(1);
    }
}

fn save_point(s: Session&, name: const u8[:]) { if s.role != Role.Guest { s.wish_point = name[..min(name.len, 48)]; } }      // host only; the session also makes one every 5 minutes
fn save_points(s: const Session&, out: u8[>..]&) -> i32 {                               // one per line: name, seconds since 1970, tick; names of automatic ones begin with @
    for &p in s.points { format(out, p.name[..], "\t", p.time, "\t", p.tick, "\n"); }
    return s.points.len as! i32;
}
// Every frame: starts a save when it is time, and does a part of the one under way.
fn autosave(s: Session&, w: const world::World&, m: matter::Matter&, c: const logic::Circuit&, now_ms: f64) {
    if !s.ready || s.tick < 1 { return; }
    if s.saving && !s.image_comes { save_some(s, m);  return; }
    if s.open || (s.begun > s.tick && !s.saving) { return; }                            // in the middle of a tick: the next frame
    if make_image(s, w, m, c) { return; }
    if s.wish_point.len > 0 {
        let name = s.wish_point;
        s.wish_point.clear();
        if !may_save(s) { return; }
        capture(s, w, m, c, name);
        s.saved_ms = now_ms;
        return;
    }
    if s.copy_to.len > 0 { write_copy(s, w, m, c);  return; }
    if s.file.len == 0 { return; }                                                      // a world without a file
    if s.saved_ms < 0.0 || s.saved_ms > now_ms { s.saved_ms = now_ms; }
    if m.awake > 0 { s.touched = true; }
    let first = s.newest < 0;
    if !first && (now_ms - s.saved_ms < SAVE_MS || !s.touched) && s.stashed < STASH { return; }
    s.saved_ms = now_ms;
    if !may_save(s) { return; }
    let now = seconds();
    var name: u8[..48] = [];
    if s.role != Role.Guest && !first && now - last_point(s) >= POINT_SECONDS { format(name, "@", now); }
    capture(s, w, m, c, name);
}
// A guest keeps the world as it is now, in a file of its own (its whole path, as for `open`). `autosave` writes it, in the next frames. Then `copied` is 1, or -1.
fn keep_copy(s: Session&, file: const u8[:]) -> bool {
    if s.role != Role.Guest || rule(s, "copies") <= 0.0 || !s.ready || s.worlds == 0 || s.again || s.copy_to.len > 0 || file.len == 0 { return false; }
    s.copy_to.append(file);
    s.copying = false;
    s.copied = 0;
    return true;
}
fn write_copy(s: Session&, w: const world::World&, m: matter::Matter&, c: const logic::Circuit&) {
    if !s.copying {                                                                     // first a save as always, but the world of a host has no file here: it lies in the memory
        capture(s, w, m, c, "");
        s.copying = true;
        return;
    }
    var bytes: u8[>..] = [];
    var pieces: u64[>..] = [];
    let good = s.newest >= 0 && one_state(s, s.newest, bytes, pieces) && write_file(s.copy_to, bytes);
    s.copied = if good { 1 } else { -1 };
    s.copy_to.clear();
    s.copying = false;
}
fn may_save(s: Session&) -> bool {
    if is_own_file(s) { return true; }
    say_trouble(s, "This world is open in another window, too, or its file was replaced. It is not saved here any more.");
    return false;
}
fn last_point(s: const Session&) -> i64 { var t = s.opened;  for &p in s.points { t = max(t, p.time); }  return t; }
fn save(s: Session&, w: const world::World&, m: matter::Matter&, c: const logic::Circuit&) {       // now, whole: closing, losing focus
    if !s.ready || s.tick < 1 || s.file.len == 0 { return; }
    finish_save(s, m);
    if s.open || s.begun > s.tick || !may_save(s) { return; }                           // a tick that waits for the chip or for a region: the save before it counts
    capture(s, w, m, c, "");
    finish_save(s, m);
}

// Sections of others: a mod's State, the pack list, a picture. Nothing in it: the section goes.
fn keep(s: Session&, section: const u8[:], bytes: const u8[:]) {
    let i = s.keeps.find_index() { it.name == section };
    if i >= 0 {
        if bytes.len > 0 && s.kept_bytes[s.keeps[i].from..s.keeps[i].from + s.keeps[i].size] == bytes { return; }
        s.keeps.remove_at(i);
        s.stamp += 1;
    }
    var used = 0;
    for &k in s.keeps { used += k.size; }
    if s.kept_bytes.len > 2 * used + 65536 {                                            // what was replaced is squeezed out
        var all: u8[>..] = [];
        for &k in s.keeps { let from = all.len;  all.append(s.kept_bytes[k.from..k.from + k.size]);  k.from = from; }
        s.kept_bytes.clear();
        s.kept_bytes.append(all);
    }
    s.touched = true;
    if bytes.len == 0 || section.len > 56 {
        let old = section_index(s, section, NOWHERE);
        if old >= 0 { s.gone.push(Where { name: section, .. });  take_out(s.sections, s.homes, old); }
        return;
    }
    s.stamp += 1;
    s.keeps.push(Kept { name: section, from: s.kept_bytes.len, size: bytes.len, stamp: s.stamp });
    s.kept_bytes.append(bytes);
}
fn kept(s: const Session&, section: const u8[:], out: u8[>..]&) -> bool {
    let i = s.keeps.find_index() { it.name == section };
    if i < 0 { return false; }
    out.append(s.kept_bytes[s.keeps[i].from..s.keeps[i].from + s.keeps[i].size]);
    return true;
}
fn is_own_section(name: const u8[:]) -> bool { return name == "session" || name == "logic" || name == "matter" || name == "world" || (name.len > 6 && name[..6] == "piece:"); }

// ── Opening ─────────────────────────────────────────────────────────────────────────────

fn new_world(s: Session&, seed: u64, style: u32) { s.wish_seed = seed;  s.wish_style = style;  s.has_wish = true; }     // before `open` with fresh: what the player chose

fn open(s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, d: const data::Store&, file: const u8[:],
        fresh: bool) -> bool {
    var path: u8[>..] = [];
    path.append(file);
    s.trouble.clear();
    if fresh {
        if path.len > 0 && (file_exists(path) || file_exists(str(path, ".old"))) { say_trouble(s, "There is already a world with this name.");  return false; }
        begin_world(s, w, m, c, d, if s.has_wish { s.wish_seed } else { random_seed() }, if s.has_wish { s.wish_style } else { 0 });
        s.has_wish = false;
        s.file.append(path);
        s.end = 16;
        if path.len == 0 { return true; }
        s.held.clear();
        var head: u8[>..] = [];
        put_start(head);
        if write_file_atomic(path, head) { know_tail(s); } else { s.end = -1;  say_trouble(s, "This world cannot be saved: Agon may not write there."); }
        return true;
    }
    if !open_state(s, w, m, c, d, path) {
        let old = str(path, ".old");                                                    // left from tidying up that was cut off
        if !file_exists(old) || !open_state(s, w, m, c, d, old) {
            say_trouble(s, "This file is no world of Agon, or it is too damaged to open. It was left as it is.");
            forget(s);
            return false;
        }
        s.file.clear();
        s.file.append(path);
        if !rename_file(old, path) { say_trouble(s, "This world cannot be saved: Agon may not write there."); }
    }
    s.was_old = file_exists(str(path, ".old"));
    tidy_file(s);
    set_people(s, s.me, []);
    return true;
}
// The newest state in a file that is whole.
fn open_state(s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, d: const data::Store&, path: const u8[:]) -> bool {
    forget(s);
    rules_from(d, s.from_data);
    s.file.append(path);
    if !is_world_file(s.file, s.held) { return false; }
    let size = bytes_in(s.file, s.held);
    var limit = size;
    for tries in 0..1000 {
        let at = index_before(s.file, s.held, limit);
        if at < 0 { return false; }
        if load_state(s, w, m, c, at) {
            s.end = if size & 15 == 0 { size } else { -1 };
            know_tail(s);
            s.opened = seconds();
            var bytes: u8[>..] = [];
            let end, whole = index_bytes(s.file, s.held, at, bytes);
            if limit != size || end + 16 != size { say_trouble(s, "The newest save in this file is damaged or was cut off. This is the one before it."); }
            return true;
        }
        limit = at;
    }
    return false;
}
// The exact state of one index. False: something that everything else needs is damaged; the worlds are then in no useful state.
fn load_state(s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&, at: i64) -> bool {
    var i = Index { .. };
    var points: Point[>..<] = [];
    var sections: Section[>..<] = [];
    var table = dictionary<Spot, i64> {};
    if !load_index(s.file, s.held, at, i, points, sections, table) { return false; }
    forget_state(s);
    s.sections.clear();
    s.homes.clear();
    for &x in sections { x.fresh = false;  x.away = x.name == "world" && x.key.level != REST;  put_in(s.sections, s.homes, x); }
    count_regions(s);
    s.stash.clear();
    s.stashed = 0;
    s.points.clear();
    for &p in points { s.points.push(copy(p)); }
    s.gone.clear();
    s.newest = at;
    s.chain = i.chain;
    s.me = core::PlayerId { slot: i.me & 15 };
    var bytes: u8[>..] = [];
    if !part_of(s, "session", NOWHERE, bytes) { return false; }
    for k in 0..64 { s.rules[k] = s.from_data[k]; }
    var r = binary::reader(bytes);
    if !get_session(r, s) || r.pos != bytes.len { return false; }
    s.begun = s.tick;
    s.taken = s.tick;
    world::create(w, s.style, s.seed);
    matter::create(m, s.rules[AWAKE] as! i32);
    logic::create(c);
    bytes.clear();
    if section_index(s, "world", REST_KEY) >= 0 && (!part_of(s, "world", REST_KEY, bytes) || !world::read(w, bytes)) { return false; }       // none: nobody changed anything yet
    bytes.clear();
    if !part_of(s, "logic", NOWHERE, bytes) || !logic::read(c, bytes) { return false; }
    bytes.clear();
    if !part_of(s, "matter", NOWHERE, bytes) || (bytes.len > 0 && !matter::read(m, bytes)) { return false; }      // empty: up to 0.0.27 nobody could have matter, and it wrote nothing
    for k in 0..s.sections.len {
        let x = s.sections[k];
        bytes.clear();
        if x.name.len > 6 && x.name[..6] == "piece:" { if read_section(s.file, s.held, x, bytes) { learn(s, bytes); } }
        else if !is_own_section(x.name) && read_section(s.file, s.held, x, bytes) { keep(s, x.name, bytes); }
    }
    for k in 0..1000000 { if bring_near(s, w) == 0 { break; } }
    s.touched = false;
    s.ready = true;
    forget_past(s);
    s.ahead_trail = s.trail;                                                    // of the file: the next list is packed as if the world had never been closed
    for slot in 0..16 { s.heard[slot] = s.seats[slot].last; }
    s.own = max(s.own, s.seats[s.me.slot].last);
    return true;
}
fn part_of(s: Session&, name: const u8[:], key: core::RegionKey, out: u8[>..]&) -> bool {
    let i = section_index(s, name, key);
    return i >= 0 && read_section(s.file, s.held, s.sections[i], out);
}
// Orders for the first tick of an opened state: who was there and is not any more leaves; who is there now comes.
fn set_people(s: Session&, me: core::PlayerId, here: const Person[:]) {
    fn from_world(s: Session&, c: Command) { s.inbox.push(Order { from: core::PlayerId { slot: 255 }, command: c, .. }); }
    for &p in s.crowd {
        var stays = p.who.slot == me.slot;
        for &h in here { if h.who.slot == p.who.slot && h.name == p.name { stays = true; } }
        if !stays { from_world(s, Command.Leave { who: p.who }); }
    }
    for &h in here {
        let old = person(s, h.who);
        if old && old.name == h.name { if old.right != h.right { from_world(s, Command.SetRight { who: h.who, right: h.right }); }  continue; }
        var n = copy(h);
        n.at = beside(s, h.who.slot);
        from_world(s, Command.Join { person: n });
    }
    let own = person(s, me);
    if !own { from_world(s, Command.Join { person: Person { who: me, right: Right.Owner, hosting: true, at: s.start, .. } }); }
    else if here.len == 0 && own.right != Right.Owner { from_world(s, Command.SetRight { who: me, right: Right.Owner }); }        // a copy that somebody kept is their own world
    if s.host.slot != me.slot { from_world(s, Command.NewHost { who: me }); }
}

// ── Going back ──────────────────────────────────────────────────────────────────────────

fn go_back(s: Session&, name: const u8[:]) -> bool {                                    // host only, after this tick; guests get that state as if they joined
    let i = s.points.find_index() { it.name == name };
    if s.role == Role.Guest || !s.ready || i < 0 { return false; }
    s.back_to = s.points[i].at;
    return true;
}
fn back(s: Session&, w: world::World&, m: matter::Matter&, c: logic::Circuit&) {
    let target = s.back_to;
    s.back_to = -1;
    finish_save(s, m);
    capture(s, w, m, c, str("@", seconds()));                                      // so that this, too, can be taken back
    finish_save(s, m);
    let newest = s.newest;
    let me = s.me;
    let age = s.age + 1;
    var here: Person[>..] = [];
    for &p in s.crowd { here.push(copy(p)); }
    var points: Point[>..] = [];
    for &p in s.points { points.push(copy(p)); }
    let good = load_state(s, w, m, c, target);
    if !good { load_state(s, w, m, c, newest);  say_trouble(s, "That save point is damaged."); }        // the state of just now; guests need it, too: the lists of the last ticks are forgotten
    s.me = me;
    s.age = age;
    s.points.clear();
    for &p in points { s.points.push(copy(p)); }
    s.inbox.clear();
    set_people(s, me, here);
    s.image_comes = false;
    for slot: u8 in 0..16 { send_again(s, core::PlayerId { slot: slot }); }              // guests get this state as if they joined
}

// ── Tidying up ──────────────────────────────────────────────────────────────────────────

// When more than half of the file (and 4 MB) is in no state that is still wanted, those that are go into a new file.
fn tidy_file(s: Session&, least: i64 = 4194304) -> bool {
    if s.file.len == 0 || s.newest < 0 || s.end < 0 { return false; }
    var states: i64[>..] = [];                                                          // the indexes to keep, oldest first
    for &p in s.points { states.push(p.at); }
    var i = Index { .. };
    var points: Point[>..<] = [];
    var sections: Section[>..<] = [];
    var table = dictionary<Spot, i64> {};
    if !load_index(s.file, s.held, s.newest, i, points, sections, table) { return false; }
    if i.before >= 0 && !contains(states, i.before) { states.push(i.before); }
    if !contains(states, s.newest) { states.push(s.newest); }
    sort(states);
    var used = 0;
    var places = dictionary<i64, i64> {};
    for at in states {
        if !load_index(s.file, s.held, at, i, points, sections, table) { return false; }
        for &x in sections { let there = ::get(places, x.at);  if !there && x.at >= 16 { places.insert(x.at, 0);  used += x.size; } }
    }
    if s.end - used < least || s.end < 2 * used { return false; }
    let part = str(s.file, ".part");
    var out: u8[>..] = [];
    put_start(out);
    if !write_file(part, out) { return false; }
    var end = 16;
    out.clear();
    var moved = dictionary<i64, i64> {};                                                // of records, and of indexes
    var last: Section[>..<] = [];                                                       // as the index before says
    var last_table = dictionary<Spot, i64> {};
    var before: i64 = -1;
    var chain: i32 = 0;
    for at in states {
        if !load_index(s.file, s.held, at, i, points, sections, table) { delete_file(part);  return false; }
        for &x in sections {
            if x.at < 16 { continue; }
            let new = ::get(moved, x.at);
            if new { x.at = new;  continue; }
            let place = end + out.len;
            if !get_bytes(s.file, s.held, x.at, x.size, out) { delete_file(part);  return false; }
            moved.insert(x.at, place);
            x.at = place;
            if out.len > 1048576 { if !append_file(part, out) { delete_file(part);  return false; }  end += out.len;  out.clear(); }
        }
        var gone: Where[>..] = [];
        for &x in last { if find(sections, table, x.name, x.key) < 0 { gone.push(Where { name: x.name, key: x.key }); } }
        for &x in sections { let k = find(last, last_table, x.name, x.key);  x.fresh = k < 0 || last[k].at != x.at || last[k].hash != x.hash; }
        i.before = before;
        i.base = before;
        i.chain = if before < 0 { 0 } else { chain + 1 };
        chain = i.chain;
        let place = end + out.len;
        points.retain() { let there = ::get(moved, it.at);  there != null };
        for &p in points { let there = ::get(moved, p.at);  if there { p.at = there; } }
        moved.insert(at, place);
        let own = s.points.find_index() { it.at == at };
        if own >= 0 { points.push(Point { name: s.points[own].name, time: s.points[own].time, tick: s.points[own].tick, at: place }); }
        var plain: u8[>..] = [];
        pack_index(plain, i, points, sections, gone);
        put_record(out, plain);
        out.append(LAST);
        binary::write_i64le(out, place);
        before = place;
        last.clear();
        last_table.clear();
        for &x in sections { put_in(last, last_table, x); }
        if !append_file(part, out) { delete_file(part);  return false; }
        end += out.len;
        out.clear();
    }
    let old = str(s.file, ".old");
    if !rename_file(s.file, old) { delete_file(part);  return false; }
    if !rename_file(part, s.file) { rename_file(old, s.file);  return false; }
    // What is in memory now points into the new file.
    for &x in s.sections { let new = ::get(moved, x.at);  if new { x.at = new; } }
    for &p in s.points { let new = ::get(moved, p.at);  if new { p.at = new; } }
    s.newest = before;
    s.chain = chain;
    s.end = end;
    know_tail(s);
    s.was_old = true;
    return true;
}

// ── Without opening it ──────────────────────────────────────────────────────────────────

fn about(file: const u8[:], out: About&) -> bool {
    var i = Index { .. };
    var points: Point[>..<] = [];
    var sections: Section[>..<] = [];
    var table = dictionary<Spot, i64> {};
    if !newest_index(file, i, points, sections, table) { return false; }
    var from = 0;
    for x, k in file { if x == '/' || x == '\\' { from = k + 1; } }
    let end = if file.len - from > 5 && file[file.len - 5..] == ".agon" { file.len - 5 } else { file.len };
    out = About { name: file[from..min(end, from + 48)], tick: i.tick, saved: i.time, bytes: bytes_in(file, ""), mods: i.mods, things: i.things };
    return true;
}
fn section(file: const u8[:], name: const u8[:], out: u8[>..]&) -> bool {               // a kept section, for example "picture"
    var i = Index { .. };
    var points: Point[>..<] = [];
    var sections: Section[>..<] = [];
    var table = dictionary<Spot, i64> {};
    if !newest_index(file, i, points, sections, table) { return false; }
    let k = find(sections, table, name, NOWHERE);
    return k >= 0 && read_section(file, "", sections[k], out);
}
fn newest_index(file: const u8[:], i: Index&, points: Point[>..<]&, sections: Section[>..<]&, table: dictionary<Spot, i64>&) -> bool {
    if file.len == 0 || !is_world_file(file, "") { return false; }
    var limit = bytes_in(file, "");
    for k in 0..100 {
        let at = index_before(file, "", limit);
        if at < 0 { return false; }
        if load_index(file, "", at, i, points, sections, table) { return true; }
        limit = at;
    }
    return false;
}
