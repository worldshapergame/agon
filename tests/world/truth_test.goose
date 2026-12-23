// tests/world/truth_test.goose (WS3): the exact world against a slow calculation with 64-bit decimals: every shape and operation,
// from 1 mm to 1,000 km, far away from the middle of the world, looked at on levels down to cells of 15 micrometres.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";

var state: u32 = 1;
fn next() -> u32 { state += 0x9e3779b9; return core::calm(state); }
fn unit() -> f64 { return next() / 4294967296.0; }
fn swing() -> f64 { return unit() * 2.0 - 1.0; }
fn within(n: i64) -> i64 { return next() % n; }
fn power(n: i64) -> f64 { return if n >= 0 { (1 << n) } else { 1.0 / ((1 << -n)) }; }
fn lesser(a: f64, b: f64) -> f64 { return if a < b { a } else { b }; }
fn greater(a: f64, b: f64) -> f64 { return if a > b { a } else { b }; }
fn within01(a: f64) -> f64 { return lesser(greater(a, 0.0), 1.0); }
fn size(a: f64) -> f64 { return if a < 0.0 { -a } else { a }; }
fn long(x: f64, y: f64, z: f64) -> f64 { return sqrt(x * x + y * y + z * z); }

// An edit is defined by the whole numbers that are stored: axes in 1/2^28.
fn stored(t: core::Turn) -> f64[9] {
    var a = world::axes_of(t);
    for k in 0..9 { a[k] = core::whole(a[k] * 268435456.0, 268435456.0) / 268435456.0; }
    return a;
}
struct Drawn { e: world::Edit = world::Edit { .. }, points: world::StrokePoint[..40] = [], works: f64 = 0.0 }

// The way from one place to another in cells of level 0. Only the difference becomes a decimal.
fn from_to(a: const world::Spot&, b: const world::Spot&) -> f64[3] {
    var out: f64[3] = [0.0; 3];
    for k in 0..3 { out[k] = (((b.cell[k] as! u64 - a.cell[k] as! u64) as! i64) * 32768 + b.sub[k] - a.sub[k]) / 32768.0; }
    return out;
}

// The union of all balls on the way u, with a radius that changes evenly from r0 to r1.
fn ball_at(x: const f64[3]&, u: const f64[3]&, r0: f64, r1: f64, t: f64) -> f64 {
    return long(x[0] - t * u[0], x[1] - t * u[1], x[2] - t * u[2]) - (r0 + t * (r1 - r0));
}
fn cone(x: f64[3], u: f64[3], r0: f64, r1: f64) -> f64 {
    let all = u[0] * u[0] + u[1] * u[1] + u[2] * u[2];
    let rest = all - (r1 - r0) * (r1 - r0);
    if rest <= 0.0 { return ball_at(x, u, r0, r1, if r1 > r0 { 1.0 } else { 0.0 }); }
    let t = (x[0] * u[0] + x[1] * u[1] + x[2] * u[2]) / all;
    let away = long(x[0] - t * u[0], x[1] - t * u[1], x[2] - t * u[2]);
    return ball_at(x, u, r0, r1, within01(t + away * (r1 - r0) / sqrt(all * rest)));
}
// The same by trying: the distance has only one lowest point along the way.
fn check_cone() {
    var worst = 0.0;
    for i in 0..4000 {
        let x: f64[3] = [swing() * 3.0, swing() * 3.0, swing() * 3.0];
        let u: f64[3] = [swing(), swing(), swing()];
        let r0 = unit();
        let r1 = unit();
        var lo = 0.0;
        var hi = 1.0;
        for k in 0..60 {
            let a = lo + (hi - lo) / 3.0;
            let b = hi - (hi - lo) / 3.0;
            if ball_at(x, u, r0, r1, a) < ball_at(x, u, r0, r1, b) { hi = b; } else { lo = a; }
        }
        worst = greater(worst, size(cone(x, u, r0, r1) - ball_at(x, u, r0, r1, lo)));
    }
    print("cone against trying: largest difference ", worst);
    if worst > 1.0e-9 { failed += 1; }
}

