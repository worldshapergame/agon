// src/world/terrain.goose (WS3): the endless landscape as a formula: a list of layers of noise, run by a small interpreter. The
// second half of this file is the same as shaders/world/terrain.glsl, operation by operation; tests/world/halves compares them.
// Plan: docs/plans/ws3-exact-edits-terrain-regions.md §2 and §3.
import binary;
import core;
import data;
import .number;
namespace world;

// ── The data kind `terrain`: files in mods/<mod>/terrain/ (docs/MODDING.md §11) ─────────

struct LayerData {                             // lengths in metres
    noise: u8[..16] = "smooth",                // smooth, ridge, billow, valley, terrace, warp, rough, stones
    size: f32 = 100.0, height: f32 = 10.0,
    width: f32 = 0.25,                         // valley: how wide; terrace: share of a step that is cliff; stones: size against their spacing
    patch: f32 = 0.0, share: f32 = 1.0,        // only in patches of this size, which cover this share of the land
    where: data::Formula = data::Formula { .. },   // 0 to 1, from `slope` (1: 45 degrees) and `height` (metres)
    material: u8[..48] = "",                   // of stones
}
struct CoverData {                             // the first line that fits says what the ground is made of
    material: u8[..48] = "", depth: f32 = 1.0e9, above: f32 = -1.0e9, below: f32 = 1.0e9,
    flatter: f32 = 1.0e9, steeper: f32 = 0.0,  // slope: 1 is 45 degrees
    band: f32 = 0.0, share: f32 = 1.0,         // layers of rock: every `band` metres of height, this share of it
}
struct CaveData { size: f32 = 60.0, radius: f32 = 2.5, above: f32 = -1.0e9, below: f32 = 1.0e9, patch: f32 = 0.0, share: f32 = 1.0 }
struct Style {
    name: u8[..48] = "", layers: LayerData[..24] = [], covers: CoverData[..16] = [], caves: CaveData[..4] = [],
    material: u8[..48] = "granite",            // where no cover fits
    water_level: f32 = -1.0e9, water: u8[..48] = "water",
}
fn describe(row: const Style&, field: const u8[:]) -> data::Field {
    let metres = data::Unit.Metre;
    if field == "layers.size" { return data::Field { unit: metres, lo: 0.01, hi: 1.0e8, log_scale: true, group: "Shape", help: "Distance from one hill to the next" }; }
    if field == "layers.height" { return data::Field { unit: metres, lo: 0.001, hi: 1.0e6, log_scale: true, group: "Shape", help: "How high the layer rises, or how far it bends the others" }; }
    if field == "layers.width" { return data::Field { unit: data::Unit.Share, lo: 0.01, hi: 1.0, group: "Shape", help: "Valley: how wide. Terrace: how much of a step is cliff. Stones: how close" }; }
    if field == "layers.patch" || field == "caves.patch" { return data::Field { unit: metres, lo: 0.0, hi: 1.0e8, group: "Where", help: "Only in patches of about this size; 0: everywhere" }; }
    if field == "layers.share" || field == "caves.share" { return data::Field { unit: data::Unit.Share, lo: 0.0, hi: 1.0, group: "Where", help: "How much of the land the patches cover" }; }
    if field == "caves.size" { return data::Field { unit: metres, lo: 1.0, hi: 1.0e6, log_scale: true, group: "Caves", help: "How far tunnels lie apart" }; }
    if field == "caves.radius" { return data::Field { unit: metres, lo: 0.1, hi: 1.0e5, log_scale: true, group: "Caves", help: "Radius of the tunnels" }; }
    if field == "covers.depth" { return data::Field { unit: metres, lo: 0.0, hi: 1.0e9, group: "Ground", help: "How deep this material reaches" }; }
    if field == "covers.band" { return data::Field { unit: metres, lo: 0.0, hi: 1.0e6, group: "Ground", help: "Repeats every so many metres of height, like layers of rock; 0: does not" }; }
    if field == "covers.flatter" || field == "covers.steeper" { return data::Field { lo: 0.0, hi: 1.0e9, group: "Ground", help: "Only on slopes up to this, or from this on; 1 is 45 degrees" }; }
    if field == "water_level" { return data::Field { unit: metres, group: "Water", help: "Height of the endless sea" }; }
    return data::Field { unit: metres, .. };
}

// ── What the interpreter reads: flat records, the same bytes on the chip (shaders/world/layout.glsl) ───────────────

let SMOOTH: i32 = 0;  let RIDGE: i32 = 1;  let BILLOW: i32 = 2;  let VALLEY: i32 = 3;  let TERRACE: i32 = 4;  let WARP: i32 = 5;
let ROUGH: i32 = 6;   let STONES: i32 = 7;  let CAVE: i32 = 8;         // these three are asked at every place, not once per column

struct Lattice {                               // 16 words: a turned lattice of noise
    a: i32 = 0, b: i32 = 0, c: i32 = 0,        // lattice cells per 2^-fine cells, 1/2^32: along, across, up
    fine: i32 = 0, seed: u32 = 0,
    from: u32[9] = [0; 9],                     // where the lattice begins, for each axis: fraction, lower half, upper half
    fa: f32 = 0.0, fb: f32 = 0.0,              // a and b as decimals, per cell
}
struct Layer {                                 // 52 words
    kind: i32 = 0, coarsest: i32 = 0,          // coarsest: up to this level it is large enough to count
    table: i32 = -1, grid: i32 = 0,            // `where`: 17 x 17 values, read at the corners of cells of 2^grid; -1: none
    height: i32 = 0, rise: f32 = 0.0, down: f32 = 0.0,         // 1/256 cell; the same in cells; 1 / rise
    by: i32 = 0, sharp: f32 = 0.0, from: i32 = 0,              // valley and terrace: 256 / width; 1 / width; where the cliff begins, 1/2^30
    part: u32 = 0, shift: i32 = 0,             // terrace: 1 / height is part / 2^(32 + shift)
    patch_by: i32 = 0, patch_sharp: f32 = 0.0, patch_from: i32 = 0,    // only where the noise `other` is above patch_from; by 0: everywhere
    width: f32 = 0.0, above: f32 = 0.0, below: f32 = 0.0, across: f32 = 0.0, recipe: u32 = 0,     // across: size in cells
    main: Lattice = Lattice { .. }, other: Lattice = Lattice { .. },
}
struct Cover {                                 // 12 words, in cells
    recipe: u32 = 0, depth: f32 = 0.0, above: f32 = 0.0, below: f32 = 0.0, flatter: f32 = 0.0, steeper: f32 = 0.0,
    bands: f32 = 0.0, share: f32 = 1.0, ragged: f32 = 0.0, phase: f32 = 0.0, spare: u32[2] = [0; 2],
}
struct Known { name: u8[..48] = "", recipe: u32 = 0 }

