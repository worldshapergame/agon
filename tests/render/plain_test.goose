// tests/render/plain_test.goose (WS6): the plain picture (src/render/plain.goose, shaders/render/plain.comp). It has to show the same land in the same colours as
// the processor's own picture, which goes by the same formula but finds everything another way; it needs only 4 shaders; and its size follows what the chip can do.
// Water and glass let the ray through (pool.png). plain.png: the processor's picture, below it the plain one of the graphics chip.
import core from "../../src/core";     import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";     import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter"; import logic from "../../src/logic";     import render from "../../src/render";
import setting from "../world/setting"; 
import std; import os; import vec; import math; import .scene;

let WIDE: i32 = 600;     let HIGH: i32 = 1000;
fn part(c: u32) -> f32 { return pow((c & 255) / 255.0, 2.2) as f32; }

fn main() {
    // The size of the picture: a quick chip gets more pixels, a slow one fewer, and nothing goes up and down all the time
    fn side_after(ms_at_540: f32, pictures: i64) -> i32, i64 {
        var p = render::Plain { .. };
        var changes: i64 = 0;
        for i in 0..pictures {
            let more = render::PLAIN_SIDES[p.side] as f32 / 540.0;
            if render::plain_fit(p, ms_at_540 * more * more) { changes += 1; }
        }
        return render::PLAIN_SIDES[p.side], changes;
    }
    let quick, a = side_after(1.0, 1000);
    let middle, b = side_after(6.0, 1000);
    let slow, c = side_after(39.0, 60);
    let slowest, f = side_after(200.0, 20);
    let edge, e = side_after(5.1, 20000);
    print("pixels along the short side: ", quick, " (", a, " changes), ", middle, " (", b, "), ", slow, " (", c, "), ", slowest, " (", f, "), ", edge, " (", e, ")\n");
    assert(quick == 1080 && a == 2 && middle == 720 && b == 0 && slow == 540 && c == 1 && slowest == 432 && f == 1 && e < 20);          // a slow chip has its size after one step and a few pictures

    gfx::headless_width = WIDE as! u32;
    gfx::headless_height = HIGH as! u32;
    assert(gfx::init(true));
    var styles: setting::Named[>..] = [];
    setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
    var w = world::World { .. };
    setting::name_all(w);
    for &s in styles { if s.key == "hills" { setting::open(w, s, 1); } }
    var r = render::Renderer { follows_day: false, .. };
    r.sun.up = 38.0;
    r.weak.plain = 1;
    for c in setting::COLORS { r.look_list.push(render::look_matt(float3 { part(c.rgb >> 16), part(c.rgb >> 8), part(c.rgb) })); }
    assert(render::create(r, WIDE, HIGH));
    assert(r.passes.len == 4 && render::find_pass(r, "light") < 0 && render::find_pass(r, "learn 0") < 0 && render::find_pass(r, "caustics 0") < 0 && render::find_pass(r, "bounce") < 0);
    let ground = setting::ground_at(w, 0, 0, -2) / 16.0;
    let at = setting::place(0.0, ground + 1.7, 0.0);
    let camera = setting::eye(at, 220.0, -4.0, 60.0, WIDE, HIGH);
    let view = setting::view_of(at, camera, 1600);
    let m = matter::Matter { .. };
    let circuit = logic::Circuit { .. };
    r.plain.skip = 1000;                                                            // for now it keeps its size
    var chip: u8[>..] = [];   var took = render::Stats { .. };
    for i in 0..30 {
        gfx::frame_begin();
        world::prepare_frame(w, view, core::PieceId { .. });
        took = render::frame(r, w, m, circuit, view, 0.05);
        let shot: u32 = if i == 29 { gfx::screenshot() } else { 0 };
        gfx::frame_end();
        if i == 29 { assert(gfx::read(shot, chip, true)); }
    }
    print("the plain picture: ", r.outer[0], " x ", r.outer[1], ", ", round(took.gpu_ms * 10.0) / 10.0, " ms on this driver\n");
    // This driver is slow, so the next size is a smaller one. It changes between two pictures, and the land looks the same
    var smaller: u8[>..] = [];
    r.plain.skip = 0;  r.plain.count = render::PLAIN_COUNTS - 1;  r.plain.sum = 25.0 * r.plain.count;  r.care.took = 25.0;
    assert(r.outer == [WIDE, HIGH]);
    for i in 0..4 {
        gfx::frame_begin();
        world::prepare_frame(w, view, core::PieceId { .. });
        render::frame(r, w, m, circuit, view, 0.05);
        let shot: u32 = if i == 3 { gfx::screenshot() } else { 0 };
        gfx::frame_end();
        if i == 3 { assert(gfx::read(shot, smaller, true)); }
    }
    assert(r.outer[0] == 540 && r.outer[1] == 900 && r.plain.side == 1);
    var change: f64 = 0.0;
    for v, i in smaller { change += abs(v as f64 - chip[i]) / chip.len; }
    print("one size smaller: ", round(change * 100.0) / 100.0, " of 255 apart\n");
    assert(change < 4.0);
    // The same view, drawn by the processor
    while r.early.step > 0 { render::early_work(r, r.early, w, view, 0, 50.0); }
    let e = &r.early;
    var both: u8[>..] = [];
    for y in 0..HIGH { for x in 0..WIDE { let i = (y as i64 * e.size[1] / HIGH * e.size[0] + x * e.size[0] / WIDE) * 4;  for k in 0..4 { both.push(e.pixels[i + k]); } } }
    // Squares of 100 x 100 pixels: how far the two are apart in red, green and blue, in numbers of the screen
    var sum: f64 = 0.0;  var worst: f64 = 0.0;
    for y in 0..HIGH / 100 { for x in 0..WIDE / 100 { for k in 0..3 {
        var one: f64 = 0.0;  var other: f64 = 0.0;
        for i in 0..100 { for j in 0..100 { let i = ((y * 100 + i) as i64 * WIDE + x * 100 + j) * 4 + k;  one += both[i];  other += chip[i]; } }
        let off = abs(one - other) / 10000.0;
        sum += off;  worst = max(worst, off);
    } } }
    both.append(chip);
    assert(host::png_write("plain.png", both, WIDE, 2 * HIGH));
    print("beside the processor's: ", round(sum / 180.0 * 10.0) / 10.0, " of 255 apart, the worst square ", round(worst * 10.0) / 10.0, "\n");
    assert(sum / 180.0 < 8.0 && worst < 40.0);

    // Water in a pool of tiles, and what stands in it: seen through the water, darker and bluer the deeper it is
    var q = render::Renderer { shows_stand_in: true, follows_day: false, .. };
    q.weak.plain = 1;
    assert(render::create(q, WIDE, HIGH));
    let pool = scene::load(q, "../../../../tests/render/golden/pool.scene");
    for i in 0..4 {
        gfx::frame_begin();
        render::frame(q, w, m, circuit, pool, 0.05);
        let shot: u32 = if i == 3 { gfx::screenshot() } else { 0 };
        gfx::frame_end();
        if i == 3 { chip.clear();  assert(gfx::read(shot, chip, true)); }
    }
    assert(host::png_write("pool.png", chip, WIDE, HIGH));
    var means: f64[3] = [0.0; 3];
    for v, i in chip { if i & 3 < 3 { means[i & 3] += v as f64 / (chip.len / 4); } }
    print("the pool: ", round(means[0]), " ", round(means[1]), " ", round(means[2]), " on average\n");
    assert(min(means[0], means[2]) > 40.0 && max(means[0], means[2]) < 230.0);
}
