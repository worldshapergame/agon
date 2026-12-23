// tests/world/view_test.goose (WS3): the same small pictures through pages, as the renderer sees the world, and straight from the exact
// world. They lie in build/test/world-view/run/. With AGON_LOOK="style seed x z above turn tilt fov width height frames" only that one
// is drawn, as large as wanted: for looking at it with one's own eyes.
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
    if env("AGON_LOOK", wish) { words(wish, v, name); } else { words("hills 1 0 0 1.7 40 -4 60 96 54 6", v, name); }
    for &s in styles { if s.key == name { setting::open(w, s, v[0] as! u64); } }
    let ground = setting::ground_at(w, (v[1] * 16.0) as! i64, (v[2] * 16.0) as! i64, -2) / 16.0;
    let at = setting::place(v[1], ground + v[3], v[2]);
    let c = setting::eye(at, v[4], v[5], v[6], v[7] as! i32, v[8] as! i32);
    var seen = setting::Seen { .. };
    let view = setting::view_of(at, c, 1600);
    for i in 0..(if v.len > 9 { v[9] as! i64 } else { 6 }) {
        let start = clock();
        setting::show(w, view, c, 1, seen);
        var sky = 0;
        for f in seen.far { if f < 0.0 { sky += 1; } }
        let s = world::statistics(w);
        print("frame ", i, ": ", clock() - start, " s, sky ", sky, ", blocks ", s.asked, ", pages ", s.baked, ", looks per ray ", seen.looks, " (most ", seen.most, "), for light ", seen.light);
    }
    for k in 0..12 {
        let i = (c.height as i64 * k / 12) * c.width + c.width / 2;
        print("  row ", c.height as i64 * k / 12, ": far ", seen.far[i], ", recipe or how far it came ", seen.recipe[i], ", level ", seen.level[i]);
    }
    setting::census();
    assert(host::png_write("view.png", seen.rgba, c.width, c.height));
    let start = clock();
    let wrong = setting::check_pages(w, 1, 2000, false);
    print("checked in ", clock() - start, " s: ", wrong, " wrong");
}