fn lattice_of(size: f64, seed: u64, number: i64) -> Lattice {          // size in cells
    var l = Lattice { .. };
    var s = size;
    while s < 4.0 && l.fine < 15 { s = s * 2.0; l.fine += 1; }
    if s < 4.0 { s = 4.0; }
    let here = core::CellPos { x: number };
    let turn = (core::rand(seed, number, here, 1) as f64) / 4294967296.0 * 6.283185307179586;
    l.a = core::whole(4294967296.0 / s * core::exact_cos(turn), 2147483647.0) as i32;
    l.b = core::whole(4294967296.0 / s * core::exact_sin(turn), 2147483647.0) as i32;
    l.c = core::whole(4294967296.0 / s, 2147483647.0) as i32;
    let per = (1 << l.fine) as f64 / 4294967296.0;
    l.fa = (l.a * per) as f32;
    l.fb = (l.b * per) as f32;
    l.seed = core::rand(seed, number, here, 2);
    for k in 0..9 { l.from[k] = core::rand(seed, number, here, (3 + k) as u32); }
    return l;
}
fn level_of(height: f64) -> i32 {              // the coarsest level where so many cells are at least a quarter of a cell
    var level: i32 = -20;
    var least = 0.25 / 1048576.0;
    while level < 60 && least * 2.0 <= height { least = least * 2.0; level += 1; }
    return level;
}
let UNNAMED: u32 = 4094;                       // nobody has told which recipe a name is (`material`): the picture draws it grey. Not 0: that is air, and rays go through it
fn recipe_of(w: const World&, name: const u8[:]) -> u32 {
    for &k in w.known { if k.name == name { return k.recipe; } }
    return if w.style < w.styles.len { UNNAMED } else { 0 };   // the flat ground of a world without a style stays 0, "nothing": tests/render/door lays its scene on it
}

