// src/render/early.goose (WS6): the world at once. The real picture needs 31 shaders, and a phone that starts Agon for the first time may take minutes
// to make them. Until then the processor draws the land: coarse at first, finer while nobody moves. No shadows, no water light, a simple sky: something to
// see and to walk in, not something to judge the light by. It needs only one very small shader (shaders/render/early.frag).
import vec;
import std;
import math;
import os;
import core;
import gfx;
import matter;
import world;
import .looks;
import .land;
import .light;
import .sky;
import .spectral;
namespace render;

let EARLY_SHORT: i32 = 80;                                                 // rays along the short side of the finest picture; the coarsest has a fourth of them
let EARLY_FAR: f32 = 6000.0;                                               // metres
struct Early {
    size: i32[2] = [0; 2], window: i32[2] = [0; 2],
    pixels: u8[163840] = [0; 163840], drawn: u8[163840] = [0; 163840],      // what is shown, and the coarse picture that is being made: at most 80 x 512, four bytes each
    texture: gfx::Handle = gfx::Handle { .. }, pipeline: gfx::Handle = gfx::Handle { .. },
    view: core::View = core::View { .. },
    step: i32 = 4, next: i64 = 0,                                          // so wide are the squares now; the next of them
    whole: bool = false,                                                   // there is a picture, at least a coarse one
    changed: bool = false,
    shows: i64 = 0,                                                        // so often it was on the screen with the land in it
    rays: i64 = 0,                                                         // since the world was opened
}

// Its shader is the first that the renderer asks for: it is there long before the others
// `wide`, `high`: the window. Its image takes 60 kB, and it is there before anything else asks for memory: this picture has to work when nothing else does
fn early_open(e: Early&, wide: i32 = 0, high: i32 = 0) { early_shape(e, wide, high);  if e.pipeline.generation == 0 { e.pipeline = gfx::graphics("render/final.vert", "render/early.frag", 4); } }

fn early_shape(e: Early&, wide: i32, high: i32) {
    if e.window == [wide, high] || wide <= 0 || high <= 0 { return; }
    let part = EARLY_SHORT as f32 / min(wide, high);
    fn four_times(v: f32) -> i32 { return clamp((v / 4.0 + 0.5) as! i32, 4, 128) * 4; }
    if e.texture.generation != 0 { gfx::destroy(e.texture); }
    e.window = [wide, high];
    e.size = [four_times(wide * part), four_times(high * part)];
    e.texture = gfx::texture(gfx::TextureInfo { width: e.size[0] as u32, height: e.size[1] as u32, format: gfx::Format.Rgba8 });
    e.whole = false; e.step = 4; e.next = 0; e.changed = true;
}

struct EarlyLight { sun_to: float3, sun: Bands, sky: Bands, ground: Bands, zenith: float3, horizon: float3, times: f32 }
fn early_light(r: const Renderer&, tick: i64) -> EarlyLight {
    let day = sun_of_day(DAY_LENGTH, DAY_START, tick);
    let to = if r.follows_day { normalize(float3 { day[0] as f32, day[1] as f32, day[2] as f32 }) } else { sun_way(r.sun) };
    let sun = sunlight(r.sky, r.sun, to.y);
    let above = sun_above(r.sun);
    // Of the light above the air about a tenth comes from a clear sky, more of the blue; after sunset it goes quickly
    let day_part = clamp(to.y * 1.6 + 0.25, 0.0, 1.0);
    var sky = NONE;
    for v, i in above { sky[i] = v * 0.10 * raised(550.0 / (WAVELENGTHS[i] as f32), 4.5) * day_part * day_part; }
    // The plain picture is all there is of the light: its nights are as bright as with a full moon in a film, so that somebody who plays sees where he goes
    if r.plain.on { for v, i in above { sky[i] += v * 0.0012; } }
    var ground = NONE;                                                     // and what the ground gives back of both: it lights what looks down
    for v, i in sun { ground[i] = 0.2 * (v * max(to.y, 0.0) + sky[i]); }
    let blue = color_of(sky);
    let all = brightness(color_of(sun)) * max(to.y, 0.0) + brightness(blue);
    let full = brightness(color_of(above));
    return EarlyLight { to, sun, sky, ground, blue * 0.75, (blue * 0.8 + color_of(sun) * 0.06) * 1.2, 0.8 / max(all, full * (if r.plain.on { 0.005 } else { 0.02 })) };       // as an eye that is used to this light; in the night it stays dark
}

fn early_screen(c: float3) -> u8[4] {                                      // BT.2020 light, 1 is white, for the screen
    fn one(v: f32) -> u8 {
        let c = clamp(v, 0.0, 1.0);
        return ((if c <= 0.0031308 { 12.92 * c } else { 1.055 * raised(c, 1.0 / 2.4) - 0.055 }) * 255.0 + 0.5) as! u8;
    }
    return [one(1.6605 * c.x - 0.5876 * c.y - 0.0728 * c.z), one(-0.1246 * c.x + 1.1329 * c.y - 0.0083 * c.z), one(-0.0182 * c.x - 0.1006 * c.y + 1.1187 * c.z), 255];
}

