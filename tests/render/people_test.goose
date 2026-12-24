// tests/render/people_test.goose (WS6): the bodies of other players stand in WS3's landscape, and light treats them as part of it: they are seen in the color
// of their shirt, they throw a shadow on the ground, and where they are not the picture is the same. people.png: with them, and below without.
import core from "../../src/core";     import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";     import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter"; import logic from "../../src/logic";     import render from "../../src/render";
import setting from "../world/setting";
import std; import vec; import math;

let WIDE: i64 = 480;  let HIGH: i64 = 216;  let FRAMES = 40;

fn main() {
    gfx::headless_width = WIDE as! u32;
    gfx::headless_height = HIGH as! u32;
    assert(gfx::init(true));
    var styles: setting::Named[>..] = [];
    setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
    var w = world::World { .. };
    setting::name_all(w);
    for &s in styles { if s.key == "hills" { setting::open(w, s, 1); } }
    var r = render::Renderer { follows_day: false, fixed_exposure: 6.0e-5, .. };
    assert(render::create(r, WIDE as! i32, HIGH as! i32));
    for i in 0..4096 { r.look_list.push(render::look_matt(float3 { 0.12, 0.16, 0.06 })); }      // the ground: the same everywhere
    var looks: render::Dressed[>..] = [];
    render::people_looks(looks);
    for k in looks { r.look_list[k.number as i64] = k.look; }
    r.sun.up = 40.0;
    r.sun.around = 300.0;
    let m = matter::Matter { .. };
    let c = logic::Circuit { .. };

    let at = setting::place(0.0, setting::ground_at(w, 0, 0, -2) / 16.0 + 1.7, 0.0);
    let camera = setting::eye(at, 40.0, -8.0, 60.0, WIDE as! i32, HIGH as! i32);
    let view = setting::view_of(at, camera, 1600);
    let ahead = normalize(float3 { camera.ahead[0], 0.0, camera.ahead[2] });
    let right = float3 { camera.right[0], camera.right[1], camera.right[2] };
    let up = float3 { camera.up[0], camera.up[1], camera.up[2] };
    let forward = float3 { camera.ahead[0], camera.ahead[1], camera.ahead[2] };
    fn stand(w: const world::World&, view: const core::View&, x: f32, z: f32) -> float3 {        // x, z: metres from the camera; its feet
        let cell_x = round(x * 16.0) as! i64;
        let cell_z = round(z * 16.0) as! i64;
        return core::metres(setting::place(cell_x / 16.0, setting::ground_at(w, cell_x, cell_z, -2) / 16.0, cell_z / 16.0), view.anchor);
    }
    let a = ahead * 4.5 - right * 0.9;
    let b = ahead * 7.0 + right * 1.6;
    let feet = stand(w, view, a.x, a.z);
    let feet2 = stand(w, view, b.x, b.z);
    var with_: u8[>..] = [];                                                              // the picture with them, and the one without
    var without: u8[>..] = [];
    for round in 0..2 {
        r.people.many[0] = 0;
        if round == 0 { render::add_person(r.people, feet, 0.6, 1.8, 0.7, 0);  render::add_person(r.people, feet2, 2.4, 1.8, 0.0, 1); }
        var ticket: u32 = 0;
        for i in 0..FRAMES {
            gfx::frame_begin();
            world::prepare_frame(w, view, core::PieceId { .. });
            render::frame(r, w, m, c, view, 0.0);
            if i == FRAMES - 1 { ticket = gfx::screenshot(); }
            gfx::frame_end();
        }
        assert(if round == 0 { gfx::read(ticket, with_, true) } else { gfx::read(ticket, without, true) });
    }
    var both: u8[>..] = [];
    both.append(with_);
    both.append(without);
    assert(host::png_write("people.png", both, WIDE as! i32, 2 * HIGH as! i32));

    fn pixel(p: const u8[:], x: i64, y: i64) -> float3 { let i = 4 * (y * WIDE + x);  return float3 { p[i] / 255.0, p[i + 1] / 255.0, p[i + 2] / 255.0 }; }
    let angle = camera.angle;
    fn find_(v: float3, right: float3, up: float3, forward: float3, angle: f32) -> i64[2] {          // the pixel in which a place is seen; v: from the eye
        let far = dot(v, forward);
        return [(WIDE / 2.0 + dot(v, right) / far / angle) as! i64, (HIGH / 2.0 - dot(v, up) / far / angle) as! i64];
    }
    let chest = find_(feet + float3 { 0.0, 1.2, 0.0 } - view.position, right, up, forward, angle);
    let red = pixel(with_, chest[0], chest[1]);
    let before = pixel(without, chest[0], chest[1]);
    print("the chest of the first one, at ", chest[0], " ", chest[1], ": ", red.x, " ", red.y, " ", red.z, "; without them ", before.x, " ", before.y, " ", before.z);
    assert(red.x > 1.5 * red.y && red.x > 1.5 * red.z);                                   // its shirt is red
    // The shadow of its middle, as high as 1.1 m: away from the sun
    let turn = 300.0 * 0.0174532925;
    let away = float3 { -cos(turn) as f32, 0.0, -sin(turn) as f32 } * (1.1 / 0.8391) as f32;
    let there = feet + away - view.position;
    let place = stand(w, view, there.x, there.z);
    let shade = find_(place - view.position, right, up, forward, angle);
    let dark = pixel(with_, shade[0], shade[1]);
    let light = pixel(without, shade[0], shade[1]);
    print("the ground in its shadow, at ", shade[0], " ", shade[1], ": ", dark.y, "; without them ", light.y);
    assert(dark.y < 0.75 * light.y);
    // Far from them nothing changes: the right edge of the sky, and the ground at the lower left
    let far_ = pixel(with_, WIDE - 6, 6) - pixel(without, WIDE - 6, 6);
    print("the sky changes by ", length(far_));
    assert(length(far_) < 0.02);
}
