// src/world/shape.goose (WS3): the shapes and operations of edits. An edit becomes one or more entries: 32 words in the shared
// memory, a stroke 64. A frame turns every entry near it into items: a few decimals that hold for the whole frame.
// The second half is the same as in shaders/world/edits.glsl, operation by operation; tests/world/halves compares them.
// Plan: docs/plans/ws3-exact-edits-terrain-regions.md §2 and §4.
import math;
import core;
import .memory;
import .number;
namespace world;

// Words of an entry; the same names are in shaders/world/layout.glsl.
let E_LO: i64 = 0;      let E_HI: i64 = 3;      let E_SUB: i64 = 6;     // its place: cell of level 0 in two halves, 1/32768 cell; above 16 bits of
                                               // E_SUB + 1 and + 2: how far from matter Flatten works, see `works_in`
let E_ORDER: i64 = 9;                          // place in the list of edits
let E_WHAT: i64 = 10;                          // operation, shape, level + 64, coarsest level where it counts + 64: 8 bits each
let E_EDIT: i64 = 11;   let E_RECIPE: i64 = 12;       // E_EDIT: its slot in `kept`
let ONLY_SHOWN: u32 = 2147483648;              // in E_EDIT: a preview, which only the picture knows
let E_HALF: i64 = 13;                          // half the size of the box in which it changes something, 1/32768 cell of its level
let E_BLEND: i64 = 16;  let E_STRENGTH: i64 = 17;      // 1/32768 cell of its level; decimal, 0 to 1
let E_SIZE: i64 = 18;                          // by shape; a stroke: where its first point lies, and how many points there are, with its number in the stroke << 8
let E_TURN: i64 = 22;                          // three rows in 1/2^28: the axes of the shape; a stroke: 0 and 1 are the units of its points, 6 the way to its plane
let E_NEXT: i64 = 31;                          // the next entry of the same edit
let E_POINTS: i64 = 32;                        // a stroke: 16 points of 2 words: steps in 1/1024 cell of the edit's level, radius in 1/64

let ADD: i32 = 0;  let REMOVE: i32 = 1;  let PAINT: i32 = 2;  let SMOOTHEN: i32 = 3;  let SHARPEN: i32 = 4;  let FLATTEN: i32 = 5;  let GRAB: i32 = 6;
let BALL: i32 = 0;  let BLOCK: i32 = 1;  let TUBE: i32 = 2;  let RING: i32 = 3;  let STROKE: i32 = 4;      // shapes of entries
let LINK: i32 = 5;  let PLANE: i32 = 6;  let END: i32 = 7;     // and only of items: part of a stroke; the plane of Flatten; the end of a stroke
let CHUNK: i64 = 16;                           // points per entry; the last one is the first one of the next entry

fn number_of(op: EditOp) -> i32 {
    return match op { Add => ADD, Remove => REMOVE, Paint => PAINT, Smooth => SMOOTHEN, Sharpen => SHARPEN, Flatten => FLATTEN, Grab => GRAB };
}

// ── From an edit to entries ─────────────────────────────────────────────────────────────

// Rows: the axes of the shape as directions of the world. The turn need not have length 1.
fn axes_of(t: core::Turn) -> f64[9] {
    let x = t.q[0] as f64;  let y = t.q[1] as f64;  let z = t.q[2] as f64;  let w = t.q[3] as f64;
    let all = x * x + y * y + z * z + w * w;
    if all < 1.0 { return [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0]; }
    let s = 2.0 / all;
    return [
        1.0 - s * (y * y + z * z), s * (x * y + w * z), s * (x * z - w * y),
        s * (x * y - w * z), 1.0 - s * (x * x + z * z), s * (y * z + w * x),
        s * (x * z + w * y), s * (y * z - w * x), 1.0 - s * (x * x + y * y),
    ];
}
fn positive(x: f64) -> f64 { return if x < 0.0 { -x } else { x }; }
fn larger(a: f64, b: f64) -> f64 { return if a > b { a } else { b }; }
fn smaller(a: f64, b: f64) -> f64 { return if a < b { a } else { b }; }

struct Box { half: f64[3] = [0.0; 3], thick: f64 = 0.0 }               // cells of the edit's level; thick: what decides whether it can still be seen
fn box_of(e: const Edit&, axes: const f64[9]&) -> Box {
    let one = 1.0 / 65536.0;
    var b = Box { .. };
    match e.shape {
        Ball s => { let r = larger(s.r * one, 0.0); b = Box { half: [r, r, r], thick: r }; },
        Block s => {
            let h = [larger(s.half[0] * one, 0.0), larger(s.half[1] * one, 0.0), larger(s.half[2] * one, 0.0)];
            for k in 0..3 { b.half[k] = positive(axes[k]) * h[0] + positive(axes[3 + k]) * h[1] + positive(axes[6 + k]) * h[2]; }
            // The second largest: a wall counts as long as its area can be seen, a wire as long as its thickness can.
            b.thick = larger(smaller(h[0], h[1]), smaller(larger(h[0], h[1]), h[2]));
        },
        Tube s => {
            let r = larger(s.r * one, 0.0);
            let straight = larger(s.half_len * one - r, 0.0);
            for k in 0..3 { b.half[k] = positive(axes[3 + k]) * straight + r; }
            b.thick = r;
        },
        Ring s => {
            let r = larger(s.r * one, 0.0);
            let t = larger(s.t * one, 0.0);
            for k in 0..3 { b.half[k] = r * sqrt(larger(1.0 - axes[3 + k] * axes[3 + k], 0.0)) + t; }
            b.thick = t;
        },
        Stroke s => {},
    }
    return b;
}