fn early_color(r: const Renderer&, w: const world::World&, l: const EarlyLight&, view: const core::View&, from: core::FinePos, d: float3) -> float3 {
    let up = clamp(d.y, 0.0, 1.0);
    let behind = l.horizon * raised(1.0 - up, 4.0) + l.zenith * (1.0 - raised(1.0 - up, 4.0));
    let hit, met = world::ray(w, from, view.position, d, EARLY_FAR);
    if !met { return behind; }
    var gives = [0.5 as f32; 8];
    if hit.recipe < r.look_list.len as u32 { gives = r.look_list[hit.recipe].give; }
    for &g in r.grounds { if g.number == hit.recipe { gives = g.look.give;  break; } }
    let facing = max(dot(hit.n, l.sun_to), 0.0);
    let open = 0.5 + 0.5 * hit.n.y;
    var back = NONE;
    for v, i in gives { back[i] = v * (l.sun[i] * facing + l.sky[i] * open + l.ground[i] * (1.0 - open)); }
    let clear = exp(-hit.t / 25000.0) as f32;
    return color_of(back) * clear + l.horizon * (1.0 - clear);
}

// Some milliseconds of work on the picture. True: there is one, and `early_show` can show it
fn early_work(r: Renderer&, e: Early&, w: const world::World&, view: const core::View&, tick: i64, milliseconds: f64) -> bool {
    let wide, high = gfx::surface_size();
    early_open(e);
    early_shape(e, wide as i32, high as i32);
    if e.size[0] == 0 { return false; }
    let began = clock();
    let turned = dot(view.forward - e.view.forward, view.forward - e.view.forward) > 1.0e-7 || view.anchor != e.view.anchor || dot(view.position - e.view.position, view.position - e.view.position) > 1.0e-5;
    if turned && (e.step < 4 || e.next == 0) { e.step = 4;  e.next = 0; }      // a coarse picture that was begun is finished first, or nobody who walks would ever see one
    if e.step == 4 && e.next == 0 { e.view = view; }
    let light = early_light(r, tick);
    let axes = axes_of(e.view, e.size[0], e.size[1]);
    if !e.whole && e.next == 0 {                                           // the first moment: the colours of the sky from above to below, no ray needed
        for y in 0..e.size[1] { let c = early_screen((light.zenith * (1.0 - y as f32 / e.size[1]) + light.horizon * (y as f32 / e.size[1])) * light.times); for x in 0..e.size[0] { for v, k in c { e.pixels[(y as i64 * e.size[0] + x) * 4 + k] = v; } } }
        e.changed = true;
    }
    let from = core::cell_of(e.view.position, e.view.anchor);
    while e.step > 0 {
        let across = (e.size[0] / e.step) as i64;
        let all = across * (e.size[1] / e.step);
        while e.next < all {
            let x = (e.next % across) as i32 * e.step;
            let y = (e.next / across) as i32 * e.step;
            e.next += 1;
            let sx = (x + e.step * 0.5) / e.size[0] * 2.0 - 1.0;
            let sy = (y + e.step * 0.5) / e.size[1] * 2.0 - 1.0;
            let c = early_screen(early_color(r, w, light, e.view, from, normalize(axes.ahead + axes.right * sx + axes.down * sy)) * light.times);
            e.rays += 1;
            for i in 0..e.step { for j in 0..e.step {
                let at = ((y + i) as i64 * e.size[0] + x + j) * 4;
                for v, k in c { if e.step == 4 { e.drawn[at + k] = v; } else { e.pixels[at + k] = v; } }
            } }
            if e.step < 4 { e.changed = true; }
            if e.next & 3 == 0 && (clock() - began) * 1000.0 >= milliseconds { return e.whole; }
        }
        if e.step == 4 {
            e.pixels = e.drawn;
            e.changed = true;
            e.whole = true;
        }
        e.step /= 2;  e.next = 0;
    }
    return e.whole;
}
fn early_show(e: Early&, dark: f32 = 0.0) {                                                 // always a picture: the land, or the sky before it; only black as long as even its own shader is not made
    gfx::screen_begin();
    let done, worked = gfx::is_ready(e.pipeline);
    if !done || !worked || e.size[0] == 0 { return; }
    if e.changed { gfx::write_texture(e.texture, e.pixels[..e.size[0] as i64 * e.size[1] * 4]); e.changed = false; }
    let push = [dark];                                                    // down to this part of the height it is darker, behind the line of text
    gfx::put(40, e.texture);
    gfx::draw(e.pipeline, bytes_of(push), 3);
    if e.whole { e.shows += 1; }
}
// The real picture may take over: the land was on the screen, so that the player looks at it while a slow driver makes its first real one
fn early_seen(e: const Early&) -> bool { let done, worked = gfx::is_ready(e.pipeline); return e.shows > 2 || done && !worked; }
fn early_again(e: Early&) { e.whole = false; e.shows = 0; e.step = 4; e.next = 0; e.rays = 0; }         // another world

// How many of the shaders that the first real picture needs are made, and how many there are
fn made(r: const Renderer&) -> i64, i64 {
    var ready: i64 = 0;
    var all: i64 = 0;
    for &p in r.passes { if comes_later(p.name) { continue; }  all += 1;  let done, worked = gfx::is_ready(p.pipeline);  if done { ready += 1; } }
    let g = &world::pages;
    let others = [g.plan, g.come, g.touch, g.near, g.sweep[0], g.sweep[1], g.sweep[2], g.blocks, g.bake, g.ask];
    for p in others { if p.generation != 0 { let done, worked = gfx::is_ready(p);  if done { ready += 1; } } }
    let looks, rounds = world::looked_share();                 // and the first look at the land near the eye
    return ready + looks, all + others.len + rounds;
}
