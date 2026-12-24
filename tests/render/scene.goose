// tests/render/scene.goose (WS6): reads a scene that tests/render/truth/truth.goose wrote down into the renderer's stand-in. Two words more
// than that writes: `water` is a look; a sixth number of a `body` means waves on its first part.
namespace scene;
import vec;
import std;
import math;
import os;
import core;
import render;

fn load(r: render::Renderer&, path: const u8[:]) -> core::View {
    var view = core::View { .. };
    var text: u8[>..] = [];
    assert(read_file(path, text));
    r.stand_in = render::StandIn { .. };
    r.look_list.clear();
    var clear_looks: bool[>..] = [];
    for line in split(text, '\n') {
        let words = split(line, ' ');
        if words.len < 2 || words[0] == "//" { continue; }
        var v: f32[..24] = [];
        for i in 1..words.len { let x, good = parse_flt(words[i]); assert(good); v.push(x as f32); }
        fn at(v: const f32[:], i: i64) -> float3 { return float3 { v[i], v[i + 1], v[i + 2] }; }
        fn eight(v: const f32[:], i: i64) -> render::Bands { var b = render::NONE; for k in 0..8 { b[k] = v[i + k]; } return b; }
        let what = words[0];
        if what == "eye" {
            view.position = at(v, 0);
            view.forward = normalize(at(v, 3) - at(v, 0));
            view.fov_y_rad = radians(v[6]);
        } else if what == "sun" {
            r.sun.up = degrees(asin(v[1]));
            r.sun.around = degrees(atan2(v[2], v[0]));
        } else if what == "matt" { r.look_list.push(render::look_matt(at(v, 0))); clear_looks.push(false); }
        else if what == "metal" {
            let metal = render::Metal { eight(v, 1), eight(v, 9) };
            r.look_list.push(render::look_metal(metal, sqrt(v[0])));       // (the truth's roughness is the slope of the tiny mirrors)
            clear_looks.push(false);
        } else if what == "clear" {
            let clear = render::Clear { eight(v, 0), eight(v, 8) };
            r.look_list.push(render::look_clear(clear));
            clear_looks.push(true);
        }
        else if what == "water" { r.look_list.push(render::look_clear(render::WATER)); clear_looks.push(true); }
        else if what == "half" { render::stand_in_half(r.stand_in, at(v, 0), at(v, 3)); }
        else if what == "ball" { render::stand_in_ball(r.stand_in, at(v, 0), v[3]); }
        else if what == "bar" { render::stand_in_bar(r.stand_in, at(v, 0), at(v, 3), v[6]); }
        else if what == "body" { let look = v[0] as! i32; let waves = if v.len > 5 { render::WAVES } else { 0 }; render::stand_in_body(r.stand_in, look, at(v, 1), v[4], (if clear_looks[look] { render::CLEAR } else { 0 }) | waves); }
        else { print("not known: ", line); assert(false); }
    }
    r.looks_changed = true;
    r.stand_in_changed = true;
    r.air_made = false;
    r.follows_day = false;
    return view;
}
