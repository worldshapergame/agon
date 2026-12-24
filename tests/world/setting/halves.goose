// tests/world/setting/halves.goose (WS3): asks both halves of the exact world the same questions and compares every bit.
import core;
import gfx;
import world;
import binary;
import .random;
namespace setting;

struct Question { cell: i64[3] = [0; 3], sub: i32[3] = [0; 3], level: i32 = 0, detail: i32 = 0, seed: u32 = 0 }

fn place(q: const Question&, i: i64) -> f32[3] {               // the same as in shaders/world/check/halves.comp
    let h = core::calm(q.seed + i as! u32);
    let c = core::calm(q.seed + 1000 + (i / 8) as! u32);
    let x = if i / 8 == 0 { 0 as u32 } else if i / 8 == 7 { 262144 as u32 } else { c & 262143 };
    let y = if i % 8 == 0 { 0 as u32 } else if i % 8 == 7 { 262144 as u32 } else { h & 262143 };
    let z = if i / 8 == 0 { 262144 as u32 } else { c >> 14 };
    let step: f32 = 0.000030517578125;
    return [(x) * step, (y) * step, (z) * step];
}

// One place where the halves differ: at which item it begins.
fn steps(w: const world::World&, n: world::Near&, q: const Question&, at: f32[3]) {
    var words: u32[15] = [0; 15];
    for k in 0..3 { words[k] = q.cell[k] as! u32; words[3 + k] = (q.cell[k] >> 32) as! u32; words[6 + k] = q.sub[k] as! u32; words[12 + k] = binary::bits_of_f32(at[k]); }
    words[9] = q.level as! u32;  words[10] = q.detail as! u32;  words[11] = q.seed;
    let from = gfx::buffer(64);
    let to = gfx::buffer(8192);
    gfx::put(gfx::AT_WORLD + 12, from);
    gfx::put(gfx::AT_WORLD + 13, to);
    let p = gfx::compute("world/check/steps.comp");
    gfx::frame_begin();
    world::feed(w);
    gfx::write_buffer(from, 0, bytes_of(words));
    gfx::run(p, [], 1);
    gfx::barrier();
    let ticket = gfx::read_later(to, 0, 8192);
    gfx::frame_end();
    var got: u8[>..] = [];
    assert(gfx::read(ticket, got, true));
    print("    chip: ", binary::u32le(got, 0), " items of ", binary::u32le(got, 4), " entries; here ", n.items.len, " of ", n.found.len);
    let c = world::column(w, n.frame, n.evens, at[0], at[2], n.wide, n.parts);
    let d, recipe = world::ground(w, n.frame, n.evens, c, at, n.wide, n.parts);
    var m = world::Mix { d: d, recipe: recipe, .. };
    var shown = 0;
    for i in 0..n.items.len {
        let item .= n.items[i];
        let alone = if item.shape < world::PLANE { world::shape_distance(item, at) } else { 0.0 };
        world::mix_in(m, item, at);
        let row = 32 + i * 32;
        if row >= 8000 { continue; }
        let kind = item.shape | (item.op << 4) | (if item.last { 256 } else { 0 });
        let same = binary::u32le(got, row) == kind as u32 && binary::u32le(got, row + 4) == binary::bits_of_f32(alone) && binary::u32le(got, row + 8) == binary::bits_of_f32(m.part)
            && binary::u32le(got, row + 12) == binary::bits_of_f32(m.d) && binary::u32le(got, row + 16) == m.recipe;
        if !same && shown < 4 {
            shown += 1;
            print("    item ", i, " shape ", item.shape, " op ", item.op, " last ", item.last, ": alone ", alone, " part ", m.part, " d ", m.d, " recipe ", m.recipe, " g0 ", item.g[0], " g9 ", item.g[9], " g16 ", item.g[16]);
            print("      chip shape ", binary::u32le(got, row) & 15, " op ", (binary::u32le(got, row) >> 4) & 15, ": alone ", binary::f32_of_bits(binary::u32le(got, row + 4)), " part ", binary::f32_of_bits(binary::u32le(got, row + 8)), " d ", binary::f32_of_bits(binary::u32le(got, row + 12)),
                " recipe ", binary::u32le(got, row + 16), " g0 ", binary::f32_of_bits(binary::u32le(got, row + 20)), " g9 ", binary::f32_of_bits(binary::u32le(got, row + 24)), " g16 ", binary::f32_of_bits(binary::u32le(got, row + 28)));
        }
    }
    let last = binary::f32_of_bits(binary::u32le(got, 8));
    let of = binary::u32le(got, 12);
    let before = m;
    world::all_groups(m);
    print("    at the end here ", m.d, " of ", m.recipe, ", chip ", last, " of ", of, ", asked again ", binary::f32_of_bits(binary::u32le(got, 24)), " of ", binary::u32le(got, 28), "; pieces before the last one: here ", before.done, " of ", before.done_recipe, ", chip ", binary::f32_of_bits(binary::u32le(got, 16)), " of ", binary::u32le(got, 20));
    gfx::destroy(from);
    gfx::destroy(to);
}

