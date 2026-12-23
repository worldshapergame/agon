// tests/world/smooth_test.goose (WS3): the ground has no steps and no grain, however large the mountain and however near the eye.
// Walks in steps of one cell over the borders of many frames and looks at how much the slope changes from one step to the next:
// a step or rounding noise shows there at once. docs/plans/ws3-exact-edits-terrain-regions.md §2.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import data from "../../src/data";
import world from "../../src/world";
import std;

var failed = 0;
var state: u32 = 9;
fn next() -> u32 { state = state * 1664525 + 1013904223; return core::calm(state); }
fn within(n: i64) -> i64 { return (((next() as u64 << 32) | next()) % (n as u64)) as i64; }

fn layer(noise: const u8[:], size: f32, height: f32) -> world::LayerData {
    var l = world::LayerData { size: size, height: height, .. };
    l.noise = "";
    l.noise.append(noise);
    return l;
}

// Down or up onto the surface: first with large cells, then with smaller and smaller ones.
fn onto_ground(w: const world::World&, n: world::Near&, from: world::Spot, level: i32) -> world::Spot {
    var s = from;
    var none = world::Evens { .. };
    let first = world::Frame { at: s, level: 4, detail: 4 };
    let c = world::walk(w, first, 0.0, 0.0, w.columns, none, false);
    s = world::moved(s, [0, (c.high * 32768.0) as! i64, 0]);
    var l: i32 = 6;
    while l >= level {
        for i in 0..6 {
            let g = world::frame_of(s, l, level);
            world::find(w, g, n);
            let d, recipe = world::reach(w, n, world::way(g, s));
            s = world::moved(s, [0, -(d * world::power(l + 15)) as! i64, 0]);
        }
        l -= 1;
    }
    return s;
}

// The largest change of slope from one cell to the next at a level, in cells; and how many places were near the ground.
fn roughness(w: const world::World&, level: i32) -> f32, i64 {
    var worst: f32 = 0.0;
    var near = 0;
    var n = world::Near { .. };
    for line in 0..150 {
        var s = world::Spot { cell: [within(2000000000000) - 1000000000000, 0, within(2000000000000) - 1000000000000], sub: [0, 0, 0] };
        let step = if level >= 0 { 32768 << level } else { 32768 >> -level };
        s = onto_ground(w, n, s, level);
        let c = world::column(w, n.frame, n.evens, 0.0, 0.0);
        s = world::frame_of(s, level - 3, level).at;           // a corner of the cells
        let up = ((c.x + c.z) * (step as f32)) as! i64;        // along the slope, so that the line stays near the ground
        var before: f32 = 0.0;
        var slope: f32 = 0.0;
        var known = 0;
        for i in 0..48 {
            let q = world::moved(s, [i * step, i * up, i * step]);
            let g = world::frame_of(q, level, level);
            world::find(w, g, n);
            let d, recipe = world::reach(w, n, world::way(g, q));
            if d >= 4.0 || d <= -4.0 { known = 0; continue; }
            near += 1;
            if known >= 2 {
                let bend = (d - before) - slope;
                if bend > worst { worst = bend; }
                if -bend > worst { worst = -bend; }
            }
            slope = d - before;
            before = d;
            known += 1;
        }
    }
    return worst, near;
}

fn check(name: const u8[:], layers: const world::LayerData[:], most: f32) {
    var w = world::World { .. };
    var s = world::Style { .. };
    for &l in layers { s.layers.push(l); }
    w.styles.push(data::Row<world::Style> { name: "test", from: 0, value: s });
    world::create(w, 0, 5);
    for t in 0..w.tables.len / 289 { for i in 0..17 { for k in 0..17 { w.tables[t * 289 + i * 17 + k] = (1.0 - i / 16.0) as f32; } } }
    world::store(w);
    var text: u8[>..] = [];
    var worst: f32 = 0.0;
    for level in -12..-3 {
        let r, near = roughness(w, level as i32);
        if near < 1000 { print("  only ", near, " places near the ground at level ", level); failed += 1; }
        format(text, "  ", level, ": ", r);
        if r > worst { worst = r; }
    }
    print(name, text);
    if worst >= most { print("  too rough: ", worst); failed += 1; }
}

fn main() {
    let hills = layer("smooth", 20000.0, 8000.0);
    check("8 km hills:", [hills], 0.1);
    check("8 km ridges:", [layer("ridge", 20000.0, 8000.0)], 0.1);
    check("valleys:", [layer("smooth", 9000.0, 2500.0), layer("valley", 6000.0, 700.0)], 0.1);
    check("bent:", [layer("warp", 3000.0, 900.0), layer("smooth", 9000.0, 2500.0), layer("ridge", 2500.0, 600.0)], 0.1);
    var some = layer("ridge", 1500.0, 500.0);
    some.patch = 9000.0;  some.share = 0.6;
    check("patches:", [layer("smooth", 9000.0, 2500.0), some], 0.1);
    var steps = layer("terrace", 700.0, 60.0);
    steps.width = 0.4;
    check("terraces:", [layer("smooth", 9000.0, 2500.0), steps], 0.1);
    var flat = layer("smooth", 900.0, 200.0);
    flat.where.code.push(1);
    check("formulas:", [layer("smooth", 9000.0, 2500.0), flat], 0.1);
    check("overhangs:", [layer("smooth", 9000.0, 2500.0), layer("rough", 60.0, 14.0)], 0.1);
    assert(failed == 0);
}
