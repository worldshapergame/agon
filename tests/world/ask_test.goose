// tests/world/ask_test.goose (WS3): the questions to the world against brute force: distances, rays that walk in tiny steps, and
// connected matter filled cell by cell. docs/plans/ws3-exact-edits-terrain-regions.md §9.
import vec;
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";

var failed = 0;
fn size(a: f64) -> f64 { return if a < 0.0 { -a } else { a }; }
fn greater(a: f64, b: f64) -> f64 { return if a > b { a } else { b }; }
fn long(x: f64, y: f64, z: f64) -> f64 { return sqrt(x * x + y * y + z * z); }

// Balls far from each other: here the right answer is known.
fn distances() {
    var w = world::World { .. };
    world::create(w, 0, 1);
    var middle: f64[4][>..] = [];
    for i in 0..60 {
        let r = 5.0 + setting::unit() * 20.0;              // thinner than 1/64 of the distance may be missing
        let at = [setting::swing() * 400.0, 60.0 + setting::unit() * 200.0, setting::swing() * 400.0, r];
        let s = world::moved(world::Spot { .. }, [(at[0] * 32768.0) as! i64, (at[1] * 32768.0) as! i64, (at[2] * 32768.0) as! i64]);
        let e = world::Edit { shape: world::EditShape.Ball { r: setting::fixed(r) }, at: world::fine_of(s), recipe: 5, .. };
        world::add(w, core::EditId { id: (i + 1) as u32 }, e);
        middle.push(at);
    }
    var near = 0.0;
    var over = 0.0;
    let started = host::now_ms();
    for i in 0..4000 {
        let p = [setting::swing() * 500.0, setting::unit() * 300.0, setting::swing() * 500.0];
        var right = p[1];
        for &m in middle { let d = long(p[0] - m[0], p[1] - m[1], p[2] - m[2]) - m[3]; if d < right { right = d; } }
        let got = world::distance(w, world::fine_of(world::moved(world::Spot { .. }, [(p[0] * 32768.0) as! i64, (p[1] * 32768.0) as! i64, (p[2] * 32768.0) as! i64]))) / 65536.0;
        if size(right) < 3.9 { near = greater(near, size(got - right)); } else { over = greater(over, size(got - right) / size(right)); }
    }
    print("distance: near a surface right to ", near, " cells, farther away to ", over * 100.0, " %, ", (host::now_ms() - started) / 4.0, " us each");
    if near > 0.001 || over > 0.01 { failed += 1; }
}

// The first place along a ray where matter begins, found with steps of a third of a cell.
fn walk(w: const world::World&, from: const world::Spot&, d: const f64[3]&, most: f64) -> f64 {
    var t = 0.0;
    while t <= most {
        let detail = world::finest_at(t);
        let s = world::along(from, d, t);
        let v, recipe = world::look(w, s, detail, detail);
        if v < 0.0 { return t; }
        t += world::cells(detail) * (if v > 1.5 { v - 1.0 } else { 0.33 });            // more than one cell of clear space is believed
    }
    return -1.0;
}
struct Seen { rays: i64 = 0, hits: i64 = 0, through: i64 = 0, early: i64 = 0, ms: f64 = 0.0 }
fn rays(w: const world::World&, middle: const world::Spot&, about: f64, count: i64, out: Seen&) {
    for i in 0..count {
        let from = setting::near(middle, about * 3.0, about * 3.0, about * 3.0);
        let at = setting::near(middle, about, about, about);
        var d: f64[3] = [0.0; 3];
        for k in 0..3 { d[k] = ((at.cell[k] as! u64 - from.cell[k] as! u64) as! i64) + (at.sub[k] - from.sub[k]) / 32768.0; }
        let all = long(d[0], d[1], d[2]);
        if all < 0.01 { continue; }
        for k in 0..3 { d[k] = d[k] / all; }
        let v, recipe = world::look(w, from, world::finest_at(0.0), world::finest_at(0.0));
        if v < 0.0 { continue; }
        var h = world::Hit { .. };
        let started = host::now_ms();
        let hit = world::march(w, from, d, about * 8.0, h);
        out.ms += host::now_ms() - started;
        let right = walk(w, from, d, about * 8.0);
        out.rays += 1;
        if right >= 0.0 { out.hits += 1; }
        let one = world::cells(world::finest_at(if hit { h.t } else { right }));
        if right >= 0.0 && (!hit || h.t > right + one * 1.5) { out.through += 1; if out.through < 4 { print("  through: ", if hit { h.t } else { -1.0 }, " instead of ", right, ", cells of ", one); } }
        if hit && (right < 0.0 || h.t < right - one * 1.5) {
            // Earlier is right only where the surface is touched.
            let near, there = world::look(w, h.at, world::finest_at(h.t), world::finest_at(h.t));
            if near > 0.3 { out.early += 1; if out.early < 4 { print("  too early: ", h.t, " instead of ", right, ", ", near, " from the surface"); } }
        }
    }
}
fn told(name: const u8[:], s: Seen) {
    print(name, ": ", s.rays, " rays, ", s.hits, " end at matter, ", s.through, " went through it, ", s.early, " stopped too early, ", s.ms * 1000.0 / s.rays, " us each");
    if s.through + s.early > 0 || s.hits < 100 { failed += 1; }
}
fn groups(soft: bool, flat: bool) -> Seen {
    var s = Seen { .. };
    var one = setting::Drawn { .. };
    for g in 0..60 {
        var w = world::World { .. };
        world::create(w, 0, 1);
        let middle = setting::any_place(1000000);
        let about = setting::power(setting::within(14) - 4) * (1.0 + setting::unit());
        for i in 0..7 {
            var op = setting::any_op(soft);
            if op == world::EditOp.Flatten && !flat { op = world::EditOp.Add; }
            setting::any_edit(middle, about, setting::within(5), op, soft, one);
            setting::put(w, core::EditId { id: (i + 1) as u32 }, one);
        }
        rays(w, middle, about, 12, s);
    }
    return s;
}

