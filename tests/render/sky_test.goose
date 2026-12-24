// tests/render/sky_test.goose (WS6): the game's sky beside the exact one (golden/sky.goose, by tests/render/truth).
import core from "../../src/core";     import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";     import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter"; import logic from "../../src/logic";     import render from "../../src/render";
import .golden.sky;
import .numbers;
import vec;
import std;
import math;

fn main() {
    gfx::headless_width = 64;
    gfx::headless_height = 64;
    assert(gfx::init(true));
    var r = render::Renderer { shows_stand_in: true, .. };
    assert(render::create(r, 64, 64));
    r.fixed_exposure = 1.0e-4;
    let w = world::World { .. };
    let m = matter::Matter { .. };
    let c = logic::Circuit { .. };
    let check = gfx::compute("render/check.comp PASS=0");
    let asked = gfx::buffer(4096 * 16);
    let nothing: u8[] = [];
    var all_off: f32[>..] = [];
    var fine = true;
    for s in 0..5 {
        let rows = sky::SKY[s * 42..(s + 1) * 42];
        r.sun.up = rows[0][0];
        r.sun.around = 25.0;
        r.follows_day = false;
        r.sky_made = false;
        let view = core::View { .. };
        var ways: float4[>..] = [];
        for row in rows {
            let turn = radians(25.0 + row[2]);
            let level = sqrt(1.0 - row[1] * row[1]);
            ways.push(float4 { level * cos(turn), row[1], level * sin(turn), 0.0 });
        }
        gfx::frame_begin();
        render::frame(r, w, m, c, view, 0.0);
        gfx::frame_end();
        gfx::frame_begin();
        gfx::write_buffer(asked, 0, bytes_of(ways));
        gfx::put(39, asked);
        gfx::put(47, r.sky_table);
        gfx::run(check, nothing, 3);
        gfx::barrier();
        let ticket = gfx::read_later(asked, 0, 42 * 16);
        gfx::frame_end();
        var got: float4[>..] = [];
        numbers::read(ticket, got);
        var worst: f32 = 0.0;
        for row, i in rows {
            let exact = 0.2126 * row[3] + 0.7152 * row[4] + 0.0722 * row[5];
            let off = 1000.0 * (0.2627 * got[i].x + 0.6780 * got[i].y + 0.0593 * got[i].z) / exact - 1.0;
            all_off.push(abs(off));
            worst = max(worst, abs(off));
        }
        let sun = render::color_of(render::sunlight(r.sky, r.sun, sin(radians(rows[0][0])))) * 1000.0;
        let known = sky::SUN[s];
        let sun_off = render::brightness(sun) / (0.2126 * known[0] + 0.7152 * known[1] + 0.0722 * known[2]) - 1.0;
        print("sun at ", rows[0][0], " degrees: worst part of the sky off by ", worst, "; sunlight ", render::brightness(sun), " lux, off by ", sun_off);
        fine = fine && worst < 0.2 && abs(sun_off) < 0.006;
    }
    var near = 0;
    for v in all_off { if v < 0.05 { near += 1; } }
    print(near, " of ", all_off.len, " places within 5 parts in 100 of the exact sky");
    assert(fine && near * 100 >= all_off.len * 80);
}
