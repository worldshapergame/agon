// tests/render/early_test.goose (WS6): the land that the processor draws while the shaders are still being made (src/render/early.goose): it comes quickly,
// sky is above and ground below, a picture gets finer while nobody moves, and coarse again when somebody does. early.png: the first one, below it the finest.
import core from "../../src/core";     import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";     import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter"; import logic from "../../src/logic";     import render from "../../src/render";
import setting from "../world/setting";
import std; import vec; import math;

let WIDE: i32 = 270;     let HIGH: i32 = 600;                                      // as tall as a phone

fn part(c: u32) -> f32 { return pow((c & 255) / 255.0, 2.2) as f32; }
fn mean(e: const render::Early&, from: f64, to: f64, k: i64) -> f64 {              // of one colour in a strip of the picture, from above to below
    var sum: f64 = 0.0;   var many: i64 = 0;
    let top = (e.size[1] * from) as! i64;   let low = (e.size[1] * to) as! i64;
    for y in top..low { for x in 0..e.size[0] as i64 { sum += e.pixels[(y * e.size[0] + x) * 4 + k];  many += 1; } }
    return sum / max(many, 1);
}

fn main() {
    gfx::headless_width = WIDE as! u32;
    gfx::headless_height = HIGH as! u32;
    assert(gfx::init(true));
    var styles: setting::Named[>..] = [];
    setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
    var w = world::World { .. };
    setting::name_all(w);
    for &s in styles { if s.key == "hills" { setting::open(w, s, 1); } }
    var r = render::Renderer { follows_day: false, .. };                          // render::create is not called: nothing of the real picture may be needed
    r.sun.up = 38.0;
    for c in setting::COLORS { r.look_list.push(render::look_matt(float3 { part(c.rgb >> 16), part(c.rgb >> 8), part(c.rgb) })); }
    let ground = setting::ground_at(w, 0, 0, -2) / 16.0;
    let at = setting::place(0.0, ground + 1.7, 0.0);
    let camera = setting::eye(at, 220.0, -4.0, 60.0, WIDE, HIGH);
    var view = setting::view_of(at, camera, 1600);
    var both: u8[>..] = [];
    fn keep(e: const render::Early&, out: u8[>..]&) { out.append(e.pixels[..e.size[0] as i64 * e.size[1] * 4]); }

    let start = clock();
    var pieces = 0;
    while !render::early_work(r, r.early, w, view, 0, 8.0) { pieces += 1;  assert(pieces < 1000); }
    let first = (clock() - start) * 1000.0;
    let rays = r.early.rays;
    keep(r.early, both);
    print("the first picture: ", rays, " rays in ", round(first), " ms, ", pieces + 1, " frames; the size at the end is ", r.early.size[0], " x ", r.early.size[1], "\n");
    while r.early.step > 0 { render::early_work(r, r.early, w, view, 0, 8.0); }
    keep(r.early, both);
    print("the finest: ", r.early.rays, " rays in ", round((clock() - start) * 1000.0), " ms\n");
    assert(host::png_write("early.png", both, r.early.size[0], 2 * r.early.size[1]));
    assert(mean(r.early, 0.0, 0.1, 2) > mean(r.early, 0.0, 0.1, 0) + 30.0);           // the sky is blue
    assert(mean(r.early, 0.8, 1.0, 0) + mean(r.early, 0.8, 1.0, 1) > 2.2 * mean(r.early, 0.8, 1.0, 2));                // the ground is not
    let done = r.early.rays;
    render::early_work(r, r.early, w, view, 0, 8.0);
    assert(r.early.rays == done);                                                   // nobody moved: nothing more to do
    view.forward = normalize(view.forward + float3 { 0.0, 0.2, 0.0 });
    render::early_work(r, r.early, w, view, 0, 8.0);
    assert(r.early.rays > done && r.early.whole);                                   // coarse again, and the last picture stays until the new one is there
    for i in 0..5 { gfx::frame_begin(); render::early_show(r.early); gfx::frame_end(); while !gfx::is_ready(r.early.pipeline) { } }
    assert(render::early_seen(r.early));
    assert(first < 3000.0);                                                         // generous: other tests run beside this one
}
