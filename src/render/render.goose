// src/render/render.goose (WS6): the picture. Light is followed from the eye through the world on the graphics chip, by eight
// wavelengths, and gathered over the last frames. Contract: docs/ARCHITECTURE.md §10.4; what each pass does: §7.1 and
// docs/plans/ws6-spectral-core-and-first-light.md.
import vec;
import std;
import math;
import binary;
import core;
import data;
import gfx;
import logic;
import matter;
import world;
import .spectral;
import .optics;
import .sky;
import .looks;
import .land;
import .people;
import .display;
import .early;
import .light;
import .weak;
import .plain;
import .stand_in;
namespace render;

struct Stats { gpu_ms: f32 = 0.0, scale: f32 = 1.0, samples: f32 = 0.0 }      // samples: rays of the eye for each pixel of the picture, in one frame

// What is true for a whole frame, as shaders/render/common.glsl has it
struct FrameFacts {
    eye: f32[4], right: f32[4], down: f32[4], ahead: f32[4],
    old_eye: f32[4], old_right: f32[4], old_down: f32[4], old_ahead: f32[4],
    jitter: f32[4], size: i32[4], anchor: i32[4], count: u32[4],
    sun: f32[4], sunlight: Bands, sun_above: Bands, air: Bands, haze: Bands, ozone: Bands,
    air_facts: f32[4], haze_wide: f32[4], sun_across: f32[4], sun_along: f32[4],
    keeps: f32[4], work: u32[4],
}

struct Pass { name: u8[..24] = "", shader: u8[..48] = "", after: u8[..24] = "", pipeline: gfx::Handle = gfx::Handle { .. }, groups: bool = false, off: bool = false, ms: f32 = 0.0 }     // groups: a mod's own, over the whole picture; off: not made yet, the picture goes without it
// What a picture can do without for a while: what glass and water mirror, light that goes on from wall to wall more than once, light that water bundles. More than half of the renderer's shaders by
// the time they take. If `lean` is set before `create`, they are made one after the other when all the others are there (make_more); a test has all from its first picture on
let LATER = ["mirror", "learn 0", "learn 1", "caustics 0", "caustics 1", "caustics 2"];
fn comes_later(name: const u8[:]) -> bool { for x in LATER { if x == name { return true; } }  return false; }

root struct Renderer {
    frame: i64 = 0,
    // the data kind `light`
    sky: Sky = Sky { .. }, sun: Sun = Sun { .. }, sight: Sight = Sight { .. }, look: ScreenLook = ScreenLook { .. }, quality: Quality = Quality { .. },
    fixed_exposure: f32 = 0.0,                         // above 0: this, and no eye that adapts (per cd/m2)
    // sizes and images
    window: i32[2] = [0; 2], outer: i32[2] = [0; 2], inner: i32[2] = [0; 2],
    quads: gfx::Handle = gfx::Handle { .. },
    far: gfx::Handle = gfx::Handle { .. }, surface: gfx::Handle = gfx::Handle { .. }, tint: gfx::Handle = gfx::Handle { .. },
    motion: gfx::Handle = gfx::Handle { .. }, bounce: gfx::Handle = gfx::Handle { .. }, joined: gfx::Handle = gfx::Handle { .. },
    settled: gfx::Handle[2] = [gfx::Handle { .. }; 2], settled_facts: gfx::Handle[2] = [gfx::Handle { .. }; 2],
    start: gfx::Handle = gfx::Handle { .. },             // for 8 x 8 pixels: where the eye's rays begin
    sun_ends: gfx::Handle[2] = [gfx::Handle { .. }; 2],                  // for 8 x 8 and for 4 x 4 pixels: how far a ray to the sun has to look
    closer: gfx::Handle = gfx::Handle { .. },          // for 2 x 2 pixels: first where the eye's rays begin; later what one of them sees of the sun, and that again
    picture: gfx::Handle[2] = [gfx::Handle { .. }; 2], known: gfx::Handle[2] = [gfx::Handle { .. }; 2],
    gloss: gfx::Handle = gfx::Handle { .. }, sky_table: gfx::Handle = gfx::Handle { .. },
    facts: gfx::Handle = gfx::Handle { .. }, looks: gfx::Handle = gfx::Handle { .. }, bodies: gfx::Handle = gfx::Handle { .. },
    turned: gfx::Handle = gfx::Handle { .. }, orders: gfx::Handle = gfx::Handle { .. },
    memory: gfx::Handle = gfx::Handle { .. }, listed: gfx::Handle = gfx::Handle { .. },
    cells: gfx::Handle = gfx::Handle { .. }, tiles: gfx::Handle = gfx::Handle { .. },
    cube: gfx::Handle = gfx::Handle { .. }, showing: gfx::Handle = gfx::Handle { .. }, meter: gfx::Handle = gfx::Handle { .. },
    passes: Pass[..48] = [],
    // what the last frame was like
    began: i64 = 0,                                    // the frame since which pictures are gathered
    last_view: core::View = core::View { .. }, last_exposure: f32 = 0.0, last_jitter: f32[2] = [0.0; 2],
    air_made: bool = false, sky_made: bool = false,    // the tables of the sky are up to date
    follows_day: bool = true, sun_was: float3 = float3 { 0.0, 0.0, 0.0 },       // the sun goes as the world's day does; where it was when the sky was made
    seconds: f64 = 0.0,
    eye: Eye = Eye { .. },
    metered: u32[..8] = [], unseen: f32 = 0.0,         // readings of the meter that are on their way; seconds since the eye last saw one
    cube_for: f32[4] = [0.0; 4],                       // exposure and colour of white the colour cube was made for
    shows_stand_in: bool = false,                      // set before `create`: a few bodies of a test scene instead of the world
    stand_in: StandIn = StandIn { .. }, stand_in_changed: bool = true,
    look_list: Look[>..] = [], looks_changed: bool = true,      // by recipe number; a test without recipes fills it itself
    recipes: matter::MaterialRecipe[>..] = [],                 // what the looks were made of
    people: People = People { .. },                            // the bodies of the other players (people.goose)
    given: data::Row<Ground>[>..] = [],                        // light/ground.json: what light does with a ground, by its name
    grounds: Dressed[>..] = [],                                // the materials of the land, with numbers and looks of their own (land.goose)
    care: Care = Care { .. }, low: Quality = Quality { short_side: 540, extras: 0, .. }, weak: Weak = Weak { .. },          // what a weak chip gets (weak.goose)
    short: bool = false, bytes: u64 = 0,                       // there was no memory for something; what all buffers and images take
    plain: Plain = Plain { .. },                               // one ray for each pixel and no light, for a phone that shall only show the land (plain.goose)
    lean: bool = false,                                        // begin with the shaders that a first picture needs, make the others later
    early: Early = Early { .. },                               // the picture that the processor draws until all shaders are made (early.goose)
}

