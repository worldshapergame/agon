// src/player/walk.goose (WS8): how a body moves: walks, runs, sneaks, jumps, climbs, flies, slides, goes up steps.
// Plan: docs/plans/ws8-player.md §2. Only the own device calculates this; the others get the rounded place. So normal decimals are allowed here.
import std;
import vec;
import core;
import world;
import session;
namespace player;

let CELL = 0.0625;                      // metres
let NEAR = 0.002;                       // metres: closer than this is touching
let PAST_EDGE = 0.1;                    // seconds in which a jump still counts after an edge, and before the ground is reached

struct Way { x: f64 = 0.0, y: f64 = 0.0, z: f64 = 0.0 }                       // metres, or metres per second
fn plus(a: Way, b: Way) -> Way { return Way { x: a.x + b.x, y: a.y + b.y, z: a.z + b.z }; }
fn times(a: Way, k: f64) -> Way { return Way { x: a.x * k, y: a.y * k, z: a.z * k }; }
fn dot(a: Way, b: Way) -> f64 { return a.x * b.x + a.y * b.y + a.z * b.z; }
fn long(a: Way) -> f64 { return sqrt(dot(a, a)); }
fn flat(a: Way) -> Way { return Way { x: a.x, z: a.z, .. }; }

struct Moves {                          // the rules, as they are now
    walk: f64 = 4.0, run: f64 = 8.0, sneak: f64 = 1.5, climb: f64 = 2.0, fly: f64 = 12.0, boost: f64 = 5.0, jump: f64 = 1.2, step: f64 = 0.6, slope: f64 = 50.0,
    climbs: bool = true, gravity: f64 = 9.81, height: f64 = 1.8, width: f64 = 0.6, eyes: f64 = 1.65, low: f64 = 1.2,
}
struct Wish { side: f64 = 0.0, ahead: f64 = 0.0, up: f64 = 0.0, run: bool = false, sneak: bool = false, jump: bool = false }      // side and ahead: together at most 1; up: only when flying
struct Walker {
    base: core::CellPos = core::CellPos { .. }, at: Way = Way { .. },         // the feet, metres from the corner of that cell
    speed: Way = Way { .. }, ground: bool = false, low: bool = false, climbs: bool = false, flies: bool = false,
    steep: Way = Way { .. },                                                 // the feet touch something too steep to stand on: which way it looks; else 0
    air: f64 = 10.0, asked: f64 = 10.0,                                      // seconds since the ground, since somebody wanted to jump
    inside: f64 = 0.0,                                                       // metres the body is inside of something after the last step
    lift: f64 = 0.0,                                                         // the eyes are so much lower than they should be: after a step they come up smoothly
}

// ── Asking the world ────────────────────────────────────────────────────────────────────

fn whole(v: f64) -> i64, i16 { let all = floor(v / CELL * 32768.0) as! i64;  return all >> 15, (all & 32767) as! i16; }
fn place(b: const Walker&, p: Way) -> core::FinePos {
    let x, sx = whole(p.x);  let y, sy = whole(p.y);  let z, sz = whole(p.z);
    return core::FinePos { cell: core::CellPos { x: b.base.x + x, y: b.base.y + y, z: b.base.z + z }, sub: [sx, sy, sz] };
}
fn free(b: const Walker&, w: const world::World&, p: Way) -> f64 { return world::distance(w, place(b, p)) / 65536.0 * CELL; }        // metres to the next surface
fn away(b: const Walker&, w: const world::World&, p: Way) -> Way {            // the direction in which the distance grows fastest: four questions
    let e = 0.02;
    let a = free(b, w, Way { x: p.x + e, y: p.y - e, z: p.z - e });  let c = free(b, w, Way { x: p.x - e, y: p.y - e, z: p.z + e });
    let d = free(b, w, Way { x: p.x - e, y: p.y + e, z: p.z - e });  let f = free(b, w, Way { x: p.x + e, y: p.y + e, z: p.z + e });
    let n = Way { x: a - c - d + f, y: d + f - a - c, z: c + f - a - d };
    let l = long(n);
    return if l > 1.0e-9 { times(n, 1.0 / l) } else { Way { y: 1.0, .. } };
}
fn tall(b: const Walker&, m: const Moves&) -> f64 { return if b.low { min(m.low, m.height) } else { m.height }; }
fn radius(m: const Moves&) -> f64 { return clamp(m.width * 0.5, 0.05, max(m.low * 0.5, 0.05)); }
fn lowest(b: const Walker&, m: const Moves&) -> f64 { return if b.flies { radius(m) } else { max(min(m.step + radius(m), tall(b, m) - radius(m)), radius(m)) }; }       // the middle of the lowest ball, above the feet
fn fits(b: const Walker&, w: const world::World&, m: const Moves&, height: f64) -> bool {        // is there room for so much body?
    let r = radius(m);
    var y = min(m.step + r, height - r);
    loop {
        if free(b, w, Way { x: b.at.x, y: b.at.y + y, z: b.at.z }) < r - NEAR { return false; }
        if y >= height - r { return true; }
        y = min(y + r, height - r);
    }
}
// Lets a ball fall from `from` above the feet: where does it touch, how high is its lowest point above the feet, and which way does the surface look?
fn below(b: const Walker&, w: const world::World&, at: Way, from: f64, r: f64, deep: f64) -> f64, Way, bool {
    var y = from;
    for i in 0..40 {
        let d = free(b, w, Way { x: at.x, y: at.y + y, z: at.z }) - r;
        if d < NEAR { return y - r + min(d, 0.0), away(b, w, Way { x: at.x, y: at.y + y, z: at.z }), true; }
        y -= d;
        if y - r < -deep { break; }
    }
    return 0.0, Way { y: 1.0, .. }, false;
}

