// src/world/room.goose (WS3): how much room there really is in an opening.
// The exact value of the world is never larger than the distance to the next surface, but in and before an opening it can be much smaller:
// it still knows the wall that was cut away. A body would not fit through a door that is wide enough. So `distance` asks here what is
// really there. Nothing of this changes the world itself.
// Plan: docs/plans/ws3-exact-edits-terrain-regions.md §11.
import core;
import .ask;
import .index;
import .number;
import .shape;
namespace world;

let ROOM: f32 = 4.0;                           // cells of level 2: up to 1 m is the room that is told right
let ROOM_SURE: f32 = 0.01;                     // an edge that is nearer by less than this is not looked for: 2.5 mm
let ROOM_THIN: f32 = 0.05;                     // half of the smallest box that is looked at: what is thinner than 2.5 cm can be missing, as in `far`
let ROOM_WORK: i64 = 12000;                    // so many shapes are looked at for one answer, about 0.3 ms; then the smaller answer, that is always safe
let ROOM_ITEMS: i64 = 256;                     // with more shapes than that within 1 m nobody looks
let ROOM_POINTS: i64 = 48;

struct V { x: f32 = 0.0, y: f32 = 0.0, z: f32 = 0.0 }
fn plus(a: V, b: V, k: f32) -> V { return V { x: a.x + b.x * k, y: a.y + b.y * k, z: a.z + b.z * k }; }
fn dot(a: V, b: V) -> f32 { return a.x * b.x + a.y * b.y + a.z * b.z; }
fn apart(a: V, b: V) -> f32 { let d = plus(a, b, -1.0); return root(dot(d, d)); }
fn list_of(a: V) -> f32[3] { return [a.x, a.y, a.z]; }
fn from_shape(i: const Item&, a: V) -> f32 { let p = list_of(a); return shape_distance(i, p); }
fn unit_of(a: V) -> V { let l = dot(a, a); if l < 1.0e-12 { return V { .. }; } let k = core::exact_rsq(l); return V { x: a.x * k, y: a.y * k, z: a.z * k }; }

// The direction away from a shape: there its distance grows by 1 for each cell. For a shape without dents this says for every other place
// how far it is at least: value here + direction * way.
fn away_from(i: const Item&, p: V) -> V {
    if i.shape == BALL { return unit_of(V { x: i.g[1] + p.x, y: i.g[2] + p.y, z: i.g[3] + p.z }); }
    if i.shape == LINK {
        let x = i.g[1] + p.x;
        let y = i.g[2] + p.y;
        let z = i.g[3] + p.z;
        let s = i.g[13] + ((p.x * i.g[5] + p.y * i.g[6]) + p.z * i.g[7]);
        var t = s * i.g[8];
        let a = V { x: x - t * i.g[5], y: y - t * i.g[6], z: z - t * i.g[7] };
        t = t + root(dot(a, a)) * i.g[14];
        if t < i.g[9] { t = i.g[9]; }
        if t > i.g[10] { t = i.g[10]; }
        return unit_of(V { x: x - t * i.g[5], y: y - t * i.g[6], z: z - t * i.g[7] });
    }
    let x = (i.g[0] * p.x + i.g[1] * p.y) + i.g[2] * p.z;
    let y = (i.g[3] * p.x + i.g[4] * p.y) + i.g[5] * p.z;
    let z = (i.g[6] * p.x + i.g[7] * p.y) + i.g[8] * p.z;
    var n = V { .. };                          // along the axes of the shape
    if i.shape == BLOCK {
        let a = largest_of(i.g[9] + x, i.g[12] - x);
        let b = largest_of(i.g[10] + y, i.g[13] - y);
        let c = largest_of(i.g[11] + z, i.g[14] - z);
        let sx: f32 = if i.g[9] + x > i.g[12] - x { 1.0 } else { -1.0 };
        let sy: f32 = if i.g[10] + y > i.g[13] - y { 1.0 } else { -1.0 };
        let sz: f32 = if i.g[11] + z > i.g[14] - z { 1.0 } else { -1.0 };
        if a <= 0.0 && b <= 0.0 && c <= 0.0 {
            if a >= b && a >= c { n.x = sx; } else if b >= c { n.y = sy; } else { n.z = sz; }
        } else {
            n = unit_of(V { x: sx * largest_of(a, 0.0), y: sy * largest_of(b, 0.0), z: sz * largest_of(c, 0.0) });
        }
    } else if i.shape == TUBE {
        let c = largest_of(largest_of(i.g[12] + y, i.g[13] - y), 0.0);
        n = unit_of(V { x: i.g[10] + x, y: if i.g[12] + y > i.g[13] - y { c } else { -c }, z: i.g[11] + z });
        if dot(n, n) < 0.5 { n = V { x: 1.0, .. }; }           // in its axis every way to the side is as long
    } else { return n; }
    return V { x: i.g[0] * n.x + i.g[3] * n.y + i.g[6] * n.z, y: i.g[1] * n.x + i.g[4] * n.y + i.g[7] * n.z, z: i.g[2] * n.x + i.g[5] * n.y + i.g[8] * n.z };
}

