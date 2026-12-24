// tests/render/golden_test.goose (WS6): still scenes beside what is true. The truth is a picture in which every ray of light was
// followed for a long time (tests/render/truth), shrunk to 64 x 36 means by golden/shrink.py. Compared are the light and the colour
// difference CIEDE2000, for an eye that is used to the scene: under 1 cannot be seen, 2 to 3 just can.
import core from "../../src/core";     import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";     import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter"; import logic from "../../src/logic";     import render from "../../src/render";
import .scene;
import .numbers;
import vec;
import std;
import math;
import os;

let ACROSS: i64 = 64;  let DOWN: i64 = 36;  let PART: i64 = 8;                  // means of 8 x 8 pixels

fn lab(c: float3, white: f32) -> float3 {
    fn f(t: f32) -> f32 { return if t > 0.008856452 { exp(log(t) / 3.0) } else { (903.2963 * t + 16.0) / 116.0 }; }
    let x = f(max(c.x, 0.0) / (white * 0.95047));
    let y = f(max(c.y, 0.0) / white);
    let z = f(max(c.z, 0.0) / (white * 1.08883));
    return float3 { 116.0 * y - 16.0, 500.0 * (x - y), 200.0 * (y - z) };
}
fn difference(p: float3, q: float3) -> f64 {                                    // CIEDE2000 (Sharma, Wu and Dalal, 2005)
    fn seventh(c: f64) -> f64 { let c2 = c * c; let c7 = c2 * c2 * c2 * c; return sqrt(c7 / (c7 + 6103515625.0)); }
    fn degrees_of(b: f64, a: f64) -> f64 { let h = degrees(atan2(b, a)); return if h < 0.0 { h + 360.0 } else { h }; }
    let g = 1.5 - 0.5 * seventh((sqrt(p.y * p.y + p.z * p.z) + sqrt(q.y * q.y + q.z * q.z)) / 2.0);
    let a1 = p.y * g;
    let a2 = q.y * g;
    let c1 = sqrt(a1 * a1 + p.z * p.z);
    let c2 = sqrt(a2 * a2 + q.z * q.z);
    let gray = c1 * c2 == 0.0;
    let h1 = degrees_of(p.z, a1);
    let h2 = degrees_of(q.z, a2);
    var dh = h2 - h1;
    if dh > 180.0 { dh -= 360.0; }
    if dh < -180.0 { dh += 360.0; }
    if gray { dh = 0.0; }
    let l = (p.x + q.x) / 2.0;
    let c = (c1 + c2) / 2.0;
    let h = if gray { h1 + h2 } else if abs(h1 - h2) <= 180.0 { (h1 + h2) / 2.0 } else if h1 + h2 < 360.0 { (h1 + h2 + 360.0) / 2.0 } else { (h1 + h2 - 360.0) / 2.0 };
    let t = 1.0 - 0.17 * cos(radians(h - 30.0)) + 0.24 * cos(radians(2.0 * h)) + 0.32 * cos(radians(3.0 * h + 6.0)) - 0.2 * cos(radians(4.0 * h - 63.0));
    let l50 = (l - 50.0) * (l - 50.0);
    let dl = (q.x - p.x) / (1.0 + 0.015 * l50 / sqrt(20.0 + l50));
    let dc = (c2 - c1) / (1.0 + 0.045 * c);
    let big = 2.0 * sqrt(c1 * c2) * sin(radians(dh) / 2.0) / (1.0 + 0.015 * c * t);
    let turn = (h - 275.0) / 25.0;
    return sqrt(dl * dl + dc * dc + big * big - 2.0 * seventh(c) * sin(radians(60.0 * exp(-turn * turn))) * dc * big);
}

