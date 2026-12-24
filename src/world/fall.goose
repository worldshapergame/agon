// src/world/fall.goose (WS3): a loose piece that nothing holds falls, tips over, rolls and comes to rest, on the ground, on what was built and on other pieces.
// It happens once per tick, on the processor, only with + - x / and roots, and what it leaves behind is whole numbers: the same on every device.
//   - A piece touches with marks: balls of a radius of its own (corners, ends, the ball of a ball), and points on its faces. They are found once, in its own frame,
//     when its form changes; so are its middle and how heavy it is to turn.
//   - Where a mark is near something, the way into it is stopped, with friction. A piece that hardly moves for half a second sleeps, and costs nothing until something
//     beside it changes.
//   - A hand pulls a point of a piece to a place, with limited force, in the same sums as the touches: so walls still stop what is carried, and it hangs and swings.
// Not yet: pieces do not push each other (what is hit stands like a wall), and nothing floats. Plan: docs/plans/ws3-pieces.md, step 4.
import core;
import .ask;
import .index;
import .memory;
import .number;
import .piece;
import .question;
import .region;
import .shape;
namespace world;

let CALM: i32 = 30;                            // after so many calm ticks it sleeps
let WEIGHT: f64 = 0.0436;                      // 9.81 m/s², in cells per tick and tick
let FASTEST: f64 = 8.0;                        // cells per tick: 30 m/s
let GRIP: f64 = 0.6;
let PULL: f64 = 0.5;                           // what a hand can do in a tick, for a weight of 1: eleven times what gravity does
let CARRY: f64 = 2.0;                          // cells per tick: no hand moves a piece faster than 7.5 m/s
let MOST_MARKS: i64 = 240;
let HIGH: i64 = 900000;                        // cells: so high above the ground of `bench` nothing else is near

struct Feeler { p: f64[3] = [0.0; 3], r: f64 = 0.0 }             // from the middle of the piece, in cells of its own frame
struct Body { first: i64 = 0, count: i64 = 0, middle: f64[3] = [0.0; 3], ease: f64[9] = [0.0; 9], wide: f64 = 0.0 }           // ease: how easily it turns, the inverse of its inertia for a mass of 1
struct Touch { arm: f64[3] = [0.0; 3], n: f64[3] = [0.0; 3], a: f64[3] = [0.0; 3], b: f64[3] = [0.0; 3], gap: f64 = 0.0, want: f64 = 0.0, by: f64 = 0.0, by_a: f64 = 0.0, by_b: f64 = 0.0, m: f64 = 0.0, m_a: f64 = 0.0, m_b: f64 = 0.0 }

fn sum_of(a: f64[3], b: f64[3]) -> f64[3] { return [a[0] + b[0], a[1] + b[1], a[2] + b[2]]; }
fn times_of(a: f64[3], x: f64) -> f64[3] { return [a[0] * x, a[1] * x, a[2] * x]; }
fn dot_of(a: f64[3], b: f64[3]) -> f64 { return (a[0] * b[0] + a[1] * b[1]) + a[2] * b[2]; }
fn cross_of(a: f64[3], b: f64[3]) -> f64[3] { return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]; }
fn length_of(a: f64[3]) -> f64 { return sqrt(dot_of(a, a)); }
fn by_rows(m: const f64[9]&, v: f64[3]) -> f64[3] { return [(m[0] * v[0] + m[1] * v[1]) + m[2] * v[2], (m[3] * v[0] + m[4] * v[1]) + m[5] * v[2], (m[6] * v[0] + m[7] * v[1]) + m[8] * v[2]]; }
fn level_under(size: f64) -> i32 {             // the coarsest level with cells not larger than this
    var l: i32 = 0;
    while l > FINEST && cells(l) > size { l -= 1; }
    while l < COARSEST && cells(l + 1) <= size { l += 1; }
    return l;
}
fn steps32(v: f64[3]) -> i64[3] { return [whole64(v[0] * 32768.0), whole64(v[1] * 32768.0), whole64(v[2] * 32768.0)]; }