fn find_pass(r: const Renderer&, name: const u8[:]) -> i64 {             // by its name, or by its shader: "render/light.comp PASS=1"
    for p, i in r.passes { if p.name == name || p.shader == name { return i; } }
    return -1;
}
fn add_own(r: Renderer&, name: const u8[:], pipeline: gfx::Handle) { r.passes.push(Pass { name: name, pipeline: pipeline }); }

// A shader whose rays go into the world, or into the stand-in (shaders/render/world.glsl)
fn add_own(r: Renderer&, name: const u8[:], shader: const u8[:], push: u32 = 0) { r.passes.push(Pass { name: name, shader: shader, pipeline: gfx::compute(shader, push) }); }
fn add_ray(r: Renderer&, name: const u8[:], shader: const u8[:]) {
    var whole: u8[..64] = "";
    format(whole, shader, if r.shows_stand_in { " WORLD=0" } else { " WORLD=1" });
    let later = r.lean && comes_later(name);
    r.passes.push(Pass { name: name, shader: shader, pipeline: if later { gfx::Handle { .. } } else { gfx::compute(whole) }, off: later });
}
// Once in every frame: the next of the shaders that came later. True once, when the last one is made
fn make_more(r: Renderer&) -> bool {
    if !r.lean || quality_of(r).extras == 0 || !warm(r) { return false; }
    for &p in r.passes {
        if !p.off { continue; }
        if p.pipeline.generation == 0 {
            var whole: u8[..64] = "";
            format(whole, p.shader, if r.shows_stand_in { " WORLD=0" } else { " WORLD=1" });
            p.pipeline = gfx::compute(whole);
        }
        let done, worked = gfx::is_ready(p.pipeline);
        if !done { return false; }                             // one at a time
        if !worked { r.lean = false; return false; }           // a driver that cannot make it: the picture stays without, as it was so far
        let word, number, two = split_once(p.name, ' ');
        if !two || p.name == "learn 1" || p.name == "caustics 2" {            // the parts of one thing begin together
            for &x in r.passes { let its, other, more = split_once(x.name, ' '); if its == word { x.off = false; } }
        }
    }
    r.lean = false;
    return true;
}
fn create(r: Renderer&, pixel_w: i32, pixel_h: i32) -> bool {
    r.plain.on = r.weak.plain > 0;
    if r.plain.on { plain_create(r);  make_things(r);  resize(r, pixel_w, pixel_h);  return true; }          // none of the light's shaders is ever asked for
    add_own(r, "sky 0", "render/sky.comp PASS=0");
    add_own(r, "sky 1", "render/sky.comp PASS=1", 4);
    add_own(r, "sky 2", "render/sky.comp PASS=2");
    add_ray(r, "start", "render/start.comp PASS=0");
    add_ray(r, "closer", "render/start.comp PASS=1");
    add_ray(r, "primary", "render/primary.comp");
    add_ray(r, "bounce", "render/light.comp PASS=0");
    add_ray(r, "mirror", "render/light.comp PASS=2");
    add_ray(r, "learn 0", "render/learn.comp PASS=0");
    add_ray(r, "learn 1", "render/learn.comp PASS=1");
    add_own(r, "filter", "render/filter.comp");
    add_ray(r, "caustics 0", "render/caustics.comp PASS=0");
    add_ray(r, "caustics 1", "render/caustics.comp PASS=1");
    add_ray(r, "caustics 2", "render/caustics.comp PASS=2");
    add_ray(r, "sun 0", "render/sun.comp PASS=0");
    add_ray(r, "sun 1", "render/sun.comp PASS=1");
    add_ray(r, "sun 2", "render/sun.comp PASS=2");
    add_ray(r, "light", "render/light.comp PASS=1");
    add_own(r, "gather", "render/gather.comp");
    add_own(r, "meter", "render/tone.comp PASS=1");
    add_own(r, "tone", "render/tone.comp PASS=0");
    add_own(r, "final", gfx::graphics("render/final.vert", "render/final.frag"));
    if quality_of(r).extras == 0 { leave_out(r); }
    make_things(r);
    resize(r, pixel_w, pixel_h);
    return true;
}
// Another step of the light (weak.goose), or the driver gave up and everything on the chip is gone: all buffers and images once more, as this step needs them
fn make_again(r: Renderer&) {
    if r.passes.len == 0 { return; }
    if quality_of(r).extras == 0 { leave_out(r); }
    if r.outer[0] > 0 { destroy_images(r); }
    r.outer = [0; 2];
    if r.care.level == 2 { drop_things(r);  return; }          // the processor draws: the chip needs none of it
    make_things(r);
    r.metered.clear();                                         // those readings never come
    r.care.shown = 0;                                          // careful again
    r.looks_changed = true;  r.stand_in_changed = true;  r.air_made = false;  r.sky_made = false;  r.cube_for = [0.0; 4];
    resize(r, r.window[0], r.window[1]);
}
// What does not depend on the window. The sizes are what the light of this step needs; none comes near what a chip has to allow for one buffer (128 MB)
fn thing(r: Renderer&, bytes: u64) -> gfx::Handle { let t = gfx::buffer(bytes);  if t.generation == 0 { r.short = true; }  r.bytes += bytes;  return t; }
fn drop_things(r: Renderer&) {
    for t in [r.facts, r.looks, r.bodies, r.orders, r.memory, r.listed, r.cells, r.tiles, r.cube, r.showing, r.meter, r.sky_table, r.gloss] { if t.generation != 0 { gfx::destroy(t); } }
    r.facts = gfx::Handle { .. };  r.looks = gfx::Handle { .. };  r.bodies = gfx::Handle { .. };  r.orders = gfx::Handle { .. };  r.memory = gfx::Handle { .. };  r.listed = gfx::Handle { .. };  r.cells = gfx::Handle { .. };  r.tiles = gfx::Handle { .. };  r.cube = gfx::Handle { .. };  r.showing = gfx::Handle { .. };  r.meter = gfx::Handle { .. };  r.sky_table = gfx::Handle { .. };  r.gloss = gfx::Handle { .. };
    r.short = false;  r.bytes = 0;
}
fn make_things(r: Renderer&) {
    drop_things(r);
    if r.plain.on { plain_things(r);  return; }
    r.facts = thing(r, 16 * 15 + 32 * 5 + 64);
    r.looks = thing(r, 64 * (MOST_LOOKS + 1) as u64);
    r.bodies = thing(r, 16 + 32 * 32 + 32 * 256);
    r.orders = thing(r, 32 * (16 * 32 * 4 + 32 * 2));
    r.memory = thing(r, 16 + 32 + 131072 * 36);
    r.listed = thing(r, 16 + MOST_LEARNS as u64 * 4);
    r.cells = thing(r, 16 + CELLS as u64 * 40);
    r.tiles = thing(r, 16 + 384 * 32 + 24576 * 4);
    r.cube = gfx::texture(gfx::TextureInfo { width: 32, height: 32, depth: 32 });
    r.showing = thing(r, size_of_showing());
    r.meter = thing(r, METERED as u64 * 4);
    r.sky_table = gfx::texture(gfx::TextureInfo { width: 24, height: 48 * 4 });
    r.gloss = gfx::texture(gfx::TextureInfo { width: GLOSS_STEPS as u32, height: GLOSS_STEPS as u32 });
    var table: u16[4 * 32 * 32] = [0; 4 * 32 * 32];
    for row in 0..GLOSS_STEPS { for column in 0..GLOSS_STEPS { for v, k in gloss_entry(row, column) { table[(row * GLOSS_STEPS + column) * 4 + k] = half_of(v); } } }
    gfx::write_texture(r.gloss, bytes_of(table));
}

