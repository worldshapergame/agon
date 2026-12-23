// src/session/frame.goose (WS8): places in the frame of a piece, exact (docs/ARCHITECTURE.md §11 rule 5: only + - x / and √).
//
// A place p in the frame of a piece lies in the world at   at + turn x (scale x p),   p counted from cell 0.
import core;
import world;
import math;
namespace session;

let EDGE: i64 = 1152921504606846976;                                    // 2^60 cells: 7.6 light years from the middle the numbers end; sums of a few still fit

struct Way { x: f64 = 0.0, y: f64 = 0.0, z: f64 = 0.0 }                  // a difference of places, in cells of level 0

fn is_still(p: const world::Piece&) -> bool {                           // neither turned nor scaled: whole numbers are enough
    return p.scale == 65536 && p.turn.q[0] == 0 && p.turn.q[1] == 0 && p.turn.q[2] == 0;
}
fn plus(a: core::CellPos, b: core::CellPos) -> core::CellPos {          // wraps at the end of the numbers instead of stopping
    return core::CellPos {
        x: (a.x as! u64 + b.x as! u64) as! i64, y: (a.y as! u64 + b.y as! u64) as! i64, z: (a.z as! u64 + b.z as! u64) as! i64,
    };
}
fn less(a: core::CellPos, b: core::CellPos) -> core::CellPos {
    return core::CellPos {
        x: (a.x as! u64 - b.x as! u64) as! i64, y: (a.y as! u64 - b.y as! u64) as! i64, z: (a.z as! u64 - b.z as! u64) as! i64,
    };
}
fn tidy(cell: core::CellPos, sub: i64[3]) -> core::FinePos {             // sub may be any number of 1/32768 cells
    let c = plus(cell, core::CellPos { x: sub[0] >> 15, y: sub[1] >> 15, z: sub[2] >> 15 });
    return core::FinePos {
        cell: core::CellPos { x: clamp(c.x, -EDGE, EDGE), y: clamp(c.y, -EDGE, EDGE), z: clamp(c.z, -EDGE, EDGE) },
        sub: [(sub[0] & 32767) as! i16, (sub[1] & 32767) as! i16, (sub[2] & 32767) as! i16],
    };
}
fn away(p: core::FinePos) -> Way {
    return Way { x: p.cell.x + p.sub[0] / 32768.0, y: p.cell.y + p.sub[1] / 32768.0, z: p.cell.z + p.sub[2] / 32768.0 };
}
fn between(a: core::FinePos, b: core::FinePos) -> Way {                  // from b to a
    return away(core::FinePos { cell: less(a.cell, b.cell), sub: [0; 3] }).add_way(Way {
        x: (a.sub[0] as i64 - b.sub[0]) / 32768.0, y: (a.sub[1] as i64 - b.sub[1]) / 32768.0, z: (a.sub[2] as i64 - b.sub[2]) / 32768.0,
    });
}
fn add_way(a: Way, b: Way) -> Way { return Way { x: a.x + b.x, y: a.y + b.y, z: a.z + b.z }; }
fn long(a: Way) -> f64 { return sqrt(a.x * a.x + a.y * a.y + a.z * a.z); }
fn moved(p: core::FinePos, by: Way) -> core::FinePos {
    let x, sx = axis(by.x);
    let y, sy = axis(by.y);
    let z, sz = axis(by.z);
    return tidy(plus(p.cell, core::CellPos { x: x, y: y, z: z }), [sx + p.sub[0], sy + p.sub[1], sz + p.sub[2]]);
}
fn axis(v: f64) -> i64, i64 {                                           // whole cells, and the rest in 1/32768
    let near = if v != v { 0.0 } else if v > 9.0e18 { 9.0e18 } else if v < -9.0e18 { -9.0e18 } else { v };
    let cells = near as! i64;
    return cells, core::whole((near - cells) * 32768.0, 40000.0);
}

