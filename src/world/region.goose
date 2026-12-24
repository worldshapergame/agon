// src/world/region.goose (WS3): what was built, as bytes. The edits lie in regions of 256 x 256 x 256 cells of their level; a region
// can be written, read and compared on its own. Every region has a number that depends on all that is in it, always up to date.
// Plan and layout of the bytes: docs/plans/ws3-storage.md.
import binary;
import core;
import dictionary;
import .index;
import .memory;
import .number;
import .shape;
namespace world;

let REST: i8 = 127;                            // the region of everything that has no place: edits on pieces, and the table of all regions
let FROM_LEVEL: i32 = -15;                     // regions there are of these levels
let TO_LEVEL: i32 = 31;
let FAR_OUT: i64 = 1152921504606846976;        // 2^60 cells: there the numbers of the session end
let FORMAT: u8 = 1;
let WITH_PIECES: u8 = 2;                       // the format of REST since the pieces are in it; a file from before has 1 there
let GONE: u8 = 7;                              // instead of a shape: this edit was removed

struct Region {
    key: core::RegionKey = core::RegionKey { .. },
    sum: u64 = 0,                              // of all its edits; of one that is away: as the table says
    first: i32 = -1, count: i64 = 0,           // its edits: a list from `after` to `after`
    away: bool = false,                        // it lies in the file and is not in memory
}
struct Home { x: i64, y: i64, z: i64, level: i8 }
fn hash(k: Home) -> u64 { return mixed(mixed(mixed(mixed(0, k.x as! u64), k.y as! u64), k.z as! u64), k.level as! u64); }

// ── Where an edit belongs, and the number of its region ─────────────────────────────────

fn home(e: const Edit&) -> core::RegionKey {   // session (far.goose) looks for a place in the same cubes
    if e.on.id != 0 { return core::RegionKey { level: REST, .. }; }
    var half: i64 = match e.shape {            // cells of its level, 16+16 bits
        Ball s => s.r,
        Block s => max(max(s.half[0], s.half[1]), s.half[2]),
        Tube s => s.r as i64 + s.half_len,
        Ring s => s.r as i64 + s.t,
        Stroke => 0,
    };
    var level = e.level as i32;
    while half > 128 * 65536 && level < TO_LEVEL { half = half >> 1; level += 1; }
    if level < FROM_LEVEL { level = FROM_LEVEL; }
    if level > TO_LEVEL { level = TO_LEVEL; }
    let s = spot_of(e.at);
    return core::RegionKey { x: grid_cell(s, 0, 8 + level), y: grid_cell(s, 1, 8 + level), z: grid_cell(s, 2, 8 + level), level: level as! i8 };
}
fn region_of(w: World&, k: core::RegionKey) -> i64 {           // its place in the list; a new one if there was none
    let name = Home { x: k.x, y: k.y, z: k.z, level: k.level };
    let known = ::get(w.region_at, name);
    if known { return copy(known); }
    w.regions.push(Region { key: k, .. });
    w.region_at.insert(name, w.regions.len - 1);
    return w.regions.len - 1;
}
fn region_known(w: const World&, k: core::RegionKey) -> i64 {                          // -1: nothing was ever there
    let known = ::get(w.region_at, Home { x: k.x, y: k.y, z: k.z, level: k.level });
    return if known { copy(known) } else { -1 };
}

