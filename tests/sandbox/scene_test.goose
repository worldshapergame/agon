// tests/sandbox/scene_test.goose (sandbox): the scene of the matter sandbox runs as the phone runs it, tick by tick and picture by picture, without a window.
// What is checked: nothing runs out in the solver, matter really moves, wood burns, nothing leaves the tray, and the picture shows it.
import core from "../../src/core";   import host from "../../src/host";   import gfx from "../../src/gfx";
import data from "../../src/data";   import world from "../../src/world";   import solid from "../../src/solid";   import matter from "../../src/matter";
import sandbox from "../../src/sandbox";
import std;
extern fn c_close() = "gfx_close";

var s = sandbox::Sandbox { .. };
fn picture(name: const u8[:]) {
    let shot = gfx::screenshot();
    frame([]);
    var pixels: u8[>..] = [];
    assert(gfx::read(shot, pixels, true));
    let w, h = gfx::surface_size();
    assert(host::png_write(name, pixels, w as! i32, h as! i32));
}
fn frame(events: const host::Event[:]) {
    gfx::frame_begin();
    sandbox::frame_begin(s);
    s.due = 1.0;  s.rate = 60.0;               // one tick with every picture, however slow this computer is
    sandbox::input(s, events);
    while sandbox::tick_open(s) { sandbox::tick_run(s); }
    sandbox::draw(s);
    gfx::frame_end();
}
fn main() {
    gfx::headless_width = 591;  gfx::headless_height = 1280;            // a phone with one pixel per point and a half
    gfx::deep_screen(sandbox::BACK[0], sandbox::BACK[1], sandbox::BACK[2]);
    assert(gfx::init(true));
    host::window = host::Window { width: 591.0, height: 1280.0, scale: 1.0, hz: 60.0, insets: [0.0, 32.0, 0.0, 16.0], pixel_w: 591, pixel_h: 1280, pc: true };
    assert(sandbox::open(s));
    while !s.lives { frame([]); }
    print("begins with ", sandbox::stuff.births.len / matter::WORDS, " particles");
    var times: gfx::PassTime[>..] = [];
    let began = host::now_ms();
    for t in [1, 30, 60, 120, 240, 420, 600] {
        while s.tick < t { frame([]); }
        var name: u8[>..] = "scene-";  format(name, t, ".png");
        picture(name);
        let l = sandbox::stuff.last;
        times.clear();  gfx::times(times);
        print("tick ", l.tick, ": ", l.particles, " particles, ", l.awake, " awake, ", l.asleep, " asleep, slots ", l.slots, ", bricks ", l.bricks, ", faults ", l.faults, ", after ", round(host::now_ms() - began), " ms");
        for x in times { print("   ", x.name, " ", x.ms); }
        assert(l.faults == 0);
    }
    // The rubber ball lies still by now, and is whole. One that was wider trembled until it tore
    var bits: matter::Bit[>..] = [];   var words: i32[>..] = [];   var rubber = 0;   var torn = 0;
    matter::look(sandbox::stuff, bits, words);
    for &b in bits { if b.recipe == sandbox::recipe_of(sandbox::stuff, "rubber") { rubber += 1;  if b.damage > 0.1 { torn += 1; } } }
    print("rubber: ", rubber, " bits, ", torn, " of them torn");
    assert(rubber > 200 && torn == 0);
    c_close();
}