// The nearest number of 16 bits, for one from 0 to 60,000
fn half_of(v: f32) -> u16 {
    if v < 6.1e-5 { return round(max(v, 0.0) * 16777216.0) as u16; }
    let power = floor(log2(v));
    let steps = round(v / exp2(power) * 1024.0) as i64;              // 1,024 to 2,048
    return ((power as i64 + 14) * 1024 + steps) as u16;
}

// The parts that a picture can do without are left out from now on; make_more brings them back
fn leave_out(r: Renderer&) { for &p in r.passes { if comes_later(p.name) { p.off = true; } }  r.lean = true; }

fn images_of(r: const Renderer&) -> gfx::Handle[20] {
    return [r.quads, r.far, r.surface, r.tint, r.motion, r.bounce, r.settled[0], r.settled[1], r.settled_facts[0], r.settled_facts[1], r.joined, r.start, r.closer, r.sun_ends[0], r.sun_ends[1], r.picture[0], r.picture[1], r.known[0], r.known[1], r.turned];
}
fn destroy_images(r: Renderer&) { for t in images_of(r) { if t.generation != 0 { gfx::destroy(t); } } }

fn resize(r: Renderer&, pixel_w: i32, pixel_h: i32) {
    if pixel_w <= 0 || pixel_h <= 0 { return; }
    let q = quality_of(r);
    let chip = gfx::device_info();
    r.window = [pixel_w, pixel_h];
    // More pixels than these are not seen on a phone (docs/ARCHITECTURE.md §7.1)
    let most = if chip.side_2d > 0 { (chip.side_2d as f64) / max(pixel_w, pixel_h) } else { 1.0 };
    let part = min(1.0, min((max(if r.plain.on { plain_side(r) } else { q.short_side }, 16) as f64) / min(pixel_w, pixel_h), most));
    let w = max(16, round(pixel_w * part) as i32);
    let h = max(16, round(pixel_h * part) as i32);
    var scale = q.scale;
    var iw: i32 = 0;
    var ih: i32 = 0;
    if r.plain.on && r.outer == [w, h] { return; }
    loop {
        iw = clamp(ceil(w * scale / 2.0) as i32 * 2, 16, max(w, 16));          // even: four pixels share a ray for bounced light
        ih = clamp(ceil(h * scale / 2.0) as i32 * 2, 16, max(h, 16));
        if chip.largest_buffer == 0 || scale < 0.11 || iw as u64 * ih as u64 * 28 <= min(chip.largest_buffer, chip.largest_piece) { break; }     // `turned`, the largest of them all
        scale *= 0.9;
    }
    if r.outer == [w, h] && r.inner == [iw, ih] { return; }
    if r.outer[0] > 0 { destroy_images(r); }
    r.outer = [w, h];
    r.inner = [iw, ih];
    if r.plain.on { r.inner = r.outer;  plain_images(r);  return; }
    fn image(size: i32[2], format: gfx::Format) -> gfx::Handle { return gfx::texture(gfx::TextureInfo { width: size[0] as u32, height: size[1] as u32, format: format }); }
    r.far = image(r.inner, gfx::Format.R32f);
    r.surface = image(r.inner, gfx::Format.R32ui);
    r.tint = image(r.inner, gfx::Format.Rgba8);
    r.motion = image(r.inner, gfx::Format.Rg16f);
    let quads = [iw / 2, ih / 2];
    r.bounce = image(quads, gfx::Format.Rg11b10f);
    r.quads = image(quads, gfx::Format.R32ui);
    r.closer = image(quads, gfx::Format.Rg16f);
    r.joined = image(r.inner, gfx::Format.Rg11b10f);
    r.start = image([(iw + 7) / 8, (ih + 7) / 8], gfx::Format.R32f);
    r.sun_ends = [image([(iw + 7) / 8, (ih + 7) / 8], gfx::Format.R32f), image([(iw + 3) / 4, (ih + 3) / 4], gfx::Format.R32f)];
    for i in 0..2 {
        r.settled[i] = image(quads, gfx::Format.Rg11b10f);
        r.settled_facts[i] = image(quads, gfx::Format.R32ui);
        r.picture[i] = image(r.outer, gfx::Format.Rg11b10f);
        r.known[i] = image(r.inner, gfx::Format.R16f);
    }
    r.turned = gfx::buffer(iw as u64 * ih as u64 * 28);
    for t in images_of(r) { if t.generation == 0 { r.short = true; } }
    r.began = r.frame;
}