fn mixed(h: u64, v: u64) -> u64 { let x = (h ^ v) * 0x9e3779b97f4a7c15; return x ^ (x >> 32); }
fn number_of(k: const Kept&) -> u64 {          // of an edit without the points of its stroke
    var h = mixed(1, (k.id.id as u64 << 32) | k.order);
    if !k.here { return mixed(h, 1) * 0xd6e8feb86659fd93; }
    let e .= k.edit;
    h = mixed(h, (op_number(e.op) as u64 << 8) | shape_number(e.shape) | (e.level as! u8 as u64 << 16) | (e.by.slot as u64 << 24) | (e.on.id as u64 << 32));
    let size = sizes(e.shape);
    h = mixed(h, (size[0] as! u32 as u64 << 32) | size[1] as! u32);
    h = mixed(h, (size[2] as! u32 as u64 << 32) | size[3] as! u32);
    h = mixed(h, e.at.cell.x as! u64);
    h = mixed(h, e.at.cell.y as! u64);
    h = mixed(h, e.at.cell.z as! u64);
    h = mixed(h, e.at.sub[0] as! u16 | (e.at.sub[1] as! u16 as u64 << 16) | (e.at.sub[2] as! u16 as u64 << 32));
    h = mixed(h, e.turn.q[0] as! u16 | (e.turn.q[1] as! u16 as u64 << 16) | (e.turn.q[2] as! u16 as u64 << 32) | (e.turn.q[3] as! u16 as u64 << 48));
    h = mixed(h, (e.blend as! u32 as u64 << 32) | e.strength as! u32);
    return mixed(h, e.recipe) * 0xd6e8feb86659fd93;
}
fn number_of(id: core::EditId, n: i64, p: const StrokePoint&) -> u64 {                 // of a point, the n-th of its stroke
    let h = mixed(mixed(2, (id.id as u64 << 32) | n as! u32), p.step[0] as! u16 | (p.step[1] as! u16 as u64 << 16) | (p.step[2] as! u16 as u64 << 32) | (p.r as u64 << 48));
    return h * 0xd6e8feb86659fd93;
}
fn number_of(l: const Lying&) -> u64 {         // of a piece; one that was taken away counts nothing
    if !l.there { return 0; }
    var h = mixed(mixed(4, l.id | ((if l.p.loose { 1 as u64 } else { 0 }) << 32) | (l.p.by.slot as u64 << 40)), l.p.scale as! u32);
    h = mixed(h, l.p.at.cell.x as! u64);
    h = mixed(h, l.p.at.cell.y as! u64);
    h = mixed(h, l.p.at.cell.z as! u64);
    h = mixed(h, l.p.at.sub[0] as! u16 | (l.p.at.sub[1] as! u16 as u64 << 16) | (l.p.at.sub[2] as! u16 as u64 << 32));
    h = mixed(h, l.p.turn.q[0] as! u16 | (l.p.turn.q[1] as! u16 as u64 << 16) | (l.p.turn.q[2] as! u16 as u64 << 32) | (l.p.turn.q[3] as! u16 as u64 << 48));
    if moves(l) {
        for k in 0..3 { h = mixed(h, l.go[k] as! u32 | (l.spin[k] as! u32 as u64 << 32)); }
        h = mixed(h, l.calm as! u32);
    }
    return h * 0xd6e8feb86659fd93;
}
fn moves(l: const Lying&) -> bool { for k in 0..3 { if l.go[k] != 0 || l.spin[k] != 0 { return true; } }  return l.calm != 0; }
fn op_number(op: EditOp) -> u8 { return match op { Add => 0, Remove => 1, Paint => 2, Smooth => 3, Sharpen => 4, Flatten => 5, Grab => 6 }; }
fn shape_number(s: const EditShape&) -> u8 { return match s { Ball => 0, Block => 1, Tube => 2, Ring => 3, Stroke => 4 }; }
fn sizes(s: const EditShape&) -> i32[4] {
    return match s { Ball b => [b.r, 0, 0, 0], Block b => [b.half[0], b.half[1], b.half[2], b.r], Tube b => [b.r, b.half_len, 0, 0], Ring b => [b.r, b.t, 0, 0], Stroke => [0, 0, 0, 0] };
}

