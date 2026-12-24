// src/world/index.goose (WS3): all edits, and how the few near a place are found among millions.
// A set of grids, each with cells twice as large as the one before. An entry lies in the grid whose cells are at least as large as
// its box, so in at most 8 cells. A cell also knows for each of its 8 parts the coarsest level at which something in there still
// counts, so a question goes down only where it finds something, and never into dust. Empty cells vanish. Everything lies in the
// shared memory. The search is the same as in shaders/world/edits.glsl.
// Plan: docs/plans/ws3-exact-edits-terrain-regions.md §5.
import core;
import .memory;
import .number;
import .pages;
import .piece;
import .region;
import .shape;
namespace world;

let GRIDS_FROM: i32 = -20;                     // grid g has cells of 2^g cells of level 0; 64 grids: -20 to 43
let SEGMENTS: i64 = 64;                        // the table of cells is in 64 parts that grow one by one: no edit ever waits for all of it
let AT_GRIDS: i64 = 9;                         // head: which grids hold something, 64 bits
let AT_PIECES: i64 = 11;                       // head: how many pieces there are
let AT_SEGMENTS: i64 = 32;                     // head: for every segment its place, then for every segment its size
let PLACE: i64 = 4;                            // words of a cell: two names; its entries: 0 none, one entry | ONLY, or where their list
                                               // lies; for each of its 8 parts 4 bits: 0 nothing smaller, else grid + 1 - the coarsest level that counts
let ONLY: u32 = 2147483648;
let SHOWN: u32 = 4294967232;                   // from this place in the order on: previews (preview.goose), on top of everything
let GOES_ON: i64 = 1048576;                    // a preview that goes on where a real stroke ends: its parts have numbers from here on, behind those of the real one
let LIST: i64 = 8;                             // smallest list: how many | power of two of its size << 27, then the entries by their order:
                                               // place of the entry | which of the cells of its box this one is

struct Kept {                                  // an edit; of a removed one the name and the order, so that it can come back to its old place
    edit: Edit = Edit { .. }, id: core::EditId = core::EditId { .. },
    order: u32 = 0,                            // 0: nothing is kept here
    first: i64 = 0, last: i64 = 0,             // its entries: a list from E_NEXT to E_NEXT
    points: i64 = 0, end: i64[3] = [0; 3],     // of a stroke; where the last one lies, 1/1024 cell from the place of the edit
    widest: i64 = 0,                           // largest radius of the stroke as it was drawn, 1/64 cell
    here: bool = false,
    region: i32 = -1, before: i32 = -1, after: i32 = -1,       // region.goose: where it belongs, and its neighbours in the list of that region
    sum: u64 = 0, dots: u64 = 0,               // the number of all its values; dots: the part of the points
    group: u32 = 0, seen: bool = true,         // which piece it belongs to, 0: the ground; not seen: there is no such piece (docs/plans/ws3-pieces.md)
    own_first: i64 = 0, own_last: i64 = 0, own_end: i64[3] = [0; 3],            // of a stroke on a piece: its points as they were drawn (piece.goose)
    shown: bool = false,                       // only for the picture (preview.goose): it has no name and belongs to no region
}

// ── Which edit has this number ──────────────────────────────────────────────────────────

fn slot_of(w: const World&, id: core::EditId) -> i64 {         // -1: never seen
    if w.ids.len == 0 { return -1; }
    var i = (core::calm(id.id)) & (w.ids.len - 1);
    while w.ids[i] != 0 {
        if (w.ids[i] >> 32) as u32 == id.id { return (w.ids[i] & 4294967295) as i64 - 1; }
        i = (i + 1) & (w.ids.len - 1);
    }
    return -1;
}
fn name_slot(w: World&, id: core::EditId, slot: i64) {
    if (w.kept.len + 1) * 2 > w.ids.len {
        let size = if w.ids.len == 0 { 1024 } else { w.ids.len * 2 };
        w.ids.clear();
        w.ids.resize(size, 0);
        for k in 0..w.kept.len { if k != slot && w.kept[k].order != 0 && !w.kept[k].shown { enter(w, w.kept[k].id, k); } }
    }
    enter(w, id, slot);
}
fn enter(w: World&, id: core::EditId, slot: i64) {
    var i = (core::calm(id.id)) & (w.ids.len - 1);
    while w.ids[i] != 0 { i = (i + 1) & (w.ids.len - 1); }
    w.ids[i] = (id.id as u64 << 32) | (slot + 1) as u64;
}
fn unname(w: World&, id: core::EditId) {       // the ones after it move up, so that every one can still be found
    let mask = w.ids.len - 1;
    var hole = (core::calm(id.id)) & mask;
    while (w.ids[hole] >> 32) as u32 != id.id || w.ids[hole] == 0 { hole = (hole + 1) & mask; }
    var i = hole;
    while true {
        i = (i + 1) & mask;
        if w.ids[i] == 0 { break; }
        let first = (core::calm((w.ids[i] >> 32) as u32)) & mask;
        if ((i - first) & mask) < ((i - hole) & mask) { continue; }
        w.ids[hole] = w.ids[i];
        hole = i;
    }
    w.ids[hole] = 0;
}