fn size_of_showing() -> u64 { return 4 * (12 + 12 + 8 + 8 + 12); }

// The eye sees what the meter counted a few frames ago
fn look_around(r: Renderer&, dt: f32) {
    r.unseen += dt;
    while r.metered.len > 0 {
        var bytes: u8[>..] = [];
        if !gfx::read(r.metered[0], bytes, false) { break; }
        for i in 1..r.metered.len { r.metered[i - 1] = r.metered[i]; }
        r.metered.pop();
        var counts: u32[1024] = [0; 1024];
        for i in 0..METERED { counts[i] = binary::u32le(bytes, i * 4); }
        see(r.eye, counts, r.unseen, r.sight);
        r.unseen = 0.0;
    }
}

// What the base game, the mods and the player want of the picture
// All shaders that it needs are made: `frame` waits for none of them. On the first start of a device that can take a while
fn warm(r: const Renderer&) -> bool {
    for &p in r.passes { if p.off { continue; }  let done, worked = gfx::is_ready(p.pipeline);  if !done { return false; } }
    return true;
}
fn reload(r: Renderer&, d: const data::Store&) {
    read_light(d, "sky", r.sky);
    read_light(d, "sun", r.sun);
    read_light(d, "eye", r.sight);
    read_light(d, "look", r.look);
    read_light(d, "quality", r.quality);
    read_light(d, "low", r.low);
    read_light(d, "weak", r.weak);
    if quality_of(r).extras == 0 && r.passes.len > 0 { leave_out(r); }
    data::table(d, "light/ground", r.given);                   // (here and not in `dress`: scripts/check_moddable.py looks at what `reload` reads)
    r.air_made = false;
    r.sky_made = false;
    r.cube_for = [0.0; 4];
    resize(r, r.window[0], r.window[1]);
}
fn lamp(r: Renderer&, at: float3, color: u32, lumens: f32) { }
fn use_pipeline(r: Renderer&, pass: const u8[:], pipeline: gfx::Handle) {
    let i = find_pass(r, pass);
    if i >= 0 { r.passes[i].pipeline = pipeline; }
}
fn add_pass(r: Renderer&, name: const u8[:], after: const u8[:], pipeline: gfx::Handle) {
    if find_pass(r, name) >= 0 || r.passes.len >= 48 { return; }
    r.passes.push(Pass { name: name, after: after, pipeline: pipeline, groups: true });
}