// ── What a piece is like: its middle, its marks ─────────────────────────────────────────

var bench = World { .. };                      // here a copy of the piece lies in its own frame, wherever the real one is: so the result is the same on every device
fn on_bench(p: f64[3], level: i32) -> f64 { let s = moved(Spot { cell: [0, HIGH, 0], .. }, steps32(p));  let d, recipe = look(bench, s, level, level);  return d * cells(level); }

fn weigh(w: World&, i: i64) {
    let id = w.pieces[i].id;
    w.pieces[i].body = -1;
    create(bench, 0, 1);
    let on = core::PieceId { id: 17 };
    let pose = Piece { at: core::FinePos { cell: core::CellPos { x: 0, y: HIGH, z: 0 }, .. }, .. };
    lay_piece(bench, on, pose);
    var slots: i64[>..] = [];
    let rest = region_known(w, core::RegionKey { level: REST, .. });
    if rest < 0 { return; }
    var s = w.regions[rest].first as i64;
    while s >= 0 { if w.kept[s].here && w.kept[s].edit.on.id == id { slots.push(s); }  s = w.kept[s].after; }
    sort(slots) { a, b => w.kept[a].order < w.kept[b].order };
    var marks: Feeler[>..] = [];                 // still from the corner of the frame
    for k in 0..slots.len {
        var e = w.kept[slots[k]].edit;
        e.on = on;
        let new = core::EditId { id: (k + 1) as! u32 };
        add_edit(bench, new, e);
        var points: StrokePoint[>..] = [];
        if is_stroke(e) { own_points(w, slots[k], points);  for &p in points { add_point(bench, new, p); } }
        if number_of(e.op) == ADD { mark_shape(e, points, marks); }
    }
    var lo: f64[3] = [1.0e30; 3];
    var hi: f64[3] = [-1.0e30; 3];
    for &k in bench.kept {
        if !k.here || number_of(k.edit.op) != ADD { continue; }
        var at = k.first;
        while at != 0 {
            let unit = cells(((bench.mem[at + E_WHAT] >> 16) & 255) as i32 - 64) / 32768.0;
            for a in 0..3 {
                let there = (cell_of_entry(bench, at, a) - (if a == 1 { HIGH } else { 0 })) as f64 + (word_i(bench, at + E_SUB + a) & 32767) / 32768.0;
                let half = word_i(bench, at + E_HALF + a) * unit;
                lo[a] = smaller(lo[a], there - half);
                hi[a] = larger(hi[a], there + half);
            }
            at = bench.mem[at + E_NEXT];
        }
    }
    if lo[0] > hi[0] { return; }
    // Its middle and its inertia, from 12 x 12 x 12 places.
    let grid: i64 = 12;
    var h: f64[3] = [0.0; 3];
    for a in 0..3 { h[a] = larger(hi[a] - lo[a], 0.001) / grid; }
    let level = level_under(smaller(smaller(h[0], h[1]), h[2])) - 3;
    let fine = if level < FINEST { FINEST } else { level };
    var n = 0.0;
    var one: f64[3] = [0.0; 3];
    var two: f64[6] = [0.0; 6];                // xx yy zz xy xz yz
    for x in 0..grid { for y in 0..grid { for z in 0..grid {
        let p = [lo[0] + h[0] * (x + 0.5), lo[1] + h[1] * (y + 0.5), lo[2] + h[2] * (z + 0.5)];
        if on_bench(p, fine) >= 0.0 { continue; }
        n += 1.0;
        for a in 0..3 { one[a] += p[a];  two[a] += p[a] * p[a]; }
        two[3] += p[0] * p[1];  two[4] += p[0] * p[2];  two[5] += p[1] * p[2];
    } } }
    if n < 1.0 { return; }
    var b = Body { .. };
    for a in 0..3 { b.middle[a] = one[a] / n; }
    for a in 0..3 { two[a] = two[a] / n - b.middle[a] * b.middle[a] + h[a] * h[a] / 12.0; }
    two[3] = two[3] / n - b.middle[0] * b.middle[1];  two[4] = two[4] / n - b.middle[0] * b.middle[2];  two[5] = two[5] / n - b.middle[1] * b.middle[2];
    b.ease = opposite([two[1] + two[2], two[0] + two[2], two[0] + two[1], -two[3], -two[4], -two[5]]);
    // Marks of shapes count only where the shape is still there: something may have been cut away.
    b.first = w.marks.len;
    for &m in marks {
        if b.count >= MOST_MARKS / 2 { break; }
        let l = level_under(larger(m.r * 0.5, 0.25)) - 1;
        if on_bench(m.p, if l < FINEST { FINEST } else { l }) > 0.05 - m.r * 0.85 { continue; }
        w.marks.push(Feeler { p: sum_of(m.p, times_of(b.middle, -1.0)), r: m.r });
        b.count += 1;
    }
    // Points on its faces: where 5 x 5 lines along every axis go in and come out.
    for a in 0..3 { for u in 0..5 { for v in 0..5 {
        var p: f64[3] = [0.0; 3];
        let c = (a + 1) % 3;
        let d = (a + 2) % 3;
        p[c] = lo[c] + (hi[c] - lo[c]) * (0.02 + 0.24 * u);
        p[d] = lo[d] + (hi[d] - lo[d]) * (0.02 + 0.24 * v);
        for side in 0..2 {
            let from = if side == 0 { lo[a] } else { hi[a] };
            let step = (if side == 0 { hi[a] - lo[a] } else { lo[a] - hi[a] }) / 24.0;
            var k = 0;
            while k < 24 { p[a] = from + step * (k + 0.5);  if on_bench(p, fine) < 0.0 { break; }  k += 1; }
            if k == 24 { break; }              // this line meets nothing
            var out = from + step * (k - 0.5);
            var within = p[a];
            for r in 0..14 { let half = (out + within) * 0.5;  p[a] = half;  if on_bench(p, fine) < 0.0 { within = half; } else { out = half; } }
            p[a] = within;
            var known = false;                 // a point on a ball that is a mark says nothing new
            for m in b.first..b.first + b.count { if w.marks[m].r > 0.0 && length_of(sum_of(sum_of(p, times_of(b.middle, -1.0)), times_of(w.marks[m].p, -1.0))) < w.marks[m].r + 0.01 { known = true;  break; } }
            if !known && b.count < MOST_MARKS { w.marks.push(Feeler { p: sum_of(p, times_of(b.middle, -1.0)), r: 0.0 });  b.count += 1; }
        }
    } } }
    for k in b.first..b.first + b.count { b.wide = larger(b.wide, length_of(w.marks[k].p) + w.marks[k].r); }
    w.bodies.push(b);
    w.pieces[i].body = w.bodies.len;
}
fn mark_shape(e: const Edit&, points: const StrokePoint[>..]&, out: Feeler[>..]&) {
    let c = cells(e.level) / 65536.0;
    let at = away_of(spot_of(e.at));
    let axes = axes_of(e.turn);
    fn put_mark(out: Feeler[>..]&, axes: const f64[9]&, at: f64[3], x: f64, y: f64, z: f64, r: f64) { out.push(Feeler { p: sum_of(at, turned_by(axes, [x, y, z])), r: r }); }
    match e.shape {
        Ball s => { put_mark(out, axes, at, 0.0, 0.0, 0.0, larger(s.r * c, 0.0)); },
        Block s => {
            let h = [larger(s.half[0] * c, 0.0), larger(s.half[1] * c, 0.0), larger(s.half[2] * c, 0.0)];
            let r = smaller(larger(s.r * c, 0.0), smaller(h[0], smaller(h[1], h[2])));
            for k in 0..8 { put_mark(out, axes, at, (if k & 1 != 0 { 1.0 } else { -1.0 }) * (h[0] - r), (if k & 2 != 0 { 1.0 } else { -1.0 }) * (h[1] - r), (if k & 4 != 0 { 1.0 } else { -1.0 }) * (h[2] - r), r); }
        },
        Tube s => { let r = larger(s.r * c, 0.0);  let half = larger(s.half_len * c - r, 0.0);  put_mark(out, axes, at, 0.0, half, 0.0, r);  put_mark(out, axes, at, 0.0, -half, 0.0, r); },
        Ring s => { for k in 0..16 { let a = k * 0.39269908169872414;  put_mark(out, axes, at, core::exact_cos(a) * s.r * c, 0.0, core::exact_sin(a) * s.r * c, larger(s.t * c, 0.0)); } },
        Stroke s => {
            var sum: i64[3] = [0; 3];
            let every = points.len / 32 + 1;
            for i in 0..points.len {
                for k in 0..3 { sum[k] += points[i].step[k]; }
                if i % every == 0 || i == points.len - 1 { out.push(Feeler { p: sum_of(at, [sum[0] * c * 64.0, sum[1] * c * 64.0, sum[2] * c * 64.0]), r: points[i].r * c * 1024.0 }); }
            }
        },
    }
}
fn away_of(s: Spot) -> f64[3] { return [s.cell[0] + s.sub[0] / 32768.0, s.cell[1] + s.sub[1] / 32768.0, s.cell[2] + s.sub[2] / 32768.0]; }
fn opposite(m: f64[6]) -> f64[9] {             // the inverse of a matrix that is the same across its diagonal: xx yy zz xy xz yz
    let a = m[1] * m[2] - m[5] * m[5];
    let b = m[4] * m[5] - m[3] * m[2];
    let c = m[3] * m[5] - m[4] * m[1];
    let all = (m[0] * a + m[3] * b) + m[4] * c;
    if !(all > 1.0e-30) { return [0.0; 9]; }   // too thin to turn
    let s = 1.0 / all;
    let e = (m[3] * m[4] - m[0] * m[5]) * s;
    return [a * s, b * s, c * s, b * s, (m[0] * m[2] - m[4] * m[4]) * s, e, c * s, e, (m[0] * m[1] - m[3] * m[3]) * s];
}
// The form of a piece changed: it is weighed again as soon as it moves, and it wakes.
fn other_form(w: World&, on: core::PieceId) {
    if on.id == 0 { return; }
    let i = lying(w, on);
    if i < 0 { return; }
    w.pieces[i].body = 0;
    wake(w, i);
}