// Writes what every entry has. `half` without the blend; `finer`: how many levels finer than the edit the entry counts.
fn write_entry(w: World&, at: i64, e: const Edit&, shape: i32, place: Spot, half: const f64[3]&, thick: f64, finer: i32, order: u32, slot: i64) {
    let level = e.level - finer;
    let unit = 32768.0 * (if finer >= 0 { (1 << finer) as f64 } else { 1.0 / (1 << -finer) });
    let blend = blend_of(e);
    let beyond = if number_of(e.op) <= REMOVE { blend } else { 0.0 };
    var coarsest = e.level + level_of(thick);
    if coarsest > 63 { coarsest = 63; }
    if coarsest < -63 { coarsest = -63; }
    let reach = works_in(w, slot);
    for k in 0..3 {
        put(w, at + E_LO + k, place.cell[k] as! u32);
        put(w, at + E_HI + k, (place.cell[k] >> 32) as! u32);
        if k == 0 { put(w, at + E_HI, (w.mem[at + E_HI] & 4095) | w.kept[slot].group << 12); }          // places go up to 2^43 cells: the other 20 bits say which piece
        put(w, at + E_SUB + k, place.sub[k] as! u32 | reach[k] << 16);
        put(w, at + E_HALF + k, core::whole((half[k] + beyond) * unit + 0.5, 1073741824.0) as i32);
    }
    put(w, at + E_ORDER, order);
    put(w, at + E_WHAT, (number_of(e.op) | (shape << 8) | ((level + 64) << 16) | ((coarsest + 64) << 24)) as! u32);
    put(w, at + E_EDIT, if w.kept[slot].shown { slot as u32 | ONLY_SHOWN } else { slot as u32 });
    put(w, at + E_RECIPE, e.recipe);
    put(w, at + E_BLEND, core::whole(blend * unit, 1073741824.0) as i32);
    put(w, at + E_STRENGTH, clamp01((e.strength / 65536.0) as f32));
}
fn cell_of_entry(w: const World&, e: i64, k: i64) -> i64 {
    let hi = w.mem[e + E_HI + k];
    let sign = if k == 0 { ((hi << 20) as! i32 >> 20) as! u32 } else { hi };
    return (w.mem[e + E_LO + k] | (sign as u64 << 32)) as! i64;
}
fn group_in(w: const World&, e: i64) -> u32 { return w.mem[e + E_HI] >> 12; }          // which piece an entry belongs to, 0: the ground
fn blend_of(e: const Edit&) -> f64 { return smaller(larger(e.blend / 65536.0, 0.0), 2048.0); }

// Flatten works only near matter: in full up to half of this reach, and not at all beyond it. The reach is 2^n cells of level 0, at least 1.5 times as wide as the brush
// itself, however it is turned. On a piece it is as many times larger or smaller as the piece: 2^n / (1 + part / 65536). Both numbers go into the entry: part, n + 64.
fn works_in(w: const World&, slot: i64) -> u32[3] {
    let e .= w.kept[slot].edit;                // as it was drawn, not as it lies
    if number_of(e.op) != FLATTEN { return [0; 3]; }
    var n = e.level as i32;
    if is_stroke(e) { n += bits_of((w.kept[slot].widest * 3 / 2) as i32) - 6; }
    else {
        let straight: f64[9] = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0];
        let b = box_of(e, straight);
        var wide = larger(larger(b.half[0], b.half[1]), b.half[2]) * 1.5;
        while wide > 1.0 { wide = wide * 0.5;  n += 1; }
        while wide <= 0.5 && n > -40 { wide = wide * 2.0;  n -= 1; }
    }
    var by = 1.0;
    let i = w.kept[slot].group as i64 - 1;
    if i >= 0 { by = 65536.0 / (if w.pieces[i].p.scale < 1 { 1 } else { w.pieces[i].p.scale }); }
    while by >= 2.0 { by = by * 0.5;  n -= 1; }
    while by < 1.0 { by = by * 2.0;  n += 1; }
    let part = floor((by - 1.0) * 65536.0 + 0.5) as! u32;
    return [0, if part > 65535 { 65535 } else { part }, (n + 64) as! u32];
}
// The level whose steps show a box of this half size (cells of the edit's level) in 27 to 28 bits: so many levels finer.
fn finer_for(half: f64, level: i32) -> i32 {
    var n: i32 = 0;
    var steps = half * 32768.0;
    while steps < 134217728.0 && level - n > FINEST { steps = steps * 2.0; n += 1; }
    while steps >= 268435456.0 { steps = steps * 0.5; n -= 1; }
    return n;
}
// Balls, blocks, tubes and rings: one entry.
fn write_shape(w: World&, at: i64, e: const Edit&, axes: const f64[9]&, order: u32, slot: i64) {
    let b = box_of(e, axes);
    let blend = blend_of(e);
    let finer = finer_for(larger(larger(b.half[0], b.half[1]), b.half[2]) + blend, e.level);
    let unit = 0.5 * (if finer >= 0 { (1 << finer) as f64 } else { 1.0 / (1 << -finer) });     // from 1/65536 cell to steps
    var size: i32[4] = [0; 4];
    var shape = BALL;
    match e.shape {
        Ball s => { size[0] = steps_of(s.r, unit); },
        Block s => {
            shape = BLOCK;
            for k in 0..3 { size[k] = steps_of(s.half[k], unit); }
            size[3] = steps_of(s.r, unit);
            for k in 0..3 { if size[3] > size[k] { size[3] = size[k]; } }
        },
        Tube s => {
            shape = TUBE;
            size[0] = steps_of(s.r, unit);
            size[1] = steps_of(s.half_len, unit);
            if size[1] < size[0] { size[1] = size[0]; }
        },
        Ring s => { shape = RING; size[0] = steps_of(s.r, unit); size[1] = steps_of(s.t, unit); },
        Stroke s => {},
    }
    write_entry(w, at, e, shape, spot_of(e.at), b.half, b.thick, finer, order, slot);
    for k in 0..4 { put(w, at + E_SIZE + k, size[k]); }
    for k in 0..9 { put(w, at + E_TURN + k, core::whole(axes[k] * 268435456.0, 268435456.0) as i32); }
}
fn steps_of(size: i32, unit: f64) -> i32 { return if size <= 0 { 0 } else { core::whole(size * unit, 1073741824.0) as i32 }; }