fn shape(d: const Drawn&, p: const world::Spot&) -> f64 {
    let e .= d.e;
    let cell = power(e.level);
    let at = world::spot_of(e.at);
    let v = from_to(at, p);
    let one = cell / 65536.0;
    let axes = stored(e.turn);
    let x = axes[0] * v[0] + axes[1] * v[1] + axes[2] * v[2];
    let y = axes[3] * v[0] + axes[4] * v[1] + axes[5] * v[2];
    let z = axes[6] * v[0] + axes[7] * v[1] + axes[8] * v[2];
    match e.shape {
        Ball s => { return long(v[0], v[1], v[2]) - s.r * one; },
        Block s => {
            let r = s.r * one;
            let a = size(x) - s.half[0] * one + r;
            let b = size(y) - s.half[1] * one + r;
            let c = size(z) - s.half[2] * one + r;
            return long(greater(a, 0.0), greater(b, 0.0), greater(c, 0.0)) + lesser(greater(a, greater(b, c)), 0.0) - r;
        },
        Tube s => { return long(x, greater(size(y) - (s.half_len - s.r) * one, 0.0), z) - s.r * one; },
        Ring s => { let q = long(x, z, 0.0) - s.r * one; return long(q, y, 0.0) - s.t * one; },
        Stroke s => {
            var best = 1.0e300;
            var a: f64[3] = [0.0; 3];
            for i in 0..d.points.len {
                var b = a;
                for k in 0..3 { b[k] += d.points[i].step[k] / 1024.0 * cell; }
                let r1 = d.points[i].r / 64.0 * cell;
                if i == 0 { best = long(v[0] - b[0], v[1] - b[1], v[2] - b[2]) - r1; } else {
                    let r0 = d.points[i - 1].r / 64.0 * cell;
                    let u: f64[3] = [b[0] - a[0], b[1] - a[1], b[2] - a[2]];
                    best = lesser(best, cone([v[0] - a[0], v[1] - a[1], v[2] - a[2]], u, r0, r1));
                }
                a = b;
            }
            return best;
        },
    }
}
fn fillet(a: f64, b: f64, r: f64) -> f64 {
    let lo = lesser(a, b);
    if greater(a, b) >= r || r <= 0.0 { return lo; }
    return r - sqrt((r - a) * (r - a) + (r - b) * (r - b));
}
// The distance and the material: flat ground, then all edits in their order.
fn truth(list: const Drawn[:], p: const world::Spot&) -> f64, u32 {
    var d = p.cell[1] + p.sub[1] / 32768.0;
    var recipe: u32 = 0;
    for &one in list {
        let e .= one.e;
        let cell = power(e.level);
        let b = shape(one, p);
        let r = e.blend * cell / 65536.0;
        match e.op {
            Add => { if b < d { recipe = e.recipe; } d = fillet(d, b, r); },
            Remove => { d = -fillet(-d, b, r); },
            Paint => { if b < 0.0 { recipe = e.recipe; } },
            Flatten => {
                if b < 0.0 {
                    let axes = stored(e.turn);
                    let at = world::spot_of(e.at);
    let v = from_to(at, p);
                    let plane = axes[3] * v[0] + axes[4] * v[1] + axes[5] * v[2];
                    let t = if r > 0.0 { within01(-b / r) } else { 1.0 };
                    let to = d + e.strength / 65536.0 * t * t * (3.0 - 2.0 * t) * within01(2.0 - 2.0 * size(d) / one.works) * (plane - d);
                    if to < 0.0 && d >= 0.0 && e.recipe != 0 { recipe = e.recipe; }
                    d = to;
                }
            },
            _ => {},
        }
    }
    return d, recipe;
}

fn any_turn() -> core::Turn {
    return core::Turn { q: [(swing() * 16384.0) as! i16, (swing() * 16384.0) as! i16, (swing() * 16384.0) as! i16, (swing() * 16384.0) as! i16] };
}
fn fixed(x: f64) -> i32 { return core::whole(x * 65536.0, 2147483647.0) as i32; }

// One edit of about this size (cells of level 0), somewhere near a place.
fn any_edit(middle: const world::Spot&, about: f64, kind: i64, op: world::EditOp, soft: bool, out: Drawn&) {
    var level: i64 = 0;
    while power(level) * 40.0 < about { level += 1; }
    while power(level) * 2.5 > about && level > -15 { level -= 1; }
    let s = about / power(level);
    var e = world::Edit { op: op, level: level as i8, turn: any_turn(), recipe: (1 + within(1000)) as u32, .. };
    let unit_of = about * 32768.0;
    e.at = world::fine_of(world::moved(middle, [(swing() * 1.2 * unit_of) as! i64, (swing() * 0.8 * unit_of) as! i64, (swing() * 1.2 * unit_of) as! i64]));
    if soft { e.blend = fixed(s * unit() * 0.7); }
    e.strength = if within(2) == 0 { 65536 } else { (unit() * 65536.0) as! i32 };
    out.points.clear();
    if kind == 0 { e.shape = world::EditShape.Ball { r: fixed(s * (0.3 + unit())) }; }
    if kind == 1 {
        let half = [fixed(s * (0.2 + unit())), fixed(s * (0.2 + unit())), fixed(s * (0.2 + unit()))];
        e.shape = world::EditShape.Block { half: half, r: if within(2) == 0 { 0 } else { fixed(s * 0.15 * unit()) } };
    }
    if kind == 2 { let r = fixed(s * (0.15 + unit() * 0.5)); e.shape = world::EditShape.Tube { r: r, half_len: r + fixed(s * unit()) }; }
    if kind == 3 { e.shape = world::EditShape.Ring { r: fixed(s * (0.6 + unit())), t: fixed(s * (0.1 + 0.3 * unit())) }; }
    if kind == 4 {
        e.shape = world::EditShape.Stroke { first: 0, count: 0 };
        for i in 0..1 + within(40) {
            var q = world::StrokePoint { r: (s * (0.1 + 0.25 * unit()) * 64.0 + 1.0) as! u16, .. };
            for k in 0..3 { q.step[k] = (swing() * s * 0.4 * 1024.0) as! i16; }
            out.points.push(q);
        }
    }
    out.e = e;
}

