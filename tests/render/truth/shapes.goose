// Bodies with exact hits. A body is what its parts have in common: balls, half spaces and round bars, and one of them may be
// water with waves on it. That makes balls, boxes, prisms, lenses, rods, cut gems and pools. Metres, y up.
namespace shapes;

import std;
import math;
import vec;

let HALF = 0;      // where dot(p, way) <= r
let BALL = 1;      // within r of `at`
let BAR = 2;       // within r of the line through `at` along `way`
let WAVY = 3;      // under water with waves: y <= r + water(x, z)

struct Part { kind: i32, r: f64, at: double3, way: double3 }
struct Body { first: i32, count: i32, matter: i32, middle: double3, reach: f64 }
struct Hit { t: f64, body: i32, part: i32, inside: bool }

// How near a hit may be to where a ray starts
let NEAREST = 1.0e-7;

var parts: Part[>..] = [];
var bodies: Body[>..] = [];

fn v3(x: f64, y: f64, z: f64) -> double3 { double3 { x, y, z } }

fn half(way: double3, through: double3) { let n = normalize(way); parts.push(Part { HALF, dot(n, through), through, n }); }
fn ball(at: double3, r: f64) { parts.push(Part { BALL, r, at, v3(0.0, 0.0, 0.0) }); }
fn bar(at: double3, way: double3, r: f64) { parts.push(Part { BAR, r, at, normalize(way) }); }
fn wavy(level: f64) { parts.push(Part { WAVY, level, v3(0.0, level, 0.0), v3(0.0, 1.0, 0.0) }); }

// Waves on water, those of shaders/render/world.glsl: six long-crested ones that run as deep water's do
struct Wave { x: f64, z: f64, long: f64, high: f64 }
let WAVES: Wave[6] = [Wave { 0.83, 0.56, 1.30, 0.0100 }, Wave { -0.38, 0.92, 0.86, 0.0066 }, Wave { 0.98, -0.21, 0.57, 0.0044 },
                      Wave { 0.24, 0.97, 0.41, 0.0026 }, Wave { -0.77, -0.64, 0.29, 0.0015 }, Wave { 0.66, -0.75, 0.21, 0.0009 }];
var seconds = 0.0;                 // when the picture is taken
let STEEPEST = 0.25;               // more than all their slopes together

fn turn_of(w: Wave, i: i64, x: f64, z: f64) -> f64 { let k = TAU / w.long; return k * (w.x * x + w.z * z) - sqrt(9.81 * k) * seconds + i * 1.7; }
fn water(x: f64, z: f64) -> f64 {
    var high = 0.0;
    for w, i in WAVES { high += w.high * sin(turn_of(w, i, x, z)); }
    return high;
}
fn water_normal(x: f64, z: f64) -> double3 {
    var n = v3(0.0, 1.0, 0.0);
    for w, i in WAVES { let steep = w.high * TAU / w.long * cos(turn_of(w, i, x, z)); n.x -= steep * w.x; n.z -= steep * w.z; }
    return normalize(n);
}

// Makes a body of the parts added since the last one. `reach` around `middle` must hold all of it; below 0: no end.
fn body(matter: i32, middle: double3, reach: f64) -> i32 {
    let first = if bodies.len == 0 { 0 } else { bodies[bodies.len - 1].first + bodies[bodies.len - 1].count };
    bodies.push(Body { first, parts.len as i32 - first, matter, middle, reach });
    return (bodies.len - 1) as i32;
}

fn add_ball(matter: i32, at: double3, r: f64) -> i32 { ball(at, r); body(matter, at, r) }

// A box turned by `turn` radians about the upright
fn add_box(matter: i32, at: double3, size: double3, turn: f64) -> i32 {
    let a = v3(cos(turn), 0.0, sin(turn));
    let b = v3(-sin(turn), 0.0, cos(turn));
    let up = v3(0.0, 1.0, 0.0);
    for side in [1.0, -1.0] {
        half(a * side, at + a * (side * size.x / 2.0));
        half(up * side, at + up * (side * size.y / 2.0));
        half(b * side, at + b * (side * size.z / 2.0));
    }
    return body(matter, at, length(size) / 2.0);
}

