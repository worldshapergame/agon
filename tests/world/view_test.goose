// tests/world/view_test.goose (WS3): the same small pictures through pages, as the renderer sees the world, and straight from the exact
// world. They lie in build/test/world-view/run/. With AGON_LOOK="style seed x z above turn tilt fov width height frames" only that one
// is drawn, as large as wanted: for looking at it with one's own eyes.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import data from "../../src/data";
import world from "../../src/world";
import setting from "./setting";
import os;
import std;

fn words(s: const u8[:], out: f64[>..]&, name: u8[..48]&) {
    var i = 0;
    if s.len > 0 && s[0] > '9' { while i < s.len && s[i] != ' ' { name.push(s[i]); i += 1; } }
    while i < s.len {
        while i < s.len && s[i] == ' ' { i += 1; }
        if i < s.len { out.push(setting::number(s, i)); }
    }
}

fn main() {
    assert(gfx::init(true));
    var styles: setting::Named[>..] = [];
    setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
    var w = world::World { .. };
    setting::name_all(w);
    var wish: u8[>..] = [];
    var name: u8[..48] = "";
    var v: f64[>..] = [];
    if env("AGON_LOOK", wish) { words(wish, v, name); } else { words("hills 1 0 0 1.7 40 -4 60 96 54 6", v, name); }
    for &s in styles { if s.key == name { setting::open(w, s, v[0] as! u64); } }
    let ground = setting::ground_at(w, (v[1] * 16.0) as! i64, (v[2] * 16.0) as! i64, -2) / 16.0;
    let at = setting::place(v[1], ground + v[3], v[2]);
    var c = setting::eye(at, v[4], v[5], v[6], v[7] as! i32, v[8] as! i32);
    var seen = setting::Seen { .. };
    var one: u8[>..] = [];                     // AGON_RAY="x y": prints the steps of that ray in the last frame
    var ray: f64[>..] = [];
    var none: u8[..48] = "";
    if env("AGON_RAY", one) { words(one, ray, none); }
    one.clear();
    if env("AGON_PART", one) { var part: f64[>..] = []; words(one, part, none); c.finest = (-100.0 - part[0]) as! i32; }        // 2 to 5: only one part of the light, see view.comp
    let view = setting::view_of(at, c, 1600);
    one.clear();                               // `env` adds to what is there
    if env("AGON_BRICKS", one) { var many: f64[>..] = []; words(one, many, none); world::limits(world::Limits { bricks: many[0] as! i32, pages: 4000, .. }); }         // a larger pool: how many pages does this view need?
    one.clear();
    if env("AGON_SHARP", one) { var sharp: f64[>..] = []; words(one, sharp, none); world::pages.sharp = sharp[0] as f32; world::pages.finest_sharp = sharp[0] as f32; }
    let frames = if v.len > 9 { v[9] as! i64 } else { 6 };
    for i in 0..5 {                            // five looks on the way, each after a fifth of the frames
        let start = clock();
        if ray.len == 2 && i == 4 { c.finest = (ray[1] * c.width + ray[0]) as! i32; }
        setting::show(w, view, c, frames / 5 + (if i < frames % 5 { 1 } else { 0 }), seen);
        var sky = 0;
        for f in seen.far { if f < 0.0 { sky += 1; } }
        let s = world::statistics(w);
        print("part ", i, ": ", clock() - start, " s, sky ", sky, ", sharpness ", world::pages.sharp, ", blocks ", s.asked, ", pages ", s.baked, ", looks per ray ", seen.looks, " (most ", seen.most, "), samples ", seen.samples, ", both for light ", seen.light);
    }
    for k in 0..12 {                           // twelve rows: how far, how fine, how much it costs
        let y = c.height as i64 * k / 12;
        let i = y * c.width + c.width / 2;
        var looks = 0;
        var samples = 0;
        var light = 0;
        for x in 0..c.width as i64 { let q = seen.cost[y * c.width + x]; looks += q % 256; samples += q / 256 % 256; light += q / 65536; }
        print("  row ", y, ": far ", seen.far[i], ", level ", seen.level[i], ", looks ", looks / c.width, ", samples ", samples / c.width, ", light ", light / c.width);
    }
    setting::print_tally(seen);
    one.clear();
    if env("AGON_TRY", one) {                  // "which value, which value, ...": counts again with other numbers in trace.glsl
        var many: f64[>..] = [];
        words(one, many, none);
        for i in 0..many.len / 2 {
            setting::tried = setting::USUAL;
            setting::tried[many[i * 2] as! i64] = many[i * 2 + 1] as f32;
            setting::show(w, view, c, 10, seen);
            print("  with number ", many[i * 2], " = ", many[i * 2 + 1], ":");
            setting::print_tally(seen);
        }
        setting::tried = setting::USUAL;
    }
    setting::census();
    assert(host::png_write("view.png", seen.rgba, c.width, c.height));
    let shades: u8[3][7] = [[220, 60, 50], [230, 160, 40], [220, 220, 70], [70, 190, 80], [60, 190, 200], [70, 90, 220], [190, 80, 200]];             // which level every pixel took
    for i in 0..seen.level.len { let l = seen.level[i]; for k in 0..3 { seen.rgba[i * 4 + k] = if l < 0 { 0 } else { shades[l % 7][k] }; } }
    assert(host::png_write("levels.png", seen.rgba, c.width, c.height));
    let start = clock();
    let wrong = setting::check_pages(w, 1, 2000, true);
    print("checked in ", clock() - start, " s: ", wrong, " wrong");
}