// Turns a style into the records. Every number is rounded here, once, in the same way on every device.
fn compile(w: World&, s: const Style&) {
    w.layers.clear();  w.covers.clear();  w.tables.clear();
    let to_cells = 16.0;
    var tallest = 1.0;
    for &l in s.layers { tallest = tallest + size_of(l.height) as f64 * to_cells; }
    w.table_from = -tallest as f32;
    w.table_by = (16.0 / (2.0 * tallest)) as f32;
    var top = tallest;                         // nothing of the landscape is higher than that
    for &l in s.layers { if kind_of(l.noise) == STONES { top = top + size_of(l.size) as f64 * to_cells; } }
    if top < 1.0e18 && top as! i64 + 2 > w.top { w.top = top as! i64 + 2; }
    var number: i64 = 1;
    var smallest = 1.0e30;                     // of the layers so far
    for stage in 0..4 {                        // the layers that are asked once per column, then 3D noise, stones, caves
        for &l in s.layers {
            let kind = kind_of(l.noise);
            if (if kind < ROUGH { 0 } else { kind - ROUGH + 1 }) != stage { continue; }
            number += 1;
            let height = l.height as f64 * to_cells;
            let size = (if l.size < 0.001 { 0.001 } else { l.size as f64 }) * to_cells;
            var r = Layer { kind: kind, across: size as f32, recipe: recipe_of(w, l.material) };
            r.height = core::whole(height * 256.0, 1073741824.0) as i32;
            if kind == TERRACE && r.height < 1 { r.height = if r.height < 0 { -r.height } else { 1 }; }
            r.rise = r.height * 0.00390625;
            r.down = if r.height == 0 { 0.0 } else { 1.0 / r.rise };
            r.coarsest = lower(level_of(size_of(r.rise)), level_of(size * 0.5));
            r.width = if l.width < 0.01 { 0.01 } else if l.width > 1.0 { 1.0 } else { l.width };
            r.by = core::whole(256.0 / (r.width as f64), 32767.0) as i32;
            r.sharp = r.by * 0.00390625;
            r.from = (((ONE << 8) / r.by) >> 16) as i32;                               // width of the cliff, 1/2^30
            r.from = 1073741824 - r.from;
            var step = r.height as i64;
            while step > 1 { step = step >> 1; r.shift += 1; }
            if r.height > 0 { r.part = (((1 as u64 << (32 + r.shift)) - 1) / (r.height as u64)) as u32; }
            r.main = lattice_of(size, w.seed, number * 2);
            r.other = lattice_of(if kind == WARP || l.patch <= 0.0 { size } else { l.patch as f64 * to_cells }, w.seed, number * 2 + 1);
            if kind != WARP { patches(r, l.patch, l.share); }
            if l.where.code.len > 0 {
                r.table = w.tables.len as i32;
                r.grid = level_of(smallest) - 6;                                       // 1/256 of the smallest shape before this layer
                for i in 0..17 { for k in 0..17 {
                    let slope = if i == 16 { 1.0e6 } else { i as f64 / (16 - i) };
                    let at = (-tallest + 2.0 * tallest * k / 16.0) / to_cells;
                    let inputs: f64[2] = [slope, at];
                    w.tables.push(clamp01(data::value(l.where, inputs) as f32));
                } }
            }
            if kind < ROUGH && size < smallest { smallest = size; }
            w.layers.push(r);
        }
        if stage == 0 { w.columns = w.layers.len; }
    }
    for &c in s.caves {
        number += 1;
        var r = Layer { kind: CAVE, rise: c.radius * 16.0, above: c.above * 16.0, below: c.below * 16.0, across: c.size * 16.0 };
        r.coarsest = level_of(c.radius as f64 * to_cells);
        r.main = lattice_of(c.size as f64 * to_cells, w.seed, number * 2);
        r.other = lattice_of(c.size as f64 * to_cells * 0.83, w.seed, number * 2 + 1);
        patches(r, c.patch, c.share);
        w.layers.push(r);
    }
    for &c in s.covers {
        w.covers.push(Cover {
            recipe: recipe_of(w, c.material), depth: c.depth * 16.0, above: c.above * 16.0, below: c.below * 16.0,
            flatter: c.flatter, steeper: c.steeper, bands: if c.band > 0.0 { 1.0 / (c.band * 16.0) } else { 0.0 }, share: c.share,
            ragged: if c.band > 0.0 { c.band * 2.0 } else { 24.0 }, phase: (core::rand(w.seed, w.covers.len, core::CellPos { .. }, 77) >> 8) * TINY, .. });
    }
    w.covers.push(Cover { recipe: recipe_of(w, s.material), depth: 1.0e30, above: -1.0e30, below: 1.0e30, flatter: 1.0e30, .. });
    w.rag = lattice_of(80.0, w.seed, 1);
    w.version += 1;
    store(w);
}
fn store(w: World&) {                          // into the memory that the chip reads
    let words = w.layers.len * 52 + w.covers.len * 12 + w.tables.len;
    if w.land_words > 0 { leave(w, w.land_at, w.land_words); }
    w.land_at = room(w, words);
    w.land_words = words;
    var bytes: u8[>..] = [];
    bytes.append(bytes_of(w.layers));
    bytes.append(bytes_of(w.covers));
    bytes.append(bytes_of(w.tables));
    put_bytes(w, w.land_at, bytes);
    put(w, 0, w.version);
    put(w, 1, w.layers.len as u32);
    put(w, 2, w.columns as u32);
    put(w, 3, w.covers.len as u32);
    put(w, 4, w.land_at as u32);
    put(w, 5, (w.land_at + w.layers.len * 52) as u32);
    put(w, 6, (w.land_at + w.layers.len * 52 + w.covers.len * 12) as u32);
    put(w, 7, w.table_from);
    put(w, 8, w.table_by);
    let rag = [w.rag];
    put_bytes(w, 16, bytes_of(rag));
}
fn lower(a: i32, b: i32) -> i32 { return if a < b { a } else { b }; }
fn kind_of(noise: const u8[:]) -> i32 {
    if noise == "ridge" { return RIDGE; }
    if noise == "billow" { return BILLOW; }
    if noise == "valley" { return VALLEY; }
    if noise == "terrace" { return TERRACE; }
    if noise == "warp" { return WARP; }
    if noise == "rough" { return ROUGH; }
    if noise == "stones" { return STONES; }
    return SMOOTH;
}
// Values of the noise are not equally frequent: this curve gives the asked share of the land to about 1/100.
fn patches(r: Layer&, size: f32, share: f32) {
    if size <= 0.0 || share >= 1.0 { return; }
    let x = 1.0 - 2.0 * clamp01(share) as f64;
    let x3 = x * x * x;
    let from = 0.66 * x + 0.1 * x3 + 0.24 * x3 * x3 * x3 * x * x;
    r.patch_by = 1024;
    r.patch_sharp = 4.0;
    r.patch_from = core::whole((from - 0.125) * 1073741824.0, 2147483647.0) as i32;
}

// ── The interpreter ─────────────────────────────────────────────────────────────────────
// Everything from here on must stay equal to shaders/world/terrain.glsl, down to the order of every sum.
//
// No large number ever becomes a decimal. Every place has a reference: the next lower point of a grid that divides each
// lattice cell by 4096. There the noise is an exact whole number, and only the short way from there is calculated with
// decimals. So a mountain of 8 km is right to 2 micrometres, and two neighbouring pages always agree.

let TINY: f32 = 0.000000059604644775390625;            // 1/2^24
let LEAST: f32 = 0.00000000023283064365386962890625;   // 1/2^32

struct Split { q: i64 = 0, d: f32 = 0.0 }      // a value: q / 2^46 at the reference, and d for the way from there
fn value(s: Split) -> f32 { return wide(s.q) * PER46 + s.d; }
fn times(a: Split, b: Split) -> Split {
    return Split { q: mul46(a.q, b.q), d: (wide(a.q) * PER46) * b.d + ((wide(b.q) * PER46) * a.d + a.d * b.d) };
}
fn held(q: i64, d: f32) -> Split, bool {       // brought into the range 0 to 1; true: it was inside
    let t = if q < 0 { 0 } else if q > ONE { ONE } else { q };
    let off = wide(q - t) * PER46 + d;
    let low = -(wide(t) * PER46);
    let top = wide(ONE - t) * PER46;
    if off <= low { return Split { q: t, d: low }, false; }
    if off >= top { return Split { q: t, d: top }, false; }
    return Split { q: t, d: off }, true;
}
fn soft(s: Split) -> Split, f32 {              // 3 t^2 - 2 t^3, and how steep it is
    let f = wide(s.q) * PER46;
    let v = f + s.d;
    return Split { q: mul46(mul46(s.q, s.q), 3 * ONE - 2 * s.q), d: s.d * (6.0 * f * (1.0 - f) + s.d * ((3.0 - 6.0 * f) - 2.0 * s.d)) }, 6.0 * v * (1.0 - v);
}

struct Mark { cell: i64 = 0, part: u32 = 0, rest: i32 = 0 }            // place in a lattice: cell, 1/2^32, 1/2^47

