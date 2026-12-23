// tests/world/look_test.goose (WS3): draws small pictures straight from the exact world and looks at the simplest things: sky
// above, ground below, no holes. The pictures lie in build/test/world-look/run/. With AGON_LOOK="style seed x z above turn tilt fov
// width height" it draws only that one, as large as wanted: for looking at it with one's own eyes.
import core from "../../src/core";
import host from "../../src/host";
import gfx from "../../src/gfx";
import data from "../../src/data";
import world from "../../src/world";
import setting from "./setting";
import os;
import std;

fn words(s: const u8[:], out: f64[>..]&, name: u8[..48]&) {
    var i = 0;
    while i < s.len && s[i] != ' ' { name.push(s[i]); i += 1; }
    while i < s.len {
        while i < s.len && s[i] == ' ' { i += 1; }
        if i < s.len { out.push(setting::number(s, i)); }
    }
}

fn main() {
    assert(gfx::init(true));
    var styles: setting::Named[>..] = [];
    setting::read_styles("../../../../mods/agon.base/terrain/hills.json", styles);
    var w = world::World { .. };
    setting::name_all(w);
    var wish: u8[>..] = [];
    var name: u8[..48] = "";
    var v: f64[>..] = [];
    if env("AGON_LOOK", wish) { words(wish, v, name); } else { words("hills 1 0 0 1.7 40 -4 60 96 54", v, name); }
    var found = false;
    for &s in styles { if s.key == name { setting::open(w, s, v[0] as! u64); found = true; } }
    assert(found);
    setting::for_pictures(w);
    let ground = setting::ground_at(w, (v[1] * 16.0) as! i64, (v[2] * 16.0) as! i64, -2) / 16.0;
    var c = setting::eye(setting::place(v[1], ground + v[3], v[2]), v[4], v[5], v[6], v[7] as! i32, v[8] as! i32);
    if env("AGON_PART", wish) { var at = 0; c.finest = (-100.0 - setting::number(wish, at)) as! i32; }              // 2 to 5: only one part of the light, see shade.glsl
    var picture: u8[>..] = [];
    let start = clock();
    setting::draw(w, c, picture);
    print("ground at ", ground, " m, drawn in ", clock() - start, " s");
    assert(host::png_write("look.png", picture, c.width, c.height));
}