// ── Cells ───────────────────────────────────────────────────────────────────────────────

// Two names of a cell. Two cells of a grid that are less than 2.4 million cells apart never share both (tried out: the shortest
// step that changes neither is that long); for all others it would be a chance of 1 in 2^64.
fn names(g: i32, x: i64, y: i64, z: i64) -> u32, u32 {
    let a = (x as! u32) * 0x3fa79ee1 + (y as! u32) * 0x5ccf7279 + (z as! u32) * 0xe4636ccf + ((x >> 32) as! u32) * 0x9e3779b1 + ((y >> 32) as! u32) * 0x85ebca77 + ((z >> 32) as! u32) * 0xc2b2ae3d + (g as! u32) * 0x27d4eb2f;
    let b = (x as! u32) * 0x8d43d05d + (y as! u32) * 0x35961c51 + (z as! u32) * 0x442205aa + ((x >> 32) as! u32) * 0x165667b1 + ((y >> 32) as! u32) * 0xd3a2646d + ((z >> 32) as! u32) * 0xfd7046c5 + (g as! u32) * 0xb55a4f09;
    return core::calm(a), core::calm(b) | 1;   // the second one is never 0: that means a free place
}
fn grid_cell(s: const Spot&, k: i64, g: i32) -> i64 {
    return if g >= 0 { s.cell[k] >> g } else { wrapping((s.cell[k] as! u64 << -g) as! i64, s.sub[k] >> (15 + g)) };
}
fn cell_at(w: const World&, g: i32, x: i64, y: i64, z: i64) -> i64 {   // its place in the memory; 0: there is nothing
    let a, b = names(g, x, y, z);
    let segment = (a >> 26) as i64;
    let size = w.mem[AT_SEGMENTS + SEGMENTS + segment] as i64;
    if size == 0 { return 0; }
    let base = w.mem[AT_SEGMENTS + segment] as i64;
    var i = (a) & (size - 1);
    while true {
        let at = base + i * PLACE;
        let name = w.mem[at];
        if name == 0 { return 0; }
        if name == b && w.mem[at + 1] == a { return at; }
        i = (i + 1) & (size - 1);
    }
    return 0;
}
fn make_cell(w: World&, g: i32, x: i64, y: i64, z: i64) -> i64 {
    let found = cell_at(w, g, x, y, z);
    if found != 0 { return found; }
    let a, b = names(g, x, y, z);
    let segment = (a >> 26) as i64;
    let size = w.mem[AT_SEGMENTS + SEGMENTS + segment] as i64;
    if (w.cells[segment] + 1) * 10 > size * 7 { set_size(w, segment, if size == 0 { 16 } else { size * 2 }); }          // at most 70 % full: then a cell is found after two looks
    let base = w.mem[AT_SEGMENTS + segment] as i64;
    let mask = w.mem[AT_SEGMENTS + SEGMENTS + segment] as i64 - 1;
    var i = (a) & mask;
    while w.mem[base + i * PLACE] != 0 { i = (i + 1) & mask; }
    let at = base + i * PLACE;
    put(w, at, b);
    put(w, at + 1, a);
    put(w, at + 2, 0 as u32);
    put(w, at + 3, 0 as u32);
    w.cells[segment] += 1;
    return at;
}
fn set_size(w: World&, segment: i64, more: i64) {              // a part of the table gets more places, or fewer
    let base = w.mem[AT_SEGMENTS + segment] as i64;
    let size = w.mem[AT_SEGMENTS + SEGMENTS + segment] as i64;
    let to = room(w, more * PLACE);
    for i in 0..more * PLACE { put(w, to + i, 0 as u32); }
    for i in 0..size {
        let old = base + i * PLACE;
        if w.mem[old] == 0 { continue; }
        var k = (w.mem[old + 1]) & (more - 1);
        while w.mem[to + k * PLACE] != 0 { k = (k + 1) & (more - 1); }
        for j in 0..PLACE { put(w, to + k * PLACE + j, w.mem[old + j]); }
    }
    put(w, AT_SEGMENTS + segment, to as u32);
    put(w, AT_SEGMENTS + SEGMENTS + segment, more as u32);
    if size > 0 { leave(w, base, size * PLACE); }
}
fn drop_cell(w: World&, at: i64) {             // the ones after it move up, so that every cell can still be found
    let segment = (w.mem[at + 1] >> 26) as i64;
    let base = w.mem[AT_SEGMENTS + segment] as i64;
    let size = w.mem[AT_SEGMENTS + SEGMENTS + segment] as i64;
    let mask = size - 1;
    var hole = (at - base) / PLACE;
    var i = hole;
    while true {
        i = (i + 1) & mask;
        let from = base + i * PLACE;
        if w.mem[from] == 0 { break; }
        let home = (w.mem[from + 1]) & mask;
        if ((i - home) & mask) < ((i - hole) & mask) { continue; }     // it would lie before its first place
        for j in 0..PLACE { put(w, base + hole * PLACE + j, w.mem[from + j]); }
        hole = i;
    }
    put(w, base + hole * PLACE, 0 as u32);
    w.cells[segment] -= 1;
    if size > 16 && w.cells[segment] * 6 < size { set_size(w, segment, size / 2); }
}

