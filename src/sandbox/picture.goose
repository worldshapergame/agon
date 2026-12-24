// src/sandbox/picture.goose (sandbox): the camera, the few things that are drawn, and the ray under a finger. Its shaders: shaders/sandbox/grain, field, and the letters of gfx.check.
import std;
import vec;
import host;
import gfx;
import gfx.check;
import matter;
namespace sandbox;

let AT_LOOKS: u32 = 32;   let AT_RECORD: u32 = 33;   let AT_PICKED: u32 = 34;   let AT_GRID: u32 = 35;   let AT_FIELD: u32 = 36;     // AT_PICTURE of shaders/common/bindings.glsl: this program has no renderer
let LIVE: i32 = 0;   let ASLEEP: i32 = 1;   let RECORDED: i32 = 2;   let BOX: i32 = 3;  // shaders/sandbox/places.glsl
let NODES: u32[3] = [28, 44, 24];                                                       // shaders/sandbox/field.glsl

struct Eye { yaw: f64 = 0.62, pitch: f64 = 0.70, far: f64 = 57.0, at: f64[3] = [12.0, 3.0, 9.0], middle: f64 = 0.0 }     // at: what it looks at, in cells of the tray; middle: where that stands on the screen, -1 to 1 down
struct Sight { eye: f64[3] = [0.0; 3], ahead: f64[3] = [0.0; 3], right: f64[3] = [0.0; 3], up: f64[3] = [0.0; 3], wide: f64 = 0.3, high: f64 = 0.6, middle: f64 = 0.0, far: f64 = 57.0 }
struct Ray { from: f64[3] = [0.0; 3], along: f64[3] = [0.0; 3] }                         // in cells of the tray

fn dot3(a: f64[3], b: f64[3]) -> f64 { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; }
fn on(r: Ray, t: f64) -> f64[3] { return [r.from[0] + r.along[0] * t, r.from[1] + r.along[1] * t, r.from[2] + r.along[2] * t]; }
fn sight(e: const Eye&) -> Sight {
    let all = host::screen();
    var s = Sight { .. };
    let cp = cos(e.pitch);  let sp = sin(e.pitch);  let cy = cos(e.yaw);  let sy = sin(e.yaw);
    s.ahead = [-cp * sy, -sp, -cp * cy];
    s.right = [cy, 0.0, -sy];
    s.up = [-sp * sy, cp, -sp * cy];
    for a in 0..3 { s.eye[a] = e.at[a] - s.ahead[a] * e.far; }
    let w: f64 = max(all.w, 1.0);  let h: f64 = max(all.h, 1.0);
    let small = min(w, h);
    s.wide = 0.3 * w / small;  s.high = 0.3 * h / small;  s.middle = e.middle;  s.far = e.far;
    return s;
}
fn ray_at(s: const Sight&, x: f32, y: f32) -> Ray {
    let all = host::screen();
    let a: f64 = (x / all.w * 2.0 - 1.0) * s.wide;  let b: f64 = (y / all.h * 2.0 - 1.0 - s.middle) * s.high;
    var r = Ray { from: s.eye };
    var long: f64 = 0.0;
    for i in 0..3 { r.along[i] = s.ahead[i] + s.right[i] * a - s.up[i] * b;  long += r.along[i] * r.along[i]; }
    for i in 0..3 { r.along[i] = r.along[i] / sqrt(long); }
    return r;
}

struct Grain {                                 // the push constants of grain.vert
    view: f32[16] = [0.0; 16], eye: f32[4] = [0.0; 4], a: f32[4] = [0.0; 4], b: f32[4] = [0.0; 4], kind: i32 = 0, colour: u32 = 0, first: i32 = 0, soft: i32 = 0,
}
fn grain_of(s: const Sight&, base: f64[3] = [0.0; 3]) -> Grain {      // base: where the corner of the tray lies in the numbers of the particles
    var g = Grain { .. };
    let e = s.eye;
    for a in 0..3 { g.eye[a] = e[a] as f32;  g.b[a] = base[a] as f32; }
    let near: f64 = max(2.0, s.far - 60.0);  let far: f64 = s.far + 420.0;       // the depth has 16 bits: as close around the tray as possible
    let k = far / (far - near);
    for a in 0..3 {
        g.view[a * 4] = (s.right[a] / s.wide) as f32;
        g.view[a * 4 + 1] = (-s.up[a] / s.high + s.middle * s.ahead[a]) as f32;
        g.view[a * 4 + 2] = (s.ahead[a] * k) as f32;
        g.view[a * 4 + 3] = s.ahead[a] as f32;
    }
    let d = dot3(s.ahead, e);
    g.view[12] = (-dot3(s.right, e) / s.wide) as f32;
    g.view[13] = (dot3(s.up, e) / s.high - s.middle * d) as f32;
    g.view[14] = (-d * k - near * k) as f32;
    g.view[15] = -d as f32;
    return g;
}