// Call it whenever an edit came, changed or went: its region and the numbers follow.
fn note(w: World&, slot: i64) {
    let old = w.kept[slot].region as i64;
    let to = if w.kept[slot].here || old < 0 { region_of(w, home(w.kept[slot].edit)) } else { old };           // a removed one stays where it was
    if old >= 0 { count_sum(w, old, 0 - w.kept[slot].sum); }
    if old != to { unlist(w, slot); enlist(w, slot, to); }
    let sum = number_of(w.kept[slot]) + w.kept[slot].dots;
    w.kept[slot].sum = sum;
    count_sum(w, to, sum);
}
fn note_point(w: World&, slot: i64, n: i64, p: const StrokePoint&) {
    let more = number_of(w.kept[slot].id, n, p);
    w.kept[slot].dots += more;
    w.kept[slot].sum += more;
    count_sum(w, w.kept[slot].region, more);
}
fn count_sum(w: World&, region: i64, more: u64) { w.regions[region].sum += more; w.sum += more; }
fn enlist(w: World&, slot: i64, region: i64) {
    let next = w.regions[region].first;
    w.kept[slot].region = region as! i32;
    w.kept[slot].before = -1;
    w.kept[slot].after = next;
    if next >= 0 { w.kept[next].before = slot as! i32; }
    w.regions[region].first = slot as! i32;
    w.regions[region].count += 1;
}
fn unlist(w: World&, slot: i64) {
    let region = w.kept[slot].region;
    if region < 0 { return; }
    let before = w.kept[slot].before;
    let after = w.kept[slot].after;
    if before >= 0 { w.kept[before].after = after; } else { w.regions[region].first = after; }
    if after >= 0 { w.kept[after].before = before; }
    w.regions[region].count -= 1;
    w.kept[slot].region = -1;
}
// An edit leaves the memory without a mark: its place in `kept` is free for another one.
fn forget_edit(w: World&, slot: i64) {
    if w.kept[slot].here { take_entries_out(w, slot); }
    drop_entries(w, slot);
    drop_own(w, slot);
    count_sum(w, w.kept[slot].region, 0 - w.kept[slot].sum);
    unlist(w, slot);
    unname(w, w.kept[slot].id);
    w.kept[slot] = Kept { .. };
    w.spare.push(slot);
}
fn empty_region(w: World&, region: i64) {      // as if nobody had ever been there
    while w.regions[region].first >= 0 { forget_edit(w, w.regions[region].first); }
    count_sum(w, region, 0 - w.regions[region].sum);                   // what the table said about one that was away
    if w.regions[region].away { w.regions[region].away = false; w.away -= 1; }
}
fn forget_edits(w: World&) {                   // everything of the world that was open
    w.mem.clear();  w.stamps.clear();  w.holes.clear();  w.free = [0; 32];  w.land_at = 0;  w.land_words = 0;
    w.kept.clear();  w.spare.clear();  w.ids.clear();  w.cells = [0; 64];  w.in_grid = [0; 64];  w.touched.clear();  w.top = 0;
    w.regions.clear();  w.region_at.clear();  w.sum = 0;  w.away = 0;  w.orders = 0;  w.copied = 0;  w.previews.clear();  w.pieces.clear();  w.own.clear();  w.own_spare = 0;  w.bodies.clear();  w.marks.clear();
}

// ── The table, and the number of the world ──────────────────────────────────────────────

fn all_regions(w: const World&, out: RegionState[>..]&) {
    let i = region_known(w, core::RegionKey { level: REST, .. });
    out.push(RegionState { key: core::RegionKey { level: REST, .. }, hash: mixed(if i < 0 { 0 } else { w.regions[i].sum }, w.orders as! u64 | (w.copied as u64 << 32)) });
    for &r in w.regions { if r.key.level != REST && (r.count > 0 || r.away) { out.push(RegionState { key: r.key, hash: r.sum }); } }
}
fn world_number(w: const World&) -> u64 { return w.sum + mixed(mixed(mixed(3, w.seed), w.style), w.orders as! u64 | (w.copied as u64 << 32)); }
fn all_wanted(w: const World&, out: core::RegionKey[>..]&) {
    if w.away == 0 { return; }
    for &r in w.regions { if r.away { out.push(r.key); } }
}

// ── Writing ─────────────────────────────────────────────────────────────────────────────

fn put_n(out: u8[>..]&, v: u64) {
    var x = v;
    while x > 127 { out.push((x & 127) as! u8 | 128); x = x >> 7; }
    out.push(x as! u8);
}
fn put_i(out: u8[>..]&, v: i64) { put_n(out, (v as! u64 << 1) ^ (v >> 63) as! u64); }
fn put_key(out: u8[>..]&, k: core::RegionKey) { put_i(out, k.x);  put_i(out, k.y);  put_i(out, k.z);  binary::write_i8(out, k.level); }

