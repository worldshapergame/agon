// src/world/number.goose (WS3): exact places, and the whole-number mathematics between them. The same functions, with `w_` in
// front, are in shaders/world/number.glsl; tests/world/halves compares every bit.
// Plan: docs/plans/ws3-exact-edits-terrain-regions.md §2.
import binary;
import core;
namespace world;

let REACH: i32 = 4;                            // an answer is right up to this many cells of its level
let FINEST: i32 = -15;                         // levels: cells of 2 micrometres
let COARSEST: i32 = 31;                        // to 134,000 km

struct Spot { cell: i64[3] = [0; 3], sub: i32[3] = [0; 3] }            // a place: cell of level 0 and 1/32768 cell, 0 to 32767
struct Frame { at: Spot = Spot { .. }, level: i32 = 0, detail: i32 = 0 }   // 8 x 8 x 8 cells of a level; what is finer than `detail` does not count

fn spot_of(p: core::FinePos) -> Spot {
    var s = Spot { cell: [p.cell.x, p.cell.y, p.cell.z], sub: [p.sub[0], p.sub[1], p.sub[2]] };
    for k in 0..3 { if s.sub[k] < 0 { s.sub[k] += 32768; s.cell[k] -= 1; } }
    return s;
}
fn fine_of(s: Spot) -> core::FinePos {
    return core::FinePos { cell: core::CellPos { x: s.cell[0], y: s.cell[1], z: s.cell[2] }, sub: [s.sub[0] as i16, s.sub[1] as i16, s.sub[2] as i16] };
}
// A place moved by whole 1/32768 cells.
fn moved(s: Spot, by: i64[3]) -> Spot {
    var out = s;
    for k in 0..3 {
        let parts = by[k] + s.sub[k];
        out.cell[k] = wrapping(s.cell[k], parts >> 15);
        out.sub[k] = (parts & 32767) as i32;
    }
    return out;
}
// Places lie on a ring of 2^64 cells: beyond the last one comes the first one, and nothing breaks there.
fn wrapping(a: i64, b: i64) -> i64 { return (a as! u64 + b as! u64) as! i64; }

// The frame that holds a place. Frames lie on a fixed grid, so every device uses the same one.
fn frame_of(s: Spot, level: i32, detail: i32) -> Frame {
    var f = Frame { at: s, level: level, detail: detail };
    let e = level + 3;                         // a frame is 2^e cells of level 0 wide
    for k in 0..3 {
        if e >= 0 { f.at.cell[k] = (s.cell[k] >> e) << e; f.at.sub[k] = 0; }
        else { f.at.sub[k] = (s.sub[k] >> (15 + e)) << (15 + e); }
    }
    return f;
}
// From the corner of the frame to a place in it, in cells of its level: 0 to 8, in steps of 1/32768.
fn way(f: const Frame&, s: const Spot&) -> f32[3] {
    var out: f32[3] = [0.0; 3];
    for k in 0..3 {
        let parts = ((s.cell[k] - f.at.cell[k]) << 15) + (s.sub[k] - f.at.sub[k]);
        out[k] = ((if f.level >= 0 { parts >> f.level } else { parts << -f.level })) * 0.000030517578125;
    }
    return out;
}

fn power(n: i32) -> f32 { return binary::f32_of_bits((n + 127) as! u32 << 23); }        // 2^n, n from -126 to 127
fn root(x: f32) -> f32 { return x * core::exact_rsq(x); }                               // square root; 0 gives 0
fn floor_of(x: f32) -> i32 { let i = x as! i32; return if i > x { i - 1 } else { i }; }
fn clamp01(x: f32) -> f32 { return if x < 0.0 { 0.0 } else if x > 1.0 { 1.0 } else { x }; }
fn size_of(x: f32) -> f32 { return if x < 0.0 { -x } else { x }; }

// A 64-bit number as a decimal, in the three parts that the chip uses too: each part and the first sum are exact.
fn wide(v: i64) -> f32 {
    let high = ((v >> 40) as f32) * 16777216.0 + ((v >> 16) & 16777215);
    return high * 65536.0 + (v & 65535);
}
fn high_of(a: u32, b: u32) -> u32 { return ((a as u64 * b) >> 32) as! u32; }

// Numbers around 1 that must not lose a digit when they are multiplied with the height of a mountain: whole, in 1/2^46.
let ONE: i64 = 70368744177664;
let PER46: f32 = 0.0000000000000142108547152020037174224853515625;
fn mul46(a: i64, b: i64) -> i64 {
    let ah = a >> 23;  let al = a & 8388607;
    let bh = b >> 23;  let bl = b & 8388607;
    return ah * bh + ((ah * bl + al * bh) >> 23);
}
fn times_height(q: i64, height: i32) -> i64 {          // q in 1/2^46, height in 1/256 cell; the result in 1/2^20 cell
    return ((q >> 23) * height + (((q & 8388607) * height) >> 23)) >> 11;
}
fn between(a: i64, b: i64, t: u32) -> i64 {            // from a to b by t / 2^32
    let d = b - a;
    return a + ((d >> 32) * t + ((((d as! u64) & 4294967295) * t) >> 32) as i64);
}

// x * m / 2^32: whole part (on the ring) and fraction.
fn scaled(x: i64, m: i32) -> i64, u32 {
    let low = (x & 4294967295) * m;
    return (x >> 32) * m + (low >> 32), low as! u32;
}

// From an exact place to the corner of a frame: whole steps of 2^(unit - 15) cells, and what is left over in cells of the
// frame's level. False: farther away than anything that matters.
struct Offset { whole: i32[3] = [0; 3], rest: f32[3] = [0.0; 3] }
fn offset(corner: const Spot&, cell: const i64[3]&, sub: const i32[3]&, unit: i32, level: i32, out: Offset&) -> bool {
    let small = power(-15 - level);
    for k in 0..3 {
        let far = wrapping(corner.cell[k], -cell[k]);
        if far >= 1 << 46 || far < -(1 << 46) { return false; }
        let parts = (far << 15) + (corner.sub[k] - sub[k]);
        if unit >= 0 {
            let steps = parts >> unit;
            if steps >= 1 << 30 || steps < -(1 << 30) { return false; }
            out.whole[k] = steps as i32;
            out.rest[k] = wide(parts & ((1 << unit) - 1)) * small;
        } else {
            if parts >= 1 << (30 + unit) || parts < -(1 << (30 + unit)) { return false; }
            out.whole[k] = (parts << -unit) as i32;
            out.rest[k] = 0.0;
        }
    }
    return true;
}