fn finer(cell: i64, sub: i32, fine: i32) -> i64, i32 {
    return wrapping((cell as! u64 << fine) as! i64, sub >> (15 - fine)), (sub << fine) & 32767;
}
fn turned(p: i64, r: i32, a: i32, q: i64, s: i32, b: i32, from: const u32[9]&, axis: i64) -> Mark {       // p a + q b; r and s: below one step
    let pw, pf = scaled(p, a);
    let qw, qf = scaled(q, b);
    let small = r as i64 * a + s as i64 * b;
    let sum = (pf as i64 + qf) + (small >> 15) + from[axis * 3];
    let begin = (from[axis * 3 + 1] | (from[axis * 3 + 2] as u64 << 32)) as! i64;
    return Mark { cell: wrapping(wrapping(pw, qw), wrapping(begin, sum >> 32)), part: sum as! u32, rest: (small & 32767) as i32 };
}
fn mark_u(l: const Lattice&, at: const Spot&) -> Mark {
    let px, rx = finer(at.cell[0], at.sub[0], l.fine);
    let pz, rz = finer(at.cell[2], at.sub[2], l.fine);
    return turned(px, rx, l.a, pz, rz, l.b, l.from, 0);
}
fn mark_v(l: const Lattice&, at: const Spot&) -> Mark {
    let px, rx = finer(at.cell[0], at.sub[0], l.fine);
    let pz, rz = finer(at.cell[2], at.sub[2], l.fine);
    return turned(pz, rz, l.a, px, rx, -l.b, l.from, 1);
}
fn mark_w(l: const Lattice&, at: const Spot&) -> Mark {
    let py, ry = finer(at.cell[1], at.sub[1], l.fine);
    return turned(py, ry, l.c, 0, 0, 0, l.from, 2);
}

struct Axis { cell: i64 = 0, t: u32 = 0, at: f32 = 0.0, step: f32 = 0.0, bend: f32 = 0.0 }
fn axis(m: Mark, way: f32) -> Axis {           // way: from the mark to the place, in lattice cells
    let s = ((m.part & 1048575) * LEAST + m.rest * 0.00000000000000710542735760100185871124267578125) + way;
    let j = floor_of(s * 4096.0);
    let w = s - j * 0.000244140625;     // from the reference to the place: below 1/4096
    let n = (m.part >> 20) as i32 + j;
    let k = (n & 4095) as u32;
    let f = k as f32 * 0.000244140625;
    let g = f * (1.0 - f);
    let v = f + w;
    let h = v * (1.0 - v);
    // 6 f^5 - 15 f^4 + 10 f^3 at the reference: exact in 1/2^60, the upper 32 bits of that are kept.
    let t = ((((k * k) as u64 * (167772160 - k * 61440 + k * k * 6)) * k) >> 28) as u32;
    return Axis {
        cell: wrapping(m.cell, n >> 12), t: t, at: t * LEAST,
        step: w * (30.0 * g * g + w * (30.0 * g * (1.0 - 2.0 * f) + w * (10.0 - 60.0 * g))), bend: 30.0 * h * h,
    };
}

fn line(cell: i64, step: i64, axis: i64) -> u32 {      // one axis of a corner; the sum over the axes names the corner
    let c = wrapping(cell, step);
    let lo = c as! u32;
    let hi = (c >> 32) as! u32;
    return if axis == 0 { lo * 0x973f7987 + hi * 0x85ebca77 } else if axis == 1 { lo * 0xe7a46309 + hi * 0x27d4eb2f } else { lo * 0x77216e9f + hi * 0xd3a2646d };
}
fn corner(h: u32) -> i32 { return core::calm(h) as! i32 >> 1; }        // from -1 to 1, in 1/2^30
fn corner_f(c: i32) -> f32 { return (c >> 6) * TINY; }
fn between30(a: i32, b: i32, t: u32) -> i64 { return (a as i64 << 32) + (b as i64 - a) * t; }          // in 1/2^62