// The cells that the box of an entry touches: its grid, the first one, and how many more in every direction (0 or 1).
struct Reach { g: i32 = 0, lo: i64[3] = [0; 3], more: i64[3] = [0; 3], from: Spot = Spot { .. }, to: Spot = Spot { .. } }          // from, to: the box itself
fn reach_of(w: const World&, e: i64) -> Reach {
    let level = ((w.mem[e + E_WHAT] >> 16) & 255) as i32 - 64;
    var s = Spot { .. };
    var by: i64[3] = [0; 3];
    var widest: i64 = 1;
    for k in 0..3 {
        s.cell[k] = cell_of_entry(w, e, k);
        s.sub[k] = word_i(w, e + E_SUB + k) & 32767;
        let half = word_i(w, e + E_HALF + k) as i64;
        by[k] = if level >= 0 { half << level } else { (half >> -level) + 1 };         // 1/32768 cell
        if by[k] * 2 > widest { widest = by[k] * 2; }
    }
    var r = Reach { g: GRIDS_FROM, .. };
    while r.g < 43 && (1 << (r.g + 15 - GRIDS_FROM)) < (widest << -GRIDS_FROM) { r.g += 1; }
    r.from = moved(s, [-by[0], -by[1], -by[2]]);
    r.to = moved(s, by);
    for k in 0..3 { r.lo[k] = grid_cell(r.from, k, r.g); r.more[k] = wrapping(grid_cell(r.to, k, r.g), -r.lo[k]); }
    return r;
}