var failed = 0;
struct Worst { d: f64 = 0.0, wrong: i64 = 0, near: i64 = 0 }

// A group of edits; then places on the surface, asked on all levels where every edit is large enough to count.
fn group(about: f64, count: i64, only: i64, soft: bool, out: Worst&) {
    var w = world::World { .. };
    world::create(w, 0, 1);
    let far = [1000, 1000000, 1000000000000][within(3)];
    let middle = world::Spot { cell: [within(2 * far) - far, 0, within(2 * far) - far], sub: [within(32768) as i32, 0, within(32768) as i32] };
    var list: Drawn[>..] = [];
    for i in 0..count {
        var one = Drawn { .. };
        let ops = [world::EditOp.Add, world::EditOp.Add, world::EditOp.Remove, world::EditOp.Paint, if soft { world::EditOp.Flatten } else { world::EditOp.Remove }];
        let kind = if only >= 0 { only } else { within(5) };
        any_edit(middle, about, kind, if count == 1 { world::EditOp.Add } else { ops[within(5)] }, soft, one);
        let id = core::EditId { id: (i + 10) as u32 };
        world::add(w, id, one.e);
        for &q in one.points { world::stroke_point(w, id, q); }
        one.works = power(world::works_to(w, w.kept[i].first));
        list.push(one);
    }
    var n = world::Near { .. };
    for i in 0..60 {
        // A line between two places: where the reference changes its sign, there is a surface.
        let r = about * 32768.0 * 2.0;
        var a = world::moved(middle, [(swing() * r) as! i64, (swing() * r) as! i64, (swing() * r) as! i64]);
        var b = world::moved(middle, [(swing() * r) as! i64, (swing() * r) as! i64, (swing() * r) as! i64]);
        let da, ra = truth(list, a);
        let db, rb = truth(list, b);
        if (da < 0.0) == (db < 0.0) { continue; }
        for k in 0..60 {
            let half = from_to(a, b);
            let m = world::moved(a, [(half[0] * 16384.0) as! i64, (half[1] * 16384.0) as! i64, (half[2] * 16384.0) as! i64]);
            let dm, rm = truth(list, m);
            if (dm < 0.0) == (da < 0.0) { a = m; } else { b = m; }
        }
        for step in 0..34 {                    // cells from 1/8 of the size down to 15 micrometres
            var level: i64 = -20;
            while power(level + 1) * 8.0 < about { level += 1; }
            level -= step;
            if level < -12 { break; }
            let q = world::moved(a, [(swing() * 2.0 * power(level) * 32768.0) as! i64, (swing() * 2.0 * power(level) * 32768.0) as! i64, (swing() * 2.0 * power(level) * 32768.0) as! i64]);
            let f = world::frame_of(q, level as i32, level as i32);
            world::find(w, f, n);
            let d, recipe = world::reach(w, n, world::way(f, q));
            let t, right = truth(list, q);
            let real = t / power(level);
            if real > 3.9 || real < -3.9 { continue; }
            out.near += 1;
            let off = size(d - real);
            let across = about / power(level);
            // Where a soft brush joins surfaces that are far away, 7 digits are left: 1/2,000,000 of the brush.
            out.d = greater(out.d, off - (if soft { across * 5.0e-7 } else { 0.0 }));
            if recipe != right && size(real) > 0.01 { out.wrong += 1; }
        }
    }
}

fn check(name: const u8[:], groups: i64, count: i64, only: i64, soft: bool, most: f64) {
    var worst = Worst { .. };
    for i in 0..groups { group(power(within(31) - 6) * (0.7 + 0.6 * unit()), count, only, soft, worst); }
    print(name, ": ", worst.near, " places near a surface, largest error ", worst.d, " cells", if soft { " and 1/2,000,000 of the brush" } else { "" }, ", wrong material ", worst.wrong);
    if worst.d > most || worst.near < 500 || worst.wrong * 200 > worst.near { print("  not good enough"); failed += 1; }
}

fn main() {
    check_cone();
    check("balls", 60, 1, 0, false, 0.001);
    check("blocks", 60, 1, 1, false, 0.001);
    check("tubes", 60, 1, 2, false, 0.001);
    check("rings", 60, 1, 3, false, 0.001);
    check("strokes", 60, 1, 4, false, 0.001);
    check("many, sharp", 200, 7, -1, false, 0.001);
    check("many, soft and flat", 200, 7, -1, true, 0.001);
    assert(failed == 0);
}
