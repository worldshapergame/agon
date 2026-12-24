// tests/render/optics_test.goose (WS6): the graphics chip's metals, clear faces and rough faces against the Goose functions,
// which spectral_test.goose holds against Specter.
import core from "../../src/core";     import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";     import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter"; import logic from "../../src/logic";     import render from "../../src/render";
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
    let metals = [render::SILVER, render::GOLD, render::COPPER, render::IRON];
    for m in metals { r.look_list.push(render::look_metal(m, 0.4)); }
    r.look_list.push(render::look_clear(render::WATER));
    r.look_list.push(render::look_clear(render::DIAMOND));
    r.look_list.push(render::look_polished(float3 { 0.6, 0.2, 0.1 }, 1.5, 0.3));
    let w = world::World { .. };
    let m = matter::Matter { .. };
    let c = logic::Circuit { .. };
    let view = core::View { .. };
    gfx::frame_begin();
    render::frame(r, w, m, c, view, 0.0);
    gfx::frame_end();
    let cosines: f32[6] = [0.02, 0.1428, 0.3, 0.55, 0.8, 1.0];
    var questions: float4[>..] = [];
    for what in 0..5 { for look in 0..7 { for cosine in cosines {
        questions.push(float4 { look, cosine, what, 1.5 });
        questions.push(float4 { 0.0, 0.0, 0.0, 0.0 });
    } } }
    let asked = gfx::buffer(4096 * 16);
    let nothing: u8[] = [];
    let check = gfx::compute("render/check.comp PASS=1");
    gfx::frame_begin();
    gfx::write_buffer(asked, 0, bytes_of(questions));
    gfx::put(39, asked);
    gfx::put(46, r.gloss);
    gfx::run(check, nothing, (questions.len as u32 + 15) / 16);
    gfx::barrier();
    let ticket = gfx::read_later(asked, 0, 16 * questions.len as u64);
    gfx::frame_end();
    var got: float4[>..] = [];
    numbers::read(ticket, got);
    // The same in Goose
    fn schlicked(k: const render::Look&, cosine: f32) -> render::Bands {
        if k.metal < 0.5 { return [render::clear_back(cosine, k.straight); 8]; }
        var b = render::NONE;
        for i in 0..8 { b[i] = render::schlick(cosine, k.give[i]) - k.more[i] * k.give[i] * render::hoffman_term(cosine); }
        return b;
    }
    fn between(rough: f32, cosine: f32) -> f32[4] {                    // the table of rough faces, as a texture is read
        let x = sqrt(cosine) * 31.0;
        let y = rough * 31.0;
        let i = min(floor(x), 30.0);
        let j = min(floor(y), 30.0);
        var sum: f32[4] = [0.0; 4];
        for n in 0..4 {
            let part = (if n % 2 == 1 { x - i } else { 1.0 - x + i }) * (if n / 2 == 1 { y - j } else { 1.0 - y + j });
            sum = sum + render::gloss_entry(j as i64 + n / 2, i as i64 + n % 2) * part;
        }
        return sum;
    }
    fn all_around(k: const render::Look&, cosine: f32) -> render::Bands {
        let t = between(k.rough, cosine);
        if k.metal < 0.5 { return [k.straight * t[0] + render::flattest(k.straight) * (t[1] + k.hoffman * t[2] + k.besides * t[3]); 8]; }
        var b = render::NONE;
        for i in 0..8 { b[i] = k.give[i] * t[0] + t[1] - k.more[i] * k.give[i] * t[2]; }
        return b;
    }
    fn index(k: const render::Look&) -> render::Bands { var b = render::NONE; for i in 0..8 { b[i] = render::parted(k.index, k.parts, i); } return b; }
    fn matt(k: const render::Look&, cosine: f32) -> render::Bands { if k.metal >= 1.0 { return render::NONE; } return k.give * (render::ONES - all_around(k, cosine)); }
    var worst: f32[5] = [0.0; 5];
    for i in 0..questions.len / 2 {
        let q = questions[2 * i];
        let k = r.look_list[q.x as! i64];
        let wanted = if q.z < 0.5 { schlicked(k, q.y) } else if q.z < 1.5 { all_around(k, q.y) } else if q.z < 2.5 { [render::dielectric(q.y, q.w); 8] }
            else if q.z < 3.5 { index(k) } else { matt(k, q.y) };
        let a = got[2 * i];
        let b = got[2 * i + 1];
        let mine: render::Bands = [a.x, a.y, a.z, a.w, b.x, b.y, b.z, b.w];
        for n in 0..8 { worst[q.z as! i64] = max(worst[q.z as! i64], abs(mine[n] - wanted[n])); }
    }
    print("off by at most: one mirror ", worst[0], ", all around ", worst[1], ", glass ", worst[2], ", index ", worst[3], ", matt ", worst[4]);
    assert(max(worst) < 0.003);
}
