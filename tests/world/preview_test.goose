// tests/world/preview_test.goose (WS3): what a finger draws is in the very next picture, exactly as the real edit will look. And nobody else
// knows of it: not bodies, not rays, not the file, not the number of the world. Plan: docs/plans/ws3-pages.md §8.
import core from "../../src/core";
import data from "../../src/data";
import gfx from "../../src/gfx";
import host from "../../src/host";
import world from "../../src/world";
import setting from "./setting";
import vec;

let W: i32 = 320;
let H: i32 = 180;
let FRAMES: i64 = 24;
fn slab(a: f64, b: f64, c: f64) -> world::EditShape { return world::EditShape.Block { half: [setting::fixed(a * 16.0), setting::fixed(b * 16.0), setting::fixed(c * 16.0)], r: 0 }; }
fn add(w: world::World&, id: u32, e: world::Edit) { world::add(w, core::EditId { id: id }, e); }
fn draw(w: world::World&, stroke: u32, e: world::Edit) { world::preview(w, stroke, e); }
fn point(w: world::World&, id: u32, i: i64) { let p = dot_(i); world::stroke_point(w, core::EditId { id: id }, p); }
fn draw_point(w: world::World&, stroke: u32, i: i64) { let p = dot_(i); world::preview_point(w, stroke, p); }
fn build(w: world::World&) {
    world::create(w, 0, 1);
    add(w, 1, world::Edit { shape: slab(6.0, 0.5, 6.0), at: setting::place(0.0, -0.5, -4.0), recipe: 1, .. });
    add(w, 2, world::Edit { shape: slab(2.0, 1.25, 0.125), at: setting::place(0.0, 1.25, -5.0), recipe: 1, .. });
}
// What is drawn: a hole into the wall, and a stroke that grows by a point in every frame.
fn hole() -> world::Edit { return world::Edit { op: world::EditOp.Remove, shape: slab(0.4, 0.5, 0.2), at: setting::place(-0.9, 1.2, -5.0), .. }; }
fn line() -> world::Edit { return world::Edit { shape: world::EditShape.Stroke { first: 0, count: 0 }, at: setting::place(-1.6, 0.5, -4.2), recipe: 1, .. }; }
fn dot_(i: i64) -> world::StrokePoint { return world::StrokePoint { step: [(if i == 0 { 0 } else { 2100 }) as! i16, (if i == 0 { 0 } else { (core::exact_sin(i * 0.5) * 2500.0) as! i32 }) as! i16, 0], r: 90 }; }
// Everything the processor can be asked, as one number.
fn asked(w: const world::World&) -> u64 {
    var sum = world::hash(w);
    setting::begin(77);
    for i in 0..300 {
        let x = setting::swing() * 2.5;
        let y = setting::unit() * 2.5;
        let z = -4.6 + setting::swing();
        sum = sum * 31 + world::distance(w, setting::place(x, y, z)) as! u32;
        let h, hit = world::ray_from(w, setting::place(x, y, -1.0), float3 { 0.0, -0.1, -1.0 }, 9.0);
        if hit { sum = sum * 31 + (h.t * 1000000.0) as! u32 + h.edit.id; }
    }
    var bytes: u8[>..] = [];
    world::write(w, [], bytes);
    for &b in bytes { sum = sum * 31 + b; }
    return sum;
}
var empty_: u8[>..] = [];                      // the picture before anything is drawn
var pictures: u8[>..] = [];                    // of the first run, one after the other
fn different(rgba: const u8[:], n: i64) -> i64 {               // pixels that differ from frame n of the first run
    let all = W as i64 * H * 4;
    var count: i64 = 0;
    for i in 0..W as i64 * H { for k in 0..3 { if rgba[i * 4 + k] != pictures[n * all + i * 4 + k] { count += 1; break; } } }
    return count;
}
fn main() {
    assert(gfx::init(true));
    let at = setting::place(0.3, 1.6, 0.0);
    let c = setting::eye(at, 0.0, -8.0, 60.0, W, H);
    let v = setting::view_of(at, c, 0);
    var seen = setting::Seen { .. };
    var before: u64 = 0;
    world::pages.finest_sharp = 2.0;           // else every run is a little sharper than the one before
    for turn in 0..3 {                         // twice with real edits (the first time only warms up), then with previews
        var w = world::World { .. };
        build(w);
        setting::show(w, v, c, 48, seen);        // all pages are there; 48 + 24 frames: rays take turns in asking, every run begins at the same one
        before = asked(w);
        empty_.clear();
        empty_.append(seen.rgba);
        var most: i64 = 0;
        var ms = 0.0;
        for n in 0..FRAMES {
            let from = host::now_ms();
            if turn < 2 {
                if n == 0 { add(w, 10, hole()); add(w, 11, line()); }
                point(w, 11, n);
            } else {
                draw(w, 7, hole());                  // the same again in every frame: nothing happens
                draw(w, 8, line());
                draw_point(w, 8, n);
            }
            ms += host::now_ms() - from;
            setting::show(w, v, c, 1, seen);
            if turn < 2 { if n == 0 { pictures.clear(); } pictures.append(seen.rgba); continue; }
            if n == 0 {                        // the hole is there at once
                var new: i64 = 0;
                for i in 0..W as i64 * H { if empty_[i * 4] != seen.rgba[i * 4] || empty_[i * 4 + 1] != seen.rgba[i * 4 + 1] { new += 1; } }
                print("  the first frame with previews: ", new, " pixels are new");
                assert(new > 500);
            }
            let d = different(seen.rgba, n);
            if d > most { most = d; }
            if n == 0 || n == FRAMES / 2 || n == FRAMES - 1 { print("  frame ", n, ": ", d, " pixels of ", W as i64 * H, " differ from the real edits; pages made ", world::pages.done.baked); }
        }
        print(if turn < 2 { "  real edits: " } else { "  previews: " }, ms / FRAMES * 1000.0, " us a frame to put them in");
        setting::show(w, v, c, 48, seen);      // and when nothing moves any more
        assert(host::png_write(if turn < 2 { "real.png" } else { "preview.png" }, seen.rgba, W, H));
        if turn < 2 { pictures.append(seen.rgba); }
        if turn < 2 { continue; }
        var changed: i64 = 0;
        for i in 0..W as i64 * H { if empty_[i * 4] != seen.rgba[i * 4] || empty_[i * 4 + 1] != seen.rgba[i * 4 + 1] { changed += 1; } }
        let still = different(seen.rgba, FRAMES);
        print("  while drawing at most ", most, " pixels differ from the real edits, after that ", still, "; the previews change ", changed, " pixels");
        assert(most < 200 && still < 20 && changed > 2000);
        assert(asked(w) == before);
        print("  bodies, rays, file and number do not see them");
        // The real ones arrive, the previews end: the picture stays the same in every frame.
        add(w, 10, hole());
        add(w, 11, line());
        for i in 0..FRAMES { point(w, 11, i); }
        let real = asked(w);
        assert(real != before);
        setting::show(w, v, c, 1, seen);
        let both = different(seen.rgba, FRAMES);
        world::preview_end(w, 7);
        world::preview_end(w, 8);
        world::preview_end(w, 8);              // once more: nothing happens
        setting::show(w, v, c, 1, seen);
        let after = different(seen.rgba, FRAMES);
        print("  the real ones arrive: ", both, " pixels differ; the previews end: ", after);
        assert(both < 100 && after < 100 && asked(w) == real);
        // Given up instead: nothing is left of it, not in the picture and not in the memory.
        world::remove(w, core::EditId { id: 10 });
        world::remove(w, core::EditId { id: 11 });
        setting::show(w, v, c, 10, seen);
        var size: i64 = 0;
        for i in 0..2000 {
            draw(w, 3, line());
            for k in 0..40 { draw_point(w, 3, k); }
            draw(w, 4, world::Edit { shape: world::EditShape.Ball { r: 65536 * (1 + i % 9) as! i32 }, at: setting::place(i % 7 * 0.1, 1.0, -4.0), recipe: 1, .. });
            world::preview_end(w, 3);
            world::preview_end(w, 4);
            if i == 100 { size = w.mem.len; }
        }
        print("  2000 strokes given up: memory ", size, " words after 100, ", w.mem.len, " after all; kept ", w.kept.len);
        assert(w.mem.len == size);
        setting::show(w, v, c, 48, seen);
        var left: i64 = 0;
        for i in 0..W as i64 * H { if empty_[i * 4] != seen.rgba[i * 4] || empty_[i * 4 + 1] != seen.rgba[i * 4 + 1] { left += 1; } }
        print("  pixels that differ from the picture before anything was drawn: ", left);
        assert(left < 20);
    }
}
