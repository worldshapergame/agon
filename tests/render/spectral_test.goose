// tests/render/spectral_test.goose (WS6): wavelengths, metals, glass, gloss and the eye against what Specter's own code says
// (golden/specter.goose, written by golden/specter.rs).
import core from "../../src/core";     import host from "../../src/host";       import gfx from "../../src/gfx";
import data from "../../src/data";     import world from "../../src/world";     import solid from "../../src/solid";
import matter from "../../src/matter"; import logic from "../../src/logic";     import render from "../../src/render";
import .golden.specter;
import vec;
import std;
import math;

fn near(what: const u8[:], got: f64, wanted: f64, within: f64) {
    if abs(got - wanted) > within { print("BAD ", what, ": ", got, ", Specter says ", wanted); wrong += 1; }
    worst = max(worst, abs(got - wanted) / within);
    count += 1;
}
var wrong = 0;
var count = 0;
var worst = 0.0;
fn done(what: const u8[:]) { print(what, ": ", count, " numbers, worst off by ", worst, " of what is allowed"); count = 0; worst = 0.0; }

fn main() {
    for row in specter::SURFACE {
        let got = render::surface_bands(float3 { row[0], row[1], row[2] });
        for v, i in got { near("surface", v, row[3 + i], 0.004); }          // Specter reads it between the entries of a table
    }
    done("colours of surfaces");
    for row in specter::LIGHT {
        let got = render::light_bands(float3 { row[0], row[1], row[2] });
        for v, i in got { near("light", v / (2.0 * max(row[0..3])), row[3 + i] / (2.0 * max(row[0..3])), 0.004); }
    }
    done("colours of light");
    for row in specter::COLOR {
        var b = render::NONE;
        for i in 0..8 { b[i] = row[i]; }
        let c = render::color_of(b);
        near("red", c.x, row[8], 1.0e-6);
        near("green", c.y, row[9], 1.0e-6);
        near("blue", c.z, row[10], 1.0e-6);
    }
    done("wavelengths to colours");
    for row in specter::METAL {
        let color = float3 { row[0], row[1], row[2] };
        let all = color.x + color.y + color.z;
        for v, i in render::metal_like(color) { near("metal", v, row[3 + i], 0.004); }
        // Specter reads the drop between four brightnesses; the game works it out for the very one
        let place = clamp(all / 0.75 - 1.0, 0.0, 3.0);
        let first = min(floor(place), 2.0);
        let low = render::metal_like_drop(color / all, 0.75 * (first + 1.0));
        let high = render::metal_like_drop(color / all, 0.75 * (first + 2.0));
        for i in 0..8 { near("metal's drop", low[i] + (high[i] - low[i]) * (place - first), row[11 + i], 1.0e-4); }
    }
    done("metal in any colour");
    let measured = [render::SILVER, render::GOLD, render::COPPER, render::ALUMINIUM, render::IRON, render::CHROME, render::TITANIUM, render::BRASS];
    for row in specter::BARE { for v, i in render::metal_back(measured[row[0] as i64], row[1]) { near("measured metal", v, row[2 + i], 2.0e-6); } }
    for row in specter::DROP { for v, i in render::metal_drop(measured[row[0] as i64]) { near("measured metal's drop", v, row[1 + i], 2.0e-5); } }
    done("measured metals");
    for row in specter::FACE {
        near("face", render::dielectric(row[0], row[1]), row[2], 1.0e-6);
        near("face by curves", render::clear_back(row[0], render::straight_of(row[1])), row[3], 1.0e-6);
    }
    for row in specter::INSIDE { near("face from inside", render::dielectric(row[0], 1.0 / row[1]), row[2], 1.0e-6); }
    // (Water is not Specter's: its measurement takes too much blue. These are red, green and blue of daylight behind so many metres by all 71 numbers
    // of Pope and Fry, 1997: tests/render/study/water.py)
    for row in [[1.0, 0.7370, 0.9545, 0.9998], [3.0, 0.3849, 0.8653, 0.9960], [8.0, 0.0116, 0.6704, 0.9753]] {
        var left: render::Bands = [0.0; 8];
        for v, i in render::WATER.takes { left[i] = exp(-v * row[0] as f32); }
        let c = render::color_of(left);
        near("red through water", c.x, row[1], 0.01); near("green through water", c.y, row[2], 0.01); near("blue through water", c.z, row[3], 0.01);
    }
    for row in specter::PARTED { for i in 0..8 { near("index", render::parted(row[0], 1.0, i), row[1 + i], 1.0e-5); } }
    done("clear things");
    // Where the sun stands: seconds from noon to noon, time of day at the start, tick; then what matter::sun_way of WS4 gave for these on 2026-12-24
    for row in [
        [1200.0, 0.35, 0.0, 0.8090169943749475, 0.509036960455127, 0.29389262614623657],
        [1200.0, 0.35, 1.0, 0.8089656973547685, 0.5090980999546991, 0.2939279250527726],
        [1200.0, 0.35, 7000.0, 0.3255681544571569, 0.8188431062190855, 0.4727592877996585],
        [1200.0, 0.35, 30000.0, -0.9945218953682734, -0.09052430460833609, -0.05226423163382654],
        [1200.0, 0.35, 123457.0, 0.39530504031022073, -0.7954875510207566, -0.45927495171883015],
        [1200.0, 0.9, 0.0, -0.5877852522924732, -0.7006292692220366, -0.4045084971874738],
        [1200.0, 0.9, 30000.0, 0.913545457642601, 0.3522442655536469, 0.20336832153790013],
        [600.0, 0.0, 7000.0, 0.9396926207859084, -0.2961981327260238, -0.17101007166283438],
        [600.0, 0.0, 123457.0, 0.4294080598373299, 0.7821167039579547, 0.45155528956782814],
        [0.0, 0.5, 0.0, 6.123233995736766e-17, 0.8660254037844386, 0.5000000000000001],
        [0.0, 0.5, 7000.0, 6.123233995736766e-17, 0.8660254037844386, 0.5000000000000001],
    ] {
        let way = render::sun_of_day(row[0], row[1], row[2] as! i64);
        for i in 0..3 { near("the sun of a day", way[i] as f32, row[3 + i] as f32, 1.0e-7); }
    }
    done("the sun of a day");
    for row in specter::GLOSS { for v, i in render::gloss_entry(row[0] as i64, row[1] as i64) { near("gloss", v, row[2 + i], 0.004); } }
    done("rough faces");
    // An eye that comes from the sun into the shade, then into a dark room
    var e = render::Eye { .. };
    let speeds = render::Sight { .. };
    let each = (render::METER_BRIGHTEST - render::METER_DARKEST) / (render::METER_STEPS - 2.0);
    fn step(cd: f32, each: f32) -> i64 { return clamp(floor((log2(cd) - render::METER_DARKEST) / each + 1.0) as i64, 0, 127); }
    for row in specter::EYE {
        var counts: u32[1024] = [0; 1024];
        let shares: f32[3] = [0.18, 0.5, 0.05];
        let many: u32[3] = [500, 300, 200];
        for share, i in shares { counts[step(row[0] * share, each)] += many[i]; }
        counts[128 + step(row[0], each)] = 800;
        counts[128 + step(row[0] * 0.1, each)] = 200;
        for i in 0..60 { render::see(e, counts, 1.0 / 60.0, speeds); }
        near("eye", render::exposure(e) / row[1], 1.0, 0.001);
        near("eye wants", render::exposure_wanted(e) / row[2], 1.0, 0.001);
    }
    done("the eye");
    assert(wrong == 0);
}