struct Noise { v: Split = Split { .. }, x: f32 = 0.0, z: f32 = 0.0 }   // a value from -1 to 1, and its change per cell of level 0
fn noise(l: const Lattice&, at: const Spot&, x: f32, z: f32, level: i32) -> Noise {
    let cell = power(level);
    let u = axis(mark_u(l, at), (x * l.fa + z * l.fb) * cell);
    let v = axis(mark_v(l, at), (z * l.fa - x * l.fb) * cell);
    let hu0 = l.seed + line(u.cell, 0, 0);
    let hu1 = l.seed + line(u.cell, 1, 0);
    let hv0 = line(v.cell, 0, 1);
    let hv1 = line(v.cell, 1, 1);
    let ca = corner(hu0 + hv0);  let cb = corner(hu1 + hv0);  let cc = corner(hu0 + hv1);  let cd = corner(hu1 + hv1);
    let va = corner_f(ca);  let vb = corner_f(cb);  let vc = corner_f(cc);  let vd = corner_f(cd);
    let k = ((va - vb) - vc) + vd;
    let bu = (vb - va) + v.at * k;
    let bv = (vc - va) + u.at * k;
    let su = u.bend * (bu + v.step * k);
    let sv = v.bend * (bv + u.step * k);
    return Noise {
        v: Split { q: between(between30(ca, cb, u.t), between30(cc, cd, u.t), v.t) >> 16, d: u.step * bu + (v.step * bv + u.step * v.step * k) },
        x: su * l.fa - sv * l.fb, z: su * l.fb + sv * l.fa,
    };
}
struct Noise3 { v: Split = Split { .. }, x: f32 = 0.0, y: f32 = 0.0, z: f32 = 0.0 }
fn noise3(l: const Lattice&, at: const Spot&, p: const f32[3]&, level: i32) -> Noise3 {
    let cell = power(level);
    let up = l.c * power(l.fine - 32);
    let u = axis(mark_u(l, at), (p[0] * l.fa + p[2] * l.fb) * cell);
    let v = axis(mark_v(l, at), (p[2] * l.fa - p[0] * l.fb) * cell);
    let w = axis(mark_w(l, at), p[1] * up * cell);
    let hu0 = l.seed + line(u.cell, 0, 0);
    let hu1 = l.seed + line(u.cell, 1, 0);
    let hv0 = line(v.cell, 0, 1);  let hv1 = line(v.cell, 1, 1);
    let hw0 = line(w.cell, 0, 2);  let hw1 = line(w.cell, 1, 2);
    let c0 = corner(hu0 + hv0 + hw0);  let c1 = corner(hu1 + hv0 + hw0);  let c2 = corner(hu0 + hv1 + hw0);  let c3 = corner(hu1 + hv1 + hw0);
    let c4 = corner(hu0 + hv0 + hw1);  let c5 = corner(hu1 + hv0 + hw1);  let c6 = corner(hu0 + hv1 + hw1);  let c7 = corner(hu1 + hv1 + hw1);
    let v0 = corner_f(c0);  let v1 = corner_f(c1);  let v2 = corner_f(c2);  let v3 = corner_f(c3);
    let v4 = corner_f(c4);  let v5 = corner_f(c5);  let v6 = corner_f(c6);  let v7 = corner_f(c7);
    let kuv = ((v3 - v2) - v1) + v0;
    let kuw = ((v5 - v4) - v1) + v0;
    let kvw = ((v6 - v4) - v2) + v0;
    let k = (((v7 - v6) - v5) + v4) - kuv;
    let cuv = kuv + w.at * k;                  // how the value changes in two directions at once, at the reference
    let cuw = kuw + v.at * k;
    let cvw = kvw + u.at * k;
    let bu = (v1 - v0) + (v.at * kuv + w.at * cuw);
    let bv = (v2 - v0) + (u.at * kuv + w.at * cvw);
    let bw = (v4 - v0) + (u.at * kuw + v.at * cvw);
    let su = u.bend * (bu + (v.step * cuv + w.step * (cuw + v.step * k)));
    let sv = v.bend * (bv + (u.step * cuv + w.step * (cvw + u.step * k)));
    let sw = w.bend * (bw + (u.step * cuw + v.step * (cvw + u.step * k)));
    let low = between(between30(c0, c1, u.t), between30(c2, c3, u.t), v.t);
    let top = between(between30(c4, c5, u.t), between30(c6, c7, u.t), v.t);
    return Noise3 {
        v: Split { q: between(low, top, w.t) >> 16, d: u.step * bu + (v.step * (bv + u.step * cuv) + w.step * (bw + (u.step * cuw + v.step * (cvw + u.step * k)))) },
        x: su * l.fa - sv * l.fb, y: sw * up, z: su * l.fb + sv * l.fa,
    };
}

// How much of a layer is there: `patch` and `where`.
struct Share { v: Split = Split { .. }, x: f32 = 0.0, z: f32 = 0.0 }
fn patch(l: const Layer&, at: const Spot&, x: f32, z: f32, level: i32) -> Share {
    let n = noise(l.other, at, x, z, level);
    let t, inside = held(((n.v.q - (l.patch_from as i64 << 16)) * l.patch_by) >> 8, n.v.d * l.patch_sharp);
    let s, steep = soft(t);
    let by = if inside { steep * l.patch_sharp } else { 0.0 };
    return Share { v: s, x: by * n.x, z: by * n.z };
}
fn look(w: const World&, table: i32, slope: f32, high: f32) -> f32 {
    let s = clamp01(slope * core::exact_rcp(1.0 + slope)) * 16.0;
    let h = clamp01((high - w.table_from) * w.table_by * 0.0625) * 16.0;
    let i = if s >= 15.0 { 15 } else { floor_of(s) };
    let k = if h >= 15.0 { 15 } else { floor_of(h) };
    let a = s - i;
    let b = h - k;
    let at = table + i * 17 + k;
    let v0 = w.tables[at] + b * (w.tables[at + 1] - w.tables[at]);
    let v1 = w.tables[at + 17] + b * (w.tables[at + 18] - w.tables[at + 17]);
    return v0 + a * (v1 - v0);
}
// The values of `where` for a small frame: calculated at the corners of a wide cell, and even in between. So the ground stays
// smooth although slopes are decimals.
struct Even { q: i64 = 0, x: f32 = 0.0, z: f32 = 0.0, xz: f32 = 0.0 }  // at the corner of the frame; change per cell of the frame's level
struct Evens { of: Even[24] = [Even { .. }; 24] }
// Only where a wide fillet asks for the distance to ground that is far away: what every layer adds along one upright line, so
// that small ones can fade out with the distance. From far a landscape is smooth.
struct Parts { rise: f32[24] = [0.0; 24], x: f32[24] = [0.0; 24], z: f32[24] = [0.0; 24] }             // cells of the frame's level; slopes
fn fade(d: f32, size: f32) -> f32 {            // how much shapes of this size still matter at the distance d; both in cells of the frame's level
    return clamp01(2.0 - (d - 4.0) * core::exact_rcp(if size > 8.0 { size * 0.5 } else { 4.0 }));
}

// The ground along one upright line of a frame.
struct Column {
    whole: i64 = 0, low: f32 = 0.0,            // how far the corner of the frame lies above the ground here: 1/2^20 cell, minus cells of the frame's level
    x: f32 = 0.0, z: f32 = 0.0,                // how the ground rises along x and z
    slope: f32 = 0.0, high: f32 = 0.0,         // 1: 45 degrees; height of the ground in cells of level 0
    rag: f32 = 0.0,                            // -1 to 1
}