// q as four decimals of length 1. All zero counts as no turn.
fn unit(t: core::Turn) -> f64[4] {
    let a = t.q[0] as f64;  let b = t.q[1] as f64;  let c = t.q[2] as f64;  let d = t.q[3] as f64;
    let n = a * a + b * b + c * c + d * d;
    if n < 1.0 { return [0.0, 0.0, 0.0, 1.0]; }
    let s = 1.0 / sqrt(n);
    return [a * s, b * s, c * s, d * s];
}
fn rounded(q: f64[4]) -> core::Turn {
    let n = sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]);
    if !(n > 1.0e-9) { return core::Turn { .. }; }
    let s = (if q[3] < 0.0 { -16384.0 } else { 16384.0 }) / n;           // one of the two ways to write a turn, always the same
    var t = core::Turn { .. };
    for i in 0..4 { t.q[i] = core::whole(q[i] * s, 16384.0) as i16; }
    return t;
}
fn turned(q: f64[4], v: Way) -> Way {                                   // v + 2 q x (q x v + w v)
    let ax = q[1] * v.z - q[2] * v.y + q[3] * v.x;
    let ay = q[2] * v.x - q[0] * v.z + q[3] * v.y;
    let az = q[0] * v.y - q[1] * v.x + q[3] * v.z;
    return Way {
        x: v.x + 2.0 * (q[1] * az - q[2] * ay), y: v.y + 2.0 * (q[2] * ax - q[0] * az), z: v.z + 2.0 * (q[0] * ay - q[1] * ax),
    };
}
fn back(q: f64[4]) -> f64[4] { return [-q[0], -q[1], -q[2], q[3]]; }
fn times(a: f64[4], b: f64[4]) -> f64[4] {                              // first b, then a
    return [
        a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1], a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
        a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3], a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2],
    ];
}

fn out_of(p: const world::Piece&, at: core::FinePos) -> core::FinePos {  // a place of the piece, in the world
    if is_still(p) { return tidy(plus(p.at.cell, at.cell), [p.at.sub[0] as i64 + at.sub[0], p.at.sub[1] as i64 + at.sub[1], p.at.sub[2] as i64 + at.sub[2]]); }
    let s = p.scale / 65536.0;
    let v = away(at);
    return moved(p.at, turned(unit(p.turn), Way { x: v.x * s, y: v.y * s, z: v.z * s }));
}
fn into(p: const world::Piece&, at: core::FinePos) -> core::FinePos {    // a place in the world, in the frame of the piece
    if is_still(p) { return tidy(less(at.cell, p.at.cell), [at.sub[0] as i64 - p.at.sub[0], at.sub[1] as i64 - p.at.sub[1], at.sub[2] as i64 - p.at.sub[2]]); }
    let s = 65536.0 / (if p.scale < 1 { 1 } else { p.scale });
    let v = turned(back(unit(p.turn)), between(at, p.at));
    return moved(core::FinePos { .. }, Way { x: v.x * s, y: v.y * s, z: v.z * s });
}
fn turn_after(outer: core::Turn, inner: core::Turn) -> core::Turn {      // first inner, then outer
    if inner.q[0] == 0 && inner.q[1] == 0 && inner.q[2] == 0 { return outer; }
    if outer.q[0] == 0 && outer.q[1] == 0 && outer.q[2] == 0 { return inner; }
    return rounded(times(unit(outer), unit(inner)));
}
fn carried(by: const world::Piece&, p: const world::Piece&) -> world::Piece {   // piece p after everything was moved by `by`
    let scale = (p.scale as i64 * by.scale) >> 16;
    return world::Piece {
        at: out_of(by, p.at), turn: turn_after(by.turn, p.turn), scale: if scale < 1 { 1 } else if scale > 2147483647 { 2147483647 } else { scale as i32 },
        loose: p.loose, by: p.by,
    };
}
fn along_y(along: i16[3]) -> core::Turn {                               // the turn that brings +y into this direction: planes of Flatten
    let v = Way { x: along[0], y: along[1], z: along[2] };
    let n = long(v);
    if n < 1.0 { return core::Turn { .. }; }
    if v.y < -0.99999 * n { return core::Turn { q: [16384, 0, 0, 0] }; }
    return rounded([v.z, 0.0, -v.x, n + v.y]);
}

// The place after many steps of 1/1024 cell of a level. The steps are added as whole numbers first, so rounding never adds up.
fn stepped(at: core::FinePos, sum: i64[3], level: i8) -> core::FinePos {
    var cells = core::CellPos { .. };
    var sub: i64[3] = [0; 3];
    for i in 0..3 {
        if level >= 10 { cells = put_axis(cells, i, sum[i] << (level - 10)); }
        else if level >= -5 { sub[i] = sum[i] << (level + 5); }
        else { sub[i] = sum[i] >> (-5 - level); }
    }
    return tidy(plus(at.cell, cells), [sub[0] + at.sub[0], sub[1] + at.sub[1], sub[2] + at.sub[2]]);
}
fn put_axis(p: core::CellPos, i: i64, v: i64) -> core::CellPos {
    return core::CellPos { x: if i == 0 { v } else { p.x }, y: if i == 1 { v } else { p.y }, z: if i == 2 { v } else { p.z } };
}