fn coarsest_of(w: const World&, e: i64) -> i32 { return (w.mem[e + E_WHAT] >> 24) as i32 - 64; }
fn code_of(g: i32, coarsest: i32) -> u32 {     // for a part of a cell of grid g; everything in it is smaller, so coarsest <= g
    let c = g + 1 - coarsest;
    return if c < 1 { 1 } else if c > 15 { 15 } else { c as u32 };
}
fn bring_in(w: World&, e: i64) {               // an entry into the lists of its cells
    let r = reach_of(w, e);
    count_in(w, r.g, 1);
    let coarsest = coarsest_of(w, e);
    touched(w, r.from, r.to, coarsest);
    for n in 0..8 {
        let dx = n & 1;  let dy = (n >> 1) & 1;  let dz = n >> 2;
        if dx > r.more[0] || dy > r.more[1] || dz > r.more[2] { continue; }
        var x = wrapping(r.lo[0], dx);  var y = wrapping(r.lo[1], dy);  var z = wrapping(r.lo[2], dz);
        list_in(w, make_cell(w, r.g, x, y, z), (e | n) as u32);
        // Every larger cell around it learns what lies in this part of it.
        var g = r.g;
        while g < 43 {
            let part = ((x & 1) | ((y & 1) << 1) | ((z & 1) << 2)) * 4;
            g += 1;
            x = x >> 1;  y = y >> 1;  z = z >> 1;
            let up = make_cell(w, g, x, y, z);
            let code = code_of(g, coarsest);
            let known = (w.mem[up + 3] >> part) & 15;
            if known != 0 && known <= code { break; }
            put(w, up + 3, (w.mem[up + 3] & ~(15 as u32 << part)) | (code << part));
        }
    }
}
fn take_out(w: World&, e: i64) {
    let r = reach_of(w, e);
    count_in(w, r.g, -1);
    touched(w, r.from, r.to, coarsest_of(w, e));
    for n in 0..8 {
        let dx = n & 1;  let dy = (n >> 1) & 1;  let dz = n >> 2;
        if dx > r.more[0] || dy > r.more[1] || dz > r.more[2] { continue; }
        var x = wrapping(r.lo[0], dx);  var y = wrapping(r.lo[1], dy);  var z = wrapping(r.lo[2], dz);
        list_out(w, cell_at(w, r.g, x, y, z), (e | n) as u32);
        // The larger cells forget it too. Cells in which nothing is left vanish.
        var g = r.g;
        while true {
            let cell = cell_at(w, g, x, y, z);
            let best = best_in(w, cell, g);
            if best == NOTHING { drop_cell(w, cell); }
            if g == 43 { break; }
            let part = ((x & 1) | ((y & 1) << 1) | ((z & 1) << 2)) * 4;
            g += 1;
            x = x >> 1;  y = y >> 1;  z = z >> 1;
            let up = cell_at(w, g, x, y, z);
            let code = if best == NOTHING { 0 } else { code_of(g, best) };
            if (w.mem[up + 3] >> part) & 15 == code { break; }
            put(w, up + 3, (w.mem[up + 3] & ~(15 as u32 << part)) | (code << part));
        }
    }
}
let NOTHING: i32 = -1000;
fn best_in(w: const World&, cell: i64, g: i32) -> i32 {        // the coarsest level at which something in a cell counts
    var best = NOTHING;
    let what = w.mem[cell + 2];
    if what & ONLY != 0 { best = coarsest_of(w, (what & 2147483640)); }
    else if what != 0 {
        for i in 1..(w.mem[what] & 134217727) as i64 + 1 {
            let c = coarsest_of(w, (w.mem[what + i] & 4294967288));
            if c > best { best = c; }
        }
    }
    for n in 0..8 {
        let code = (w.mem[cell + 3] >> (n * 4)) & 15;
        if code != 0 && g + 1 - code as i32 > best { best = g + 1 - code as i32; }
    }
    return best;
}
fn count_in(w: World&, g: i32, by: i64) {      // which grids hold something
    let i = g - GRIDS_FROM;
    w.in_grid[i] += by;
    let at = AT_GRIDS + i / 32;
    let bit = 1 as u32 << (i & 31);
    put(w, at, if w.in_grid[i] > 0 { w.mem[at] | bit } else { w.mem[at] & ~bit });
}
fn list_in(w: World&, cell: i64, v: u32) {     // by order; a new edit simply comes to the end
    let what = w.mem[cell + 2];
    if what == 0 { put(w, cell + 2, v | ONLY); return; }
    var list = what as i64;
    var count = 1;
    var power: i64 = 3;
    if what & ONLY != 0 {
        list = room(w, LIST);
        put(w, list + 1, what & 2147483647);
        put(w, cell + 2, list as u32);
    } else {
        count = (w.mem[list] & 134217727);
        power = (w.mem[list] >> 27);
        if count + 1 >= 1 << power {
            let to = room(w, 2 << power);
            for i in 1..count + 1 { put(w, to + i, w.mem[list + i]); }
            leave(w, list, 1 << power);
            power += 1;
            list = to;
            put(w, cell + 2, list as u32);
        }
    }
    let order = w.mem[(v & 4294967288) + E_ORDER];
    var i = count + 1;
    while i > 1 && w.mem[(w.mem[list + i - 1] & 4294967288) + E_ORDER] > order { put(w, list + i, w.mem[list + i - 1]); i -= 1; }
    put(w, list + i, v);
    put(w, list, (count + 1) as u32 | (power << 27) as u32);
}
fn list_out(w: World&, cell: i64, v: u32) {
    let what = w.mem[cell + 2];
    if what & ONLY != 0 { put(w, cell + 2, 0 as u32); return; }
    let list = what as i64;
    let count = (w.mem[list] & 134217727) as i64;
    let power = w.mem[list] >> 27;
    var i = 1;
    while w.mem[list + i] != v { i += 1; }
    while i < count { put(w, list + i, w.mem[list + i + 1]); i += 1; }
    if count == 2 { put(w, cell + 2, w.mem[list + 1] | ONLY); leave(w, list, 1 << power); return; }
    put(w, list, (count - 1) as u32 | (power << 27));
}

// ── Edits come, change and go ───────────────────────────────────────────────────────────

fn new_slot(w: World&, id: core::EditId, order: u32) -> i64 {
    var slot = w.kept.len;
    let kept = Kept { id: id, order: order, .. };
    if w.spare.len > 0 { slot = w.spare.pop(); w.kept[slot] = kept; } else { w.kept.push(kept); }
    name_slot(w, id, slot);
    return slot;
}
fn is_stroke(e: const Edit&) -> bool { return match e.shape { Stroke s => true, _ => false }; }