// Halton's points: they fill a square evenly, however many are taken
fn halton(i: i64, base: i64) -> f32 {
    var left = i;
    var part = 1.0;
    var sum = 0.0;
    while left > 0 { part /= base; sum += part * (left % base); left /= base; }
    return sum as f32;
}

struct Axes { ahead: float3, right: float3, down: float3 }
fn axes_of(view: const core::View&, w: i32, h: i32) -> Axes {
    let tall = tan(view.fov_y_rad / 2.0);
    let ahead = normalize(view.forward);
    let right = normalize(cross(ahead, view.up));
    let up = cross(right, ahead);
    return Axes { ahead, right * (tall * w / h), -up * tall };
}
fn four(v: float3, w: f32) -> f32[4] { return [v.x, v.y, v.z, w]; }

fn begin_pass(r: const Renderer&, name: const u8[:]) -> gfx::Handle { gfx::pass(name); return r.passes[find_pass(r, name)].pipeline; }
// One pass, then those that mods have put after it or after one another: each over the whole picture, with what this one had under the numbers 32 to 47
fn run_pass(r: Renderer&, name: const u8[:], x: u32, y: u32 = 1, z: u32 = 1) {
    let nothing: u8[] = [];
    if r.passes[find_pass(r, name)].off { return; }
    gfx::run(begin_pass(r, name), nothing, x, y, z);
    gfx::barrier();
    run_added(r, name);
    hand_over(r, find_pass(r, name));                                          // many short pieces of work: a phone's driver gives up on one that takes too long
}
fn run_added(r: const Renderer&, name: const u8[:]) {
    let nothing: u8[] = [];
    var done: i64[..48] = [find_pass(r, name)];
    var i = 0;
    while i < done.len {
        for &p, k in r.passes {
            if !p.groups || p.after != r.passes[done[i]].name { continue; }
            gfx::run(begin_pass(r, p.name), nothing, (r.outer[0] as u32 + 7) / 8, (r.outer[1] as u32 + 7) / 8);
            gfx::barrier();
            done.push(k);
        }
        i += 1;
    }
}
// What the picture took of the graphics chip's time, in the last frame it has finished. Such a frame may only have shown the last picture once more; `care.took` is that of the last real one
fn own_time(r: Renderer&) -> f32 {
    var times: gfx::PassTime[>..] = [];
    gfx::times(times);
    var sum: f32 = 0.0;
    var real = false;
    for &t in times { let i = find_pass(r, t.name);  if i >= 0 { r.passes[i].ms = t.ms;  sum += t.ms;  if t.name == "start" { real = true; } } }
    if real { r.care.took = sum; }
    return sum;
}
fn put_images(images: const gfx::Handle[:]) { for t, i in images { if t.generation != 0 { gfx::put(40 + i as u32, t); } } }

