// tests/render/land_test.goose (WS6): the picture in WS3's landscape, through the game's own door (shaders/render/world.glsl, WORLD=1), beside an
// exact picture of the same places, in which every path of light is followed by itself (shaders/render/exact.comp). The pictures lie in
// build/test/render-land/run/: the exact one above, ours below. AGON_LAND="above tilt up around width height frames exact-frames" draws only that view:
// metres above the ground, degrees; for looking at it with one's own eyes. Its light goes to light.bin: four numbers of the exact picture, four of ours, for each pixel.
import core from "../../src/core";     import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";     import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter"; import logic from "../../src/logic";     import render from "../../src/render";
import setting from "../world/setting";
import std; import os; import binary; import vec; import math;

struct Passes { exact: gfx::Handle, ours: gfx::Handle, sums: gfx::Handle }
struct Seen { light: f64 = 0.0, half: f64 = 0.0, nearly: f64 = 0.0 }
fn bright(c: float3) -> f64 { return 0.2627002 * c.x + 0.6779981 * c.y + 0.0593017 * c.z; }
fn part(c: u32) -> f32 { return pow((c & 255) / 255.0, 2.2) as f32; }
fn shown(c: float3) -> u8[4] {                                                 // BT.2020 light to a picture's numbers
    fn one(v: f64) -> u8 { let c = clamp(v, 0.0, 1.0); return ((if c <= 0.0031308 { 12.92 * c } else { 1.055 * pow(c, 1.0 / 2.4) - 0.055 }) * 255.0 + 0.5) as! u8; }
    return [one(1.6605 * c.x - 0.5876 * c.y - 0.0728 * c.z), one(-0.1246 * c.x + 1.1329 * c.y - 0.0083 * c.z), one(-0.0182 * c.x - 0.1006 * c.y + 1.1187 * c.z), 255];
}

fn look(w: world::World&, r: render::Renderer&, p: const Passes&, name: const u8[:], above: f64, tilt: f64, up: f64, around: f64, frames: i64, exact: i64) -> Seen {
    let start = clock();
    let ground = setting::ground_at(w, 0, 0, -2) / 16.0;
    let at = setting::place(0.0, ground + above, 0.0);
    let camera = setting::eye(at, 40.0, tilt, 60.0, r.inner[0], r.inner[1]);
    let view = setting::view_of(at, camera, 1600);
    r.sun.up = up as f32;
    r.sun.around = around as f32;
    r.began = r.frame;
    let nothing: u8[] = [];
    let across = r.inner[0] as i64;
    let down = r.inner[1] as i64;
    let all = across * down;
    let size = 32 * all as u64;
    var none: u8[>..] = [];                                                   // light remembered from the view before this one has another sun in it
    for i in 0..48 + 131072 * 36 { none.push(0); }
    let m = matter::Matter { .. };
    let c = logic::Circuit { .. };
    let counted = 32;                                                         // of the picture's frames the last ones count, when it has settled
    var zeros: u8[>..] = [];
    for i in 0..size { zeros.push(0); }
    var ticket: u32 = 0;
    var sharp: f32 = 0.0;                                                     // how coarse WS3's world is by the last frame of ours (2: as it begins; more: its memory for pages ran short)
    for i in 0..frames + exact {
        gfx::frame_begin();
        if i == frames { sharp = world::pages.sharp; }
        world::prepare_frame(w, view, core::PieceId { .. });
        if i == 0 { gfx::write_buffer(p.sums, 0, zeros); gfx::write_buffer(r.memory, 0, none); }
        render::frame(r, w, m, c, view, 0.0);
        gfx::barrier();
        gfx::put(39, p.sums);
        gfx::put(45, r.joined);
        gfx::put(47, r.sky_table);
        if i >= frames - counted && i < frames { gfx::run(p.ours, nothing, (across as u32 + 7) / 8, (down as u32 + 7) / 8); }
        if i >= frames { gfx::run(p.exact, nothing, (across as u32 + 7) / 8, (down as u32 + 7) / 8); }
        gfx::barrier();
        if i == frames + exact - 1 { ticket = gfx::read_later(p.sums, 0, size); }
        gfx::frame_end();
    }
    var bytes: u8[>..] = [];
    assert(gfx::read(ticket, bytes, true));
    var light: float3[>..] = [];                                               // the exact one, then ours
    for which in 0..2 { for i in 0..all {
        fn one(bytes: const u8[:], at: i64) -> f32 { return binary::f32_of_bits(binary::u32le(bytes, at)); }
        let q = 32 * i + 16 * which;
        let n = one(bytes, q + 12);
        assert(n > 0.0);
        light.push(float3 { one(bytes, q) / n, one(bytes, q + 4) / n, one(bytes, q + 8) / n });
    } }
    // Squares of 8 x 8 pixels: by how much of its light each is off
    var off: f64[>..] = [];
    var sum: f64[2] = [0.0, 0.0];
    for y in 0..down / 8 { for x in 0..across / 8 {
        var two: f64[2] = [0.0, 0.0];
        for which in 0..2 { for k in 0..64 { two[which] += bright(light[which * all + (y * 8 + k / 8) * across + x * 8 + k % 8]); } sum[which] += two[which]; }
        off.push(abs(two[1] / two[0] - 1.0) * 100.0);
    } }
    fn under(off: const f64[:], share: f64) -> f64 { var at = 0.0; loop { var n = 0; for d in off { if d <= at { n += 1; } } if n >= off.len * share { return at; } at += 0.05; } }
    if name == "land" { assert(write_file("light.bin", bytes)); }
    let seen = Seen { sum[1] / sum[0], under(off, 0.5), under(off, 0.95) };
    let white = 0.35 * (all / 64) as f64 * 64.0 / sum[0];
    var picture: u8[>..] = [];
    for c in light { let four = shown(c * white as f32); for v in four { picture.push(v); } }
    var path: u8[>..] = [];
    format(path, name, ".png");
    assert(host::png_write(path, picture, r.inner[0], 2 * r.inner[1]));
    print(name, ": light beside the exact picture ", seen.light, ", squares of 8: half are under ", seen.half, " % off, 95 of 100 under ", seen.nearly, " % (", across, " x ", down, ", ", clock() - start, " s); coarseness of the world ", sharp, ", at the end ", world::pages.sharp);
    return seen;
}

