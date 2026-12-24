// tests/sandbox/finger.goose (sandbox): for the tests of the matter sandbox: runs it without a window, as a phone runs it, with fingers on the screen as a phone reports them.
import core from "../../src/core";   import host from "../../src/host";   import gfx from "../../src/gfx";
import data from "../../src/data";   import world from "../../src/world";   import solid from "../../src/solid";   import matter from "../../src/matter";
import sandbox from "../../src/sandbox";
import std;
namespace finger;

var s = sandbox::Sandbox { .. };
var free = false;                              // the sandbox itself decides when a tick is due
var slow = false;                              // a phone that cannot keep up
var bits: matter::Bit[>..] = [];   var words: i32[>..] = [];
fn frame(events: const host::Event[:] = []) {
    gfx::frame_begin();
    sandbox::frame_begin(s);
    if !free { s.plain = slow; }
    if !s.paused && !free { s.due = 1.0;  s.rate = if slow { 12.0 } else { 60.0 }; }          // one tick with every picture, however slow this computer is
    sandbox::input(s, events);
    while sandbox::tick_open(s) { sandbox::tick_run(s); }
    sandbox::draw(s);
    gfx::frame_end();
}
fn frames(n: i64) { for i in 0..n { frame(); } }
fn run(n: i64) {                               // so many ticks without a picture: much faster on this computer
    for i in 0..n {
        gfx::frame_begin();
        sandbox::frame_begin(s);
        s.due = 1.0;  s.rate = 60.0;  s.plain = false;
        sandbox::input(s, []);
        while sandbox::tick_open(s) { sandbox::tick_run(s); }
        sandbox::bounds(s);
        gfx::screen_begin();
        gfx::frame_end();
    }
}
fn look(far: f64, x: f64, y: f64, z: f64) { s.eye.far = far;  s.eye.at = [x, y, z];  frame(); }
fn places(name: const u8[:], out: f64[3][>..]&) {        // where every particle of this material is, in cells of the tray
    let id = sandbox::recipe_of(sandbox::stuff, name);
    matter::look(sandbox::stuff, bits, words);
    out.clear();
    for &b in bits { if b.recipe == id { var p: f64[3] = [0.0; 3];  for a in 0..3 { p[a] = b.at[a] * 16.0 - sandbox::TRAY[a]; }  out.push(p); } }
}
fn picture(name: const u8[:]) {
    let shot = gfx::screenshot();
    frame();
    var pixels: u8[>..] = [];
    assert(gfx::read(shot, pixels, true));
    let w, h = gfx::surface_size();
    assert(host::png_write(name, pixels, w as! i32, h as! i32));
}
fn down(x: f32, y: f32, id: i32 = 1) { let e: host::Event[1] = [host::Event.PointerDown { p: host::Pointer { id: id, x: x, y: y } }];  frame(e); }
fn move(x: f32, y: f32, id: i32 = 1) { let e: host::Event[1] = [host::Event.PointerMove { p: host::Pointer { id: id, x: x, y: y } }];  frame(e); }
fn up(x: f32, y: f32, id: i32 = 1) { let e: host::Event[1] = [host::Event.PointerUp { p: host::Pointer { id: id, x: x, y: y }, cancelled: false }];  frame(e); }
fn tap(x: f32, y: f32) { down(x, y);  up(x, y); }
fn press(a: sandbox::Act) {
    var r = core::Rect { .. };
    for &b in s.buttons { if b.act == a { r = b.at; } }
    assert(r.w > 0.0);
    tap(r.x + r.w * 0.5, r.y + r.h * 0.5);
}
fn choose(name: const u8[:]) {                 // looks for it in the strip and taps it, after pushing the strip along with a finger
    for round in 0..12 {
        for i in 0..s.chips.len {
            let r = s.chips[i].at;  let paint = s.chips[i].paint;
            if sandbox::PAINTS[paint].name != name || r.x < 0.0 || r.x + r.w > host::screen().w { continue; }
            tap(r.x + r.w * 0.5, r.y + r.h * 0.5);
            assert(s.paint == paint && s.tool == sandbox::Act.None);
            return;
        }
        let y = s.panel.strip.y + 30.0;
        down(400.0, y);  move(330.0, y);  move(250.0, y);  up(250.0, y);
        s.panel.runs = 0.0;
    }
    assert(false);
}
fn spot(x: f64, y: f64, z: f64) -> f32, f32 {  // where a place of the tray stands on the screen
    let e = s.sees;  let all = host::screen();
    let d: f64[3] = [x - e.eye[0], y - e.eye[1], z - e.eye[2]];
    let deep = sandbox::dot3(d, e.ahead);
    return ((sandbox::dot3(d, e.right) / deep / e.wide + 1.0) * 0.5 * all.w) as f32, ((-sandbox::dot3(d, e.up) / deep / e.high + e.middle + 1.0) * 0.5 * all.h) as f32;
}
fn stroke(x: f64, z: f64, to_x: f64, to_z: f64, n: i64, y: f64 = 0.0) {
    let ax, ay = spot(x, y, z);  let bx, by = spot(to_x, y, to_z);
    down(ax, ay);
    for i in 0..n { let t = (i as f64 / max(n - 1, 1) as f64) as f32;  move(ax + (bx - ax) * t, ay + (by - ay) * t); }
    up(bx, by);
}
fn many(name: const u8[:]) -> i64 {            // so many particles of this material are there; the others are left out
    matter::look(sandbox::stuff, bits, words);
    var n = 0;
    for &b in bits { if b.recipe as i64 < sandbox::stuff.recipes.len && sandbox::recipe_of(sandbox::stuff, name) == b.recipe { n += 1; } }
    return n;
}
fn middle(name: const u8[:]) -> f64[3] {
    let id = sandbox::recipe_of(sandbox::stuff, name);
    matter::look(sandbox::stuff, bits, words);
    var p: f64[3] = [0.0; 3];  var n = 0;
    for &b in bits { if b.recipe == id { n += 1;  for a in 0..3 { p[a] += b.at[a] * 16.0 - sandbox::TRAY[a]; } } }
    for a in 0..3 { p[a] = p[a] / max(n, 1); }
    return p;
}
fn clean(what: const u8[:]) {
    let l = sandbox::stuff.last;
    if l.faults != 0 { print("FAULTS ", l.faults, " in ", what); }
    assert(l.faults == 0);
}

fn open(shows: f64) {                          // shows: how much of the recorded beginning was shown already; 0: the shaders were there before anybody could see it
    gfx::headless_width = 591;  gfx::headless_height = 1280;            // a phone with one pixel for each point
    gfx::deep_screen(sandbox::BACK[0], sandbox::BACK[1], sandbox::BACK[2]);
    assert(gfx::init(true));
    host::window = host::Window { width: 591.0, height: 1280.0, scale: 1.0, hz: 60.0, insets: [0.0, 32.0, 0.0, 16.0], pixel_w: 591, pixel_h: 1280, pc: true };
    assert(sandbox::open(s));
    s.shows = shows;
}
fn start() { open(0.0);  s.began += 1.0e9;  while !s.lives { frame(); }  s.began -= 1.0e9; }