// What things are made of, as light sees it. Somebody may turn a knob of a material at any time, so every frame looks whether one is another now
fn take_recipes(r: Renderer&, m: const matter::Matter&) {
    var same = m.recipes.len == r.recipes.len;
    for i in 0..m.recipes.len { if !same { break; } same = m.recipes[i] == r.recipes[i]; }
    if same || m.recipes.len == 0 { return; }
    r.recipes.clear();
    r.look_list.clear();
    for &one in m.recipes { if r.recipes.len < MOST_LOOKS { r.recipes.push(one); r.look_list.push(look_of(one)); } }
    r.looks_changed = true;
}
fn show(r: Renderer&, which: i64) {
    if r.plain.on { plain_show(r);  return; }
    let nothing: u8[] = [];
    gfx::screen_begin();
    put_images([r.picture[which], r.cube]);
    gfx::draw(begin_pass(r, "final"), nothing, 3);
}
// The last picture once more, without calculating anything. false: there is none for this window
fn again(r: Renderer&) -> bool {
    let wide, high = gfx::surface_size();
    if r.frame == r.began || wide as i32 != r.window[0] || high as i32 != r.window[1] { return false; }
    show(r, (r.frame - 1) & 1);
    return true;
}
// A driver without a graphics chip makes the machine code of a shader when it is first used, and everything stands still that long
fn by_processor() -> bool { let chip = gfx::device_info().name; return chip.len >= 8 && chip[..8] == "llvmpipe"; }

