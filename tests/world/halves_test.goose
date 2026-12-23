// tests/world/halves_test.goose (WS3): the exact world exists twice, for the processor and for the chip. Both must give the same
// bits at every place, or two devices would play in different worlds. docs/plans/ws3-exact-edits-terrain-regions.md §7.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import data from "../../src/data";
import world from "../../src/world";
import binary;
import std;

struct Question { cell: i64[3] = [0; 3], sub: i32[3] = [0; 3], level: i32 = 0, detail: i32 = 0, seed: u32 = 0 }

var state: u32 = 1;
fn next() -> u32 { state = state * 1664525 + 1013904223; return core::calm(state); }
fn within(n: i64) -> i64 { return next() % n; }

fn layer(noise: const u8[:], size: f32, height: f32) -> world::LayerData {
    var l = world::LayerData { size: size, height: height, .. };
    l.noise = "";
    l.noise.append(noise);
    return l;
}
// Every kind of layer, with and without patches and formulas.
fn full_style() -> world::Style {
    var s = world::Style { .. };
    s.layers.push(layer("warp", 900.0, 160.0));
    s.layers.push(layer("smooth", 5000.0, 900.0));
    s.layers.push(layer("ridge", 1300.0, 420.0));
    var valley = layer("valley", 2100.0, 130.0);
    valley.width = 0.2;
    s.layers.push(valley);
    var steps = layer("terrace", 700.0, 24.0);
    steps.width = 0.35;  steps.patch = 1500.0;  steps.share = 0.5;
    s.layers.push(steps);
    var heaps = layer("billow", 90.0, 11.0);
    heaps.where.code.push(1);
    s.layers.push(heaps);
    var small = layer("smooth", 7.0, 0.6);
    small.patch = 60.0;  small.share = 0.6;
    small.where.code.push(1);
    s.layers.push(small);
    s.layers.push(layer("ridge", 0.7, 0.05));
    var rough = layer("rough", 23.0, 9.0);
    rough.patch = 300.0;  rough.share = 0.5;
    s.layers.push(rough);
    var stones = layer("stones", 5.0, 1.4);
    stones.width = 0.8;  stones.patch = 80.0;  stones.share = 0.7;
    stones.material = "granite";
    s.layers.push(stones);
    var gravel = layer("stones", 0.2, 0.05);
    gravel.where.code.push(1);
    gravel.material = "gravel";
    s.layers.push(gravel);
    s.caves.push(world::CaveData { size: 70.0, radius: 3.0, below: 400.0, .. });
    s.covers.push(world::CoverData { material: "grass", depth: 0.2, flatter: 0.6, .. });
    s.covers.push(world::CoverData { material: "soil", depth: 1.5, flatter: 1.0, .. });
    s.covers.push(world::CoverData { material: "sandstone", band: 6.0, share: 0.4, .. });
    s.material = "granite";
    return s;
}
fn fill_tables(w: world::World&) {             // instead of formulas, as long as `data` cannot read them
    for t in 0..w.tables.len / 289 { for i in 0..17 { for k in 0..17 { w.tables[t * 289 + i * 17 + k] = (1.0 - i / 16.0) as f32; } } }
    world::store(w);
}

// Frames near the ground, of every level, near and far from the middle of the world.
fn frames(w: const world::World&, count: i64, out: Question[>..]&) {
    for i in 0..count {
        var q = Question { seed: next(), .. };
        q.level = (within(33) - 12) as i32;
        q.detail = if within(4) == 0 { q.level - 2 } else { q.level };
        let far = [1000, 1000000, 1000000000, 1000000000000000][within(4)];
        q.cell[0] = within(2 * far) - far;
        q.cell[2] = within(2 * far) - far;
        for k in 0..3 { q.sub[k] = within(32768) as i32; }
        var none = world::Evens { .. };
        let f = world::Frame { at: world::Spot { cell: q.cell, sub: q.sub }, level: q.level, detail: q.level };
        let c = world::walk(w, f, 0.0, 0.0, w.columns, none, false);
        let off = (within(13) - 7) * (if q.level >= 0 { (1 << q.level) as f64 } else { 1.0 / (1 << -q.level) as f64 });
        let y = c.high + off;
        q.cell[1] = y as! i64 - 1;
        out.push(q);
    }
}