// One piece of a stroke: up to 16 points, the first one `from` (1/1024 cells from the place of the edit).
fn write_chunk(w: World&, at: i64, e: const Edit&, axes: const f64[9]&, from: const i64[3]&, points: const StrokePoint[:], number: i64, order: u32, slot: i64) {
    var lo = from;
    var hi = from;
    var p = from;
    var most: i64 = 0;
    for i in 0..points.len {
        for k in 0..3 {
            if i > 0 { p[k] += points[i].step[k]; }
            let r = points[i].r as i64 * 16;   // 1/64 to 1/1024
            if p[k] - r < lo[k] || i == 0 { lo[k] = p[k] - r; }
            if p[k] + r > hi[k] || i == 0 { hi[k] = p[k] + r; }
        }
        if points[i].r > most { most = points[i].r; }
    }
    // Its place: the middle, on a corner that both the points and the 1/32768 cells of the world have.
    let level = e.level as i32;
    let grid: i64 = if level < -5 { 1 << (-5 - level) } else { 1 };
    var middle: i64[3] = [0; 3];
    var half: f64[3] = [0.0; 3];
    var by: i64[3] = [0; 3];
    for k in 0..3 {
        middle[k] = (lo[k] + hi[k]) / 2 / grid * grid;
        half[k] = larger((hi[k] - middle[k]), (middle[k] - lo[k])) / 1024.0;
        by[k] = if level >= -5 { middle[k] << (level + 5) } else { middle[k] >> (-5 - level) };
    }
    let largest = larger(larger(half[0], half[1]), half[2]) + blend_of(e);
    var finer = finer_for(largest, level);
    if finer < -5 { finer = -5; }              // a step of 1/1024 stays a whole number
    write_entry(w, at, e, STROKE, moved(spot_of(e.at), by), half, most / 64.0, finer, order, slot);
    for k in 0..3 { put(w, at + E_SIZE + k, ((from[k] - middle[k]) << (5 + finer)) as i32); }
    put(w, at + E_SIZE + 3, (points.len | (number << 8)) as! u32);
    var plane: i64 = 0;
    for k in 0..3 {
        let m = core::whole(axes[3 + k] * 268435456.0, 268435456.0);
        plane += m * (middle[k] << (5 + finer) >> 8);
        put(w, at + E_TURN + 3 + k, m as i32);
    }
    put(w, at + E_TURN, 5 + finer);
    put(w, at + E_TURN + 1, 9 + finer);
    put(w, at + E_TURN + 6, core::whole((plane >> 20), 1073741824.0) as i32);
    for i in 0..points.len {
        let q .= points[i];
        put(w, at + E_POINTS + i * 2, (q.step[0] as! u16) | ((q.step[1] as! u16) as u32 << 16));
        put(w, at + E_POINTS + i * 2 + 1, (q.step[2] as! u16) | (q.r as u32 << 16));
    }
}

// ── From entries to items ───────────────────────────────────────────────────────────────
// Everything from here on must stay equal to shaders/world/edits.glsl, down to the order of every sum.
//
// All large numbers are whole: the way from the entry to the corner of the frame, its square, the size. So the decimals that
// are left are as small as the frame, and a mountain is as smooth as a pea.

struct Item {
    shape: i32 = 0, op: i32 = 0, last: bool = false,           // last: here the operation happens
    sides: i32 = 0,                                            // block: 2 bits for each axis: 1 this side, 2 the other one, 0 neither
    recipe: u32 = 0, blend: f32 = 0.0, strength: f32 = 0.0,    // blend in cells of the frame's level
    g: f32[17] = [0.0; 17],
    entry: i64 = 0, group: u32 = 0,            // only here, not on the chip: where it comes from; its piece
}
struct Seen {                                  // an entry from the corner of a frame
    whole: i32[3] = [0; 3], rest: f32[3] = [0.0; 3],           // steps of 2^(unit - 15) cells, and what is left in cells of the frame's level
    down: i32 = 0, k: f32 = 0.0,               // by how many bits its sizes are shifted; cells of the frame's level per step
    thin: i32 = 0,                             // steps: half a cell of the detail (thinner matter would fall through the grid),
    near: i32 = 0, across: i32 = 0,            // the distance that matters around the frame, and the frame itself
}
fn steps_in(n: i32) -> i32 { return if n < 0 { 0 } else { 1 << n }; }
fn shifted(v: i32, n: i32) -> i32 { return if n >= 0 { v << n } else if n < -31 { 0 } else { v >> -n }; }
fn bits_of(n: i32) -> i32 { var b: i32 = 0; while b < 31 && (1 << b) < n { b += 1; } return b; }       // smallest b with 2^b >= n

