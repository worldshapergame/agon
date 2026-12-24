// tests/sandbox/lost_test.goose (sandbox): the graphics driver gives up while matter moves (pretended: AGON_LOSE, native/vk/vk_device.c). What was in the tray is gone with it; the scene
// begins again by itself, and fingers work as before.
import core from "../../src/core";   import host from "../../src/host";   import gfx from "../../src/gfx";
import data from "../../src/data";   import world from "../../src/world";   import solid from "../../src/solid";   import matter from "../../src/matter";
import sandbox from "../../src/sandbox";
import finger;
import std;
extern fn c_close() = "gfx_close";
extern fn lose_every(frames: i32);

fn main() {
    lose_every(150);
    finger::start();
    finger::frames(40);
    let before = gfx::renewals();
    assert(sandbox::stuff.last.particles > 3000);
    var waited = 0;
    while gfx::renewals() == before && waited < 400 { finger::frame();  waited += 1; }
    assert(gfx::renewals() == before + 1);
    finger::frames(30);
    print("lost once; then tick ", finger::s.tick, " with ", sandbox::stuff.last.particles, " particles, faults ", sandbox::stuff.last.faults);
    assert(finger::s.tick < 40 && sandbox::stuff.last.particles > 3000 && sandbox::stuff.last.faults == 0);
    finger::picture("again.png");
    finger::press(sandbox::Act.Clear);  finger::choose("Sand");  finger::stroke(14.0, 9.0, 18.0, 9.0, 20);
    assert(finger::many("sand") > 100);
    c_close();
}