var ways: gfx::Handle[..2] = [];               // the two builds of the check shader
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
    var longest = 0;
    var bad: i64[..3] = [];                    // some places that differ
    // What the processor says, once.
    var here: f32[>..] = [];
    var stuff: u32[>..] = [];
    var n = world::Near { .. };
    for &q in questions {
        let s = world::Spot { cell: q.cell, sub: q.sub };
        world::find(w, world::frame_of(s, q.level, q.detail), n);
        for i in 0..64 {
            let d, recipe = world::reach(w, n, place(q, i));
            here.push(d);
            stuff.push(recipe);
            if d < 0.0 { inside += 1; }
            if d < 4.0 && d > -4.0 { near += 1; }
        }
        if n.found.len > longest { longest = n.found.len; }
    }
    for group in 0..2 {
        if ways.len <= group { ways.push(gfx::compute(if group == 0 { "world/check/halves.comp GROUP=0" } else { "world/check/halves.comp GROUP=1" })); }
        let p = ways[group];
        gfx::frame_begin();
        world::feed(w);
        gfx::write_buffer(from, 0, asked);
        gfx::run(p, [], questions.len as u32);
        gfx::barrier();
        let ticket = gfx::read_later(to, 0, bytes);
        gfx::frame_end();
        var got: u8[>..] = [];
        assert(gfx::read(ticket, got, true));
        for q in 0..questions.len {
            for i in 0..64 {
                let d = here[q * 64 + i];
                let recipe = stuff[q * 64 + i];
                let at = (q * 64 + i) * 8;
                let there = binary::u32le(got, at);
                let what = binary::u32le(got, at + 4);
                if there != binary::bits_of_f32(d) || what != recipe {
                    if wrong < 6 { print("  differs: build ", group, " frame ", q, " place ", i, " level ", questions[q].level, " detail ", questions[q].detail, ": here ", d, " of ", recipe, ", chip ", binary::f32_of_bits(there), " of ", what); }
                    wrong += 1;
                    if bad.len < 3 && (bad.len == 0 || bad[bad.len - 1] / 64 != q) { bad.push(q * 64 + i); }
                }
            }
        }
    }
    print(name, ": ", questions.len * 64, " places twice, ", near, " near a surface, ", inside, " inside, up to ", longest, " edits in a frame; ", wrong, " differ");
    gfx::destroy(from);
    gfx::destroy(to);
    for b in bad {
        let q .= questions[b / 64];
        let s = world::Spot { cell: q.cell, sub: q.sub };
        world::find(w, world::frame_of(s, q.level, q.detail), n);
        print("  frame ", b / 64, " place ", b % 64);
        steps(w, n, q, place(q, b % 64));
    }
    return wrong;
}

// ── Edits ───────────────────────────────────────────────────────────────────────────────

// A place where the world changes from solid to empty, on a line between two places near the edits.
fn surface(w: const world::World&, n: world::Near&, middle: const world::Spot&, about: f64, out: world::Spot&) -> bool {
    var a = near(middle, about * 2.0, about * 2.0, about * 2.0);
    let b = near(middle, about * 2.0, about * 2.0, about * 2.0);
    var way: f64[3] = [0.0; 3];
    for k in 0..3 { way[k] = ((b.cell[k] as! u64 - a.cell[k] as! u64) as! i64) * 32768.0 + (b.sub[k] - a.sub[k]); }
    var level: i64 = -14;
    while power(level) * 16.0 < about { level += 1; }
    if level > 26 { level = 26; }
    let first = solid(w, n, a, level as i32);
    if solid(w, n, b, level as i32) == first { return false; }
    for i in 0..44 {
        for k in 0..3 { way[k] = way[k] * 0.5; }
        let m = world::moved(a, [way[0] as! i64, way[1] as! i64, way[2] as! i64]);
        if solid(w, n, m, level as i32) == first { a = m; }
        if i % 2 == 1 && level > -12 { level -= 1; }
    }
    out = a;
    return true;
}
fn solid(w: const world::World&, n: world::Near&, at: const world::Spot&, level: i32) -> bool {
    let f = world::frame_of(at, level, level);
    world::find(w, f, n);
    let d, recipe = world::reach(w, n, world::way(f, at));
    return d < 0.0;
}
// Groups of edits, each somewhere else and with another size, and frames on their surfaces.
fn edited(w: world::World&, groups: i64, count: i64, each: i64, on_land: bool, out: Question[>..]&) {
    var n = world::Near { .. };
    var one = Drawn { .. };
    for g in 0..groups {
        let far = [1000, 1000000, 1000000000, 1000000000000000][within(4)];
        let about = power(within(if on_land { 21 } else { 31 }) - 6) * (0.7 + 0.6 * unit());
        var middle = any_place(far);
        if on_land {
            let f = world::Frame { at: middle, .. };
            let c = world::below(w, f);
            middle = world::moved(middle, [0, (c.high * 32768.0) as! i64, 0]);
        }
        let soft = within(3) > 0;
        for i in 0..count {
            any_edit(middle, about, within(5), any_op(soft), soft, one);
            put(w, core::EditId { id: (w.kept.len + 10) as u32 }, one);
        }
        var found = 0;
        for i in 0..each * 6 {
            if found == each { break; }
            var at = middle;
            if !surface(w, n, middle, about, at) { continue; }
            found += 1;
            var level: i64 = -14;
            while power(level) * 4.0 < about { level += 1; }
            level -= within(level + 13);
            if level > 26 { level = 26; }
            let two = 3.0 * power(level);
            let q = near(at, two, two, two);
            let detail = if within(4) == 0 && level > -14 { level - 2 } else { level };
            out.push(Question { cell: q.cell, sub: q.sub, level: level as i32, detail: (if detail < -15 { -15 } else { detail }) as i32, seed: next() });
        }
    }
}