// ── What a box can hold ─────────────────────────────────────────────────────────────────

struct Part { count: i64 = 0, p: V[48] = [V { .. }; 48] }      // a body without dents: its corners, and maybe some more points of it
struct Cube { at: V = V { .. }, half: f32 = 0.0, near: f32 = 0.0, which: u64[4] = [0; 4] }     // near: from the place that is asked about; which: the shapes that touched the box around it
struct Room {
    p: V = V { .. }, free: f32 = 0.0,          // up to here nothing may be
    ground: bool = false,                      // the ground is near enough to count
    wet: bool = false,                         // a liquid is near: painting can make it solid
    parts: Part[4] = [Part { .. }; 4], some: i64 = 0,          // what of the box can still be matter
    whole: Part = Part { .. },
    touch: u64[4] = [0; 4],                    // the shapes that touch the last box: only these count for the 8 in it
    asked: i64 = 0, work: i64 = 0,             // how many boxes, how many shapes
}
var room = Room { .. };
var boxes: Cube[>..] = [];                      // the nearest one is taken first
var near_items: Item[>..] = [];

// Keeps what lies on the lower side of a plane: n * x <= d. pairs: the corners are those of a box, so only its edges are cut.
fn clip(a: Part&, n: V, d: f32, edges: bool) {
    var over: f32[48] = [0.0; 48];
    var out: i64 = 0;
    for i in 0..a.count { over[i] = dot(n, a.p[i]) - d; if over[i] > 0.0 { out += 1; } }
    if out == 0 { return; }
    if out == a.count { a.count = 0; return; }
    var b = Part { .. };
    for i in 0..a.count {
        if over[i] > 0.0 { continue; }
        if b.count == ROOM_POINTS { return; }
        b.p[b.count] = a.p[i];
        b.count += 1;
        for j in 0..a.count {
            if over[j] <= 0.0 { continue; }
            if edges { let k = i ^ j; if k != 1 && k != 2 && k != 4 { continue; } }
            if b.count == ROOM_POINTS { return; }              // too many: it stays as large as it was
            b.p[b.count] = plus(a.p[i], plus(a.p[j], a.p[i], -1.0), over[i] / (over[i] - over[j]));
            b.count += 1;
        }
    }
    a = b;
}
fn keep(a: const Part&) { if room.some < 4 { room.parts[room.some] = a; room.some += 1; } else { room.parts[0] = room.whole; } }
// Takes a cut away from a part. True: nothing is left of it that is near enough. If more is left than one side of the cut can say, it stays as
// large as it was.
fn cut_away(a: Part&, i: const Item&) -> bool {
    if i.shape != BLOCK || i.g[15] > 0.0 {
        for j in 0..a.count { if from_shape(i, a.p[j]) > 0.0005 { return false; } }
        return true;
    }
    var beyond: i64 = 0;                       // over which of its six sides the part sticks out
    for j in 0..a.count {
        for k in 0..3 {
            let y = (i.g[k * 3] * a.p[j].x + i.g[k * 3 + 1] * a.p[j].y) + i.g[k * 3 + 2] * a.p[j].z;
            if i.g[9 + k] + y > 0.0005 { beyond = beyond | (1 << (2 * k)); }
            if i.g[12 + k] - y > 0.0005 { beyond = beyond | (2 << (2 * k)); }
        }
        if beyond & (beyond - 1) != 0 { return false; }
    }
    if beyond == 0 { return true; }
    // Over one only: what is left lies behind the plane of that side.
    var k = 0;
    while beyond > 2 { beyond = beyond >> 2; k += 1; }
    let axis = V { x: i.g[k * 3], y: i.g[k * 3 + 1], z: i.g[k * 3 + 2] };
    let n = if beyond == 1 { V { x: -axis.x, y: -axis.y, z: -axis.z } } else { axis };         // into the cut
    let to = if beyond == 1 { i.g[9 + k] } else { i.g[12 + k] };               // behind it: n * x <= to
    if dot(n, room.p) - to >= room.free { return true; }
    clip(a, n, to, false);
    return a.count == 0;
}
// Can there be matter in this box, nearer than `room.free`? The edits are gone through in their order. False: certainly not.
fn can_hold(w: const World&, n: Near&, b: const Cube&) -> bool {
    let round = b.half * 1.7321;
    room.asked += 1;
    room.some = 0;
    room.touch = [0; 4];
    var vague = false;                         // something whose form is not known here
    room.whole.count = 8;
    for i in 0..8 { room.whole.p[i] = V { x: b.at.x + (if i & 1 != 0 { b.half } else { -b.half }), y: b.at.y + (if i & 2 != 0 { b.half } else { -b.half }), z: b.at.z + (if i & 4 != 0 { b.half } else { -b.half }) }; }
    let far = apart(b.at, room.p);
    let middle = list_of(b.at);
    var edges = true;
    if far + round > room.free && far > 0.001 {
        let u = unit_of(plus(b.at, room.p, -1.0));
        let before = room.whole.count;
        clip(room.whole, u, dot(u, room.p) + room.free, true);
        if room.whole.count == 0 { return false; }
        edges = false;
    }
    if room.ground {
        let c = column(w, n.frame, n.evens, b.at.x, b.at.z, n.wide, n.parts);
        n.last_x = -1.0;
        let d, recipe = ground(w, n.frame, n.evens, c, middle, n.wide, n.parts);
        room.work += 8;
        if d < round { keep(room.whole); vague = true; }
    }
    var group: u32 = 0;
    var own: i64 = 0;                          // from this part on they belong to the same piece as the next shape: a cut takes only from these
    for index in 0..near_items.len {
        if (b.which[index >> 6] >> (index & 63)) & 1 == 0 { continue; }
        let i .= near_items[index];
        room.work += 1;
        if i.group != group { group = i.group; own = room.some; }
        let d = shape_distance(i, middle);
        let cuts = i.op == REMOVE || i.op == ADD && flows(w, i.recipe);
        if d >= round + (if cuts { 0.0 } else { i.blend }) { continue; }
        room.touch[index >> 6] = room.touch[index >> 6] | (1 as u64 << (index & 63));
        if cuts {
            var k = own;
            let whole = d <= -round || from_shape(i, room.p) <= -room.free;            // all of the box, or all that is near enough
            while k < room.some {
                if whole || i.shape != RING && cut_away(room.parts[k], i) { room.some -= 1; if k < room.some { room.parts[k] = room.parts[room.some]; } } else { k += 1; }
            }
            continue;
        }
        if i.op == PAINT { if room.wet && !flows(w, i.recipe) { keep(room.whole); vague = true; } continue; }
        if i.op == FLATTEN || i.shape == RING || i.blend > 0.0 { keep(room.whole); vague = true; continue; }
        if d <= -round { keep(room.whole); continue; }
        var part = room.whole;
        let g = away_from(i, b.at);
        if dot(g, room.p) - dot(g, b.at) + d >= room.free { continue; }        // all of it is farther away
        clip(part, g, dot(g, b.at) - d, edges);
        if part.count > 0 { keep(part); }
    }
    if room.some == 0 { return false; }
    if !vague { return true; }
    room.work += n.items.len;
    let m = mixed(w, n, middle);               // then what rays go by: how far it is at least
    return m.d <= 0.0 || m.d < round * m.steep || m.free < round;
}