fn write_regions(w: const World&, only: const core::RegionKey[:], out: u8[>..]&) {
    if only.len > 0 { for k in only { write_region(w, k, out); }  return; }
    write_region(w, core::RegionKey { level: REST, .. }, out);
    for &r in w.regions { if r.key.level != REST && r.count > 0 && !r.away { write_region(w, r.key, out); } }
}
fn write_region(w: const World&, k: core::RegionKey, out: u8[>..]&) {
    out.push(if k.level == REST { WITH_PIECES } else { FORMAT });
    put_key(out, k);
    let from = out.len;
    binary::write_u32le(out, 0);               // the length, as soon as it is known
    if k.level == REST {
        put_n(out, w.orders as! u64);
        var all: RegionState[>..] = [];
        all_regions(w, all);
        put_n(out, (all.len - 1) as! u64);
        for i in 1..all.len { put_key(out, all[i].key);  binary::write_u64le(out, all[i].hash); }
        put_n(out, w.copied);
        write_pieces(w, out);
    }
    var slots: i64[>..] = [];
    let i = region_known(w, k);
    if i >= 0 && !w.regions[i].away {
        var s = w.regions[i].first;
        while s >= 0 { slots.push(s); s = w.kept[s].after; }
        sort(slots) { a, b => w.kept[a].order < w.kept[b].order };
    }
    put_n(out, slots.len as! u64);
    let corner = corner_of(k);
    var id: i64 = 0;
    var order: i64 = 0;
    for s in slots {
        let x .= w.kept[s];
        put_i(out, x.id.id - id);
        put_n(out, (x.order - order) as! u64);
        id = x.id.id;
        order = x.order;
        if x.here { write_edit(w, s, x.edit, corner, out); } else { out.push(GONE << 3); }
    }
    let size = (out.len - from - 4) as! u32;
    for b in 0..4 { out[from + b] = (size >> (b * 8)) as! u8; }
}
fn write_pieces(w: const World&, out: u8[>..]&) {
    var which: i64[>..] = [];
    for i in 0..w.pieces.len { if w.pieces[i].there { which.push(i); } }
    sort(which) { a, b => w.pieces[a].id < w.pieces[b].id };
    put_n(out, which.len as! u64);
    var id: u32 = 0;
    for i in which {
        let l .= w.pieces[i];
        put_n(out, l.id - id);
        id = l.id;
        put_i(out, l.p.at.cell.x);  put_i(out, l.p.at.cell.y);  put_i(out, l.p.at.cell.z);
        for v in l.p.at.sub { binary::write_i16le(out, v); }
        for v in l.p.turn.q { binary::write_i16le(out, v); }
        put_i(out, l.p.scale);
        out.push((if l.p.loose { 1 } else { 0 }) | (if moves(l) { 2 } else { 0 }));
        out.push(l.p.by.slot);
        if moves(l) { for v in l.go { put_i(out, v); }  for v in l.spin { put_i(out, v); }  put_i(out, l.calm); }
    }
}
fn corner_of(k: core::RegionKey) -> i64[3] {   // in cells of level 0
    if k.level == REST { return [0; 3]; }
    let n = 8 + k.level as i64;
    return if n >= 0 { [(k.x as! u64 << n) as! i64, (k.y as! u64 << n) as! i64, (k.z as! u64 << n) as! i64] } else { [k.x >> -n, k.y >> -n, k.z >> -n] };
}
let NO_TURN: i16[4] = [0, 0, 0, 16384];
fn write_edit(w: const World&, slot: i64, e: const Edit&, corner: i64[3], out: u8[>..]&) {               // slot: whose points, if it is a stroke
    let x .= w.kept[slot];
    out.push(op_number(e.op) | (shape_number(e.shape) << 3));
    let turned = e.turn.q != NO_TURN;
    out.push((if turned { 1 } else { 0 }) | (if e.blend != 0 { 2 } else { 0 }) | (if e.strength != 65536 { 4 } else { 0 }) | (if e.recipe != 0 { 8 } else { 0 }) | (if e.on.id != 0 { 16 } else { 0 }) | (if e.by.slot != 0 { 32 } else { 0 }));
    binary::write_i8(out, e.level);
    put_i(out, e.at.cell.x - corner[0]);  put_i(out, e.at.cell.y - corner[1]);  put_i(out, e.at.cell.z - corner[2]);
    for v in e.at.sub { binary::write_i16le(out, v); }
    match e.shape {
        Ball s => { put_i(out, s.r); },
        Block s => { for v in s.half { put_i(out, v); }  put_i(out, s.r); },
        Tube s => { put_i(out, s.r);  put_i(out, s.half_len); },
        Ring s => { put_i(out, s.r);  put_i(out, s.t); },
        Stroke => {},
    }
    if turned { for v in e.turn.q { binary::write_i16le(out, v); } }
    if e.blend != 0 { put_i(out, e.blend); }
    if e.strength != 65536 { put_i(out, e.strength); }
    if e.recipe != 0 { put_n(out, e.recipe); }
    if e.on.id != 0 { put_n(out, e.on.id); }
    if e.by.slot != 0 { out.push(e.by.slot); }
    if is_stroke(e) {
        put_n(out, x.points as! u64);
        var points: StrokePoint[>..] = [];
        stroke(w, x.id, points);
        for &p in points { for v in p.step { binary::write_i16le(out, v); }  binary::write_u16le(out, p.r); }
    }
}