fn frame(r: Renderer&, w: const world::World&, m: const matter::Matter&, c: const logic::Circuit&, view: const core::View&, dt: f32) -> Stats {
    if r.plain.on { return plain_frame(r, m, view, dt); }
    let wide, high = gfx::surface_size();
    if wide as i32 != r.window[0] || high as i32 != r.window[1] { resize(r, wide as i32, high as i32); }     // the window has another shape now
    r.seconds += dt;
    // In a world the sun follows the day, as the sensors of light do; pictures of a test have it where they want it
    let day = sun_of_day(DAY_LENGTH, DAY_START, m.now);
    let sun_to = if r.follows_day { normalize(float3 { day[0] as f32, day[1] as f32, day[2] as f32 }) } else { sun_way(r.sun) };
    if dot(sun_to - r.sun_was, sun_to - r.sun_was) > 1.0e-8 { r.sky_made = false; r.sun_was = sun_to; }           // it has moved by more than 0.006 degrees: another sky
    let light = sunlight(r.sky, r.sun, sun_to.y);
    look_around(r, dt);
    // Exposure: what light is multiplied by; in the shaders 1 is 1,000 candela per square metre
    let exposed = (if r.fixed_exposure > 0.0 { r.fixed_exposure } else { exposure(r.eye) * exp2(r.sight.exposure) }) * 1000.0;
    let n = r.frame % 32 + 1;
    let jitter = [halton(n, 2) - 0.5, halton(n, 3) - 0.5];
    if r.frame == r.began { r.last_view = view; r.last_exposure = exposed; r.last_jitter = jitter; }
    let now = axes_of(view, r.outer[0], r.outer[1]);
    let old = axes_of(r.last_view, r.outer[0], r.outer[1]);
    let moved = core::metres(r.last_view.anchor, view.anchor);
    let air = air_of(r.sky);
    let wide_air = color_of(air.air + air.haze);
    let q = quality_of(r);
    let learns = clamp(q.learns, 1, MOST_LEARNS) as u32;
    let searches = clamp(q.searches, 1, 24576) as u32;
    let paths = max(q.paths, 0) as u32;
    let across = normalize(cross(if abs(sun_to.y) < 0.9 { float3 { 0.0, 1.0, 0.0 } } else { float3 { 1.0, 0.0, 0.0 } }, sun_to));
    let software = by_processor();
    var facts: FrameFacts[1] = [FrameFacts {
        eye: four(view.position, 2.0 * tan(view.fov_y_rad / 2.0) / r.inner[1]), right: four(now.right, fract(r.seconds / 3600.0) as f32 * 3600.0),
        down: four(now.down, exposed), ahead: four(now.ahead, r.last_exposure),
        old_eye: four(r.last_view.position + moved, dt), old_right: four(old.right, 0.5 / dot(old.right, old.right)), old_down: four(old.down, 0.5 / dot(old.down, old.down)), old_ahead: four(old.ahead, max(q.waves_frames, 0.25)),
        jitter: [jitter[0], jitter[1], r.last_jitter[0], r.last_jitter[1]], size: [r.inner[0], r.inner[1], r.outer[0], r.outer[1]],
        anchor: [view.anchor.x as! i32, view.anchor.y as! i32, view.anchor.z as! i32, if software { 1 } else { 0 }],
        count: [r.frame as! u32, (r.frame - r.began) as! u32, (r.frame * 2654435769) as! u32, (MOST_LOOKS + 1) as! u32],
        sun: four(sun_to, radians(r.sky.sun_size) / 2.0), sunlight: light, sun_above: sun_above(r.sun), air: air.air, haze: air.haze, ozone: air.ozone,
        air_facts: [r.sky.haze_forward, r.sky.haze_keeps, r.sky.ground, 1.0 - r.sky.haze_forward * r.sky.haze_keeps],
        haze_wide: [wide_air.x / 1000.0, wide_air.y / 1000.0, wide_air.z / 1000.0, r.sky.haze_height / 1000.0],
        sun_across: four(across, 0.0), sun_along: four(cross(sun_to, across), 0.0),
        keeps: [q.still_frames, q.moving_frames, q.bounce_frames, q.caustic_frames], work: [learns, searches, paths, max(q.caustic_moving_frames, 1.0) as! u32],
    }];
    hand_over(r);                                                              // what the world and the matter have asked for
    gfx::write_buffer(r.facts, 0, bytes_of(facts));
    if !r.shows_stand_in { let all = [r.people]; gfx::write_buffer(r.bodies, 0, bytes_of(all)); }
    else if r.stand_in_changed { let all = [r.stand_in]; gfx::write_buffer(r.bodies, 0, bytes_of(all)); r.stand_in_changed = false; }
    take_recipes(r, m);
    if r.looks_changed {
        var packed: u16[>..] = [];
        for k in r.look_list { let p = packed_look(k); packed.append(p); }
        let grey = look_matt(float3 { 0.5, 0.5, 0.5 });                                                         // of a recipe nobody told about
        let unknown = packed_look(grey);
        for i in r.look_list.len..MOST_LOOKS + 1 { packed.append(unknown); }
        for g in r.grounds { let p = packed_look(g.look); for v, i in p { packed[g.number as i64 * p.len + i] = v; } }
        gfx::write_buffer(r.looks, 0, bytes_of(packed));
        r.looks_changed = false;
    }
    gfx::put(32, r.facts);
    gfx::put(33, r.looks);
    gfx::put(34, r.bodies);
    gfx::put(35, r.memory);
    gfx::put(36, r.turned);
    gfx::put(37, r.cells);
    gfx::put(38, r.tiles);
    gfx::put(39, r.orders);

    let none = gfx::Handle { .. };
    let nothing: u8[] = [];
    let iw8 = (r.inner[0] as u32 + 7) / 8;
    let ih8 = (r.inner[1] as u32 + 7) / 8;
    if !r.air_made {                                                          // the air changed: how light goes about in it
        run_pass(r, "sky 0", 8, 4);
        let pass = begin_pass(r, "sky 1");
        for order in 0..6 { let push = [order as u32]; gfx::run(pass, bytes_of(push), 8, 4); gfx::barrier(); }
        run_added(r, "sky 1");
        r.air_made = true;
        r.sky_made = false;
    }
    if !r.sky_made {                                                          // the sun moved, or that: the sky as it looks from here
        gfx::put(40, r.sky_table);
        run_pass(r, "sky 2", 6, 12);
        r.sky_made = true;
    }
    put_images([none, none, none, none, none, none, none, r.start]);
    run_pass(r, "start", (iw8 + 7) / 8, (ih8 + 7) / 8);
    put_images([none, none, none, none, none, none, r.start, r.closer]);
    run_pass(r, "closer", (iw8 + 1) / 2, (ih8 + 1) / 2);
    put_images([r.far, r.surface, r.tint, r.motion, none, none, r.gloss, r.closer]);
    run_pass(r, "primary", iw8, ih8);
    let new = r.frame & 1;
    let qw8 = (iw8 + 1) / 2;
    let qh8 = (ih8 + 1) / 2;
    put_images([r.far, r.surface, r.tint, r.quads, none, r.bounce, r.gloss, r.sky_table]);
    run_pass(r, "bounce", (qw8 + 3) / 4 * 4, (qh8 + 3) / 4 * 4);               // (squares of 32 x 32 quads: see light.comp)
    put_images([r.far, r.surface, r.tint, none, r.bounce, none, r.gloss, r.sky_table]);
    run_pass(r, "mirror", iw8, ih8);
    let zero: u32[4] = [0; 4];
    gfx::write_buffer(r.listed, 0, bytes_of(zero));
    gfx::put(39, r.listed);
    run_pass(r, "learn 0", 131072 / 64);
    run_pass(r, "learn 1", (learns + 63) / 64);
    put_images([r.quads, r.motion, r.tint, r.bounce, r.settled[1 - new], r.settled_facts[1 - new], r.settled[new], r.settled_facts[new]]);
    run_pass(r, "filter", qw8, qh8);
    gfx::write_buffer(r.tiles, 0, bytes_of(zero));
    put_images([none, none, none, none, none, none, r.gloss]);
    run_pass(r, "caustics 0", 384 / 64);
    run_pass(r, "caustics 1", (searches + paths + 63) / 64);
    run_pass(r, "caustics 2", CELLS / 64);
    put_images([r.far, none, none, none, none, none, none, r.sun_ends[0]]);
    run_pass(r, "sun 0", (iw8 + 7) / 8, (ih8 + 7) / 8);
    put_images([r.far, none, none, none, none, none, r.sun_ends[0], r.sun_ends[1]]);
    run_pass(r, "sun 1", (iw8 + 3) / 4, (ih8 + 3) / 4);
    gfx::put(39, r.quads);
    put_images([r.far, r.surface, r.tint, none, none, none, r.sun_ends[1], r.closer]);
    run_pass(r, "sun 2", qw8, qh8);
    gfx::put(38, r.closer);
    put_images([r.far, r.surface, r.tint, r.settled[new], r.bounce, r.joined, r.gloss, r.sky_table]);
    run_pass(r, "light", iw8, ih8);
    put_images([r.far, r.joined, r.motion, r.picture[1 - new], r.known[1 - new], r.picture[new], r.known[new]]);
    run_pass(r, "gather", (r.outer[0] as u32 + 15) / 16, (r.outer[1] as u32 + 15) / 16);
    if r.fixed_exposure <= 0.0 && r.metered.len < 8 {
        let nobody: u32[1024] = [0; 1024];
        gfx::write_buffer(r.meter, 0, bytes_of(nobody));
        gfx::put(39, r.meter);
        put_images([r.far, r.surface, r.tint, r.joined]);
        run_pass(r, "meter", (iw8 + 3) / 4, (ih8 + 3) / 4);
        r.metered.push(gfx::read_later(r.meter, 0, METERED as u64 * 4));
    }
    let taken = if r.fixed_exposure > 0.0 { float3 { 1.0, 1.0, 1.0 } } else { eye_white(r.eye) };
    let made = r.cube_for;
    if abs(made[0] / exposed - 1.0) + abs(made[1] - taken.x) + abs(made[2] - taken.y) + abs(made[3] - taken.z) > 0.002 {      // the eye is in another state
        let all = [showing(taken, white_for(exposed / 1000.0), r.look)];
        gfx::write_buffer(r.showing, 0, bytes_of(all));
        gfx::put(39, r.showing);
        put_images([r.cube]);
        run_pass(r, "tone", 4, 4, 32);
        r.cube_for = [exposed, taken.x, taken.y, taken.z];
    }
    show(r, new);

    r.last_view = view;
    r.last_exposure = exposed;
    r.last_jitter = jitter;
    r.frame += 1;
    let scale = r.inner[1] as f32 / r.outer[1];
    return Stats { gpu_ms: own_time(r), scale: scale, samples: scale * scale };
}
