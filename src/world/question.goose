// src/world/question.goose (WS3): what the rest of the game asks the exact world: how far, along a ray, what belongs together.
// Everything here is calculated on the processor at once; nothing waits for the graphics chip.
// Plan: docs/plans/ws3-exact-edits-terrain-regions.md §9.
import vec;
import core;
import .ask;
import .index;
import .number;
import .piece;
import .room;
import .shape;
namespace world;

// The last frame that was asked about: questions often come close together, and finding what lies near is most of the work.
var asked = Near { .. };
var asked_world: u32 = 0;
var asked_clock: i64 = -1;
fn ask_in(w: const World&, f: const Frame&) {
    if asked_world == w.number && asked_clock == w.clock && f.at == asked.frame.at && f.level == asked.frame.level && f.detail == asked.frame.detail { return; }
    find(w, f, asked);
    asked_world = w.number;
    asked_clock = w.clock;
}
fn look(w: const World&, s: const Spot&, level: i32, detail: i32) -> f32, u32 {        // in cells of the level, right up to 4
    let f = frame_of(s, level, detail);
    ask_in(w, f);
    return reach(w, asked, way(f, s));
}
fn look_solid(w: const World&, s: const Spot&, level: i32, detail: i32) -> f32, f32, u32 {             // only what is solid; everything; what lies there
    let f = frame_of(s, level, detail);
    ask_in(w, f);
    return solid(w, asked, way(f, s));
}
fn cells(level: i32) -> f64 { return if level >= 0 { (1 << level) } else { 1.0 / (1 << -level) }; }      // cells of level 0 in one of this level

// ── How far ─────────────────────────────────────────────────────────────────────────────

fn at_level(w: const World&, at: core::FinePos, level: i32) -> i32, u32 {      // in cells of that level, 16+16 bits, right up to 4; and what is there
    let s = spot_of(at);
    let l = if level < FINEST { FINEST } else if level > COARSEST { COARSEST } else { level };
    let d, recipe = look(w, s, l, l);
    return (d * 65536.0) as! i32, recipe;
}
// In cells of level 0. Near a surface it is exact; the farther away it is, the coarser the levels that are asked: what is thinner
// than 1/64 of the distance may then be missing.
fn far(w: const World&, s: const Spot&, only_solid: bool = false) -> f64 {
    var least = 0.0;                           // up to here a finer level found nothing
    var level: i32 = 0;
    while true {
        let firm, all, recipe = look_solid(w, s, level, if level > 4 { level - 4 } else { 0 });
        let d = if only_solid { firm } else { all };
        let v = d * cells(level);
        if d < 4.0 && d > -4.0 || level == 14 { return if v < 0.0 { if v > -least { -least } else { v } } else if v < least { least } else { v }; }
        least = 4.0 * cells(level);
        level += 2;
    }
    return least;
}
fn far_of(w: const World&, at: core::FinePos) -> i32 { let s = spot_of(at); return core::whole(real_room(w, s, far(w, s, true)) * 65536.0, 2147483647.0) as i32; }
// Which liquid is at this place. 0: none.
fn liquid_in(w: const World&, at: core::FinePos) -> u32 {
    if w.liquids.len == 0 { return 0; }
    let s = spot_of(at);
    let firm, all, recipe = look_solid(w, s, 0, 0);
    return if all < 0.0 && firm > 0.0 && flows(w, recipe) { recipe } else { 0 };
}

// ── Rays ────────────────────────────────────────────────────────────────────────────────
// A ray goes on by a part of the distance that is free around it. The frame it asks in grows where much is free and shrinks near
// matter; what it can see is as fine as a pixel at that distance from its start: cells of 1/1024 of the way.

fn finest_at(t: f64) -> i32 {                  // t: cells of level 0 from the start
    var level: i32 = -12;
    while level < 27 && cells(level) * 2048.0 <= t { level += 1; }
    return level;
}
fn along(from: const Spot&, d: const f64[3]&, t: f64) -> Spot { return moved(from, [(d[0] * t * 32768.0) as! i64, (d[1] * t * 32768.0) as! i64, (d[2] * t * 32768.0) as! i64]); }
// The value at a place, and how far from there it is safe to go: a value that changes quickly from place to place says less.
fn probe(w: const World&, s: const Spot&, level: i32, detail: i32) -> f64, f64 {
    let f = frame_of(s, level, detail);
    ask_in(w, f);
    let p = way(f, s);
    let m = mixed(w, asked, p);
    let d = if m.d > 4.0 { 4.0 } else if m.d < -4.0 { -4.0 } else { m.d };
    let step = d * 0.7 / m.steep;
    return d, if step > m.free { m.free } else { step };
}

