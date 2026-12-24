// tests/render/picture.goose (WS6): draws one scene with the game's renderer, without a window, and keeps the picture:
//     picture <file.scene> <width> <height> <frames> <exposure per cd/m2, or 0> <name> [pass <pass> <file.spv>] [walk] [moves] [day <tick> <ticks a frame>] [last <n>]
// <name>.pfm holds the light (XYZ in candela per square metre), <name>.rgba what the screen shows. picture.py builds and runs it.
// pass: this compiled shader takes the pass's place, as a mod's would. walk: 1.5 m/s ahead, turning by 20 degrees per second,
// and ending where the scene begins. moves: time goes on, 60 frames a second. last: of the last n frames the light is kept, as <name>-0.pfm and so on.
// day: the sun goes as in a world and is in the last frame where it stands in that tick; the game has 60 ticks a second.
// count: says what the paths of sunlight did in the last frame, as caustics_test.goose does for a small picture.
import core from "../../src/core";     import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";     import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter"; import logic from "../../src/logic";     import render from "../../src/render";
import .scene;
import .numbers;
import vec;
import std;
import math;
import os;
import binary;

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
    var r = render::Renderer { shows_stand_in: true, .. };
    assert(render::create(r, width, height));
    r.fixed_exposure = number(a[5]) as f32;
    var walks = false;
    var last = 1;
    var step: f32 = 0.0;
    var counts = gfx::Handle { .. };
    var counting = false;
    var day: f64[2] = [0.0; 2];
    var by_day = false;
    var counted: u32 = 0;
    for i in 7..a.len {
        if a[i] == "walk" { walks = true; }
        if a[i] == "moves" { step = 1.0 / 60.0; }
        if a[i] == "day" { by_day = true; day = [number(a[i + 1]), number(a[i + 2])]; }
        if a[i] == "count" { counting = true; counts = gfx::buffer(128); render::use_pipeline(r, "caustics 1", gfx::compute("render/caustics.comp PASS=3 WORLD=0")); }
        if a[i] == "last" { last = number(a[i + 1]) as i64; }
        if a[i] == "pass" {
            var code: u8[>..] = [];
            assert(read_file(a[i + 2], code));
            let mine = gfx::compute_from_spirv(code);
            loop { let finished, worked = gfx::is_ready(mine); if finished { assert(worked); break; } }
            render::use_pipeline(r, a[i + 1], mine);
        }
    }
    let view = scene::load(r, a[1]);
    let w = world::World { .. };
    var m = matter::Matter { .. };
    if by_day { r.follows_day = true; }
    let c = logic::Circuit { .. };
    let reader = numbers::reader(r.outer[0], r.outer[1]);
    var shot: u32 = 0;
    var patches: u32[3] = [0; 3];
    let start = clock();
    var made: f64 = 0.0;
    for i in 0..frames {
        gfx::frame_begin();
        if i == 3 { made = clock(); }
        if counting { let nothing: u32[32] = [0; 32]; gfx::write_buffer(counts, 0, bytes_of(nothing)); gfx::put(56, counts); }
        let from = if walks { walked(view, i - frames + 1) } else { view };
        if by_day { m.now = (day[0] - day[1] * (frames - 1 - i)) as! i64; }
        render::frame(r, w, m, c, from, step);
        let keep = i >= frames - last;
        if keep { numbers::ask(reader, r.picture[1 - (r.frame & 1)]); }
        if i == frames - 1 { shot = gfx::screenshot(); for b, k in [r.memory, r.tiles, r.cells] { patches[k] = gfx::read_later(b, 0, 16); } if counting { counted = gfx::read_later(counts, 0, 128); } }
        gfx::frame_end();
        if keep { write_light(r, reader, a[6], if last > 1 { i - frames + last } else { -1 }); }
    }
    var name: u8[>..] = [];
    var pixels: u8[>..] = [];
    assert(gfx::read(shot, pixels, true));
    format(name, a[6], ".rgba");
    assert(write_file(name, pixels));
    for what, k in ["patches of light remembered", "squares with paths of light from the sun", "cells of such light"] {
        var head: u8[>..] = [];
        assert(gfx::read(patches[k], head, true));
        print(binary::u32le(head, 0), " ", what);
        if k == 2 { print("cells are ", 1 << binary::u32le(head, 8), " times as wide as they should be (more than 1: the table was too full)"); }
    }
    if counting {
        var n: u8[>..] = [];
        assert(gfx::read(counted, n, true));
        fn at(n: const u8[:], i: i64) -> f64 { return binary::u32le(n, 4 * i); }
        let gave = at(n, 9) + at(n, 10);
        print("paths of sunlight: ", at(n, 2), " started, ", at(n, 7), " landed; narrow, wider, widest ", at(n, 14), ", ", at(n, 15), ", ", at(n, 16), "; each that landed gave light to ", gave / max(at(n, 7), 1.0), " cells, ", 100.0 * at(n, 9) / max(gave, 1.0), " of 100 of them where somebody looks, and to ", at(n, 11) / max(at(n, 7), 1.0), " large ones; no place in the table ", at(n, 12), " times");
    }
    print(frames, " frames of ", width, " x ", height, " in ", clock() - start, " s, exposure ", r.last_exposure / 1000.0);
}

// The view so many frames later (or earlier) on the way
fn walked(view: const core::View&, frames: i64) -> core::View {
    var v = view;
    let turn = radians(20.0 / 60.0) as f32;
    for i in 0..abs(frames) {
        let level = normalize(float3 { v.forward.x, 0.0, v.forward.z });
        let a = if frames < 0 { -turn } else { turn };
        v.position += level * (if frames < 0 { -1.5 / 60.0 } else { 1.5 / 60.0 });
        v.forward = float3 { v.forward.x * cos(a) - v.forward.z * sin(a), v.forward.y, v.forward.x * sin(a) + v.forward.z * cos(a) };
    }
    return v;
}

fn write_light(r: const render::Renderer&, reader: const numbers::Reader&, to: const u8[:], number: i64) {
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
    if number >= 0 { format(name, to, "-", number, ".pfm"); } else { format(name, to, ".pfm"); }
    assert(write_file(name, out));
}