// ── The search ──────────────────────────────────────────────────────────────────────────

fn solid_at(w: const World&, n: Near&, p: V) -> f32 { let firm, all, recipe = solid(w, n, list_of(p)); return firm; }
fn put_box(b: Cube) {
    boxes.push(b);
    var i = boxes.len - 1;
    while i > 0 {
        let up = (i - 1) / 2;
        if boxes[up].near <= b.near { break; }
        boxes[i] = boxes[up];
        i = up;
    }
    boxes[i] = b;
}
fn take_box() -> Cube {
    let out = boxes[0];
    let last = boxes.pop();
    let count = boxes.len;
    if count == 0 { return out; }
    var i = 0;
    while true {
        var k = i * 2 + 1;
        if k >= count { break; }
        if k + 1 < count && boxes[k + 1].near < boxes[k].near { k += 1; }
        if boxes[k].near >= last.near { break; }
        boxes[i] = boxes[k];
        i = k;
    }
    boxes[i] = last;
    return out;
}
// A surface in the direction `to`, `far` away: is matter behind it?
fn is_real(w: const World&, n: Near&, to: V, far: f32) -> bool { return solid_at(w, n, plus(room.p, to, far + 0.02)) < -0.001; }
// The place of an edge or a corner near `x` that is nearest to room.p: where two or three surfaces meet. How far it is; -1: there is none.
fn edge_at(n: Near&, from: V) -> f32 {
    var x = from;
    for turn in 0..6 {
        var g: V[3] = [V { .. }; 3];
        var d: f32[3] = [0.0; 3];              // each surface near x as a plane: g * (y - room.p) = d
        var count: i64 = 0;
        for &i in near_items {
            if i.shape == PLANE || i.shape == END || i.op == PAINT || i.shape == RING { continue; }
            let s = from_shape(i, x);
            if size_of(s) > 0.15 { continue; }
            // The sides of a block are planes of their own.
            for side in 0..(if i.shape == BLOCK { 3 } else { 1 }) {
                var a = V { .. };
                var v = s;
                if i.shape == BLOCK {
                    let axis = V { x: i.g[side * 3], y: i.g[side * 3 + 1], z: i.g[side * 3 + 2] };
                    let y = dot(axis, x);
                    let up = i.g[9 + side] + y - i.g[15];
                    let down = i.g[12 + side] - y - i.g[15];
                    a = if up > down { axis } else { V { x: -axis.x, y: -axis.y, z: -axis.z } };
                    v = if up > down { up } else { down };
                    if size_of(v) > 0.15 { continue; }
                } else { a = away_from(i, x); }
                var new = count < 3;
                for k in 0..count { if size_of(dot(a, g[k])) > 0.98 { new = false; } }
                if !new { continue; }
                g[count] = a;
                d[count] = dot(a, plus(x, room.p, -1.0)) - v;
                count += 1;
            }
        }
        if count == 0 { return -1.0; }
        // The nearest place that lies in all of these planes: room.p + a sum of their directions.
        var m: f32[12] = [0.0; 12];
        for a in 0..count { for b in 0..count { m[a * 4 + b] = dot(g[a], g[b]); } m[a * 4 + 3] = d[a]; }
        for a in 0..count {
            if size_of(m[a * 4 + a]) < 0.0005 { return -1.0; }
            for b in 0..count {
                if b == a { continue; }
                let k = m[b * 4 + a] / m[a * 4 + a];
                for c in 0..4 { m[b * 4 + c] = m[b * 4 + c] - k * m[a * 4 + c]; }
            }
        }
        var y = room.p;
        for a in 0..count { y = plus(y, g[a], m[a * 4 + 3] / m[a * 4 + a]); }
        let step = apart(x, y);
        if step > 0.4 { return -1.0; }
        x = y;
        if step < 0.0001 { return apart(x, room.p); }
    }
    return apart(x, room.p);
}
// `v`: what the value of the world says, in cells of level 0. Never less than that, and not more than there is, but for a few millimetres.
fn real_room(w: const World&, s: const Spot&, v: f64) -> f64 {
    if !(v >= 0.0 && v < 16.0) { return v; }
    let f = frame_of(s, 2, 0);
    ask_in(w, f);
    let at = way(f, s);
    room.p = V { x: at[0], y: at[1], z: at[2] };
    room.asked = 0;
    room.work = 0;
    let least = (v * 0.25) as! f32;
    // Without a cut near by, the value is right.
    var cut = false;
    for &i in asked.items { if (i.op == REMOVE || i.op == FLATTEN || flows(w, i.recipe)) && i.shape != PLANE && i.shape != END && shape_distance(i, at) < ROOM { cut = true; break; } }
    if !cut { return v; }
    // Is there matter where the value says?
    let e: f32 = 0.02;
    var g = V { x: solid_at(w, asked, plus(room.p, V { x: 1.0, .. }, e)) - solid_at(w, asked, plus(room.p, V { x: 1.0, .. }, -e)),
        y: solid_at(w, asked, plus(room.p, V { y: 1.0, .. }, e)) - solid_at(w, asked, plus(room.p, V { y: 1.0, .. }, -e)),
        z: solid_at(w, asked, plus(room.p, V { z: 1.0, .. }, e)) - solid_at(w, asked, plus(room.p, V { z: 1.0, .. }, -e)) };
    g = unit_of(g);
    if dot(g, g) > 0.5 && solid_at(w, asked, plus(room.p, g, -(least + 0.02))) < -0.001 { return v; }
    // No. Then the nearest surface that is really there.
    var best = ROOM;
    near_items.clear();
    room.wet = false;
    for &i in asked.items {
        if i.shape == PLANE || i.shape == END { continue; }
        let d = shape_distance(i, at);
        if d - i.blend < ROOM { near_items.push(i); if flows(w, i.recipe) { room.wet = true; } }
    }
    for &i in near_items {
        if i.op == PAINT || i.op == FLATTEN || i.shape == RING { continue; }
        let d = shape_distance(i, at);
        let a = away_from(i, room.p);
        if d >= 0.0 {
            if d < best && i.op == ADD && is_real(w, asked, V { x: -a.x, y: -a.y, z: -a.z }, d) { best = d; }
            continue;
        }
        if i.shape != BLOCK { if -d < best && is_real(w, asked, a, -d) { best = -d; } continue; }
        for k in 0..3 {
            let axis = V { x: i.g[k * 3], y: i.g[k * 3 + 1], z: i.g[k * 3 + 2] };
            let y = dot(axis, room.p);
            let up = i.g[15] - i.g[9 + k] - y;
            let down = i.g[15] - i.g[12 + k] + y;
            if up < best && is_real(w, asked, axis, up) { best = up; }
            if down < best && is_real(w, asked, V { x: -axis.x, y: -axis.y, z: -axis.z }, down) { best = down; }
        }
    }
    let c = column(w, asked.frame, asked.evens, at[0], at[2], asked.wide, asked.parts);
    asked.last_x = -1.0;
    let deep, recipe = ground(w, asked.frame, asked.evens, c, at, asked.wide, asked.parts);
    room.ground = deep < best;
    // And nothing may be nearer: an edge, a corner, the ground.
    boxes.clear();
    room.free = best - ROOM_SURE;
    if near_items.len > ROOM_ITEMS { return v; }
    put_box(Cube { at: room.p, half: best, near: 0.0, which: [~(0 as u64); 4] });
    while boxes.len > 0 {
        let b = take_box();
        if b.near >= room.free { break; }
        if room.work > ROOM_WORK { best = largest_of(b.near, 0.0); break; }
        if !can_hold(w, asked, b) { continue; }
        let which = room.touch;
        if b.half < ROOM_THIN {
            var x = b.at;
            var real = solid_at(w, asked, x) < -0.001;
            for i in 0..8 { if real { break; } x = V { x: b.at.x + (if i & 1 != 0 { b.half } else { -b.half }), y: b.at.y + (if i & 2 != 0 { b.half } else { -b.half }), z: b.at.z + (if i & 4 != 0 { b.half } else { -b.half }) }; real = solid_at(w, asked, x) < -0.001; }
            if !real { continue; }
            let d = edge_at(asked, x);
            if d >= b.near - 0.001 && d < apart(x, room.p) + 0.001 { if d < best { best = d; room.free = best - ROOM_SURE; } }
            else { best = b.near; break; }     // nothing is nearer than this box: the boxes come in that order
            continue;
        }
        let h = b.half * 0.5;
        for i in 0..8 {
            let m = V { x: b.at.x + (if i & 1 != 0 { h } else { -h }), y: b.at.y + (if i & 2 != 0 { h } else { -h }), z: b.at.z + (if i & 4 != 0 { h } else { -h }) };
            let to = V { x: largest_of(size_of(m.x - room.p.x) - h, 0.0), y: largest_of(size_of(m.y - room.p.y) - h, 0.0), z: largest_of(size_of(m.z - room.p.z) - h, 0.0) };
            let near = root(dot(to, to));
            if near < room.free { put_box(Cube { at: m, half: h, near: near, which: which }); }
        }
    }
    let told = best as f64 * 4.0;
    return if told > v { told } else { v };
}