fn compare(r: render::Renderer&, reader: numbers::Reader&, name: const u8[:], light_from: f64, light_to: f64, median: f64, most: f64) {
    var path: u8[>..] = [];
    format(path, "../../../../tests/render/golden/", name, ".truth");
    var text: u8[>..] = [];
    assert(read_file(path, text));
    var truth: float3[>..] = [];
    var white: f32 = 0.0;
    for line, i in split(text, '\n') {
        let words = split(line, ' ');
        if i == 0 { let v, good = parse_flt(words[0]); assert(good); white = v as f32; continue; }
        if words.len != 3 * ACROSS { continue; }
        for k in 0..ACROSS {
            let y, _ = parse_flt(words[3 * k]);
            let x, _ = parse_flt(words[3 * k + 1]);
            let z, _ = parse_flt(words[3 * k + 2]);
            truth.push(float3 { (y * x / 1000.0) as f32, y as f32, (y * z / 1000.0) as f32 });
        }
    }
    assert(truth.len == ACROSS * DOWN);

    r.fixed_exposure = 1.0 / white;
    path.clear();
    format(path, "../../../../tests/render/golden/", name, ".scene");
    let view = scene::load(r, path);
    r.began = r.frame;
    let w = world::World { .. };
    let m = matter::Matter { .. };
    let c = logic::Circuit { .. };
    for i in 0..56 {
        gfx::frame_begin();
        render::frame(r, w, m, c, view, 0.0);
        if i == 55 { numbers::ask(reader, r.picture[1 - (r.frame & 1)]); }
        gfx::frame_end();
    }
    var light: float4[>..] = [];
    numbers::get(reader, light);
    var off: f64[>..] = [];
    var all = 0.0;
    var true_all = 0.0;
    for row in 0..DOWN { for column in 0..ACROSS {
        var sum = float3 { 0.0, 0.0, 0.0 };
        for y in 0..PART { for x in 0..PART {
            let c = light[(row * PART + y) * ACROSS * PART + column * PART + x] * white;             // BT.2020 to XYZ
            let one = float3 { 0.6369580 * c.x + 0.1446169 * c.y + 0.1688810 * c.z, 0.2627002 * c.x + 0.6779981 * c.y + 0.0593017 * c.z, 0.0280727 * c.y + 1.0609851 * c.z };
            sum += one * (min(1.0, 4.0 * white / max(one.y, 1.0e-6)) / (PART * PART) as f32);
        } }
        let goal = truth[row * ACROSS + column];
        all += sum.y;
        true_all += goal.y;
        off.push(difference(lab(goal, white), lab(sum, white)));
    } }
    // Half of all places are under this, and 95 of 100
    fn under(off: const f64[:], share: f64) -> f64 { var at = 0.0; loop { var n = 0; for d in off { if d <= at { n += 1; } } if n >= off.len * share { return at; } at += 0.01; } }
    let half = under(off, 0.5);
    let nearly = under(off, 0.95);
    print(name, ": light beside the truth ", all / true_all, ", colour difference: half under ", half, ", 95 of 100 under ", nearly);
    assert(all / true_all > light_from && all / true_all < light_to && half < median && nearly < most);
}

fn main() {
    // Pairs that Sharma published
    let blue = float3 { 50.0, 0.0, -82.7485 };
    assert(abs(difference(float3 { 50.0, 2.6772, -79.7751 }, blue) - 2.0425) < 1.0e-3 && abs(difference(float3 { 50.0, 2.5, 0.0 }, float3 { 73.0, 25.0, -18.0 }) - 27.1492) < 1.0e-3);
    assert(abs(difference(float3 { 22.7233, 20.0904, -46.6940 }, float3 { 23.0331, 14.9730, -42.5619 }) - 2.0373) < 1.0e-3 && abs(difference(float3 { 60.2574, -34.0099, 36.2677 }, float3 { 60.4626, -34.1751, 39.4387 }) - 1.2644) < 1.0e-3);

    let width = (ACROSS * PART) as i32;
    let height = (DOWN * PART) as i32;
    gfx::headless_width = width as u32;
    gfx::headless_height = height as u32;
    assert(gfx::init(true));
    var r = render::Renderer { shows_stand_in: true, .. };
    assert(render::create(r, width, height));
    var reader = numbers::reader(width, height);
    compare(r, reader, "noon", 0.98, 1.02, 1.0, 3.0);
    compare(r, reader, "evening", 0.93, 1.0, 2.5, 5.5);                         // (the sky so near the horizon lacks some red: docs/plans/ws6-….md §8)
    compare(r, reader, "optics", 0.97, 1.02, 1.0, 6.5);
}
