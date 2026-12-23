// tests/render/display_test.goose (WS6): what the screen shows of a light, as the graphics chip finds it, against Specter's own answers.
import core from "../../src/core";     import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";     import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter"; import logic from "../../src/logic";     import render from "../../src/render";
import .golden.specter;
import .numbers;
import vec;
import std;
import math;

fn main() {
    gfx::headless_width = 64;
    gfx::headless_height = 64;
    assert(gfx::init(true));
    let check = gfx::compute("render/check.comp PASS=2");
    let how = render::ScreenLook { lively: 0.0 };                      // (Specter's own function is without that)
    let nothing: u8[] = [];
    var worst = 0.0;
    var many = 0;
    var i = 0;
    while i < specter::SHOWN.len {
        // All rows in a line with the same white
        let row = specter::SHOWN[i];
        let first = i;
        var questions: float4[>..] = [];
        let white = render::white_for(1.0 / row[3] * render::shown(row[3] * render::USUAL));
        assert(abs(white / row[3] - 1.0) < 1.0e-3);
        let dim = render::shown(row[3] * render::USUAL);
        while i < specter::SHOWN.len && specter::SHOWN[i][3] == row[3] {
            let q = specter::SHOWN[i];
            questions.push(float4 { q[4] * dim, q[5] * dim, q[6] * dim, 0.0 });          // (light comes as the exposure has it)
            i += 1;
        }
        let state = gfx::buffer(render::size_of_showing());
        let asked = gfx::buffer(4096 * 16);
        let all = [render::showing(float3 { row[0], row[1], row[2] }, white, how)];
        gfx::frame_begin();
        gfx::write_buffer(state, 0, bytes_of(all));
        gfx::write_buffer(asked, 0, bytes_of(questions));
        gfx::put(39, state);
        gfx::put(38, asked);
        gfx::run(check, nothing, (questions.len as u32 + 15) / 16);
        gfx::barrier();
        let ticket = gfx::read_later(asked, 0, 16 * questions.len as u64);
        gfx::frame_end();
        var got: float4[>..] = [];
        numbers::read(ticket, got);
        for k in first..i {
            let s = specter::SHOWN[k];
            let g = got[k - first];
            for v, c in [g.x, g.y, g.z] {
                let off = abs(v - s[7 + c]);
                if off > 0.004 { print("white of ", s[3], " cd/m2, colour ", s[4], " ", s[5], " ", s[6], ": ", v, " where Specter shows ", s[7 + c]); }
                worst = max(worst, off);
                many += 1;
            }
        }
    }
    print(many, " numbers, worst off by ", worst, " where 1 is the screen's white");
    assert(many == 165 && worst < 0.004);
}