fn place(q: const Question&, i: i64) -> f32[3] {               // the same as in shaders/world/check/halves.comp
    let h = core::calm(q.seed + i as! u32);
    let c = core::calm(q.seed + 1000 + (i / 8) as! u32);
    let x = if i / 8 == 0 { 0 as u32 } else if i / 8 == 7 { 262144 as u32 } else { c & 262143 };
    let y = if i % 8 == 0 { 0 as u32 } else if i % 8 == 7 { 262144 as u32 } else { h & 262143 };
    let z = if i / 8 == 0 { 262144 as u32 } else { c >> 14 };
    let step: f32 = 0.000030517578125;
    return [(x) * step, (y) * step, (z) * step];
}

fn compare(w: const world::World&, name: const u8[:], questions: const Question[:]) -> i64 {
    var asked: u8[>..] = [];
    for &q in questions {
        var words: u32[12] = [0; 12];
        for k in 0..3 { words[k] = q.cell[k] as! u32; words[3 + k] = (q.cell[k] >> 32) as! u32; words[6 + k] = q.sub[k] as! u32; }
        words[9] = q.level as! u32;  words[10] = q.detail as! u32;  words[11] = q.seed;
        asked.append(bytes_of(words));
    }
    let bytes = (questions.len * 64 * 8) as u64;
    let from = gfx::buffer(asked.len as u64);
    let to = gfx::buffer(bytes);
    gfx::put(gfx::AT_WORLD + 12, from);
    gfx::put(gfx::AT_WORLD + 13, to);
    var wrong = 0;
    var inside = 0;
    var near = 0;
    for group in 0..2 {
        let p = gfx::compute(if group == 0 { "world/check/halves.comp GROUP=0" } else { "world/check/halves.comp GROUP=1" });
        gfx::frame_begin();
        world::feed(w);
        gfx::write_buffer(from, 0, asked);
        gfx::run(p, [], questions.len as u32);
        gfx::barrier();
        let ticket = gfx::read_later(to, 0, bytes);
        gfx::frame_end();
        var got: u8[>..] = [];
        assert(gfx::read(ticket, got, true));
        var n = world::Near { .. };
        for q in 0..questions.len {
            let s = world::Spot { cell: questions[q].cell, sub: questions[q].sub };
            world::find(w, world::frame_of(s, questions[q].level, questions[q].detail), n);
            for i in 0..64 {
                let d, recipe = world::reach(w, n, place(questions[q], i));
                let at = (q * 64 + i) * 8;
                let there = binary::u32le(got, at);
                let what = binary::u32le(got, at + 4);
                if there != binary::bits_of_f32(d) || what != recipe {
                    if wrong < 6 { print("  differs: frame ", q, " place ", i, " level ", questions[q].level, " detail ", questions[q].detail, ": here ", d, " of ", recipe, ", chip ", binary::f32_of_bits(there), " of ", what); }
                    wrong += 1;
                }
                if d < 0.0 { inside += 1; }
                if d < 4.0 && d > -4.0 { near += 1; }
            }
        }
    }
    print(name, ": ", questions.len * 64, " places twice, ", near / 2, " near a surface, ", inside / 2, " inside; ", wrong, " differ");
    gfx::destroy(from);
    gfx::destroy(to);
    return wrong;
}

fn main() {
    assert(gfx::init(true));
    var w = world::World { .. };
    for name in ["granite", "gravel", "grass", "soil", "sandstone"] { world::material(w, name, 10 + w.known.len as u32); }
    w.styles.push(data::Row<world::Style> { name: "test", from: 0, value: full_style() });
    world::create(w, 0, 77);
    fill_tables(w);
    var questions: Question[>..] = [];
    frames(w, 2000, questions);
    let wrong = compare(w, "landscape", questions);
    assert(wrong == 0);
}