// ── Moving ──────────────────────────────────────────────────────────────────────────────

struct Touch { wall: Way = Way { .. }, walls: bool = false, roof: bool = false }
// Pushes the body out of everything it has got into. `touch` collects what it met. Returns how deep it still is: between two walls there may be no way out.
fn push_out(b: Walker&, w: const world::World&, m: const Moves&, touch: Touch&) -> f64 {
    let r = radius(m);
    for turn in 0..6 {
        var worst = -NEAR * 0.5;  var deepest = 0.0;
        var y = lowest(b, m);
        let top = tall(b, m) - r;
        loop {
            let d = free(b, w, Way { x: b.at.x, y: b.at.y + y, z: b.at.z }) - r;
            if d < worst { worst = d;  deepest = y; }
            if y >= top { break; }
            y = min(y + r, top);
        }
        if deepest == 0.0 { return 0.0; }
        if turn == 5 { return -worst; }
        let n = away(b, w, Way { x: b.at.x, y: b.at.y + deepest, z: b.at.z });
        b.at = plus(b.at, times(n, -worst));
        let into = dot(b.speed, n);
        if into < 0.0 { b.speed = plus(b.speed, times(n, -into)); }
        if n.y < -0.5 { touch.roof = true; } else if n.y < 0.7 { touch.walls = true;  touch.wall = n; }
    }
    return 0.0;
}
// Pinched between two bodies: it stays where it was and holds on there. Only if it was deeper before, it may go on: then it is on its way out.
fn hold_on(b: Walker&, before: Way, left: f64) {
    if left > 0.01 && left > b.inside {
        b.at = before;
        b.speed = Way { .. };
        b.ground = !b.flies;  b.air = 0.0;
        return;
    }
    b.inside = left;
}
fn ease(dt: f64, time: f64) -> f64 { return 1.0 - exp(-dt / time); }           // the same after a second, however many frames it had
fn toward(b: Walker&, x: f64, z: f64, k: f64) { b.speed.x += (x - b.speed.x) * k;  b.speed.z += (z - b.speed.z) * k; }

// The feet: finds the ground, follows it, lands on it, or notes that it is too steep.
fn feet(b: Walker&, w: const world::World&, m: const Moves&) {
    let small = radius(m) * 0.5;
    let from = lowest(b, m);
    let was = b.ground;
    let up, n, there = below(b, w, b.at, from, small, if was { m.step } else { NEAR });
    b.ground = false;
    if !there || up > m.step + NEAR { return; }
    let level = cos(m.slope * 0.017453292519943295);
    if n.y < level {
        // Steep, or only an edge? A quarter of a metre further in it is flat, if this is a step.
        let l = max(long(flat(n)), 1.0e-9);
        let further = plus(b.at, Way { x: -n.x / l * 0.25, z: -n.z / l * 0.25, .. });
        let high, top, more = below(b, w, further, from, small, m.step);
        if !more || top.y < level || high > m.step + NEAR {
            b.steep = n;
            if up > 0.0 { b.at = plus(b.at, times(n, up * n.y)); }              // out of it, on the shortest way
            let into = dot(b.speed, n);
            if into < 0.0 { b.speed = plus(b.speed, times(n, -into)); }
            return;
        }
    }
    if !was && b.speed.y > 0.0 {                                              // still rising: the ground lifts the feet, and the jump is so much shorter
        if up <= 0.0 { return; }
        b.at.y += up;
        b.lift = clamp(b.lift + up, -m.step, m.step);
        let left = b.speed.y * b.speed.y - 2.0 * m.gravity * up;
        if left > 0.01 { b.speed.y = sqrt(left);  return; }
    } else {
        b.at.y += up;
        b.lift = clamp(b.lift + up, -m.step, m.step);
    }
    b.speed.y = 0.0;
    b.ground = true;
    b.air = 0.0;
}

