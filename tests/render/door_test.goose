// tests/render/door_test.goose (WS6): the same bodies through both doors of shaders/render/world.glsl: once as WS3's world has them, once as the stand-in
// has them, which was held against the exact renderer before (golden_test.goose). The two pictures have to be the same. In it: matt things, a mirror of
// gold, a ball of glass, a pool with water and a ball in it. The materials are WS4's recipes, so this also tests that they become looks.
// The pictures lie in build/test/render-door/run/: the stand-in above, the world below. AGON_DOOR=1 keeps the test from failing, for looking at it.
import core from "../../src/core";     import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";     import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter"; import logic from "../../src/logic";     import render from "../../src/render";
import setting from "../world/setting";
import .numbers;
import std; import os; import vec; import math;

let FRAMES: i64 = 48;  let WIDE: i32 = 480;  let HIGH: i32 = 272;
let STONE: u32 = 1;  let CLAY: u32 = 2;  let WATER: u32 = 3;  let GLASS: u32 = 4;  let GOLD: u32 = 5;  let WHITE: u32 = 6;

let UP: float3 = float3 { 0.0, 4.0, 0.0 };                                     // a world without a style has ground at 0, which has no recipe: everything lies above it
struct Scene { s: render::StandIn = render::StandIn { .. }, edits: u32 = 0 }
fn kind_of(recipe: u32) -> i32 { return if recipe == WATER || recipe == GLASS { render::CLEAR } else { 0 }; }
fn add(w: world::World&, k: Scene&, shape: world::EditShape, level: i8, at: float3, recipe: u32) {
    k.edits += 1;
    let e = world::Edit { shape: shape, level: level, at: setting::place(at.x, at.y + UP.y, at.z), recipe: recipe, .. };
    world::add(w, core::EditId { id: k.edits }, e);
}
fn box(w: world::World&, k: Scene&, recipe: u32, lo: float3, hi: float3) {
    let half = (hi - lo) / 2.0;
    let middle = (lo + hi) / 2.0;
    render::stand_in_box(k.s, recipe as! i32, middle + UP, half * 2.0, 0.0, kind_of(recipe));
    let size = max(half.x, max(half.y, half.z));
    let level: i64 = if size > 4.0 { 3 } else { 0 };
    let per = 16.0 / setting::power(level);
    add(w, k, world::EditShape.Block { half: [setting::fixed(half.x * per), setting::fixed(half.y * per), setting::fixed(half.z * per)], r: 0 }, level as i8, middle, recipe);
}
fn ball(w: world::World&, k: Scene&, recipe: u32, at: float3, r: f32) {
    render::stand_in_ball(k.s, at + UP, r);
    render::stand_in_body(k.s, recipe as! i32, at + UP, r, kind_of(recipe));
    add(w, k, world::EditShape.Ball { r: setting::fixed(r * 16.0) }, 0, at, recipe);
}
fn recipe(name: const u8[:], color: f32[3]) -> matter::MaterialRecipe { return matter::MaterialRecipe { name: name, albedo: color, ior: 1.0, roughness: 1.0, absorption: [1.0e6; 8], .. }; }

fn bright(c: float3) -> f64 { return 0.2627002 * c.x + 0.6779981 * c.y + 0.0593017 * c.z; }
fn shown(c: float3) -> u8[4] {                                                 // BT.2020 light to a picture's numbers
    fn one(v: f64) -> u8 { let c = clamp(v, 0.0, 1.0); return ((if c <= 0.0031308 { 12.92 * c } else { 1.055 * pow(c, 1.0 / 2.4) - 0.055 }) * 255.0 + 0.5) as! u8; }
    return [one(1.6605 * c.x - 0.5876 * c.y - 0.0728 * c.z), one(-0.1246 * c.x + 1.1329 * c.y - 0.0083 * c.z), one(-0.0182 * c.x - 0.1006 * c.y + 1.1187 * c.z), 255];
}