struct Fullness { base: f32[4] = [0.0; 4], far: i32[4] = [0; 4] }                      // the push constants of field.comp
root struct Picture {
    grain: gfx::Handle = gfx::Handle { .. }, soft: gfx::Handle = gfx::Handle { .. }, fill: gfx::Handle[4] = [gfx::Handle { .. }; 4], grid: gfx::Handle = gfx::Handle { .. }, field: gfx::Handle = gfx::Handle { .. },
    letters: gfx::CheckLetters = gfx::CheckLetters { .. }, looks: gfx::Handle = gfx::Handle { .. }, marks: gfx::CheckMark[>..] = [],
}
fn picture_open(p: Picture&) {
    p.grain = gfx::graphics_deep("sandbox/grain.vert", "sandbox/grain.frag", 128);
    p.soft = gfx::graphics_soft("sandbox/grain.vert", "sandbox/grain.frag", 128);
    p.fill[0] = gfx::compute("sandbox/field.comp STAGE=0", 32);  p.fill[1] = gfx::compute("sandbox/field.comp STAGE=1", 32);
    p.fill[2] = gfx::compute("sandbox/field.comp STAGE=2", 32);  p.fill[3] = gfx::compute("sandbox/field.comp STAGE=3", 32);
    p.grid = gfx::buffer(NODES[0] as u64 * NODES[1] * NODES[2] * 12);
    p.field = gfx::texture(gfx::TextureInfo { width: NODES[0], height: NODES[1], depth: NODES[2], format: gfx::Format.Rgba8 });
    gfx::check_letters_open(p.letters);
    p.looks = gfx::buffer(4096 * 16);
}
fn colour_of(c: u8[4]) -> u32 { return c[0] | (c[1] as u32) << 8 | (c[2] as u32) << 16 | 0xff000000; }
fn mixed(c: u32, to: u32, much: f64) -> u32 {
    var out: u32 = 0xff000000;
    for i: u32 in 0..3 { let a = (c >> (i * 8) & 255) as f64;  let b = (to >> (i * 8) & 255) as f64;  out |= ((a + (b - a) * much) as! u32) << (i * 8); }
    return out;
}
fn picture_dress(p: Picture&, m: const matter::Matter&) {              // how each material looks: its colour from mods/agon.base/matter
    var rows: u32[>..] = [];
    for &r in m.recipes {
        let gas = matter::has_tag(r, "gas");  var liquid = matter::has_tag(r, "liquid");
        var c = colour_of(r.color);  var cold = c;
        if r.name == "Water" { c = 0xffc9803a;  cold = 0xfff0dcc8; }                        // alpha, blue, green, red. Frozen water is ice
        if r.name == "Lava" { c = 0xff2c323e;  cold = 0xff30343c; }                         // it shines by its heat; cold it is rock
        if r.name == "Rubber" { c = 0xff5a3ce0; }                                           // black rubber is a hole in a picture without light: here it is a red ball's colour
        if r.name == "Smoke" { c = 0xff6e6a66; }
        var melts = if liquid { r.melt_start as! u32 } else { 0 };
        if r.name == "Ice" { c = 0xffc9803a;  melts = 273;  liquid = true; }                // melted it is water, and looks like it
        let cracks = !gas && (r.name == "Ice" || !liquid && !matter::has_tag(r, "grains") && !matter::has_tag(r, "thin"));
        let boils = if r.boil_start > 0.0 { min(r.boil_start, 65000.0) as! u32 } else { 65535 };
        rows.append([c, cold, melts | boils << 16, (if gas { 2 } else if liquid { 1 } else { 0 }) | (if cracks { 4 } else { 0 })]);
    }
    if rows.len > 0 { gfx::write_buffer(p.looks, 0, bytes_of(rows)); }
}

let BACK: f32[3] = [0.20, 0.245, 0.30];        // red, green, blue behind everything; the others are alpha, blue, green, red
let FLOOR: u32 = 0xffb4aca2;   let WALL: u32 = 0xff9a9288;   let EDGE: u32 = 0xffd8d2ca;
// How full every cell of the tray is, for the common surface of the blobs. places: so many of the solver's list have to be looked at; or so many particles of a recorded picture, from the first one on
fn field_make(p: const Picture&, s: const Sight&, base: f64[3], steps: f64, places: u32, first: i32 = -1) {
    var f = Fullness { .. };
    for a in 0..3 { f.base[a] = base[a] as f32; }
    f.base[3] = steps as f32;
    f.far = [if s.eye[0] > SIZE[0] * 0.5 { 1 } else { 2 }, max(first, 0), if s.eye[2] > SIZE[2] * 0.5 { 1 } else { 2 }, if first >= 0 { places as! i32 } else { matter::W_SLEEP + 1 }];
    gfx::pass("blobs");
    gfx::barrier();
    gfx::run(p.fill[0], gfx::flat(f), (NODES[0] * NODES[1] * NODES[2] * 3 + 63) / 64);
    gfx::barrier();
    gfx::run(p.fill[if first >= 0 { 2 } else { 1 }], gfx::flat(f), (places + 63) / 64);
    gfx::barrier();
    gfx::run(p.fill[3], gfx::flat(f), NODES[0] / 4, NODES[1] / 4, NODES[2] / 4);
    gfx::barrier();
}
fn box_draw(p: const Picture&, g: const Grain&, lo: f64[3], hi: f64[3], colour: u32) {      // in cells of the tray
    var b = g;
    b.kind = BOX;  b.colour = colour;
    for a in 0..3 { b.a[a] = lo[a] as f32;  b.b[a] = hi[a] as f32; }
    gfx::draw(p.grain, gfx::flat(b), 18);
}
fn tray_draw(p: const Picture&, s: const Sight&) {
    let g = grain_of(s);
    let w = SIZE[0];  let d = SIZE[2];
    box_draw(p, g, [-0.7, -1.4, -0.7], [w + 0.7, 0.0, d + 0.7], FLOOR);
    box_draw(p, g, [POOL[0], 0.0, POOL[2] - 1.0], [POOL[1] + 1.0, RIM, POOL[2]], WALL);
    box_draw(p, g, [POOL[1], 0.0, POOL[2]], [POOL[1] + 1.0, RIM, POOL[3]], WALL);
}