fn walk(w: const World&, f: const Frame&, x: f32, z: f32, upto: i64, evens: const Evens&, even: bool, keep: bool, parts: Parts&) -> Column {
    let cell = power(f.level);
    let per = power(-f.level);
    var at = f.at;                             // where the lattices are asked: `warp` moves it
    var px = x;
    var pz = z;
    var j0: f32 = 1.0;                         // how that place moves when x and z move
    var j1: f32 = 0.0;
    var j2: f32 = 0.0;
    var j3: f32 = 1.0;
    var high: i64 = 0;                         // height of the ground: 1/2^20 cell,
    var low: f32 = 0.0;                        // and cells of the frame's level
    var sx: f32 = 0.0;
    var sz: f32 = 0.0;
    for i in 0..upto {
        let l .= w.layers[i];
        if keep { parts.rise[i] = 0.0; parts.x[i] = 0.0; parts.z[i] = 0.0; }
        if f.detail > l.coarsest { continue; }
        let bx0 = sx;
        let bz0 = sz;
        var s = Share { v: Split { q: ONE, .. }, .. };
        if l.patch_by != 0 { s = patch(l, at, px, pz, f.level); }
        if l.table >= 0 {
            var t = Split { .. };
            if even && f.level + 3 <= l.grid {
                let e .= evens.of[i];
                t = Split { q: e.q, d: x * e.x + (z * e.z + x * z * e.xz) };
            } else { t.d = look(w, l.table, root(sx * sx + sz * sz), wide(high) * 0.00000095367431640625 + low * cell); }
            let v = value(t);
            s = Share { v: times(s.v, t), x: s.x * v, z: s.z * v };
        }
        let share = value(s.v);
        if share <= 0.0 { continue; }
        let n = noise(l.main, at, px, pz, f.level);
        if l.kind == WARP {
            let m = noise(l.other, at, px, pz, f.level);
            let nv = times(n.v, s.v);
            let mv = times(m.v, s.v);
            let nh = times_height(nv.q, l.height);
            let mh = times_height(mv.q, l.height);
            at = moved(at, [nh >> 5, 0, mh >> 5]);
            px = px + ((nh & 31) * 0.00000095367431640625 + nv.d * l.rise) * per;
            pz = pz + ((mh & 31) * 0.00000095367431640625 + mv.d * l.rise) * per;
            let rise = l.rise * share;
            let ax = 1.0 + n.x * rise;
            let az = n.z * rise;
            let bx = m.x * rise;
            let bz = 1.0 + m.z * rise;
            let k0 = ax * j0 + az * j2;
            let k1 = ax * j1 + az * j3;
            let k2 = bx * j0 + bz * j2;
            let k3 = bx * j1 + bz * j3;
            j0 = k0; j1 = k1; j2 = k2; j3 = k3;
            continue;
        }
        var v = n.v;
        var turn: f32 = 1.0;                   // how the value of the layer changes with the noise
        if l.kind == TERRACE {
            // The height so far is cut into steps; the noise moves their edges up and down by up to half a step.
            let swing = high + (times_height(n.v.q, l.height) >> 1);
            let way = (low + n.v.d * l.rise * per * 0.5) * cell * l.down;              // in steps
            let coarse = ((swing >> 12) as! u32 ^ 0x80000000) % (l.height as! u32);
            let big = coarse as i64 * l.part;
            let t = (if l.shift >= 14 { big >> (l.shift - 14) } else { big << (14 - l.shift) }) + ((((swing & 4095) * l.part) << 2) >> l.shift);
            let j = floor_of(wide(t) * PER46 + way);
            if j == 0 {
                let e, inside = held(((t - (l.from as i64 << 16)) * l.by) >> 8, way * l.sharp);
                let q, steep = soft(e);
                v = Split { q: q.q - t, d: q.d - way };
                turn = (if inside { steep * l.sharp } else { 0.0 }) - 1.0;
            } else if j > 0 {                  // the edge of a step lies between the reference and here
                let r = wide(t - j * ONE) * PER46 + way;
                let e = clamp01((r - 1.0) * l.sharp + 1.0);
                v = Split { q: 0, d: e * e * (3.0 - 2.0 * e) - r };
                turn = 6.0 * e * (1.0 - e) * l.sharp - 1.0;
            } else {
                let r = wide((j + 1) * ONE - t) * PER46 - way;                         // from here to the end of this step
                let e = clamp01(r * l.sharp);
                v = Split { q: 0, d: r - e * e * (3.0 - 2.0 * e) };
                turn = 6.0 * e * (1.0 - e) * l.sharp - 1.0;
            }
            sx = sx + sx * turn * share;
            sz = sz + sz * turn * share;
            turn = turn * 0.5;
        } else if l.kind != SMOOTH {
            var sign: f32 = 1.0;
            if v.q < 0 { v = Split { q: -v.q, d: -v.d }; sign = -1.0; }
            let m = wide(v.q) * PER46;
            if m + v.d < 0.0 { v.d = -v.d - 2.0 * m; sign = -sign; }                   // the line where the noise is 0 lies between the reference and here
            if l.kind == RIDGE {               // (1 - |n|)^2
                let top = wide(ONE - v.q) * PER46;
                turn = -2.0 * (top - v.d) * sign;
                v = Split { q: mul46(ONE - v.q, ONE - v.q), d: v.d * (v.d - 2.0 * top) };
            } else if l.kind == VALLEY {       // the soft step of |n| / width, minus 1
                let t, inside = held((v.q * l.by) >> 8, v.d * l.sharp);
                let q, steep = soft(t);
                v = Split { q: q.q - ONE, d: q.d };
                turn = if inside { steep * l.sharp * sign } else { 0.0 };
            } else { turn = sign; }
        }
        let had = value(v);
        let gx = (turn * n.x * share + had * s.x) * l.rise;
        let gz = (turn * n.z * share + had * s.z) * l.rise;
        v = times(v, s.v);
        high = high + times_height(v.q, l.height);
        low = low + v.d * l.rise * per;
        sx = sx + (gx * j0 + gz * j2);
        sz = sz + (gx * j1 + gz * j3);
        if keep { parts.rise[i] = value(v) * l.rise * per; parts.x[i] = sx - bx0; parts.z[i] = sz - bz0; }
    }
    let tall: i64 = 1 << 42;
    let y = if f.at.cell[1] > tall { tall } else if f.at.cell[1] < -tall { -tall } else { f.at.cell[1] };
    return Column {
        whole: ((y << 20) + (f.at.sub[1] << 5)) - high, low: low, x: sx, z: sz, slope: root(sx * sx + sz * sz),
        high: wide(high) * 0.00000095367431640625 + low * cell, rag: 0.0,
    };
}