// The part of the ray that is within a part: from where to where
fn span(p: Part&, o: double3, d: double3) -> f64, f64 {
    if p.kind == HALF {
        let steep = dot(p.way, d);
        let left = p.r - dot(p.way, o);
        if abs(steep) < 1.0e-14 {
            if left >= 0.0 { return -INF, INF; }
            return INF, -INF;
        }
        if steep > 0.0 { return -INF, left / steep; }
        return left / steep, INF;
    }
    var from = o - p.at;
    var way = d;
    if p.kind == BAR {
        from -= p.way * dot(from, p.way);
        way -= p.way * dot(way, p.way);
    }
    let a = dot(way, way);
    if a < 1.0e-14 {
        if dot(from, from) <= p.r * p.r { return -INF, INF; }
        return INF, -INF;
    }
    // (from the ray's nearest point to the middle, which keeps its digits when the ray starts far away)
    let b = -dot(from, way) / a;
    let nearest = from + way * b;
    let rest = p.r * p.r - dot(nearest, nearest);
    if rest <= 0.0 { return INF, -INF; }
    let side = sqrt(rest / a);
    return b - side, b + side;
}

// The same where one part is water with waves; the others hold the ray from `enter` to `leave`. It goes on by no more than the
// steepest waves allow, until the surface lies between two places, and then finds it as exactly as numbers are.
fn through_waves(part: i32, o: double3, d: double3, enter: f64, in_part: i32, leave: f64, out_part: i32) -> f64, i32, bool {
    fn over(o: double3, d: double3, level: f64, t: f64) -> f64 { let p = o + d * t; return p.y - level - water(p.x, p.z); }
    let level = parts[part].r;
    let quick = abs(d.y) + STEEPEST * sqrt(d.x * d.x + d.z * d.z);
    var t = max(enter, NEAREST);
    if t >= leave { return INF, 0, false; }
    var now = over(o, d, level, t);
    let under = now <= 0.0;
    if under && enter > NEAREST { return enter, in_part, false; }          // through the body's side, below the water
    while t < leave {
        let next = min(t + abs(now) / quick + 2.0e-6, leave);
        now = over(o, d, level, next);
        if (now <= 0.0) != under {
            var a = t;
            var z = next;
            for step in 50 { let m = (a + z) / 2.0; if (over(o, d, level, m) <= 0.0) == under { a = m; } else { z = m; } }
            return z, part, under;
        }
        t = next;
    }
    if under { return leave, out_part, true; }
    return INF, 0, false;
}

// Where the ray meets this body first
fn meet(b: Body&, o: double3, d: double3) -> f64, i32, bool {
    if b.reach >= 0.0 {
        let from = b.middle - o;
        let along = dot(from, d);
        let off = from - d * along;
        if dot(off, off) > b.reach * b.reach * 1.000001 || along < -b.reach { return INF, 0, false; }
    }
    var enter = -INF;
    var leave: f64 = INF;
    var in_part: i32 = 0;
    var out_part: i32 = 0;
    var waves: i32 = -1;
    for i: i32 in b.first..b.first + b.count {
        if parts[i].kind == WAVY { waves = i; continue; }
        let a, z = span(parts[i], o, d);
        if a > enter { enter = a; in_part = i; }
        if z < leave { leave = z; out_part = i; }
        if enter > leave { return INF, 0, false; }
    }
    if waves >= 0 { return through_waves(waves, o, d, enter, in_part, leave, out_part); }
    if enter > NEAREST { return enter, in_part, false; }
    if leave > NEAREST { return leave, out_part, true; }
    return INF, 0, false;
}

fn nearest(o: double3, d: double3) -> Hit, bool {
    var best = Hit { INF, -1, 0, false };
    for b, i in bodies {
        let t, part, inside = meet(bodies[i], o, d);
        if t < best.t { best = Hit { t, i as i32, part, inside }; }
    }
    return best, best.body >= 0;
}

fn blocked(o: double3, d: double3) -> bool {
    for b, i in bodies {
        let t, part, inside = meet(bodies[i], o, d);
        if t < INF { return true; }
    }
    return false;
}

// Out of the body, at a hit
fn normal(part: i32, p: double3) -> double3 {
    let it .= parts[part];
    if it.kind == HALF { return it.way; }
    if it.kind == WAVY { return water_normal(p.x, p.z); }
    var from = p - it.at;
    if it.kind == BAR { from -= it.way * dot(from, it.way); }
    return normalize(from);
}