// Where a cut ends exactly at a surface the value is 0 in the open air. So a ray has met something only when it is this deep in it, in cells.
let REALLY: f64 = 0.02;
struct Hit { t: f64 = 0.0, at: Spot = Spot { .. }, n: float3 = float3 { 0.0, 1.0, 0.0 }, recipe: u32 = 0, slot: i64 = -1 }
fn march(w: const World&, from: const Spot&, d: const f64[3]&, most: f64, out: Hit&) -> bool {         // t and most: cells of level 0
    var t = 0.0;
    var before = 0.0;                          // the last place outside of matter
    var level: i32 = -4;
    var steps = 0;
    while t <= most {
        let detail = finest_at(t);
        if level < detail { level = detail; }
        let s = along(from, d, t);
        let v, free = probe(w, s, level, detail);
        steps += 1;
        if v < -REALLY || t == 0.0 && v < 0.0 {
            if t == 0.0 {                      // it starts inside of matter
                let v0, recipe = look(w, from, detail, detail);
                out = Hit { at: from, n: float3 { -d[0] as! f32, -d[1] as! f32, -d[2] as! f32 }, recipe: recipe, .. };
                return true;
            }
            var hi = t;
            for i in 0..40 {
                if hi - before < cells(detail) * 0.01 { break; }
                let m = (before + hi) * 0.5;
                let a = along(from, d, m);
                let vm, unused = probe(w, a, if hi - before < cells(detail) * 4.0 { detail } else { level }, detail);
                if vm < 0.0 { hi = m; } else { before = m; }
            }
            touch(w, from, d, before, detail, out);
            return true;
        }
        if v >= 0.0 { before = t; }
        if v < 1.0 && level > detail { level = if v < 0.3 && level > detail + 2 { level - 2 } else { level - 1 }; if v < 0.5 { continue; } }
        let least = cells(detail) * 0.25;      // nothing that counts is thinner
        let step = free * cells(level);
        t += if step > least { step } else { least };
        if v >= 4.0 && level < 27 { level += 2; }
    }
    return false;
}
// What a ray finds where it ends: which way the surface looks, what it is made of, and which edit made it.
fn touch(w: const World&, from: const Spot&, d: const f64[3]&, t: f64, detail: i32, out: Hit&) {
    out.t = t;
    out.at = along(from, d, t);
    let f = frame_of(out.at, detail, detail);
    ask_in(w, f);
    let p = way(f, out.at);
    var g: f64[3] = [0.0; 3];
    for k in 0..3 {
        var a = p;
        var b = p;
        a[k] = if p[k] > 0.5 { p[k] - 0.5 } else { 0.0 };
        b[k] = if p[k] < 7.5 { p[k] + 0.5 } else { 8.0 };
        let da, ra = reach(w, asked, a);
        let db, rb = reach(w, asked, b);
        g[k] = (db as f64 - da) / (b[k] as f64 - a[k]);
    }
    let long = sqrt(g[0] * g[0] + g[1] * g[1] + g[2] * g[2]);
    if long > 0.0001 { for k in 0..3 { g[k] = g[k] / long; } } else { for k in 0..3 { g[k] = -d[k]; } }
    out.n = float3 { g[0] as! f32, g[1] as! f32, g[2] as! f32 };
    // The material comes from just below the surface.
    var inner = p;
    for k in 0..3 { inner[k] = inner[k] - (g[k] * 0.1) as! f32; if inner[k] < 0.0 { inner[k] = 0.0; } if inner[k] > 8.0 { inner[k] = 8.0; } }
    let v, recipe = reach(w, asked, inner);
    out.recipe = recipe;
    out.slot = maker(w, asked, inner);
}
fn maker(w: const World&, n: Near&, at: f32[3]) -> i64 {       // the edit that gave the surface its form here; -1: the landscape
    let c = column(w, n.frame, n.evens, at[0], at[2], n.wide, n.parts);
    n.last_x = -1.0;
    let d, recipe = ground(w, n.frame, n.evens, c, at, n.wide, n.parts);
    var m = Mix { d: d, recipe: recipe, .. };
    var slot: i64 = -1;
    var best: i64 = -1;                        // of the pieces that are over
    for &i in n.items {
        if i.group != m.group { if m.d < m.done { best = slot; } next_group(m, i.group); slot = -1; }
        let part = m.part;
        let old = m.d;
        mix_in(m, i, at);
        if !i.last || i.op == PAINT || m.d == old { continue; }
        let mine = if i.shape == PLANE || i.shape == END { part } else { shape_distance(i, at) };
        if i.op == ADD && mine < old || i.op == REMOVE && -mine > old || i.op == FLATTEN { slot = w.mem[i.entry + E_EDIT]; }
    }
    return if m.group == 0 || m.d < m.done { slot } else { best };
}
fn direction(d: float3) -> f64[3], bool {
    let long = sqrt(d.x as f64 * d.x + d.y as f64 * d.y + d.z as f64 * d.z);
    if !(long > 1.0e-30) || long > 1.0e30 { return [0.0, 0.0, 0.0], false; }
    return [d.x / long, d.y / long, d.z / long], true;
}
fn ray(w: const World&, from: core::FinePos, start: float3, d: float3, most: f32) -> RayHit, bool {     // start: where p begins to count
    var hit = RayHit { .. };
    var h = Hit { .. };
    let way_, fine = direction(d);
    let s = spot_of(from);
    if !fine || !march(w, s, way_, most * 16.0, h) { return hit, false; }
    let metres_ = h.t * 0.0625;
    hit.t = metres_ as! f32;
    hit.p = float3 { (start.x + way_[0] * metres_) as! f32, (start.y + way_[1] * metres_) as! f32, (start.z + way_[2] * metres_) as! f32 };
    hit.n = h.n;
    hit.recipe = h.recipe;
    hit.at = fine_of(h.at);
    if h.slot >= 0 {
        hit.edit = w.kept[h.slot].id;
        let group = w.kept[h.slot].group as i64;
        if group > 0 { hit.on = core::PieceId { id: w.pieces[group - 1].id };  hit.at = into_piece(w.pieces[group - 1].p, h.at); }
    }
    return hit, true;
}