// How an entry lies to a frame. False: it changes nothing at places less than `range` cells away from the frame.
fn see(w: const World&, f: const Frame&, e: i64, range: i32, out: Seen&) -> bool {
    let what = w.mem[e + E_WHAT];
    if f.detail > (what >> 24) as i32 - 64 { return false; }
    let op = (what & 255) as i32;
    let level = ((what >> 16) & 255) as i32 - 64;
    let unit = at_least(at_least(level, f.level - 6), f.level - 13 + bits_of(range));
    if unit - level > 31 { return false; }
    var cell: i64[3] = [0; 3];
    var sub: i32[3] = [0; 3];
    for k in 0..3 { cell[k] = cell_of_entry(w, e, k); sub[k] = word_i(w, e + E_SUB + k) & 32767; }
    var o = Offset { .. };
    if !offset(f.at, cell, sub, unit, f.level, o) { return false; }
    out.whole = o.whole;
    out.rest = o.rest;
    out.down = unit - level;
    out.k = power(unit - 15 - f.level);
    out.thin = if op == ADD || op == PAINT { steps_in(f.detail + 14 - unit) } else { 0 };
    let n = f.level + 15 - unit;
    out.near = shifted(range, n) + 1;
    out.across = steps_in(n + 3) + 1;
    for k in 0..3 {
        let most = (word_i(w, e + E_HALF + k) >> out.down) + 1 + out.thin + out.near;
        if out.whole[k] > most || out.whole[k] < -(most + out.across) { return false; }
    }
    return true;
}

// Up to which distance an entry asks for the matter before it, in cells of a level: as far as its fillet reaches; Flatten works
// only near matter, else it would fill the air.
fn need_of(w: const World&, e: i64, level: i32) -> i32 {
    let what = w.mem[e + E_WHAT];
    let op = (what & 255) as i32;
    if op <= REMOVE { return cells_of(word_i(w, e + E_BLEND), ((what >> 16) & 255) as i32 - 79 - level); }
    if op == FLATTEN { return cells_of(1, works_to(w, e) - level); }
    return 0;
}
fn cells_of(n: i32, by: i32) -> i32 {          // n * 2^by, rounded up, not more than 2^29
    if n <= 0 { return 0; }
    if by <= 0 { return ((n - 1) >> (if by < -31 { 31 } else { -by })) + 1; }
    return if by >= 29 || n > (536870912 >> by) { 536870912 } else { n << by };
}
fn works_to(w: const World&, e: i64) -> i32 { return (w.mem[e + E_SUB + 2] >> 16) as! i32 - 64; }           // Flatten: not farther than 2^n cells of level 0
fn at_least(a: i32, b: i32) -> i32 { return if a < b { b } else { a }; }
fn largest_of(a: f32, b: f32) -> f32 { return if a > b { a } else { b }; }
fn lesser(a: f32, b: f32) -> f32 { return if a < b { a } else { b }; }