fn put_entries_in(w: World&, slot: i64) {
    var e = if w.kept[slot].seen { w.kept[slot].first } else { 0 };
    while e != 0 { bring_in(w, e); e = w.mem[e + E_NEXT]; }
    w.kept[slot].here = true;
}
fn take_entries_out(w: World&, slot: i64) {
    var e = if w.kept[slot].seen { w.kept[slot].first } else { 0 };
    while e != 0 { take_out(w, e); e = w.mem[e + E_NEXT]; }
    w.kept[slot].here = false;
}
fn drop_entries(w: World&, slot: i64) {
    var e = w.kept[slot].first;
    while e != 0 {
        let next = w.mem[e + E_NEXT] as i64;
        leave(w, e, if ((w.mem[e + E_WHAT] >> 8) & 255) as i32 == STROKE { 64 } else { 32 });
        e = next;
    }
    w.kept[slot].first = 0;
    w.kept[slot].last = 0;
}

fn add_edit(w: World&, id: core::EditId, e: const Edit&) {     // of a stroke only the head; its points follow one by one
    var slot = slot_of(w, id);
    if slot < 0 {
        if w.orders < SHOWN - 1 { w.orders += 1; }
        slot = new_slot(w, id, w.orders as u32);
    }
    if w.kept[slot].here { take_entries_out(w, slot); }
    belong(w, slot, e.on);
    w.kept[slot].edit = e;                     // one that was there before comes to its old place in the order
    begin_again(w, slot);
    put_entries_in(w, slot);
    note(w, slot);
}
fn begin_again(w: World&, slot: i64) {
    drop_entries(w, slot);
    drop_own(w, slot);
    w.kept[slot].points = 0;
    w.kept[slot].dots = 0;
    w.kept[slot].widest = 0;
    w.kept[slot].end = [0; 3];
    if !is_stroke(w.kept[slot].edit) { fresh_shape(w, slot); }
}
fn fresh_shape(w: World&, slot: i64) {
    let at = room(w, 32);
    let l = laid(w, slot);
    write_shape(w, at, l.edit, l.axes, w.kept[slot].order, slot);
    put(w, at + E_NEXT, 0 as u32);
    w.kept[slot].first = at;
    w.kept[slot].last = at;
}
fn set_edit(w: World&, id: core::EditId, e: const Edit&) {     // other values, the same place in the order; a stroke keeps its points
    let slot = slot_of(w, id);
    if slot < 0 || !w.kept[slot].here { return; }
    change(w, slot, e);
    note(w, slot);
}
fn change(w: World&, slot: i64, e: const Edit&) {
    take_entries_out(w, slot);
    let old = w.kept[slot].edit;
    let stays = is_stroke(e) && is_stroke(old);
    var points: StrokePoint[>..] = [];
    if stays && (old.on.id != 0 || e.on.id != 0) { points_of(w, slot, points);  drop_own(w, slot); }
    belong(w, slot, e.on);
    w.kept[slot].edit = e;
    if points.len > 0 { again(w, slot, points); } else if stays { rewrite_stroke(w, slot); } else { begin_again(w, slot); }
    put_entries_in(w, slot);
}
fn remove_edit(w: World&, id: core::EditId) {
    let slot = slot_of(w, id);
    if slot < 0 || !w.kept[slot].here { return; }
    take_entries_out(w, slot);
    w.kept[slot].edit = Edit { .. };
    drop_entries(w, slot);
    drop_own(w, slot);
    w.kept[slot].points = 0;
    w.kept[slot].dots = 0;
    note(w, slot);
}