// ── Reading: first everything is looked at, then everything is put in ───────────────────

fn get_n(r: binary::Reader&, ok: bool&) -> u64 {               // ok becomes false when something is wrong, and stays so
    var v: u64 = 0;
    var shift: i64 = 0;
    while ok {
        let b, there = binary::read_u8(r);
        if !there || shift > 63 { ok = false; return 0; }
        v = v | ((b & 127) as u64 << shift);
        if b < 128 { return v; }
        shift += 7;
    }
    return 0;
}
fn get_i(r: binary::Reader&, ok: bool&) -> i64 { let v = get_n(r, ok); return (v >> 1) as! i64 ^ -((v & 1) as! i64); }
fn get_i32(r: binary::Reader&, ok: bool&) -> i32 {
    let v = get_i(r, ok);
    if v < -2147483648 || v > 2147483647 { ok = false; return 0; }
    return v as! i32;
}
fn get_u32(r: binary::Reader&, ok: bool&) -> u32 {
    let v = get_n(r, ok);
    if v > 4294967295 { ok = false; return 0; }
    return v as! u32;
}
fn get_i16(r: binary::Reader&, ok: bool&) -> i16 { let v, there = binary::read_i16le(r); if !there { ok = false; } return v; }
fn get_u8(r: binary::Reader&, ok: bool&) -> u8 { let v, there = binary::read_u8(r); if !there { ok = false; } return v; }
fn get_key(r: binary::Reader&, ok: bool&) -> core::RegionKey {
    let x = get_i(r, ok);  let y = get_i(r, ok);  let z = get_i(r, ok);
    let level = get_u8(r, ok) as! i8;
    if level != REST && (level < FROM_LEVEL || level > TO_LEVEL) || level == REST && (x != 0 || y != 0 || z != 0) { ok = false; }
    return core::RegionKey { x: x, y: y, z: z, level: level };
}

struct Coming { id: u32 = 0, order: u32 = 0, here: bool = false, edit: Edit = Edit { .. }, first: i64 = 0, count: i64 = 0 }           // first, count: points
struct Arrival { key: core::RegionKey = core::RegionKey { .. }, orders: i64 = 0, regions: i64 = 0, table: i64 = 0, lies: i64 = 0, lying: i64 = 0, copied: u32 = 0, first: i64 = 0, count: i64 = 0 }
// lies, lying: its pieces, from where and how many
root struct Parcel { pieces: Lying[>..] = [], arrivals: Arrival[>..] = [], table: RegionState[>..] = [], edits: Coming[>..] = [], points: StrokePoint[>..] = [] }