fn head(w: const World&, e: i64, s: const Seen&, out: Item&) {
    out.entry = e;
    out.group = group_in(w, e);
    out.op = (w.mem[e + E_WHAT] & 255) as i32;
    out.recipe = w.mem[e + E_RECIPE];
    out.blend = (word_i(w, e + E_BLEND) >> s.down) * s.k;
    out.strength = word_f(w, e + E_STRENGTH);
}
// A shape that is one entry.
fn item_of(w: const World&, e: i64, s: const Seen&, out: Item&) {
    head(w, e, s, out);
    out.shape = ((w.mem[e + E_WHAT] >> 8) & 255) as i32;
    out.last = out.op != FLATTEN;
    let k = s.k;
    let kk = k * k;
    if out.shape == BALL {
        let r = at_least(at_least(word_i(w, e + E_SIZE) >> s.down, s.thin), 1);
        let a = square(s.whole[0]) + square(s.whole[1]) + square(s.whole[2]) - square(r);
        let x = s.whole[0] * k;
        let y = s.whole[1] * k;
        let z = s.whole[2] * k;
        out.g[0] = wide(a) * kk + (2.0 * ((x * s.rest[0] + y * s.rest[1]) + z * s.rest[2]) + ((s.rest[0] * s.rest[0] + s.rest[1] * s.rest[1]) + s.rest[2] * s.rest[2]));
        out.g[1] = x + s.rest[0];
        out.g[2] = y + s.rest[1];
        out.g[3] = z + s.rest[2];
        out.g[4] = r * k;
        return;
    }
    // The corner of the frame, seen along the axes of the shape.
    var y: i32[3] = [0; 3];
    var c: f32[3] = [0.0; 3];
    for i in 0..3 {
        var sum: i64 = 0;
        for j in 0..3 {
            let m = word_i(w, e + E_TURN + i * 3 + j);
            sum += m as i64 * s.whole[j];
            out.g[i * 3 + j] = m * 0.0000000037252902984619140625;
        }
        y[i] = (sum >> 28) as! i32;
        c[i] = ((out.g[i * 3] * s.rest[0] + out.g[i * 3 + 1] * s.rest[1]) + out.g[i * 3 + 2] * s.rest[2]) + (sum & 268435455) * 0.0000000037252902984619140625 * k;
    }
    // Behind a round edge the distance is a square root of large squares minus the radius. Their difference is taken here, in
    // whole numbers. Sides that the frame does not reach (`beyond`) are left out.
    let beyond = -2 * s.across;
    if out.shape == BLOCK {
        let r = word_i(w, e + E_SIZE + 3) >> s.down;
        var all = -square(r);
        var small: f32 = 0.0;
        out.sides = 0;
        for i in 0..3 {
            let h = at_least(at_least(word_i(w, e + E_SIZE + i) >> s.down, s.thin) - r, 0);
            out.g[9 + i] = (y[i] - h) * k + c[i];
            out.g[12 + i] = (-y[i] - h) * k - c[i];
            let there = y[i] >= 0;
            let far = (if there { y[i] } else { -y[i] }) - h;
            if far < beyond { continue; }
            all += square(far);
            small = small + (2.0 * (far * k) * (if there { c[i] } else { -c[i] }) + c[i] * c[i]);
            out.sides = out.sides | ((if there { 1 } else { 2 }) << (2 * i));
        }
        out.g[15] = r * k;
        out.g[16] = wide(all) * kk + small;
        return;
    }
    let x = y[0] * k;
    let z = y[2] * k;
    let over = 2.0 * (x * c[0] + z * c[2]) + (c[0] * c[0] + c[2] * c[2]);
    let round = square(y[0]) + square(y[2]);
    out.g[10] = x + c[0];
    out.g[11] = z + c[2];
    if out.shape == TUBE {
        let r = at_least(at_least(word_i(w, e + E_SIZE) >> s.down, s.thin), 1);
        let h = at_least((word_i(w, e + E_SIZE + 1) >> s.down) - r, 0);
        out.g[12] = (y[1] - h) * k + c[1];
        out.g[13] = (-y[1] - h) * k - c[1];
        out.g[14] = r * k;
        let there = y[1] >= 0;
        let far = (if there { y[1] } else { -y[1] }) - h;
        if far < beyond {                      // between the two ends
            out.g[9] = wide(round - square(r)) * kk + over;
            out.g[15] = 0.0;
            out.g[16] = 0.0;
            return;
        }
        let part = if there { c[1] } else { -c[1] };
        out.g[9] = wide(round + square(far) - square(r)) * kk + (over + (2.0 * (far * k) * part + part * part));
        out.g[15] = if there { 1.0 } else { -1.0 };
        out.g[16] = far * k + part;
        return;
    }
    // A ring: first how far the place is from the circle in its middle, to the side (a whole number `side` for the corner and a
    // small rest), then the distance in that cross-section.
    let r = at_least(word_i(w, e + E_SIZE) >> s.down, 1);
    let t = at_least(at_least(word_i(w, e + E_SIZE + 1) >> s.down, s.thin), 1);
    let far = round - square(r);
    let side = (wide(far) * core::exact_rcp(root(wide(round)) + r)) as! i32;
    let turnover = r + side;
    out.g[9] = wide(far - side * (side + 2 * (r as i64))) * kk + over;
    out.g[12] = turnover * k;
    out.g[13] = side * k;
    let up = y[1] * k;
    out.g[14] = wide(square(side) + square(y[1]) - square(t)) * kk + (2.0 * up * c[1] + c[1] * c[1]);
    out.g[15] = up + c[1];
    out.g[16] = t * k;
}
fn square(a: i32) -> i64 { return a as i64 * a; }