fn main() {
    var wish: u8[>..] = [];
    var v: f64[>..] = [];
    if env("AGON_LAND", wish) { var i = 0; while i < wish.len { while i < wish.len && wish[i] == ' ' { i += 1; } if i < wish.len { v.push(setting::number(wish, i)); } } }
    let wide = if v.len == 8 { v[4] as! i32 } else { 480 };
    let high = if v.len == 8 { v[5] as! i32 } else { 216 };
    gfx::headless_width = wide as! u32;
    gfx::headless_height = high as! u32;
    assert(gfx::init(true));
    var styles: setting::Named[>..] = [];
    setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
    var w = world::World { .. };
    setting::name_all(w);
    for &s in styles { if s.key == "hills" { setting::open(w, s, 1); } }
    var r = render::Renderer { follows_day: false, .. };
    assert(render::create(r, wide, high));
    r.look_list.push(render::look_matt(float3 { 0.0, 0.0, 0.0 }));
    for c in setting::COLORS { r.look_list.push(render::look_matt(float3 { part(c.rgb >> 16), part(c.rgb >> 8), part(c.rgb) })); }
    r.looks_changed = true;
    let p = Passes { gfx::compute("render/exact.comp PASS=0"), gfx::compute("render/exact.comp PASS=1"), gfx::buffer(32 * r.inner[0] as u64 * r.inner[1] as u64) };
    if v.len == 8 { look(w, r, p, "land", v[0], v[1], v[2], v[3], v[6] as! i64, v[7] as! i64); return; }
    let near = look(w, r, p, "near", 1.7, -4.0, 38.0, 40.0, 44, 14);
    let low = look(w, r, p, "low-sun", 60.0, -6.0, 8.0, 40.0, 44, 14);
    assert(near.light > 0.98 && near.light < 1.02 && near.half < 2.0 && near.nearly < 10.0);
    // (With a low sun strips of sunlight get lost where WS3's world has become coarse: docs/status/ws6.md)
    assert(low.light > 0.9 && low.light < 1.05 && low.half < 5.0 && low.nearly < 25.0);
}