fn point_at(w: const World&, e: i64, i: i64) -> StrokePoint {
    let a = w.mem[e + E_POINTS + i * 2];
    let b = w.mem[e + E_POINTS + i * 2 + 1];
    return StrokePoint { step: [a as! i16, (a >> 16) as! i16, b as! i16], r: (b >> 16) as u16 };
}
fn points_in(w: const World&, e: i64) -> i64 { return (w.mem[e + E_SIZE + 3] & 255); }
// Writes one piece again with new values; `from`: its first point.
fn rewrite_chunk(w: World&, slot: i64, e: i64, from: i64[3], number: i64) -> i64[3] {
    var points: StrokePoint[..16] = [];
    for i in 0..points_in(w, e) { points.push(point_at(w, e, i)); }
    let edit = w.kept[slot].edit;
    let next = w.mem[e + E_NEXT];
    let axes = axes_of(edit.turn);
    write_chunk(w, e, edit, axes, from, points, number, w.kept[slot].order, slot);
    put(w, e + E_NEXT, next);
    var end = from;
    for i in 1..points.len { for k in 0..3 { end[k] += points[i].step[k]; } }
    return end;
}
fn rewrite_stroke(w: World&, slot: i64) {
    var e = w.kept[slot].first;
    if e == 0 { return; }
    let p = point_at(w, e, 0);
    var from: i64[3] = [p.step[0], p.step[1], p.step[2]];
    var number = 0;
    while e != 0 { from = rewrite_chunk(w, slot, e, from, number); number += 1; e = w.mem[e + E_NEXT]; }
}
fn add_point(w: World&, id: core::EditId, p: const StrokePoint&) {
    let slot = slot_of(w, id);
    if slot < 0 || !w.kept[slot].here || !is_stroke(w.kept[slot].edit) { return; }
    let count = w.kept[slot].points;
    longer(w, slot, p);
    note_point(w, slot, count, p);
}
fn longer(w: World&, slot: i64, drawn: const StrokePoint&) {   // a stroke gets one more point
    let l = laid(w, slot);
    let edit .= l.edit;
    var p = drawn;
    if edit.on.id != 0 { keep_own(w, slot, drawn);  var own_end = w.kept[slot].own_end;  p = laid_point(l, own_end, w.kept[slot].end, drawn);  w.kept[slot].own_end = own_end; }
    let before = w.kept[slot].end;
    let end: i64[3] = [before[0] + p.step[0], before[1] + p.step[1], before[2] + p.step[2]];
    let count = w.kept[slot].points;
    let last = w.kept[slot].last;
    let on_ground = w.kept[slot].seen;
    if drawn.r > w.kept[slot].widest {
        w.kept[slot].widest = drawn.r;
        // Flatten works up to a distance that is the same for the whole stroke.
        let to = works_in(w, slot);
        var e = w.kept[slot].first;
        while e != 0 && w.mem[e + E_SUB + 2] >> 16 != to[2] { put(w, e + E_SUB + 2, (w.mem[e + E_SUB + 2] & 65535) | to[2] << 16);  e = w.mem[e + E_NEXT]; }       // the other number depends only on the piece
    }
    if count > 0 && points_in(w, last) < CHUNK {
        // One more point in the last piece: its box grows, so it may move to other cells.
        if on_ground { take_out(w, last); }
        var points: StrokePoint[..16] = [];
        for i in 0..points_in(w, last) { points.push(point_at(w, last, i)); }
        var from = before;
        for i in 1..points.len { for k in 0..3 { from[k] -= points[i].step[k]; } }
        points.push(p);
        let number = (w.mem[last + E_SIZE + 3] >> 8) as i64;
        write_chunk(w, last, edit, l.axes, from, points, number, w.kept[slot].order, slot);
        if on_ground { bring_in(w, last); }
    } else {
        // A new piece. It begins with the last point of the one before.
        let at = room(w, 64);
        var points: StrokePoint[..16] = [];
        var number = if w.kept[slot].shown && w.kept[slot].order < SHOWN { GOES_ON } else { 0 };
        var from = end;
        if count > 0 {
            var again = point_at(w, last, CHUNK - 1);
            again.step = [0; 3];
            points.push(again);
            number = (w.mem[last + E_SIZE + 3] >> 8) as i64 + 1;
            from = before;
        }
        points.push(p);
        write_chunk(w, at, edit, l.axes, from, points, number, w.kept[slot].order, slot);
        put(w, at + E_NEXT, 0 as u32);
        if last != 0 { put(w, last + E_NEXT, at as u32); } else { w.kept[slot].first = at; }
        w.kept[slot].last = at;
        if on_ground { bring_in(w, at); }
    }
    w.kept[slot].end = end;
    w.kept[slot].points = count + 1;
}
// All points of a stroke at once, as they come from a file: the same entries as if they had come one by one.
fn fresh_stroke(w: World&, slot: i64, all: const StrokePoint[:]) {
    let id = w.kept[slot].id;
    for i in 0..all.len { w.kept[slot].dots += number_of(id, i, all[i]); }
    again(w, slot, all);
}
fn again(w: World&, slot: i64, all: const StrokePoint[:]) {    // all: as they were drawn
    if w.kept[slot].edit.on.id != 0 { for &p in all { keep_own(w, slot, p); }  stroke_again(w, slot); } else { drop_entries(w, slot);  w.kept[slot].widest = widest_of(all);  chunks(w, slot, all); }
}
fn widest_of(all: const StrokePoint[:]) -> i64 { var r: i64 = 0;  for &p in all { if p.r > r { r = p.r; } }  return r; }
fn chunks(w: World&, slot: i64, all: const StrokePoint[:]) {   // all: as they lie in the world
    let l = laid(w, slot);
    var next = 0;
    var number = 0;
    var end: i64[3] = [0; 3];                  // where the last point lies
    while next < all.len {
        var points: StrokePoint[..16] = [];
        var from = end;
        if number > 0 { var again = all[next - 1]; again.step = [0; 3]; points.push(again); }
        else { for k in 0..3 { from[k] = all[0].step[k]; } }
        while points.len < CHUNK && next < all.len {
            points.push(all[next]);
            for k in 0..3 { end[k] += all[next].step[k]; }
            next += 1;
        }
        let at = room(w, 64);
        write_chunk(w, at, l.edit, l.axes, from, points, number, w.kept[slot].order, slot);
        put(w, at + E_NEXT, 0 as u32);
        let last = w.kept[slot].last;
        if last != 0 { put(w, last + E_NEXT, at as u32); } else { w.kept[slot].first = at; }
        w.kept[slot].last = at;
        number += 1;
    }
    w.kept[slot].end = end;
    w.kept[slot].points = all.len;
}