// The points of a stroke one after the other, in steps from the place of the entry.
struct Pen { p: i32[3] = [0; 3], r: i32 = 0 }
fn pen_at(w: const World&, e: i64, i: i64, before: const Pen&) -> Pen {
    let a = w.mem[e + E_POINTS + i * 2];
    let b = w.mem[e + E_POINTS + i * 2 + 1];
    let by = word_i(w, e + E_TURN);
    let r = word_i(w, e + E_TURN + 1);
    var out = Pen { r: ((b >> 16) << r) as! i32, .. };
    if i == 0 { for k in 0..3 { out.p[k] = word_i(w, e + E_SIZE + k); } return out; }
    out.p[0] = before.p[0] + (((a << 16) as! i32 >> 16) << by);
    out.p[1] = before.p[1] + ((a as! i32 >> 16) << by);
    out.p[2] = before.p[2] + (((b << 16) as! i32 >> 16) << by);
    return out;
}
let PER30: f32 = 0.000000000931322574615478515625;     // 1/2^30
// A link: two balls of a stroke and everything between them, a cone that touches both. False: too far away.
//
// It is the union of all balls between them, with a radius that changes evenly. The nearest one lies not straight across but
// `lean` times the distance from the line further on, towards the thicker end.
fn link_of(w: const World&, e: i64, s: const Seen&, a: const Pen&, b: const Pen&, out: Item&) -> bool {
    head(w, e, s, out);
    out.shape = LINK;
    out.last = false;
    let k = s.k;
    let kk = k * k;
    let ra = at_least(at_least(a.r >> s.down, s.thin), 1);
    let rb = at_least(at_least(b.r >> s.down, s.thin), 1);
    let more = at_least(ra, rb) + (word_i(w, e + E_BLEND) >> s.down) + s.near;
    var from: i32[3] = [0; 3];
    var u: i32[3] = [0; 3];
    for i in 0..3 {
        let pa = a.p[i] >> s.down;
        let pb = b.p[i] >> s.down;
        from[i] = s.whole[i] - pa;
        u[i] = pb - pa;
        if from[i] > more + at_least(u[i], 0) || from[i] < -(more + s.across + at_least(-u[i], 0)) { return false; }
        out.g[5 + i] = u[i] * k;
    }
    let long = square(u[0]) + square(u[1]) + square(u[2]);
    let rest_long = long - square(rb - ra);    // not above 0: one ball lies inside of the other one
    out.g[8] = 0.0;
    out.g[14] = 0.0;
    var t: i32 = if rest_long <= 0 && rb > ra { 1073741824 } else { 0 };               // the ball nearest to the corner of the frame, in 1/2^30 of the link
    if rest_long > 0 {
        out.g[8] = core::exact_rcp(wide(long) * kk);
        out.g[14] = ((rb - ra) * k) * (core::exact_rsq(wide(long) * kk) * core::exact_rsq(wide(rest_long) * kk));
        let straight = wide(from[0] as i64 * u[0] + from[1] as i64 * u[1] + from[2] as i64 * u[2]) * kk * out.g[8];
        var away: f32 = 0.0;
        for i in 0..3 { let m = from[i] * k - straight * out.g[5 + i]; away = away + m * m; }
        t = (clamp01(straight + root(away) * out.g[14]) * 1073741824.0) as! i32;
    }
    var c: i32[3] = [0; 3];
    var rest: f32[3] = [0.0; 3];
    var v: f32[3] = [0.0; 3];
    for i in 0..3 {
        let part = u[i] as i64 * t;
        c[i] = from[i] - (part >> 30) as i32;
        rest[i] = s.rest[i] - ((part & 1073741823)) * PER30 * k;
        v[i] = c[i] * k;
        out.g[1 + i] = v[i] + rest[i];
    }
    let grow = (rb - ra) as i64 * t;
    let r = ra + (grow >> 30) as i32;
    let r_rest = ((grow & 1073741823)) * PER30 * k;
    let r_whole = r * k;
    out.g[0] = (wide(square(c[0]) + square(c[1]) + square(c[2]) - square(r)) * kk
        + (2.0 * ((v[0] * rest[0] + v[1] * rest[1]) + v[2] * rest[2]) + ((rest[0] * rest[0] + rest[1] * rest[1]) + rest[2] * rest[2]))) - r_rest * (2.0 * r_whole + r_rest);
    out.g[4] = r_whole + r_rest;
    out.g[9] = if rest_long > 0 { -((t) * PER30) } else { 0.0 };                // from here to both ends
    out.g[10] = if rest_long > 0 { ((1073741824 - t)) * PER30 } else { 0.0 };
    out.g[11] = (rb - ra) * k;
    out.g[12] = wide(long) * kk;
    out.g[13] = wide(c[0] as i64 * u[0] + c[1] as i64 * u[1] + c[2] as i64 * u[2]) * kk + ((rest[0] * out.g[5] + rest[1] * out.g[6]) + rest[2] * out.g[7]);
    return true;
}
// After the parts of a stroke, and after the shape of Flatten: here the operation happens. Flatten needs its plane: through the
// place of the edit, its normal is the second axis of the turn.
fn end_of(w: const World&, f: const Frame&, e: i64, s: const Seen&, out: Item&) {
    head(w, e, s, out);
    out.shape = END;
    out.last = true;
    if out.op != FLATTEN { return; }
    out.shape = PLANE;
    var sum: i64 = 0;
    for j in 0..3 {
        let m = word_i(w, e + E_TURN + 3 + j);
        sum += m as i64 * s.whole[j];
        out.g[j] = m * 0.0000000037252902984619140625;
    }
    let way = if ((w.mem[e + E_WHAT] >> 8) & 255) as i32 == STROKE { word_i(w, e + E_TURN + 6) >> s.down } else { 0 };
    out.g[3] = (wide((sum >> 28) + way) + (sum & 268435455) * 0.0000000037252902984619140625) * s.k + ((out.g[0] * s.rest[0] + out.g[1] * s.rest[1]) + out.g[2] * s.rest[2]);
    out.g[4] = (1.0 + (w.mem[e + E_SUB + 1] >> 16) * 0.0000152587890625) * power(f.level + 1 - works_to(w, e));
}

// ── From items to a distance ────────────────────────────────────────────────────────────

