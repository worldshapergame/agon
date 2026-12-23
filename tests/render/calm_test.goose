// tests/render/calm_test.goose (WS6): how much noise is left in the finished picture, standing and walking.
//     Standing: how far each pixel goes up and down over 16 frames.
//     Walking (1.5 m/s, turning 20 degrees per second): how far it is from what the same view shows when nothing moves.
// In steps of lightness (CIE L*, black 0, white 100): under 0.5 cannot be seen, 1 just can.
// With words: calm_test <scene> <width> <height> <exposure>, for looking into one scene.
import core from "../../src/core";     import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";     import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter"; import logic from "../../src/logic";     import render from "../../src/render";
import .scene;
import .numbers;
import vec;
import std;
import math;
import os;

fn lightness(c: float4) -> f32 {
    let y = clamp(0.2627 * c.x + 0.6780 * c.y + 0.0593 * c.z, 0.0, 1.0);
    return if y > 0.008856 { 116.0 * exp(log(y) / 3.0) - 16.0 } else { 903.3 * y };
}
struct Spread { mean: f32, half: f32, most: f32, worst: f32 }          // half of all pixels are under `half`, 95 of 100 under `most`, 99.9 under `worst`
fn spread_of(v: f32[>..]&) -> Spread {
    var bins: i64[4096] = [0; 4096];
    var sum: f64 = 0.0;
    for x in v { sum += x; bins[clamp(floor(x * 64.0) as i64, 0, 4095)] += 1; }
    fn at(bins: const i64[4096]&, count: f64) -> f32 { var left = count; for n, i in bins { left -= n; if left <= 0.0 { return (i + 1) / 64.0 as f32; } } return 64.0; }
    return Spread { (sum / v.len) as f32, at(bins, v.len * 0.5), at(bins, v.len * 0.95), at(bins, v.len * 0.999) };
}

var walker = render::Renderer { .. };
var stander = render::Renderer { .. };
var no_world = world::World { .. };
var no_matter = matter::Matter { .. };
var no_circuit = logic::Circuit { .. };

fn draw(r: render::Renderer&, reader: numbers::Reader&, view: const core::View&, keep: bool) {
    gfx::frame_begin();
    render::frame(r, no_world, no_matter, no_circuit, view, 0.0);
    if keep { numbers::ask(reader, r.picture[1 - (r.frame & 1)]); }
    gfx::frame_end();
}

fn measure(reader: numbers::Reader&, name: const u8[:], width: i32, height: i32, exposure: f32) -> f32, f32 {
    var path: u8[>..] = [];
    format(path, "../../../../tests/render/golden/", name, ".scene");              // (tests run in build/test/<name>/run)
    walker.fixed_exposure = exposure;
    stander.fixed_exposure = exposure;
    let begin = scene::load(walker, path);
    scene::load(stander, path);
    walker.began = walker.frame;
    var light: float4[>..] = [];

    // Standing
    for i in 0..64 { draw(walker, reader, begin, false); }
    let size = width as i64 * height;
    var sum: f32[>..] = [];
    var squares: f32[>..] = [];
    sum.resize(size, 0.0);
    squares.resize(size, 0.0);
    for i in 0..16 {
        draw(walker, reader, begin, true);
        numbers::get(reader, light);
        for c, k in light { let l = lightness(c); sum[k] += l; squares[k] += l * l; }
    }
    var off: f32[>..] = [];
    for k in 0..size { off.push(sqrt(max(squares[k] / 16.0 - (sum[k] / 16.0) * (sum[k] / 16.0), 0.0))); }
    let still = spread_of(off);
    print(name, " standing: mean ", still.mean, ", half under ", still.half, ", 95 of 100 under ", still.most, ", 999 of 1000 under ", still.worst);

    // Walking
    var view = begin;
    var all: f32[>..] = [];
    for i in 0..60 {
        let level = normalize(float3 { view.forward.x, 0.0, view.forward.z });
        view.position += level * (1.5 / 60.0);
        let a: f32 = radians(20.0 / 60.0) as f32;
        view.forward = float3 { view.forward.x * cos(a) - view.forward.z * sin(a), view.forward.y, view.forward.x * sin(a) + view.forward.z * cos(a) };
        let keep = i % 20 == 19;
        draw(walker, reader, view, keep);
        if !keep { continue; }
        numbers::get(reader, light);
        stander.began = stander.frame;
        for k in 0..64 { draw(stander, reader, view, k == 63); }
        var goal: float4[>..] = [];
        numbers::get(reader, goal);
        for k in 0..size { all.push(abs(lightness(light[k]) - lightness(goal[k]))); }
    }
    let moving = spread_of(all);
    print(name, " walking: mean ", moving.mean, ", half under ", moving.half, ", 95 of 100 under ", moving.most, ", 999 of 1000 under ", moving.worst);
    return still.most, moving.most;
}

fn main() {
    let a = args();
    let one = a.len >= 5;
    var w: i32 = 480;
    var h: i32 = 270;
    if one { let x, _ = parse_flt(a[2]); let y, _ = parse_flt(a[3]); w = x as i32; h = y as i32; }
    gfx::headless_width = w as u32;
    gfx::headless_height = h as u32;
    assert(gfx::init(true));
    assert(render::create(walker, w, h));
    assert(render::create(stander, w, h));
    var reader = numbers::reader(w, h);
    if one { let e, _ = parse_flt(a[4]); measure(reader, a[1], w, h, e as f32); return; }
    measure(reader, "noon", w, h, 0.00006);
    measure(reader, "evening", w, h, 0.0002);
    measure(reader, "optics", w, h, 0.00006);
}