fn read_regions(w: World&, from: const u8[:]) -> bool {
    var p = Parcel { .. };
    var r = binary::reader(from);
    while r.pos < from.len { if !look_at(r, p) { return false; } }
    for &a in p.arrivals { put_region(w, a, p); }
    return true;
}
fn look_at(r: binary::Reader&, p: Parcel&) -> bool {           // the next region
    var ok = true;
    let format = get_u8(r, ok);
    if format != FORMAT && format != WITH_PIECES { return false; }
    var a = Arrival { key: get_key(r, ok), first: p.edits.len, table: p.table.len, lies: p.pieces.len, .. };
    let size, there = binary::read_u32le(r);
    let end = r.pos + size;
    if !ok || !there || end > r.data.len { return false; }
    if a.key.level == REST {
        a.orders = get_u32(r, ok);
        let n = get_n(r, ok);
        var i: u64 = 0;
        while ok && i < n {
            let k = get_key(r, ok);
            let h, whole = binary::read_u64le(r);
            if !whole || k.level == REST { return false; }
            p.table.push(RegionState { key: k, hash: h });
            i += 1;
        }
        a.regions = p.table.len - a.table;
        if ok && format == WITH_PIECES { a.copied = get_u32(r, ok);  if !ok || !look_at_pieces(r, p) { return false; } }
        a.lying = p.pieces.len - a.lies;
    }
    let n = get_n(r, ok);
    let corner = corner_of(a.key);
    var id: i64 = 0;
    var order: i64 = 0;
    var i: u64 = 0;
    while ok && i < n {
        var c = Coming { .. };
        id = wrapping(id, get_i(r, ok));
        let more = get_u32(r, ok);
        order += more;
        if !ok || id < 0 || id > 4294967295 || more == 0 || order > 4294967295 { return false; }
        c.id = id as! u32;
        c.order = order as! u32;
        if !look_at_edit(r, corner, c, p) { return false; }
        c.here = c.here && home(c.edit) == a.key;                      // else it comes back as removed
        p.edits.push(c);
        i += 1;
    }
    a.count = p.edits.len - a.first;
    p.arrivals.push(a);
    return ok && r.pos == end;
}
fn look_at_pieces(r: binary::Reader&, p: Parcel&) -> bool {
    var ok = true;
    let n = get_n(r, ok);
    var id: i64 = 0;
    var i: u64 = 0;
    while ok && i < n {
        let more = get_u32(r, ok);
        id += more;
        if more == 0 || id > 4294967295 { return false; }
        var l = Lying { id: id as! u32, there: true, .. };
        let x = get_i(r, ok);  let y = get_i(r, ok);  let z = get_i(r, ok);
        for v in [x, y, z] { if v < -FAR_OUT || v > FAR_OUT { return false; } }
        l.p.at.cell = core::CellPos { x: x, y: y, z: z };
        for k in 0..3 { l.p.at.sub[k] = get_i16(r, ok);  if l.p.at.sub[k] < 0 { return false; } }
        for k in 0..4 { l.p.turn.q[k] = get_i16(r, ok); }
        l.p.scale = get_i32(r, ok);
        let loose = get_u8(r, ok);
        if loose > 3 { return false; }
        l.p.loose = loose & 1 != 0;
        l.p.by.slot = get_u8(r, ok);
        if loose & 2 != 0 { for k in 0..3 { l.go[k] = get_i32(r, ok); }  for k in 0..3 { l.spin[k] = get_i32(r, ok); }  l.calm = get_i32(r, ok); }
        if ok { p.pieces.push(l); }
        i += 1;
    }
    return ok;
}
fn look_at_edit(r: binary::Reader&, corner: i64[3], c: Coming&, p: Parcel&) -> bool {
    var ok = true;
    let what = get_u8(r, ok);
    if what == GONE << 3 { return ok; }
    var e = Edit { .. };
    e.op = match what & 7 { 0 => EditOp.Add, 1 => EditOp.Remove, 2 => EditOp.Paint, 3 => EditOp.Smooth, 4 => EditOp.Sharpen, 5 => EditOp.Flatten, 6 => EditOp.Grab, _ => { ok = false; EditOp.Add } };
    let more = get_u8(r, ok);
    e.level = get_u8(r, ok) as! i8;
    e.at.cell.x = wrapping(corner[0], get_i(r, ok));
    e.at.cell.y = wrapping(corner[1], get_i(r, ok));
    e.at.cell.z = wrapping(corner[2], get_i(r, ok));
    for k in 0..3 { e.at.sub[k] = get_i16(r, ok); }
    match what >> 3 {
        0 => { let a = get_i32(r, ok);  e.shape = EditShape.Ball { r: a }; },
        1 => {
            let a = get_i32(r, ok);  let b = get_i32(r, ok);  let d = get_i32(r, ok);  let round = get_i32(r, ok);
            e.shape = EditShape.Block { half: [a, b, d], r: round };
        },
        2 => { let a = get_i32(r, ok);  let b = get_i32(r, ok);  e.shape = EditShape.Tube { r: a, half_len: b }; },
        3 => { let a = get_i32(r, ok);  let b = get_i32(r, ok);  e.shape = EditShape.Ring { r: a, t: b }; },
        4 => { e.shape = EditShape.Stroke { first: 0, count: 0 }; },
        _ => { return false; },
    }
    if more & 1 != 0 { for k in 0..4 { e.turn.q[k] = get_i16(r, ok); } }
    if more & 2 != 0 { e.blend = get_i32(r, ok); }
    if more & 4 != 0 { e.strength = get_i32(r, ok); }
    if more & 8 != 0 { e.recipe = get_u32(r, ok); }
    if more & 16 != 0 { e.on.id = get_u32(r, ok); }
    if more & 32 != 0 { e.by.slot = get_u8(r, ok); }
    if !ok || more > 63 { return false; }
    c.first = p.points.len;
    if is_stroke(e) {
        let n = get_n(r, ok);
        if !ok || n > ((r.data.len - r.pos) / 8) as! u64 { return false; }
        for i in 0..n as! i64 {
            var q = StrokePoint { .. };
            for k in 0..3 { q.step[k] = get_i16(r, ok); }
            q.r = get_i16(r, ok) as! u16;
            p.points.push(q);
        }
        c.count = n as! i64;
    }
    c.edit = e;
    c.here = ok && possible(e);
    return ok;
}
fn possible(e: const Edit&) -> bool {          // every size and every turn is fine, but not every place
    if e.level < FROM_LEVEL || e.level > TO_LEVEL { return false; }
    for v in [e.at.cell.x, e.at.cell.y, e.at.cell.z] { if v < -FAR_OUT || v > FAR_OUT { return false; } }
    return e.at.sub[0] >= 0 && e.at.sub[1] >= 0 && e.at.sub[2] >= 0;
}
fn put_region(w: World&, a: const Arrival&, p: const Parcel&) {
    let region = region_of(w, a.key);
    empty_region(w, region);
    if a.key.level == REST {
        // The pieces first: the edits on them ask where they lie. All edits on pieces are gone from the memory by now.
        for &l in w.pieces { l.there = false;  l.body = 0; }
        for i in a.lies..a.lies + a.lying { lay_piece(w, core::PieceId { id: p.pieces[i].id }, p.pieces[i].p);  restless(w, lying(w, core::PieceId { id: p.pieces[i].id }), p.pieces[i]); }
        // The table says what there is. What is in memory already and is the same stays there.
        w.orders = a.orders;
        w.copied = a.copied;
        var named: bool[>..] = [];
        named.resize(w.regions.len, false);
        for i in a.table..a.table + a.regions {
            let k = region_of(w, p.table[i].key);
            if k >= named.len { named.resize(k + 1, false); }
            named[k] = true;
            if w.regions[k].count > 0 && !w.regions[k].away && w.regions[k].sum == p.table[i].hash { continue; }
            empty_region(w, k);
            count_sum(w, k, p.table[i].hash);
            w.regions[k].away = true;
            w.away += 1;
        }
        for k in 0..named.len { if !named[k] && w.regions[k].key.level != REST { empty_region(w, k); } }
        for &k in w.kept { if k.order > w.orders && !k.shown { w.orders = k.order; } }
    }
    for i in a.first..a.first + a.count {
        let c .= p.edits[i];
        let id = core::EditId { id: c.id };
        let old = slot_of(w, id);
        if old >= 0 { forget_edit(w, old); }
        let slot = new_slot(w, id, c.order);
        if c.order > w.orders { w.orders = c.order; }
        arrive(w, slot, region, c, p.points);
    }
}
fn arrive(w: World&, slot: i64, region: i64, c: const Coming&, points: const StrokePoint[:]) {         // an edit from bytes takes its place
    if c.here {
        w.kept[slot].edit = c.edit;
        belong(w, slot, c.edit.on);
        if is_stroke(c.edit) { fresh_stroke(w, slot, points[c.first..c.first + c.count]); } else { fresh_shape(w, slot); }
        put_entries_in(w, slot);
    }
    enlist(w, slot, region);
    note(w, slot);
}