// ── Sleeping and waking ─────────────────────────────────────────────────────────────────

fn wake(w: World&, i: i64) { if w.pieces[i].calm == 0 { return; }  var l = w.pieces[i];  l.calm = 0;  restless(w, i, l); }
// Something changed in a box of the world: whoever lies there wakes. but: this one does not count.
fn stir(w: World&, lo: const Spot&, hi: const Spot&, but: i64) {
    for i in 0..w.pieces.len {
        if i == but || w.pieces[i].calm == 0 || !w.pieces[i].there { continue; }
        if w.pieces[i].body == 0 { weigh(w, i); }                               // it slept when it came from a file
        let body = w.pieces[i].body;
        let wide = if body > 0 { (w.bodies[body - 1].wide + length_of(w.bodies[body - 1].middle)) * w.pieces[i].p.scale / 65536.0 + 2.0 } else { 1.0e9 };         // around its place
        let at = spot_of(w.pieces[i].p.at);
        var near = true;
        for k in 0..3 { if at.cell[k] - hi.cell[k] > wide || lo.cell[k] - at.cell[k] > wide { near = false; } }
        if near { wake(w, i); }
    }
}
fn someone_sleeps(w: const World&) -> bool { for &p in w.pieces { if p.calm > 0 && p.there { return true; } }  return false; }
fn stir_piece(w: World&, id: core::PieceId) {  // where all of a piece lies
    let rest = region_known(w, core::RegionKey { level: REST, .. });
    if rest < 0 || !someone_sleeps(w) { return; }
    var s = w.regions[rest].first as i64;
    while s >= 0 { if w.kept[s].here && w.kept[s].edit.on.id == id.id { stir_boxes(w, s, true, lying(w, id)); }  s = w.kept[s].after; }
}
fn stir_edit(w: World&, slot: i64, all: bool) {                // all: or only the newest piece of a stroke
    if slot < 0 || !w.kept[slot].here { return; }
    other_form(w, w.kept[slot].edit.on);
    if someone_sleeps(w) { stir_boxes(w, slot, all, -1); }
}
fn stir_boxes(w: World&, slot: i64, all: bool, but: i64) {
    var e = if all { w.kept[slot].first } else { w.kept[slot].last };
    while e != 0 {
        let level = ((w.mem[e + E_WHAT] >> 16) & 255) as i32 - 64;
        var lo = Spot { .. };
        for k in 0..3 { lo.cell[k] = cell_of_entry(w, e, k); }
        var hi = lo;
        for k in 0..3 { let half = whole64(word_i(w, e + E_HALF + k) / 32768.0 * cells(level)) + 1;  lo.cell[k] = wrapping(lo.cell[k], -half);  hi.cell[k] = wrapping(hi.cell[k], half); }
        stir(w, lo, hi, but);
        e = w.mem[e + E_NEXT];
    }
}