// `yaw` in radians. One frame.
fn move(b: Walker&, w: const world::World&, m: const Moves&, wish: Wish, yaw: f64, flying: bool, dt: f64) {
    if dt <= 0.0 { return; }
    let r = radius(m);
    let sx = cos(yaw);  let sz = -sin(yaw);                                   // to the right
    let ax = -sin(yaw); let az = -cos(yaw);                                   // ahead
    let much = min(sqrt(wish.side * wish.side + wish.ahead * wish.ahead), 1.0) / max(sqrt(wish.side * wish.side + wish.ahead * wish.ahead), 1.0e-9);
    let hx = (sx * wish.side + ax * wish.ahead) * much;
    let hz = (sz * wish.side + az * wish.ahead) * much;
    if wish.jump { b.asked = 0.0; }
    if flying && !b.flies && b.ground { b.at.y += NEAR * 2.0; }
    b.flies = flying;
    if wish.sneak && !flying { b.low = true; } else if b.low && fits(b, w, m, m.height) { b.low = false; }       // stands up as soon as there is room

    var rest = dt;
    for turn in 0..64 {
        if rest <= 1.0e-9 { break; }
        // How much of the rest in one step: half a radius of way, or everything if nothing is near.
        let speed = if flying { m.fly * (if wish.run { m.boost } else { 1.0 }) } else if b.low { m.sneak } else if wish.run { m.run } else { m.walk };
        let fast = max(long(b.speed), speed) + (if flying { 0.0 } else { m.climb + abs(m.gravity) * rest });
        var step = rest;
        let half = tall(b, m) * 0.5;
        if fast * rest > r * 0.5 && free(b, w, Way { x: b.at.x, y: b.at.y + half, z: b.at.z }) < fast * rest + half + m.step { step = max(r * 0.5 / fast, rest / (64 - turn)); }
        rest -= step;
        b.air += step;  b.asked += step;
        b.lift *= exp(-step / 0.08);
        var touch = Touch { .. };
        if flying {
            let k = ease(step, 0.12);
            toward(b, hx * speed, hz * speed, k);
            b.speed.y += (clamp(wish.up, -1.0, 1.0) * speed - b.speed.y) * k;
            let before = b.at;
            b.at = plus(b.at, times(b.speed, step));
            b.ground = false;  b.climbs = false;  b.steep = Way { .. };
            let left = push_out(b, w, m, touch);
            hold_on(b, before, left);
            continue;
        }
        var wx = hx;  var wz = hz;                                            // nobody walks up what is too steep
        let slides = b.steep.x * hx + b.steep.z * hz;
        if slides < 0.0 { let l = b.steep.x * b.steep.x + b.steep.z * b.steep.z;  wx -= b.steep.x * slides / l;  wz -= b.steep.z * slides / l; }
        let asks = hx * hx + hz * hz > 0.0001;
        toward(b, wx * speed, wz * speed, ease(step, if b.ground { 0.07 } else if asks { 0.3 } else { 2.0 }));
        if b.asked < PAST_EDGE && b.air < PAST_EDGE && m.gravity > 0.0 {
            b.speed.y = sqrt(2.0 * m.gravity * m.jump);
            b.ground = false;  b.climbs = false;  b.air = 10.0;  b.asked = 10.0;
        }
        let before = b.at;
        b.at = plus(b.at, times(b.speed, step));
        if !b.ground && !b.climbs { b.at.y -= 0.5 * m.gravity * step * step;  b.speed.y -= m.gravity * step; }       // exact for a fall: every frame rate jumps equally high
        b.climbs = false;  b.steep = Way { .. };
        var left = push_out(b, w, m, touch);
        if touch.roof { b.speed.y = min(b.speed.y, 0.0); }
        feet(b, w, m);
        left = push_out(b, w, m, touch);
        hold_on(b, before, left);
        let wall = if touch.walls { touch.wall } else { b.steep };
        let l = long(flat(wall));
        if m.climbs && asks && !wish.sneak && !touch.roof && l > 0.1 && (hx * wall.x + hz * wall.z) / l < -0.4 && b.speed.y < m.climb + 0.01 {
            b.climbs = true;  b.ground = false;
            b.speed.y = m.climb;
        }
    }
    let bx = floor(b.at.x / CELL);  let by = floor(b.at.y / CELL);  let bz = floor(b.at.z / CELL);       // the sums start near the body again
    b.base = core::CellPos { x: b.base.x + bx as! i64, y: b.base.y + by as! i64, z: b.base.z + bz as! i64 };
    b.at = Way { x: b.at.x - bx * CELL, y: b.at.y - by * CELL, z: b.at.z - bz * CELL };
}
fn put(b: Walker&, at: core::FinePos) {                                       // stands there now
    b.base = at.cell;
    b.at = Way { x: at.sub[0] / 32768.0 * CELL, y: at.sub[1] / 32768.0 * CELL, z: at.sub[2] / 32768.0 * CELL };
    b.speed = Way { .. };  b.ground = false;  b.climbs = false;  b.lift = 0.0;  b.air = 10.0;  b.inside = 1000.0;
}