fn shape_distance(i: const Item&, p: const f32[3]&) -> f32 {           // p: from the corner of the frame, in cells of its level
    if i.shape == BALL {
        let x = i.g[1] + p[0];
        let y = i.g[2] + p[1];
        let z = i.g[3] + p[2];
        let n = i.g[0] + (2.0 * ((i.g[1] * p[0] + i.g[2] * p[1]) + i.g[3] * p[2]) + ((p[0] * p[0] + p[1] * p[1]) + p[2] * p[2]));
        return n * core::exact_rcp(root((x * x + y * y) + z * z) + i.g[4]);
    }
    if i.shape == LINK {
        let x = i.g[1] + p[0];
        let y = i.g[2] + p[1];
        let z = i.g[3] + p[2];
        let s = i.g[13] + ((p[0] * i.g[5] + p[1] * i.g[6]) + p[2] * i.g[7]);
        var t = s * i.g[8];
        let ax = x - t * i.g[5];
        let ay = y - t * i.g[6];
        let az = z - t * i.g[7];
        t = t + root((ax * ax + ay * ay) + az * az) * i.g[14];
        if t < i.g[9] { t = i.g[9]; }
        if t > i.g[10] { t = i.g[10]; }
        let mx = x - t * i.g[5];
        let my = y - t * i.g[6];
        let mz = z - t * i.g[7];
        let grow = t * i.g[11];
        let n = ((i.g[0] + (2.0 * ((i.g[1] * p[0] + i.g[2] * p[1]) + i.g[3] * p[2]) + ((p[0] * p[0] + p[1] * p[1]) + p[2] * p[2]))) + t * (t * i.g[12] - 2.0 * s)) - grow * (2.0 * i.g[4] + grow);
        return n * core::exact_rcp(root((mx * mx + my * my) + mz * mz) + (i.g[4] + grow));
    }
    let x = (i.g[0] * p[0] + i.g[1] * p[1]) + i.g[2] * p[2];
    let y = (i.g[3] * p[0] + i.g[4] * p[1]) + i.g[5] * p[2];
    let z = (i.g[6] * p[0] + i.g[7] * p[1]) + i.g[8] * p[2];
    if i.shape == BLOCK {
        let a = largest_of(i.g[9] + x, i.g[12] - x);
        let b = largest_of(i.g[10] + y, i.g[13] - y);
        let c = largest_of(i.g[11] + z, i.g[14] - z);
        let m = largest_of(largest_of(a, b), c);
        if m <= 0.0 { return m - i.g[15]; }
        let u: f32[3] = [largest_of(a, 0.0), largest_of(b, 0.0), largest_of(c, 0.0)];
        let all = (u[0] * u[0] + u[1] * u[1]) + u[2] * u[2];
        if i.g[15] <= 0.0 { return root(all); }
        let way: f32[3] = [x, y, z];
        var n = i.g[16];
        for k in 0..3 {
            let side = (i.sides >> (2 * k)) & 3;
            if side == 0 { continue; }
            let from = if side == 1 { i.g[9 + k] } else { i.g[12 + k] };
            let step = if side == 1 { way[k] } else { -way[k] };
            let there = from + step;
            n = n + ((2.0 * from * step + step * step) + (u[k] - there) * (u[k] + there));
        }
        return n * core::exact_rcp(root(all) + i.g[15]);
    }
    let n = i.g[9] + (2.0 * (i.g[10] * x + i.g[11] * z) + (x * x + z * z));
    if i.shape == TUBE {
        let u = i.g[10] + x;
        let v = i.g[11] + z;
        let c = largest_of(largest_of(i.g[12] + y, i.g[13] - y), 0.0);
        let step = i.g[15] * y;
        let there = i.g[16] + step;
        return (n + ((2.0 * i.g[16] * step + step * step) + (c - there) * (c + there))) * core::exact_rcp(root((u * u + v * v) + c * c) + i.g[14]);
    }
    let e = n * core::exact_rcp(largest_of(i.g[12] + root(largest_of(i.g[12] * i.g[12] + n, 0.0)), 0.000001));  // a ring
    let u = i.g[13] + e;
    let v = i.g[15] + y;
    return (i.g[14] + (2.0 * i.g[13] * e + e * e) + (2.0 * i.g[15] * y + y * y)) * core::exact_rcp(root(u * u + v * v) + i.g[16]);
}

// What the world is at a place while its edits are gone through one after the other. The parts of one edit are joined first.
struct Mix {
    d: f32 = 0.0, recipe: u32 = 0, part: f32 = 1267650600228229401496703205376.0, plane: f32 = 0.0,
    // Only here, for rays: how steep the value is at most, and up to where nothing unforeseen happens (at the rim of Flatten the
    // ground can suddenly be higher).
    steep: f32 = 1.0, free: f32 = 1267650600228229401496703205376.0,
    b: f32 = 0.0,              // only here: how far the shape of the last operation was
    group: u32 = 0,            // the piece that is gone through now; 0: the ground
    done: f32 = 1267650600228229401496703205376.0, done_recipe: u32 = 0,       // the smallest value of the pieces that are over
}
// Pieces (docs/plans/ws3-pieces.md): the ground and every piece have a sum of their own, and the smallest value is the world. Where a place is as deep
// (or 4 cells and more) in two of them, the smaller number of the recipe counts, so the answer does not depend on which piece came first.
let AIR: f32 = 536870912.0;    // a piece begins with this
fn over(m: Mix&) { if m.d < -4.0 { m.d = -4.0; }  if m.d < m.done || m.d == m.done && m.recipe < m.done_recipe { m.done = m.d; m.done_recipe = m.recipe; } }
fn next_group(m: Mix&, group: u32) { over(m); m.d = AIR; m.recipe = 0; m.group = group; }
fn all_groups(m: Mix&) { if m.group == 0 { return; } over(m); m.d = m.done; m.recipe = m.done_recipe; }      // after the last edit