fn below(w: const World&, f: const Frame&) -> Column {         // the ground at the corner of a frame, for once
    let none = Evens { .. };
    var parts = Parts { .. };
    return walk(w, f, 0.0, 0.0, w.columns, none, false, false, parts);
}

// Once per frame, before `column`.
fn even_out(w: const World&, f: const Frame&, out: Evens&) {
    let none = Evens { .. };
    var parts = Parts { .. };
    for i in 0..w.layers.len {
        let l .= w.layers[i];
        if l.table < 0 || f.detail > l.coarsest || f.level + 3 > l.grid { continue; }
        let wide_one = frame_of(f.at, l.grid - 3, f.detail);           // a cell of 2^grid, as a frame
        var v: i64[4] = [0; 4];
        for k in 0..4 {
            let by = 1 as i64 << (15 + l.grid);
            let c = Frame { at: moved(wide_one.at, [(k & 1) * by, 0, (k >> 1) * by]), level: f.level, detail: f.detail };
            let g = walk(w, c, 0.0, 0.0, if i < w.columns { i } else { w.columns }, none, false, false, parts);
            v[k] = (look(w, l.table, g.slope, g.high) * 16777216.0) as! i64 << 22;
        }
        let u = part_of(f.at, wide_one.at, 0, l.grid);
        let w = part_of(f.at, wide_one.at, 2, l.grid);
        let k = wide(((v[0] - v[1]) - v[2]) + v[3]) * PER46;
        let by = power(f.level - l.grid);
        out.of[i] = Even {
            q: between(between(v[0], v[1], u), between(v[2], v[3], u), w),
            x: (wide(v[1] - v[0]) * PER46 + w * LEAST * k) * by, z: (wide(v[2] - v[0]) * PER46 + u * LEAST * k) * by, xz: k * by * by,
        };
    }
}
fn part_of(at: const Spot&, corner: const Spot&, k: i64, grid: i32) -> u32 {           // how far into a cell of 2^grid, in 1/2^32
    let parts = (wrapping(at.cell[k], -corner.cell[k]) << 15) + (at.sub[k] - corner.sub[k]);
    return (if grid <= 17 { parts << (17 - grid) } else { parts >> (grid - 17) }) as! u32;
}

fn column(w: const World&, f: const Frame&, evens: const Evens&, x: f32, z: f32, wide: bool, parts: Parts&) -> Column {
    var c = walk(w, f, x, z, w.columns, evens, true, wide, parts);
    // Also where cells are larger than its waves: from afar the share of each material is right. From cells of 128 km on it is left out:
    // the place in the noise would not fit into 32 bits, and every device makes something else of such a number.
    if f.level <= 20 { c.rag = value(noise(w.rag, f.at, x, z, f.level).v); }
    return c;
}

fn byte_of(h: u32, n: i64) -> f32 { return ((h >> (n * 8)) & 255) * 0.00392156862745098; }      // 0 to 1
fn fraction(m: Mark, way: f32) -> i32, f32 {   // for shapes that do not need every digit: whole lattice cells from the mark, and the rest
    let u = (m.part >> 8) * TINY;
    let r = way + (m.part & 255) * LEAST;
    let i = floor_of(u + r);
    return i, (u - i) + r;
}

