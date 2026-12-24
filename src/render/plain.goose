// src/render/plain.goose (WS6): the plain picture. One ray for each pixel, and one short formula for what it finds: its colour, the sun, the sky, haze
// (shaders/render/plain.comp). It takes 4 small shaders instead of 22, no memory of the pictures before, and the size of the picture follows what the
// graphics chip can do. `plain` in mods/agon.base/light/weak.json switches it on, before the game starts.
import vec;
import std;
import math;
import core;
import gfx;
import logic;
import matter;
import world;
import .early;
import .land;
import .light;
import .looks;
import .people;
import .sky;
import .spectral;
import .weak;
namespace render;

let PLAIN_SIDES: i32[] = [432, 540, 640, 720, 900, 1080];       // pixels along the short side
let PLAIN_COUNTS: i64 = 40;                                     // so many pictures are looked at before the size changes, or fewer slow ones: 0.5 s of the chip's work
struct Plain {
    on: bool = false,
    other: bool = false,                                       // from the next picture on it has another size
    side: i64 = 3,                                             // which of PLAIN_SIDES
    skip: i64 = 8, sum: f32 = 0.0, count: i64 = 0,             // so many pictures are not counted, those of the size before; the others
    down: i64 = -1, calm: i64 = 0,                             // this size was too much before; so many rounds of pictures ago
}
// So many milliseconds of the chip may a picture of this size take. Up to 540 a sharper picture is worth more than a quicker one
fn plain_most(side: i64) -> f32 { return if PLAIN_SIDES[side] > 540 { 18.0 } else { 40.0 }; }
// Its time in another size, if it is `ms` in this one: so many rays more or fewer
fn plain_time(ms: f32, side: i64, other: i64) -> f32 { let k = PLAIN_SIDES[other] as f32 / PLAIN_SIDES[side];  return ms * k * k; }

// `ms`: what the chip needed for a picture. True: the pictures get another size from now on
fn plain_fit(p: Plain&, ms: f32) -> bool {
    if ms <= 0.0 { return false; }
    if p.skip > 0 { p.skip -= 1;  return false; }
    p.sum += ms;  p.count += 1;
    if p.count < PLAIN_COUNTS && (p.count < 6 || p.sum < 500.0) { return false; }
    let mean = p.sum / p.count;
    p.sum = 0.0;  p.count = 0;  p.calm += 1;
    let was = p.side;
    if mean > plain_most(p.side) {                              // at once to the size that fits
        p.down = p.side;  p.calm = 0;
        while p.side > 0 { p.side -= 1;  if plain_time(mean, was, p.side) <= plain_most(p.side) { break; } }
    }
    else if p.side < PLAIN_SIDES.len - 1 && plain_time(mean, was, was + 1) < 0.8 * plain_most(was + 1) && (p.down != was + 1 || p.calm > 30) { p.side += 1; }          // (what was too much is tried again only after a long while)
    if p.side == was { return false; }
    p.skip = 5;
    return true;
}
struct PlainLight { sun: f32[4], sky: f32[4], ground: f32[4], zenith: f32[4], horizon: f32[4] }

// `ms`: what the chip needed for a picture. True: the pictures get another size from now on
fn plain_fit(p: Plain&, ms: f32) -> bool {
    if ms <= 0.0 { return false; }
    if p.skip > 0 { p.skip -= 1;  return false; }
    p.sum += ms;  p.count += 1;
    if p.count < PLAIN_COUNTS { return false; }
    let mean = p.sum / p.count;
    p.sum = 0.0;  p.count = 0;  p.calm += 1;
    let was = p.side;
    if mean > PLAIN_SLOW { if p.side > 0 { p.down = p.side;  p.calm = 0;  p.side -= 1; } }
    else if p.side < PLAIN_SIDES.len - 1 {
        let more = PLAIN_SIDES[p.side + 1] as f32 / PLAIN_SIDES[p.side];
        if mean * more * more < 0.8 * PLAIN_SLOW && (p.down != p.side + 1 || p.calm > 30) { p.side += 1; }          // (what was too much is tried again only after a long while)
    }
    if p.side == was { return false; }
    p.skip = 8;
    return true;
}

fn plain_create(r: Renderer&) {
    add_ray(r, "start", "render/start.comp PASS=0");
    add_ray(r, "closer", "render/start.comp PASS=1");
    add_ray(r, "plain", "render/plain.comp");
    add_own(r, "final", gfx::graphics("render/final.vert", "render/early.frag", 4));
}
fn plain_things(r: Renderer&) {
    r.facts = thing(r, 16 * 15 + 32 * 5 + 64);
    r.looks = thing(r, 80 + 16 * (MOST_LOOKS + 1) as u64);
    r.bodies = thing(r, 16 + 32 * 32 + 32 * 256);
}
fn plain_side(r: const Renderer&) -> i32 { let side = PLAIN_SIDES[r.plain.side];  return if r.care.level > 0 { min(side, max(r.low.short_side, 16)) } else { side }; }
fn plain_images(r: Renderer&) {
    let w = r.outer[0] as u32;
    let h = r.outer[1] as u32;
    r.picture[0] = gfx::texture(gfx::TextureInfo { width: w, height: h, format: gfx::Format.Rgba8 });
    r.closer = gfx::texture(gfx::TextureInfo { width: (w + 1) / 2, height: (h + 1) / 2, format: gfx::Format.Rg16f });
    r.start = gfx::texture(gfx::TextureInfo { width: (w + 7) / 8, height: (h + 7) / 8, format: gfx::Format.R32f });
    if r.picture[0].generation == 0 || r.closer.generation == 0 || r.start.generation == 0 { r.short = true; }
    r.began = r.frame;
}
fn plain_show(r: Renderer&) {
    let nothing: f32[1] = [0.0];
    gfx::screen_begin();
    gfx::put(40, r.picture[0]);
    gfx::draw(begin_pass(r, "final"), bytes_of(nothing), 3);
}