// Two surfaces that meet, joined with a round fillet of radius r. It is exactly as wide as r: farther away nothing changes.
fn joined(a: f32, b: f32, r: f32) -> f32 {
    let lo = if b < a { b } else { a };
    let hi = if b < a { a } else { b };
    if hi >= r || r <= 0.0 { return lo; }
    let u = r - lo;
    let t = r - hi;
    return lo - t * t * core::exact_rcp(root(u * u + t * t) + u);
}
fn mix_in(m: Mix&, i: const Item&, p: const f32[3]&) {
    if i.group != m.group { next_group(m, i.group); }
    if i.shape == PLANE { m.plane = i.g[3] + ((i.g[0] * p[0] + i.g[1] * p[1]) + i.g[2] * p[2]); } else if i.shape != END {
        let s = shape_distance(i, p);
        if s < m.part { m.part = s; }
    }
    if !i.last { return; }
    let b = m.part;
    m.b = b;
    m.part = 1267650600228229401496703205376.0;
    if i.op == ADD {
        if b < 0.0 || b < m.d { m.recipe = i.recipe; }                 // the newer one wins where it is; in a fillet the nearer one
        let d = joined(m.d, b, i.blend);
        if i.blend > 0.0 { round_off(m, m.d, b, i.blend, d); }
        m.d = d;
    } else if i.op == REMOVE {
        let d = joined(-m.d, b, i.blend);
        if i.blend > 0.0 { round_off(m, -m.d, b, i.blend, d); }
        m.d = -d;
    } else if i.op == PAINT {
        if b < 0.0 { m.recipe = i.recipe; }
    } else if i.op == FLATTEN {
        if m.d >= AIR { return; }              // a piece with nothing in it yet
        watch(m, i, b);
        if b >= 0.0 { return; }
        let t = if i.blend > 0.0 { clamp01(-b * core::exact_rcp(i.blend)) } else { 1.0 };             // soft towards the rim of the brush
        let near = clamp01(2.0 - size_of(m.d) * i.g[4]);
        let k = i.strength * (t * t * (3.0 - 2.0 * t)) * near;
        let d = m.d * (1.0 - k) + m.plane * k;
        if d < 0.0 && m.d >= 0.0 && i.recipe != 0 { m.recipe = i.recipe; }
        m.d = d;
    }
}
// The same operation on what is solid. `m`: everything together, after it; `before`: before it. `s`: only what is solid, before it; gives it after it.
// A liquid takes the place of what was there, so for what is solid it is like Remove. Without liquids both are always equal.
fn mix_solid(m: const Mix&, before: f32, s: f32, i: const Item&, flows: bool) -> f32 {
    let b = m.b;
    if i.op == ADD { return if !flows { joined(s, b, i.blend) } else if -b > s { -b } else { s }; }
    if i.op == REMOVE { return -joined(-s, b, i.blend); }
    if i.op == PAINT {                         // from one to the other, without another form
        if flows { return if -b > s { -b } else { s }; }
        let both = if b > before { b } else { before };
        return if both < s { both } else { s };
    }
    if i.op == FLATTEN {
        if b >= 0.0 { return s; }
        let t = if i.blend > 0.0 { clamp01(-b * core::exact_rcp(i.blend)) } else { 1.0 };
        let k = i.strength * (t * t * (3.0 - 2.0 * t)) * clamp01(2.0 - size_of(s) * i.g[4]);
        let d = s * (1.0 - k) + m.plane * k;
        return if flows && d < s { s } else { d };                     // a liquid fills nothing with something solid
    }
    return s;
}
// Where two surfaces run nearly the same way, a fillet sticks out beyond both of them. So its surface can be nearer than a and b say:
// it lies where (r - a)² + (r - b)² = r², and on the way there both shrink by not more than the way. d: a and b joined.
fn round_off(m: Mix&, a: f32, b: f32, r: f32, d: f32) {
    var known = a;                             // what was sure before counts, not only the value
    if a > 0.0 { known = a / m.steep; if m.free < known { known = m.free; } }
    let lo = if b < known { b } else { known };
    let hi = if b < known { known } else { b };
    var sure = lo;
    if lo < 0.0 { if hi >= r { return; } sure = -lo; }         // beyond the surface: the fillet only adds to that
    else if d < 0.0 { sure = d * -0.7071; }    // in the fillet: there the value changes by up to the root of 2 for each cell
    else {
        if hi - lo >= r { return; }
        sure = 0.5 * (root(2.0 * r * r - (hi - lo) * (hi - lo)) - (r - lo) - (r - hi));
    }
    if sure < m.free { m.free = sure; }
}
// Flatten lifts or cuts the ground only inside of its brush, so close to its rim the value outside says nothing about what is behind it.
fn watch(m: Mix&, i: const Item&, b: f32) {
    let to = m.plane - m.d;
    let there = if to < 0.0 { -to } else { to };
    let d = size_of(m.d);
    // Ground and plane on the same side: the sign changes only where one of them does.
    if (m.plane > 0.0) == (m.d > 0.0) {
        let p = size_of(m.plane);
        if b < 0.0 {
            // What was there before is still there beside the brush. Well inside of a brush of full strength only the plane is left of it.
            var known = d / m.steep;
            if i.strength >= 1.0 { let inside = lesser(-b - i.blend, core::exact_rcp(i.g[4]) - d); if inside > known { known = inside; } }
            if known < m.free { m.free = known; }
            if there * i.g[4] > m.steep { m.steep = there * i.g[4]; }
        }
        if p < m.free { m.free = p; }
        return;
    }
    if b >= 0.0 { if b < m.free { m.free = b; } return; }
    let soft = i.blend > -b;
    let steep = 1.0 + there * (i.g[4] + (if soft { 1.5 / i.blend } else { 0.0 }));
    if steep > m.steep { m.steep = steep; }
    if !soft && -b < m.free { m.free = -b; }
    let far = d - 2.0 / i.g[4];                // beyond this distance it does nothing
    if far > 0.0 && far < m.free { m.free = if far > d / steep { far } else { d / steep }; }
}