// The same fill, cell by cell, with a plain list.
fn connected() {
    var one = setting::Drawn { .. };
    var cells = 0;
    var wrong = 0;
    var ms = 0.0;
    for g in 0..6 {
        var w = world::World { .. };
        world::create(w, 0, 1);
        let middle = world::Spot { cell: [setting::within(100000), 300, setting::within(100000)], sub: [100, 200, 300] };
        for i in 0..5 {
            setting::any_edit(middle, 9.0, setting::within(5), world::EditOp.Add, false, one);
            one.e.recipe = (1 + setting::within(2)) as u32;
            setting::put(w, core::EditId { id: (i + 1) as u32 }, one);
        }
        var h = world::Hit { .. };
        let from = setting::near(middle, 40.0, 40.0, 40.0);
        var d: f64[3] = [0.0; 3];
        for k in 0..3 { d[k] = (middle.cell[k] - from.cell[k]); }
        let all = long(d[0], d[1], d[2]);
        for k in 0..3 { d[k] = d[k] / all; }
        if !world::march(w, from, d, 200.0, h) { continue; }
        let same = g % 2 == 0;
        let started = host::now_ms();
        var got: world::PickedBrick[>..] = [];
        world::connected(w, core::PieceId { .. }, world::fine_of(h.at), same, 24, got);
        ms += host::now_ms() - started;
        // Cells of level 0; what lies outside of the cube of 64 cells is left out by both.
        var lo: i64[3] = [0; 3];
        for k in 0..3 { lo[k] = (((h.at.cell[k] + 4) >> 3) - 4) << 3; }
        var state: u8[>..] = [];               // 0 unknown, 1 air, 2 other matter, 3 matter, 4 belongs to it
        state.resize(262144, 0);
        var kinds: u32[>..] = [];
        kinds.resize(262144, 0);
        for i in 0..262144 {
            let c = core::FinePos { cell: core::CellPos { x: lo[0] + (i & 63), y: lo[1] + ((i >> 6) & 63), z: lo[2] + (i >> 12) }, sub: [16384, 16384, 16384] };
            let v, recipe = world::at_level(w, c, 0);
            state[i] = if v < 0 { 3 } else { 1 };
            kinds[i] = recipe;
        }
        var list: i64[>..] = [];
        var best = 1.0e9;
        var first: i64 = -1;
        for i in 0..262144 {
            if state[i] != 3 { continue; }
            let a = long(lo[0] + (i & 63) + 0.5 - h.at.cell[0] - h.at.sub[0] / 32768.0, lo[1] + ((i >> 6) & 63) + 0.5 - h.at.cell[1] - h.at.sub[1] / 32768.0, lo[2] + (i >> 12) + 0.5 - h.at.cell[2] - h.at.sub[2] / 32768.0);
            if a < best { best = a; first = i; }
        }
        list.push(first);
        state[first] = 4;
        while list.len > 0 {
            let i = list.pop();
            for k in 0..3 { for side in 0..2 {
                let x = (i >> (6 * k)) & 63;
                if side == 0 && x == 0 || side == 1 && x == 63 { continue; }
                let n = if side == 0 { i - (1 << (6 * k)) } else { i + (1 << (6 * k)) };
                if state[n] == 3 && (!same || kinds[n] == kinds[first]) { state[n] = 4; list.push(n); }
            } }
        }
        // Every filled cell must be there; more may only be skin: air next to it.
        var there: bool[>..] = [];
        there.resize(262144, false);
        for &b in got { for i in 0..512 { if (b.cells[i >> 6] >> (i & 63)) & 1 != 0 {
            there[(b.at.x - lo[0] + (i & 7)) | ((b.at.y - lo[1] + ((i >> 3) & 7)) << 6) | ((b.at.z - lo[2] + (i >> 6)) << 12)] = true;
        } } }
        for i in 0..262144 {
            if state[i] == 4 { cells += 1; if !there[i] { wrong += 1; } }
            else if there[i] && state[i] != 1 { wrong += 1; }
        }
    }
    print("connected: ", cells, " cells, ", wrong, " wrong, ", ms / 6.0, " ms each");
    if wrong > 0 || cells < 5000 { failed += 1; }
}

fn main() {
    distances();
    told("sharp", groups(false, false));
    told("soft", groups(true, false));
    told("flattened", groups(true, true));
    {
        var w = world::World { .. };
        setting::land(w);
        var s = Seen { .. };
        for i in 0..40 {
            var at = setting::any_place(1000000);
            let f = world::Frame { at: at, .. };
            let c = world::below(w, f);
            at = world::moved(at, [0, (c.high * 32768.0) as! i64 + 32768 * 30, 0]);
            rays(w, at, setting::power(setting::within(12) - 1), 10, s);
        }
        told("landscape", s);
    }
    connected();
    assert(failed == 0);
}