// Distance to the ground at a place of the frame, in cells of its level, and what is there.
fn ground(w: const World&, f: const Frame&, evens: const Evens&, c: const Column&, p: const f32[3]&, far: bool, parts: const Parts&) -> f32, u32 {
    let cell = power(f.level);
    let per = power(-f.level);
    let scale = power(-20 - f.level);
    var whole = c.whole;
    var low = c.low;
    var above = (wide(whole) * scale - low) + p[1];                    // straight up from the ground
    let up = c.high + above * cell;            // height of the place in cells of level 0
    var lean = core::exact_rsq(1.0 + (c.x * c.x + c.z * c.z));         // 1 / steepness
    var gx = c.x;
    var gy: f32 = 0.0;
    var gz = c.z;
    var d = above * lean;
    if far && size_of(d) > 4.0 {
        let away = size_of(d);
        for i in 0..w.columns {
            let gone = 1.0 - fade(away, w.layers[i].across * per);
            if gone <= 0.0 { continue; }
            low = low - parts.rise[i] * gone;
            gx = gx - parts.x[i] * gone;
            gz = gz - parts.z[i] * gone;
        }
        above = (wide(whole) * scale - low) + p[1];
        lean = core::exact_rsq(1.0 + (gx * gx + gz * gz));
        d = above * lean;
    }
    var solid = d;                             // before stones and caves: how deep a place lies in the ground
    var recipe: u32 = 0;
    var stone = false;
    for i in w.columns..w.layers.len {
        let l .= w.layers[i];
        if f.detail > l.coarsest { continue; }
        let high = l.rise * per;
        if l.kind == CAVE {
            if d >= 4.0 || up > l.below || up < l.above { continue; }
            var radius = l.rise * (1.0 + 0.4 * c.rag);
            if l.patch_by != 0 { radius = radius * value(patch(l, f.at, p[0], p[2], f.level).v); }
            let a = noise3(l.main, f.at, p, f.level);
            let b = noise3(l.other, f.at, p, f.level);
            let least = 0.04 * (l.main.fa * l.main.fa + l.main.fb * l.main.fb);
            let da = value(a.v) * core::exact_rsq(a.x * a.x + a.y * a.y + a.z * a.z + least);
            let db = value(b.v) * core::exact_rsq(b.x * b.x + b.y * b.y + b.z * b.z + least);
            let hole = (root(da * da + db * db) - radius) * per * 0.7;
            if -hole > d { d = d - (hole + d) * (if far && hole > 4.0 { fade(hole, l.across * per) } else { 1.0 }); }
            continue;
        }
        let left = if far { fade(size_of(d), l.across * per) } else { 1.0 };
        if left <= 0.0 || !far && size_of(d) - size_of(high) >= 24.0 { continue; }
        var s = Share { v: Split { q: ONE, .. }, .. };
        if l.patch_by != 0 { s = patch(l, f.at, p[0], p[2], f.level); }
        if l.table >= 0 {
            var t = Split { .. };
            if f.level + 3 <= l.grid {
                let e .= evens.of[i];
                t = Split { q: e.q, d: p[0] * e.x + (p[2] * e.z + p[0] * p[2] * e.xz) };
            } else { t.d = look(w, l.table, c.slope, c.high); }
            let v = value(t);
            s = Share { v: times(s.v, t), x: s.x * v, z: s.z * v };
        }
        if left < 1.0 { s = Share { v: Split { q: 0, d: value(s.v) * left }, x: s.x * left, z: s.z * left }; }
        let share = value(s.v);
        if share <= 0.0 { continue; }
        if l.kind == ROUGH {                   // moves the ground up and down, at every place differently: so it can hang over
            let n = noise3(l.main, f.at, p, f.level);
            let had = value(n.v);
            let v = times(n.v, s.v);
            whole = whole - times_height(v.q, l.height);
            low = low + v.d * high;
            gx = gx + (n.x * share + had * s.x) * l.rise;
            gy = gy + n.y * share * l.rise;
            gz = gz + (n.z * share + had * s.z) * l.rise;
            above = (wide(whole) * scale - low) + p[1];
            let steep = gx * gx + gz * gz + (1.0 - gy) * (1.0 - gy);
            lean = core::exact_rsq(if steep < 0.25 { 0.25 } else { steep });
            d = above * lean;
            solid = d;
            continue;
        }
        // Stones: one in every lattice cell, or none, and never beyond its border. Close to a border the one behind it counts too.
        let mu = mark_u(l.main, f.at);
        let mv = mark_v(l.main, f.at);
        let cu, tu = fraction(mu, (p[0] * l.main.fa + p[2] * l.main.fb) * cell);
        let cv, tv = fraction(mv, (p[2] * l.main.fa - p[0] * l.main.fb) * cell);
        let across = l.across * per;           // size of the lattice in cells of this level
        let beside = (if far { 8.0 } else { 4.0 }) * core::exact_rcp(across);
        let du = if tu < 0.5 { if tu < beside { -1 } else { 0 } } else if 1.0 - tu < beside { 1 } else { 0 };
        let dv = if tv < 0.5 { if tv < beside { -1 } else { 0 } } else if 1.0 - tv < beside { 1 } else { 0 };
        var q = d;
        for n in 0..4 {
            if n & 1 != 0 && du == 0 || n > 1 && dv == 0 { continue; }
            let su = if n & 1 != 0 { du } else { 0 };
            let sv = if n > 1 { dv } else { 0 };
            var h = core::calm(l.main.seed + line(mu.cell, cu + su, 0) + line(mv.cell, cv + sv, 1));
            let grow = clamp01((share * 0.75 - byte_of(h, 0)) * 8.0);  // towards the rim of a patch they get smaller
            if grow <= 0.0 { continue; }
            let size = 0.35 + 0.65 * byte_of(h, 1) * byte_of(h, 2);
            let reach = 0.5 * l.width * size;  // radius in lattice cells
            h = core::calm(h + 0x9e3779b9);
            let r = reach * grow * across;
            let tall = high * size * grow * (0.7 + 0.3 * byte_of(h, 2));
            let q0 = ((tu - su) - (reach + byte_of(h, 0) * (1.0 - 2.0 * reach))) * across;
            let q1 = (above + tall * 0.25) * (r * core::exact_rcp(tall));
            let q2 = ((tv - sv) - (reach + byte_of(h, 1) * (1.0 - 2.0 * reach))) * across;
            var e = root(q0 * q0 + q1 * q1 + q2 * q2) - r;
            for k in 0..5 {                    // flat faces
                h = core::calm(h + 0x9e3779b9);
                let n0 = byte_of(h, 0) - 0.5;
                let n1 = byte_of(h, 1) - 0.35;
                let n2 = byte_of(h, 2) - 0.5;
                let face = (q0 * n0 + q1 * n1 + q2 * n2) * core::exact_rsq(n0 * n0 + n1 * n1 + n2 * n2 + 0.0001) - r * (0.62 + 0.3 * byte_of(h, 3));
                if face > e { e = face; }
            }
            e = e * lean * (if tall < r { tall * core::exact_rcp(r) } else { 1.0 });
            if far && e > 4.0 { e = e + (d - e) * clamp01((e - 4.0) * 0.25); }         // the next stones are not known farther away
            if e < q { q = e; }
        }
        if q >= d { continue; }
        d = q;
        stone = true;
        recipe = l.recipe;
    }
    if !stone { recipe = cover(w, c, solid * cell, up); }
    return d, recipe;
}

fn cover(w: const World&, c: const Column&, d: f32, high: f32) -> u32 {
    let deep = if d < 0.0 { -d } else { 0.0 };
    for &v in w.covers {
        let wave = c.rag * v.ragged;
        if deep > v.depth * (1.0 + 0.6 * c.rag) || high < v.above + wave || high >= v.below + wave { continue; }
        if c.slope > v.flatter * (1.0 + 0.3 * c.rag) || c.slope < v.steeper * (1.0 + 0.3 * c.rag) { continue; }
        if v.bands > 0.0 {
            let t = (high + wave) * v.bands + v.phase;
            if t - floor_of(t) >= v.share { continue; }
        }
        return v.recipe;
    }
    return 0;
}