fn edit_of(w: const World&, id: core::EditId) -> Edit, bool {  // true: it is in the world
    let slot = slot_of(w, id);
    if slot < 0 || !w.kept[slot].here { return Edit { .. }, false; }
    var e = w.kept[slot].edit;
    if is_stroke(e) { e.shape = EditShape.Stroke { first: 0, count: w.kept[slot].points as u32 }; }
    return e, true;
}
fn stroke(w: const World&, id: core::EditId, out: StrokePoint[>..]&) -> bool {         // the points of a stroke
    let slot = slot_of(w, id);
    if slot < 0 || !w.kept[slot].here || !is_stroke(w.kept[slot].edit) { return false; }
    points_of(w, slot, out);
    return true;
}
fn points_of(w: const World&, slot: i64, out: StrokePoint[>..]&) {
    if w.kept[slot].own_first != 0 { own_points(w, slot, out);  return; }
    var e = w.kept[slot].first;
    var first = true;
    while e != 0 {
        for i in 0..points_in(w, e) { if i > 0 || first { out.push(point_at(w, e, i)); } }
        first = false;
        e = w.mem[e + E_NEXT];
    }
}

// ── The entries near a frame ────────────────────────────────────────────────────────────
// The same search as w_gather in shaders/world/edits.glsl. The order in which they are found does not matter: they are sorted.

struct Found { group: u32 = 0, order: u32 = 0, part: u32 = 0, at: i64 = 0, range: i32 = 0 }

// How far around a frame matter counts. Normally 4 cells. But a fillet of radius r asks for everything before it up to the
// distance r: so an entry with a lower order than one of these counts up to that range.
struct Needs { count: i64 = 0, order: u32[7] = [0; 7], range: i32[7] = [0; 7] }
fn needed(n: Needs&, order: u32, range: i32) {
    for j in 0..n.count { if n.order[j] >= order && n.range[j] >= range { return; } }
    var k = 0;
    for j in 0..n.count {
        if n.order[j] <= order && n.range[j] <= range { continue; }    // the new one says more
        n.order[k] = n.order[j];
        n.range[k] = n.range[j];
        k += 1;
    }
    var o = order;
    var r = range;
    if k == 7 {                                // no room: one that is enough for both
        k = 6;
        if n.order[6] > o { o = n.order[6]; }
        if n.range[6] > r { r = n.range[6]; }
    }
    n.order[k] = o;
    n.range[k] = r;
    n.count = k + 1;
}
fn range_for(n: const Needs&, order: u32) -> i32 {
    var r = REACH;
    for j in 0..n.count { if n.order[j] > order && n.range[j] > r { r = n.range[j]; } }
    return r;
}

var open: i64[4][>..] = [];                    // cells to look into: x, y, z, grid