// ── One tick ────────────────────────────────────────────────────────────────────────────

// How far the next solid thing is that is not of this piece, in cells of the level, right up to 4. The same sums as `solid` in ask.goose.
fn firm_but(w: const World&, s: Spot, level: i32, detail: i32, group: u32) -> f64 {
    let f = frame_of(s, level, detail);
    ask_in(w, f);
    let at = way(f, s);
    let c = column(w, f, asked.evens, at[0], at[2], asked.wide, asked.parts);
    asked.last_x = -1.0;
    let d, recipe = ground(w, f, asked.evens, c, at, asked.wide, asked.parts);
    var m = Mix { d: d, recipe: recipe, .. };
    var one = d;
    var least = one;
    for &i in asked.items {
        if i.group != 0 && i.group == group { continue; }
        if i.group != m.group { least = lesser(least, one);  one = AIR;  next_group(m, i.group); }
        let before = m.d;
        mix_in(m, i, at);
        if i.last { one = mix_solid(m, before, one, i, flows(w, i.recipe)); }
    }
    if m.group != 0 { one = lesser(least, one); }
    return clamp(one, -4.0, 4.0);
}
fn away_from(w: const World&, s: Spot, group: u32, level: i32, detail: i32) -> f64[3] {     // which way leads out
    let h: i64 = 1 << (level + 12);            // an eighth of a cell
    var n: f64[3] = [0.0; 3];
    for k in 0..3 {
        var by: i64[3] = [0; 3];
        by[k] = h;
        let more = firm_but(w, moved(s, by), level, detail, group);
        by[k] = -h;
        n[k] = more - firm_but(w, moved(s, by), level, detail, group);
    }
    let long = length_of(n);
    return if long > 1.0e-6 { times_of(n, 1.0 / long) } else { [0.0, 1.0, 0.0] };
}