// The colour of everything, by the numbers that light has for it
fn plain_look(k: const Look&) -> f32[4] {
    let white = color_of(DAYLIGHT);
    var seen = NONE;
    if k.clear > 0.5 {                                          // what a metre of it takes of red, green and blue
        for v, i in k.more { seen[i] = DAYLIGHT[i] * (exp(-v) as f32); }
        let c = color_of(seen);
        return [plain_takes(c.x, white.x), plain_takes(c.y, white.y), plain_takes(c.z, white.z), 1.0];
    }
    for v, i in k.give { seen[i] = DAYLIGHT[i] * v; }
    let c = color_of(seen);
    return [max(c.x / white.x, 0.0), max(c.y / white.y, 0.0), max(c.z / white.z, 0.0), if max(k.glow) > 0.0 { 2.0 } else { 0.0 }];
}
fn plain_takes(left: f32, of: f32) -> f32 { return -log(clamp(left / of, 1.0e-4, 1.0)) as f32; }

fn plain_frame(r: Renderer&, m: const matter::Matter&, view: const core::View&, dt: f32) -> Stats {
    let wide, high = gfx::surface_size();
    if wide as i32 != r.window[0] || high as i32 != r.window[1] || r.plain.other { r.plain.other = false;  resize(r, wide as i32, high as i32); }
    r.seconds += dt;
    let light = early_light(r, m.now);
    let axes = axes_of(view, r.outer[0], r.outer[1]);
    let none: f32[4] = [0.0; 4];
    var facts: FrameFacts[1] = [FrameFacts {
        eye: four(view.position, 2.0 * tan(view.fov_y_rad / 2.0) / r.outer[1]), right: four(axes.right, fract(r.seconds / 3600.0) as f32 * 3600.0), down: four(axes.down, 1.0), ahead: four(axes.ahead, 1.0),
        old_eye: four(view.position, dt), old_right: four(axes.right, 0.5 / dot(axes.right, axes.right)), old_down: four(axes.down, 0.5 / dot(axes.down, axes.down)), old_ahead: four(axes.ahead, 1.0),
        jitter: none, size: [r.outer[0], r.outer[1], r.outer[0], r.outer[1]],
        anchor: [view.anchor.x as! i32, view.anchor.y as! i32, view.anchor.z as! i32, if by_processor() { 1 } else { 0 }],
        count: [r.frame as! u32, 0, 0, (MOST_LOOKS + 1) as! u32],
        sun: four(light.sun_to, radians(r.sky.sun_size) / 2.0), sunlight: NONE, sun_above: NONE, air: NONE, haze: NONE, ozone: NONE,
        air_facts: none, haze_wide: none, sun_across: none, sun_along: none, keeps: none, work: [0; 4],
    }];
    hand_over(r);                                               // what the world and the matter have asked for
    gfx::write_buffer(r.facts, 0, bytes_of(facts));
    if r.shows_stand_in { let bodies = [r.stand_in];  gfx::write_buffer(r.bodies, 0, bytes_of(bodies)); } else { let people = [r.people];  gfx::write_buffer(r.bodies, 0, bytes_of(people)); }
    take_recipes(r, m);
    if r.looks_changed {
        var all: f32[4][>..] = [];
        let grey: f32[4] = [0.5, 0.5, 0.5, 0.0];                // of a recipe nobody told about
        for &k in r.look_list { all.push(plain_look(k)); }
        for i in r.look_list.len..MOST_LOOKS + 1 { all.push(grey); }
        for &g in r.grounds { all[g.number as i64] = plain_look(g.look); }
        gfx::write_buffer(r.looks, 80, bytes_of(all));
        r.looks_changed = false;
    }
    let now = [PlainLight { four(color_of(light.sun) * light.times, 0.0), four(color_of(light.sky) * light.times, 0.0), four(color_of(light.ground) * light.times, 0.0), four(light.zenith * light.times, 0.0), four(light.horizon * light.times, 0.0) }];
    gfx::write_buffer(r.looks, 0, bytes_of(now));
    gfx::put(32, r.facts);
    gfx::put(33, r.looks);
    gfx::put(34, r.bodies);
    let empty = gfx::Handle { .. };
    let w8 = (r.outer[0] as u32 + 7) / 8;
    let h8 = (r.outer[1] as u32 + 7) / 8;
    put_images([empty, empty, empty, empty, empty, empty, empty, r.start]);
    run_pass(r, "start", (w8 + 7) / 8, (h8 + 7) / 8);
    put_images([empty, empty, empty, empty, empty, empty, r.start, r.closer]);
    run_pass(r, "closer", (w8 + 1) / 2, (h8 + 1) / 2);
    put_images([r.picture[0], empty, empty, empty, empty, empty, empty, r.closer]);
    run_pass(r, "plain", w8, h8);
    plain_show(r);
    r.last_view = view;
    r.frame += 1;
    let took = own_time(r);
    if plain_fit(r.plain, r.care.took) { r.plain.other = true; }         // (not now: this picture is still on its way)
    return Stats { gpu_ms: took, scale: 1.0, samples: 1.0 };
}