fn gather(w: const World&, f: const Frame&, range: i32, needs: const Needs&, out: Found[>..]&) {
    if w.mem.len == 0 { return; }              // nothing was ever added
    let used = w.mem[AT_GRIDS] | (w.mem[AT_GRIDS + 1] as u64 << 32);
    if used == 0 { return; }
    let near = range as i64 << (f.level + 15);                         // 1/32768 cell
    let far = near + (8 as i64 << (f.level + 15));
    let lo = moved(f.at, [-near, -near, -near]);
    let hi = moved(f.at, [far, far, far]);
    // Grids with cells at least as large as the frame and its surroundings: at most 8 cells each.
    var top = f.level + bits_of(8 + 2 * range);
    if top > 43 { top = 43; }
    for g in top..44 { if (used >> (g - GRIDS_FROM)) & 1 != 0 { look_in(w, f, lo, hi, g, needs, out); } }
    // Smaller ones: only where a larger cell says that something counts.
    open.clear();
    for n in 0..8 { let c = part_cell(lo, top, n); if touches(c, lo, hi, top) { open.push(c); } }
    while open.len > 0 {
        let c = open.pop();
        let g = c[3] as i32;
        let cell = cell_at(w, g, c[0], c[1], c[2]);
        if cell == 0 { continue; }
        if g < top { take_from(w, f, cell, c, lo, needs, out); }
        let parts = parts_for(w.mem[cell + 3], g + 1 - f.detail);
        if parts == 0 { continue; }
        for n in 0..8 {
            if (parts >> (((n >> 1) << 3) + (n & 1) + 4)) & 1 == 0 { continue; }
            let d: i64[4] = [(c[0] as! u64 << 1) as! i64 + (n & 1), (c[1] as! u64 << 1) as! i64 + ((n >> 1) & 1), (c[2] as! u64 << 1) as! i64 + (n >> 2), g - 1];
            if touches(d, lo, hi, g - 1) { open.push(d); }
        }
    }
}
// Which of the 8 parts of a cell have a number from 1 to `most`: bit 4 of every byte for the even parts, bit 5 for the odd ones.
fn parts_for(parts: u32, most: i32) -> u32 {
    if most < 1 { return 0; }
    let m = (16 + (if most > 15 { 15 } else { most as u32 })) * 0x01010101;
    let x = parts & 0x0f0f0f0f;
    let y = (parts >> 4) & 0x0f0f0f0f;
    return ((m - x) & (x + 0x0f0f0f0f) & 0x10101010) | (((m - y) & (y + 0x0f0f0f0f) & 0x10101010) << 1);
}
fn part_cell(lo: const Spot&, g: i32, n: i64) -> i64[4] {              // one of the 8 cells from the lowest corner on
    return [wrapping(grid_cell(lo, 0, g), n & 1), wrapping(grid_cell(lo, 1, g), (n >> 1) & 1), wrapping(grid_cell(lo, 2, g), n >> 2), g];
}
fn touches(c: const i64[4]&, lo: const Spot&, hi: const Spot&, g: i32) -> bool {
    for k in 0..3 { if wrapping(c[k], -grid_cell(lo, k, g)) < 0 || wrapping(grid_cell(hi, k, g), -c[k]) < 0 { return false; } }
    return true;
}
fn look_in(w: const World&, f: const Frame&, lo: const Spot&, hi: const Spot&, g: i32, needs: const Needs&, out: Found[>..]&) {
    for n in 0..8 {
        let c = part_cell(lo, g, n);
        if !touches(c, lo, hi, g) { continue; }
        let cell = cell_at(w, g, c[0], c[1], c[2]);
        if cell != 0 { take_from(w, f, cell, c, lo, needs, out); }
    }
}
fn take_from(w: const World&, f: const Frame&, cell: i64, c: const i64[4]&, lo: const Spot&, needs: const Needs&, out: Found[>..]&) {
    let what = w.mem[cell + 2];
    if what == 0 { return; }
    let only = what & ONLY != 0;
    let g = c[3] as i32;
    let first = [c[0] == grid_cell(lo, 0, g), c[1] == grid_cell(lo, 1, g), c[2] == grid_cell(lo, 2, g)];
    var s = Seen { .. };
    for i in 1..(if only { 1 } else { (w.mem[what] & 134217727) as i64 }) + 1 {
        let v = if only { what & 2147483647 } else { w.mem[what + i] };
        // An entry lies in up to 8 cells. It is taken only from the first one of them that the question looks at.
        if v & 1 != 0 && !first[0] || v & 2 != 0 && !first[1] || v & 4 != 0 && !first[2] { continue; }
        let e = (v & 4294967288) as i64;
        if w.mem[e + E_EDIT] & ONLY_SHOWN != 0 { continue; }   // a preview: only the picture knows it
        let kind = w.mem[e + E_WHAT];
        let range = if (kind & 255) as i32 <= REMOVE { range_for(needs, w.mem[e + E_ORDER]) } else { REACH };
        if !see(w, f, e, range, s) { continue; }
        out.push(Found { group: group_in(w, e), order: w.mem[e + E_ORDER], part: if ((kind >> 8) & 255) as i32 == STROKE { w.mem[e + E_SIZE + 3] >> 8 } else { 0 }, at: e, range: range });
    }
}
fn comes_after(a: const Found&, b: const Found&) -> bool { return if a.group != b.group { a.group > b.group } else if a.order != b.order { a.order > b.order } else { a.part > b.part }; }
fn order_them(list: Found[>..]&) {             // piece by piece, then by the order of the edits, the parts of a stroke by their number
    for i in 1..list.len {
        let one = list[i];
        var k = i;
        while k > 0 && comes_after(list[k - 1], one) { list[k] = list[k - 1]; k -= 1; }
        list[k] = one;
    }
}