fn held(hands: const Hand[:], id: u32) -> bool { for &h in hands { if h.id.id == id { return true; } }  return false; }
fn fall_all(w: World&, out: core::PieceId[>..]&, hands: const Hand[:]) {
    var which: i64[>..] = [];
    for i in 0..w.pieces.len { let l .= w.pieces[i];  if l.there && l.p.loose && l.id > 16 && (l.calm < CALM || held(hands, l.id)) { which.push(i); } }
    sort(which) { a, b => w.pieces[a].id < w.pieces[b].id };                   // the list itself may stand in another order on another device
    for i in which { if fall_one(w, i, hands) { out.push(core::PieceId { id: w.pieces[i].id }); } }
    if w.marks.len > 100000 { w.marks.clear();  w.bodies.clear();  for &l in w.pieces { l.body = 0; } }           // many forms ago: all are weighed again when needed
}
struct Pull { arm: f64[3] = [0.0; 3], own: f64[3] = [0.0; 3], to: f64[3] = [0.0; 3], want: f64[3] = [0.0; 3], m: f64[3] = [0.0; 3], by: f64[3] = [0.0; 3] }         // of a hand; own: in the piece, from its middle; to: from the place of the piece at the beginning of the tick
var pulls: Pull[>..] = [];
var touching: Touch[>..] = [];  var near_marks: i64[>..] = [];
fn fall_one(w: World&, i: i64, hands: const Hand[:]) -> bool {       // true: it lies somewhere else now
    if w.pieces[i].body == 0 { weigh(w, i); }
    if w.pieces[i].body < 0 { return false; }
    var l = w.pieces[i];
    let b = w.bodies[l.body - 1];
    let group = (i + 1) as u32;
    let size = (if l.p.scale < 1 { 1 } else { l.p.scale }) / 65536.0;
    let wide = b.wide * size;
    let base = spot_of(l.p.at);
    for k in 0..3 { if base.cell[k] > FAR_OUT / 2 || base.cell[k] < -FAR_OUT / 2 { return false; } }
    var q: f64[4] = [l.p.turn.q[0], l.p.turn.q[1], l.p.turn.q[2], l.p.turn.q[3]];
    q = of_length_1(q);
    var axes = axes_from(q);
    var c = turned_by(axes, times_of(b.middle, size));                         // its middle, from its place at the beginning of the tick
    var v = [l.go[0] / 65536.0, l.go[1] / 65536.0, l.go[2] / 65536.0];
    var o = [l.spin[0] / 16777216.0, l.spin[1] / 16777216.0, l.spin[2] / 16777216.0];
    pulls.clear();
    for &h in hands {
        if h.id.id != l.id || pulls.len >= 16 { continue; }
        let grip = spot_of(h.grip);
        let to = spot_of(h.to);
        var one = Pull { .. };
        for k in 0..3 {
            one.own[k] = (clamp(grip.cell[k], -FAR_OUT, FAR_OUT) + grip.sub[k] / 32768.0 - b.middle[k]) * size;
            one.to[k] = clamp(wrapping(to.cell[k], -base.cell[k]), -FAR_OUT, FAR_OUT) + (to.sub[k] - base.sub[k]) / 32768.0;
        }
        pulls.push(one);
    }
    let more = if pulls.len > 0 { PULL * 3.0 } else { 0.0 };   // so much faster it can become in this tick
    // Is anything near? If not, it flies, and that is one step.
    let fast = length_of(v) + length_of(o) * wide + WEIGHT + more;
    let above = level_under(wide + fast + 1.0) + 1;
    let far = if above > COARSEST { COARSEST } else { above };
    let free = firm_but(w, moved(base, steps32(c)), far, far, group) * cells(far) * 0.5;
    let flies = free > wide + fast + 0.5;
    var steps: i64 = if flies { 1 } else { floor(fast / 0.4) as! i64 + 1 };
    if steps > 24 { steps = 24; }
    let dt = 1.0 / steps;
    var touched = false;
    near_marks.clear();
    if !flies { for k in b.first..b.first + b.count { near_marks.push(k); } }
    let level: i32 = -1;
    let detail: i32 = -4;
    for step in 0..steps {
        v[1] -= WEIGHT * dt;
        let rush = length_of(v);
        if rush > FASTEST { v = times_of(v, FASTEST / rush); }
        touching.clear();
        if !flies {
            let reach = (length_of(v) + length_of(o) * wide + more) * dt + 0.05;
            var kept: i64 = 0;                 // after the first step only marks that can still get near something
            for which in 0..near_marks.len {
                let k = near_marks[which];
                let arm = turned_by(axes, times_of(w.marks[k].p, size));
                let r = w.marks[k].r * size;
                // A large ball: asked where its value still says something.
                var lev = level;
                while lev < COARSEST && cells(lev) * 3.0 < r + reach { lev += 1; }
                let s = moved(base, steps32(sum_of(c, arm)));
                let det = if lev - 3 < detail { detail } else { lev - 3 };
                let gap = firm_but(w, s, lev, det, group) * cells(lev) - r;
                if step > 0 || gap < fast * 2.0 + 0.3 || fast * 2.0 + 0.3 > cells(lev) * 4.0 - r { near_marks[kept] = k;  kept += 1; }
                if gap > reach || touching.len >= 64 { continue; }
                let n = away_from(w, s, group, lev, det);
                var t = Touch { arm: sum_of(arm, times_of(n, -r)), n: n, gap: gap, .. };
                t.a = if n[1] * n[1] < 0.5 { cross_of(n, [0.0, 1.0, 0.0]) } else { cross_of(n, [1.0, 0.0, 0.0]) };
                t.a = times_of(t.a, 1.0 / length_of(t.a));
                t.b = cross_of(n, t.a);
                touching.push(t);
            }
            near_marks.resize(kept, 0);
        }
        // How easily it turns around the axes of the world.
        var ease: f64[9] = [0.0; 9];
        for k in 0..3 {
            var unit: f64[3] = [0.0; 3];
            unit[k] = 1.0;
            let own = [dot_of([axes[0], axes[1], axes[2]], unit), dot_of([axes[3], axes[4], axes[5]], unit), dot_of([axes[6], axes[7], axes[8]], unit)];
            let column = turned_by(axes, by_rows(b.ease, own));
            for a in 0..3 { ease[a * 3 + k] = column[a] / (size * size); }
        }
        fn light(ease: const f64[9]&, arm: f64[3], way: f64[3]) -> f64 { let x = cross_of(arm, way);  return 1.0 / (1.0 + dot_of(x, by_rows(ease, x))); }
        for &t in touching {
            t.m = light(ease, t.arm, t.n);  t.m_a = light(ease, t.arm, t.a);  t.m_b = light(ease, t.arm, t.b);
            let speed = dot_of(sum_of(v, cross_of(o, t.arm)), t.n);
            t.want = if t.gap > 0.0 { -t.gap / dt } else { smaller(larger(-t.gap - 0.01, 0.0) * 0.2 / dt, 0.4) };
            if speed < -0.35 && speed * dt < -t.gap { t.want = larger(t.want, speed * -0.2); }             // it bounces a little
        }
        for &h in pulls {
            h.arm = turned_by(axes, h.own);
            h.want = times_of(sum_of(h.to, times_of(sum_of(c, h.arm), -1.0)), 0.3);                    // a third of the way in every tick: it follows softly
            let rush_ = length_of(h.want);
            if rush_ > CARRY { h.want = times_of(h.want, CARRY / rush_); }
            for k in 0..3 { var way: f64[3] = [0.0; 3];  way[k] = 1.0;  h.m[k] = light(ease, h.arm, way);  h.by[k] = 0.0; }
        }
        fn push(v: f64[3]&, o: f64[3]&, ease: const f64[9]&, arm: f64[3], way: f64[3], by: f64) { v = sum_of(v, times_of(way, by));  o = sum_of(o, times_of(by_rows(ease, cross_of(arm, way)), by)); }
        for round in 0..(if touching.len > 0 { 16 } else if pulls.len > 0 { 6 } else { 0 }) {
          for &h in pulls { for k in 0..3 {
            var way: f64[3] = [0.0; 3];
            way[k] = 1.0;
            let old = h.by[k];
            h.by[k] = clamp(old + (h.want[k] - dot_of(sum_of(v, cross_of(o, h.arm)), way)) * h.m[k], -PULL * dt, PULL * dt);
            push(v, o, ease, h.arm, way, h.by[k] - old);
          } }
          for &t in touching {
            let old = t.by;
            t.by = larger(old + (t.want - dot_of(sum_of(v, cross_of(o, t.arm)), t.n)) * t.m, 0.0);
            push(v, o, ease, t.arm, t.n, t.by - old);
            let most = t.by * GRIP;
            let old_a = t.by_a;
            t.by_a = clamp(old_a - dot_of(sum_of(v, cross_of(o, t.arm)), t.a) * t.m_a, -most, most);
            push(v, o, ease, t.arm, t.a, t.by_a - old_a);
            let old_b = t.by_b;
            t.by_b = clamp(old_b - dot_of(sum_of(v, cross_of(o, t.arm)), t.b) * t.m_b, -most, most);
            push(v, o, ease, t.arm, t.b, t.by_b - old_b);
        } }
        for &t in touching { if t.by > 0.0 { touched = true; } }
        c = sum_of(c, times_of(v, dt));
        let h = times_of(o, dt * 0.5);
        q = of_length_1([q[0] + (h[0] * q[3] + h[1] * q[2] - h[2] * q[1]), q[1] + (h[1] * q[3] + h[2] * q[0] - h[0] * q[2]), q[2] + (h[2] * q[3] + h[0] * q[1] - h[1] * q[0]), q[3] - (h[0] * q[0] + h[1] * q[1] + h[2] * q[2])]);
        axes = axes_from(q);
    }
    let slower = if touched { 0.99 } else { 0.9995 };         // what rolls comes to rest
    let turns = length_of(o);
    let drag = if touched { 0.0015 / larger(wide, 0.1) } else { 0.0 };         // too little to hold a door that leans by more than 2 degrees
    o = if turns <= drag { [0.0; 3] } else { times_of(o, (if pulls.len > 0 { 0.92 } else { slower }) * (1.0 - drag / turns)) };                 // in a hand it soon stops swinging
    v = times_of(v, 0.9995);
    // Back to whole numbers.
    let old = l.p;
    for k in 0..4 { l.p.turn.q[k] = core::whole((if q[3] < 0.0 { -q[k] } else { q[k] }) * 16384.0, 16384.0) as i16; }
    let lies = axes_of(l.p.turn);
    l.p.at = fine_of(moved(base, steps32(sum_of(c, times_of(turned_by(lies, times_of(b.middle, size)), -1.0)))));
    let quiet = length_of(v) < 0.008 && length_of(o) * wide < 0.012;
    l.calm = if quiet { l.calm + 1 } else { 0 };
    if pulls.len > 0 && l.calm >= CALM { l.calm = CALM - 1; }  // in a hand it never sleeps: else it would stay in the air when the hand opens
    if l.calm >= CALM { v = [0.0; 3];  o = [0.0; 3];  l.p = old; }
    for k in 0..3 { l.go[k] = core::whole(v[k] * 65536.0, 2147483647.0) as i32;  l.spin[k] = core::whole(o[k] * 16777216.0, 2147483647.0) as i32; }
    if l.p.at == old.at && l.p.turn == old.turn { restless(w, i, l);  return false; }
    let id = core::PieceId { id: l.id };
    lay_piece(w, id, l.p);
    restless(w, i, l);
    if !quiet {                                // whoever lies on it or beside it wakes
        let around = whole64(wide) + 2;
        let middle = moved(base, steps32(c));
        var lo = middle;
        var hi = middle;
        for k in 0..3 { lo.cell[k] -= around;  hi.cell[k] += around; }
        stir(w, lo, hi, i);
    }
    return true;
}
fn of_length_1(q: f64[4]) -> f64[4] {
    let n = (q[0] * q[0] + q[1] * q[1]) + (q[2] * q[2] + q[3] * q[3]);
    if n < 1.0e-12 { return [0.0, 0.0, 0.0, 1.0]; }
    let s = 1.0 / sqrt(n);
    return [q[0] * s, q[1] * s, q[2] * s, q[3] * s];
}
fn axes_from(q: f64[4]) -> f64[9] {            // of a turn of length 1; the same rows as `axes_of`
    let x = q[0];  let y = q[1];  let z = q[2];  let w = q[3];
    return [
        1.0 - 2.0 * (y * y + z * z), 2.0 * (x * y + w * z), 2.0 * (x * z - w * y),
        2.0 * (x * y - w * z), 1.0 - 2.0 * (x * x + z * z), 2.0 * (y * z + w * x),
        2.0 * (x * z + w * y), 2.0 * (y * z - w * x), 1.0 - 2.0 * (x * x + y * y),
    ];
}