// ── What belongs together ───────────────────────────────────────────────────────────────
// Fills connected matter, cell by cell, in a cube around a place: 64 cells wide, of a level that fits the reach. Cells with a
// surface in them belong to it as well, so that a selected thing keeps its skin.

let WIDE: i64 = 64;
struct Filling { matter: u64[4096] = [0; 4096], skin: u64[4096] = [0; 4096], full: u64[4096] = [0; 4096], known: bool[512] = [false; 512] }    // 8 words for each of 8 x 8 x 8 bricks
var filling = Filling { .. };
var to_do: u32[>..] = [];

fn fill(w: const World&, from: const Spot&, same: bool, distance_: i32, out: PickedBrick[>..]&) {
    var level: i32 = -14;
    while level < 27 && cells(level) * 32.0 < distance_ { level += 1; }
    // The cube begins on the grid of the bricks, so that the place lies close to its middle.
    var base: i64[3] = [0; 3];                 // its first cell, in cells of the level
    for k in 0..3 { base[k] = (((cell_number(from, k, level) + 4) >> 3) - 4) << 3; }
    filling.known = [false; 512];
    var start: i64 = -1;
    var best = 1.0e9;
    for n in 0..27 {                           // the nearest cell with matter in its middle
        let c: i64[3] = [cell_number(from, 0, level) - base[0] + n % 3 - 1, cell_number(from, 1, level) - base[1] + n / 3 % 3 - 1, cell_number(from, 2, level) - base[2] + n / 9 - 1];
        let at = place_in(c);
        if !has(w, base, level, at, false, 0) { continue; }
        var all = 0.0;
        for k in 0..3 { let x = (n / (if k == 0 { 1 } else if k == 1 { 3 } else { 9 })) % 3 - 1 + 0.5 - part_of(from, k, level); all += x * x; }
        if all < best { best = all; start = at; }
    }
    if start < 0 { return; }
    let kind = kind_at(w, base, level, start);
    if same { filling.known = [false; 512]; }
    filling.full = [0; 4096];
    to_do.clear();
    if !has(w, base, level, start, same, kind) { return; }
    mark(start);
    while to_do.len > 0 {
        let at = to_do.pop() as i64;
        for k in 0..3 {
            let by = 1 << (6 * k);
            let x = (at >> (6 * k)) & 63;
            if x > 0 && !is_full(at - by) && has(w, base, level, at - by, same, kind) { mark(at - by); }
            if x < 63 && !is_full(at + by) && has(w, base, level, at + by, same, kind) { mark(at + by); }
        }
    }
    for b in 0..512 {
        var brick = PickedBrick { level: level as i8, .. };
        var some: u64 = 0;
        if !filling.known[b] { continue; }
        let bx = b & 7;  let by = (b >> 3) & 7;  let bz = b >> 6;
        for i in 0..512 {
            let bit = 1 as u64 << (i & 63);
            let at = place_in([bx * 8 + (i & 7), by * 8 + ((i >> 3) & 7), bz * 8 + (i >> 6)]);
            var mine = is_full(at);
            if !mine && filling.skin[b * 8 + (i >> 6)] & bit != 0 {
                for k in 0..3 {
                    let x = (at >> (6 * k)) & 63;
                    if x > 0 && is_full(at - (1 << (6 * k))) || x < 63 && is_full(at + (1 << (6 * k))) { mine = true; }
                }
            }
            if mine { brick.cells[i >> 6] = brick.cells[i >> 6] | bit; some = 1; }
        }
        if some == 0 { continue; }
        brick.at = core::CellPos { x: base[0] + bx * 8, y: base[1] + by * 8, z: base[2] + bz * 8 };
        out.push(brick);
    }
}
fn cell_number(s: const Spot&, k: i64, level: i32) -> i64 { return grid_cell(s, k, level); }           // on the grid of a level
fn part_of(s: const Spot&, k: i64, level: i32) -> f64 {        // where in its cell, 0 to 1
    let one = 15 + level;
    let parts = if level >= 0 { ((s.cell[k] & ((1 << level) - 1)) << 15) + s.sub[k] } else { (s.sub[k] & ((1 << one) - 1)) as i64 };
    return parts / (1 << one) as f64;
}
fn place_in(c: i64[3]) -> i64 { return c[0] | (c[1] << 6) | (c[2] << 12); }
fn word_and_bit(at: i64) -> i64, u64 {
    let b = ((at >> 3) & 7) | (((at >> 9) & 7) << 3) | (((at >> 15) & 7) << 6);
    let i = (at & 7) | (((at >> 6) & 7) << 3) | (((at >> 12) & 7) << 6);
    return b * 8 + (i >> 6), 1 as u64 << (i & 63);
}
fn is_full(at: i64) -> bool { let word, bit = word_and_bit(at); return filling.full[word] & bit != 0; }
fn mark(at: i64) { let word, bit = word_and_bit(at); filling.full[word] = filling.full[word] | bit; to_do.push(at as u32); }
fn frame_at(base: const i64[3]&, b: i64, level: i32) -> Frame {
    var f = Frame { level: level, detail: level, .. };
    let c: i64[3] = [base[0] + (b & 7) * 8, base[1] + ((b >> 3) & 7) * 8, base[2] + (b >> 6) * 8];
    for k in 0..3 {
        if level >= 0 { f.at.cell[k] = c[k] << level; } else { f.at.cell[k] = c[k] >> -level; f.at.sub[k] = ((c[k] & ((1 << -level) - 1)) << (15 + level)) as i32; }
    }
    return f;
}
fn has(w: const World&, base: const i64[3]&, level: i32, at: i64, same: bool, kind: u32) -> bool {
    let word, bit = word_and_bit(at);
    let b = word / 8;
    if !filling.known[b] {
        filling.known[b] = true;
        let f = frame_at(base, b, level);
        ask_in(w, f);
        for k in 0..8 { filling.matter[b * 8 + k] = 0; filling.skin[b * 8 + k] = 0; }
        for x in 0..8 { for z in 0..8 { for y in 0..8 {
            let d, recipe = reach(w, asked, [(x) + 0.5, (y) + 0.5, (z) + 0.5]);
            let i = x | (y << 3) | (z << 6);
            let one = 1 as u64 << (i & 63);
            if d < 0.0 { if !same || recipe == kind { filling.matter[b * 8 + (i >> 6)] = filling.matter[b * 8 + (i >> 6)] | one; } }
            else if d < 0.9 { filling.skin[b * 8 + (i >> 6)] = filling.skin[b * 8 + (i >> 6)] | one; }
        } } }
    }
    return filling.matter[word] & bit != 0;
}
fn kind_at(w: const World&, base: const i64[3]&, level: i32, at: i64) -> u32 {
    let word, bit = word_and_bit(at);
    let f = frame_at(base, word / 8, level);
    ask_in(w, f);
    let d, recipe = reach(w, asked, [(at & 7) + 0.5, ((at >> 6) & 7) + 0.5, ((at >> 12) & 7) + 0.5]);
    return recipe;
}
