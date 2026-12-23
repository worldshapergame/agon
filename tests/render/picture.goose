// tests/render/picture.goose (WS6): draws one scene with the game's renderer, without a window, and keeps the picture:
//     picture <file.scene> <width> <height> <frames> <exposure per cd/m2, or 0> <name> [<pass> <file.spv>]
// <name>.pfm holds the light (XYZ in candela per square metre), <name>.rgba what the screen shows. picture.py builds and runs it.
// With a pass and a compiled shader, that shader takes the pass's place, as a mod's would.
import core from "../../src/core";     import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";     import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter"; import logic from "../../src/logic";     import render from "../../src/render";
import .scene;
import .numbers;
import vec;
import std;
import math;
import os;

fn number(text: const u8[:]) -> f64 { let v, good = parse_flt(text); assert(good); return v; }

fn main() {
    let a = args();
    assert(a.len >= 7);
    let width = number(a[2]) as i32;
    let height = number(a[3]) as i32;
    let frames = number(a[4]) as i64;
    gfx::headless_width = width as u32;
    gfx::headless_height = height as u32;
    assert(gfx::init(true));
    var r = render::Renderer { .. };
    assert(render::create(r, width, height));
    r.fixed_exposure = number(a[5]) as f32;
    if a.len >= 9 {
        var code: u8[>..] = [];
        assert(read_file(a[8], code));
        let mine = gfx::compute_from_spirv(code);
        loop { let finished, worked = gfx::is_ready(mine); if finished { assert(worked); break; } }
        render::use_pipeline(r, a[7], mine);
    }
    let view = scene::load(r, a[1]);
    let w = world::World { .. };
    let m = matter::Matter { .. };
    let c = logic::Circuit { .. };
    let reader = numbers::reader(r.outer[0], r.outer[1]);
    var shot: u32 = 0;
    let start = clock();
    var made: f64 = 0.0;
    for i in 0..frames {
        gfx::frame_begin();
        if i == 3 { made = clock(); }
        render::frame(r, w, m, c, view, 0.0);
        if i == frames - 1 { numbers::ask(reader, r.picture[1 - (r.frame & 1)]); shot = gfx::screenshot(); }
        gfx::frame_end();
    }
    var light: float4[>..] = [];
    numbers::get(reader, light);
    let white = r.last_exposure / 1000.0;
    var out: u8[>..] = [];
    format(out, "PF\n", r.outer[0], " ", r.outer[1], "\n-1.0\n");
    for y in 0..r.outer[1] {
        var row: f32[>..] = [];
        for x in 0..r.outer[0] {
            let c = light[(r.outer[1] as i64 - 1 - y) * r.outer[0] + x] / white;            // BT.2020 to XYZ
            row.push(0.6369580 * c.x + 0.1446169 * c.y + 0.1688810 * c.z);
            row.push(0.2627002 * c.x + 0.6779981 * c.y + 0.0593017 * c.z);
            row.push(0.0280727 * c.y + 1.0609851 * c.z);
        }
        out.append(bytes_of(row));
    }
    var name: u8[>..] = [];
    format(name, a[6], ".pfm");
    assert(write_file(name, out));
    var pixels: u8[>..] = [];
    assert(gfx::read(shot, pixels, true));
    name.clear();
    format(name, a[6], ".rgba");
    assert(write_file(name, pixels));
    print(frames, " frames of ", width, " x ", height, " in ", clock() - start, " s, exposure ", white);
}