fn main() {
    gfx::headless_width = WIDE as! u32;
    gfx::headless_height = HIGH as! u32;
    assert(gfx::init(true));
    var m = matter::Matter { .. };
    m.recipes.push(recipe("nothing", [0.0, 0.0, 0.0]));
    m.recipes.push(recipe("stone", [0.42, 0.42, 0.38]));
    m.recipes.push(recipe("clay", [0.62, 0.20, 0.10]));
    var water = recipe("water", [1.0, 1.0, 1.0]);  water.ior = 1.333;  water.roughness = 0.0;  water.absorption = render::WATER.takes;
    m.recipes.push(water);
    var glass = recipe("glass", [1.0, 1.0, 1.0]);  glass.ior = 1.519;  glass.roughness = 0.0;  glass.absorption = [0.28, 0.32, 0.277, 0.24, 0.163, 0.208, 0.24, 0.24];
    m.recipes.push(glass);
    var gold = recipe("gold", [1.0, 0.71, 0.29]);  gold.metalness = 1.0;  gold.roughness = 0.0;
    m.recipes.push(gold);
    m.recipes.push(recipe("white", [0.8, 0.8, 0.78]));
    var clear: u32[>..] = [];
    render::clear_ones(m, clear);
    assert(clear.len == 2 && clear[0] == WATER && clear[1] == GLASS);

    var k = Scene { .. };
    var w = world::World { .. };
    world::create(w, 0, 1);
    world::clear_recipes(w, clear);
    render::stand_in_half(k.s, float3 { 0.0, 1.0, 0.0 }, float3 { 0.0, 0.0, 0.0 });          // the ground at 0
    render::stand_in_body(k.s, 0, float3 { 0.0, 0.0, 0.0 }, -1.0, 0);
    // Where two lie over each other the last one counts in the world, and in the stand-in what is not clear: so the water comes first
    box(w, k, WATER, float3 { -1.7, -1.35, -5.6 }, float3 { 1.7, -0.12, -2.9 });
    box(w, k, STONE, float3 { -12.0, -2.0, -20.0 }, float3 { -1.6, 0.0, 8.0 });
    box(w, k, STONE, float3 { 1.6, -2.0, -20.0 }, float3 { 12.0, 0.0, 8.0 });
    box(w, k, STONE, float3 { -1.6, -2.0, -20.0 }, float3 { 1.6, 0.0, -5.5 });
    box(w, k, STONE, float3 { -1.6, -2.0, -3.0 }, float3 { 1.6, 0.0, 8.0 });
    box(w, k, STONE, float3 { -1.7, -2.0, -5.6 }, float3 { 1.7, -1.3, -2.9 });
    box(w, k, WHITE, float3 { -4.0, -0.1, -6.6 }, float3 { 4.0, 2.2, -6.3 });
    ball(w, k, CLAY, float3 { -0.7, -1.02, -4.4 }, 0.28);
    ball(w, k, GLASS, float3 { 0.9, 0.32, -2.3 }, 0.32);
    ball(w, k, GOLD, float3 { -1.1, 0.4, -2.4 }, 0.4);
    ball(w, k, CLAY, float3 { 2.2, 0.35, -3.6 }, 0.35);

    let at = setting::place(0.2, 1.7 + UP.y, 0.4);
    let camera = setting::eye(at, -3.0, -24.0, 55.0, WIDE, HIGH);
    let view = setting::view_of(at, camera, 160);
    // The stand-in counts from the anchor of the view, as places in shaders do
    let off = core::metres(setting::place(0.0, 0.0, 0.0), view.anchor);
    for i in 0..k.s.many[0] { let b = k.s.bodies[i].ball; k.s.bodies[i].ball = [b[0] + off.x, b[1] + off.y, b[2] + off.z, b[3]]; }
    for i in 0..k.s.many[1] {
        let p = k.s.parts[i];
        if p.way[3] < 0.5 { k.s.parts[i].at[3] += p.way[0] * off.x + p.way[1] * off.y + p.way[2] * off.z; }
        k.s.parts[i].at[0] += off.x;  k.s.parts[i].at[1] += off.y;  k.s.parts[i].at[2] += off.z;
    }

    var light: float4[>..] = [];                                               // both pictures
    var one: float4[>..] = [];
    var reader = numbers::reader(WIDE, HIGH);
    var times: gfx::PassTime[>..] = [];
    var said: u8[>..] = [];
    for which in 0..2 {
        let start = clock();
        var r = render::Renderer { follows_day: false, shows_stand_in: which == 0, fixed_exposure: 0.00003, stand_in: k.s, .. };
        assert(render::create(r, WIDE, HIGH));
        r.sun.up = 47.0;
        r.sun.around = 30.0;
        let c = logic::Circuit { .. };
        for i in 0..FRAMES {
            gfx::frame_begin();
            world::prepare_frame(w, view, core::PieceId { .. });
            render::frame(r, w, m, c, view, 0.0);
            if i == FRAMES - 1 { numbers::ask(reader, r.picture[1 - (r.frame & 1)]); }
            gfx::frame_end();
        }
        numbers::get(reader, one);
        light.append(one);
        if env("AGON_DOOR", said) { gfx::times(times); for &t in times { if t.ms > 5.0 { print("    ", t.name, " ", t.ms, " ms"); } } }
        print(if which == 0 { "stand-in: " } else { "world: " }, clock() - start, " s");
    }
    var picture: u8[>..] = [];
    for c in light { let four = shown(float3 { c.x, c.y, c.z }); for v in four { picture.push(v); } }
    assert(host::png_write("door.png", picture, WIDE, 2 * HIGH));
    var off_by: f64[>..] = [];
    var sum: f64[2] = [0.0, 0.0];
    for y in 0..HIGH as i64 / 8 { for x in 0..WIDE as i64 / 8 {
        var two: f64[2] = [0.0, 0.0];
        for which in 0..2 { for n in 0..64 { let c = light[(which * HIGH + y * 8 + n / 8) * WIDE + x * 8 + n % 8]; two[which] += bright(float3 { c.x, c.y, c.z }); } sum[which] += two[which]; }
        off_by.push(abs(two[1] / two[0] - 1.0) * 100.0);
    } }
    fn under(off: const f64[:], share: f64) -> f64 { var at = 0.0; loop { var n = 0; for d in off { if d <= at { n += 1; } } if n >= off.len * share { return at; } at += 0.05; } }
    let half = under(off_by, 0.5);
    let nearly = under(off_by, 0.95);
    print("the world beside the stand-in: light ", sum[1] / sum[0], ", squares of 8: half are under ", half, " % off, 95 of 100 under ", nearly, " %");
    var looking: u8[>..] = [];
    if env("AGON_DOOR", looking) { return; }
    assert(sum[1] / sum[0] > 0.98 && sum[1] / sum[0] < 1.02 && half < 1.0 && nearly < 13.0);
}
