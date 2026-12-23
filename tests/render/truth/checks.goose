// The truth renderer against numbers that are known without any renderer.
namespace checks;

import std;
import math;
import vec;
import tables;
import air;
import matter;
import shapes;
import light;
import scenes;
import ways;

var good = true;

fn near(what: const u8[:], value: f64, wanted: f64, within: f64) {
    let ok = abs(value - wanted) <= within;
    if !ok { good = false; }
    print(if ok { "ok   " } else { "BAD  " }, what, ": ", value, ", must be ", wanted, " to ", within);
}

fn empty() {
    shapes::parts.clear();
    shapes::bodies.clear();
    matter::rows.clear();
    matter::matters.clear();
    light::forget();
    light::told = [0.0; 4];
    air::even = -1.0;
}

// A sun without air, as strong as 1 at every wavelength
fn bare_sun(way: double3) {
    air::sun_way = normalize(way);
    for &v in air::sun_here { v = 1.0; }
}

fn lux(table: const f64[:]) -> f64 {
    var sum = 0.0;
    for i in tables::COUNT { sum += table[i] * tables::CIE_Y[i]; }
    return 683.0 * tables::STEP * sum;
}

// What falls on level ground from the sky without the sun, in lux
fn sky_lux() -> f64 {
    var sum = 0.0;
    for i in 90 {
        for j in 180 {
            let up = (i + 0.5) / 90.0;               // even in the sine
            let turn = TAU * (j + 0.5) / 180.0;
            let flat = sqrt(1.0 - up * up);
            let way = double3 { flat * cos(turn), up, flat * sin(turn) };
            for w in 35 {
                let nm = 385.0 + 10.0 * w;
                sum += air::sky(way, nm) * air::at(tables::CIE_Y, nm) * up;
            }
        }
    }
    return 683.0 * 10.0 * sum * TAU / (90.0 * 180.0);
}

fn sunlight(r: rng&) {
    near("sun outside the air, lux", lux(tables::SUN), 134000.0, 1500.0);
    empty();
    scenes::sun_at(60.0, 0.0);
    let sun = lux(air::sun_here) * sin(radians(60.0));
    let sky = sky_lux();
    print("     sun 60 degrees up: ", sun, " lux on level ground from the sun, ", sky, " from the sky");
    // The illuminating engineers' clear day (IES, RP-21): 133,100 exp(-0.21 / sin h) sin h, and 800 + 15,500 sqrt(sin h)
    near("  sun beside the engineers' clear day", sun / (133100.0 * exp(-0.21 / sin(radians(60.0))) * sin(radians(60.0))), 1.0, 0.12);
    near("  sky beside the engineers' clear day", sky / (800.0 + 15500.0 * sqrt(sin(radians(60.0)))), 1.0, 0.25);
    // And the paths from the eye must find the same light on white ground
    scenes::ground(matter::matt_even(1.0));
    var sum = 0.0;
    let N = 400000;
    for i in N {
        let nm = light::four(fract(i * 0.6180339887498949));
        sum += light::seen(light::follow(r, double3 { 0.0, 1.0, 0.0 }, normalize(double3 { 0.3, -1.0, 0.1 }), nm), nm).y;
    }
    near("  what a path finds beside that", sum / N * PI / (sun + sky), 1.0, 0.005);
}

fn white_room(r: rng&) {
    empty();
    air::even = 1.0;
    let nothing = [0.0; tables::COUNT];
    let white = matter::matt_even(1.0);
    scenes::ground(white);
    shapes::add_ball(white, double3 { -0.5, 0.5, 0.0 }, 0.5);
    shapes::add_ball(matter::clear(tables::FLINT_N, nothing), double3 { 0.55, 0.501, 0.0 }, 0.5);
    var sum = 0.0;
    let N = 400000;
    for i in N {
        let to = double3 { 2.4 * rand_flt(r) - 1.2, 1.2 * rand_flt(r) - 0.1, 0.0 };
        let nm = light::four(rand_flt(r));
        let got = light::follow(r, double3 { 0.0, 0.7, 4.0 }, normalize(to - double3 { 0.0, 0.7, 4.0 }), nm);
        for v in got { sum += v / 4.0; }
    }
    near("white room", sum / N, 1.0, 0.005);
}

// Newton's prism, standing in light that meets its first side at 49.3 degrees
fn prism(r: rng&) {
    let lines = [486.13, 587.56, 656.27];
    let known = [1.522376, 1.516800, 1.514322];          // Schott's N-BK7 at those
    let apex = radians(60.0);
    let meets = radians(49.3);
    for nm, i in lines {
        empty();
        let glass = matter::clear(tables::CROWN_N, tables::CROWN_TAKES);
        // First side faces -x turned by `meets`; the light goes along +x
        let first = double3 { -cos(meets), 0.0, sin(meets) };
        let turn = atan2(first.z, first.x);
        let second = double3 { cos(turn + PI - apex), 0.0, sin(turn + PI - apex) };
        let other = double3 { cos(turn - PI + apex), 0.0, sin(turn - PI + apex) };
        let middle = double3 { 0.0, 0.0, 0.0 };
        for way in [first, second, other] { shapes::half(way, middle + way * 0.01); }
        shapes::half(double3 { 0.0, 1.0, 0.0 }, double3 { 0.0, 1.0, 0.0 });
        shapes::half(double3 { 0.0, -1.0, 0.0 }, double3 { 0.0, -1.0, 0.0 });
        shapes::body(glass, middle, 2.0);
        // A wall 1000 m away all around: a bar seen from within does not stop light, so a far plane for each side
        let white = matter::matt_even(1.0);
        shapes::half(double3 { -1.0, 0.0, 0.0 }, double3 { 1000.0, 0.0, 0.0 });
        shapes::body(white, middle, -1.0);
        let bends = asin(known[i] * sin(apex - asin(sin(meets) / known[i]))) + meets - apex;
        var sum = 0.0;
        var many = 0;
        for k in 400 {
            let before = light::photons.len;
            light::fly(r, double3 { -1.0, 0.0, 0.004 * rand_flt(r) - 0.002 }, double3 { 1.0, 0.0, 0.0 }, nm, 1.0, 0);
            if light::photons.len > before {
                let p = light::photons[before].p;
                let angle = abs(atan2(p.z, p.x));
                if abs(angle - bends) < radians(3.0) { sum += angle; many++; }
            }
        }
        near(str("prism turns ", nm, " nm, degrees (", many, " photons)"), degrees(sum / max(many, 1)), degrees(bends), 0.002);
    }
}

fn ball_lens(r: rng&) {
    empty();
    let glass = matter::clear(tables::CROWN_N, tables::CROWN_TAKES);
    let R = 0.5;
    shapes::add_ball(glass, double3 { 0.0, 0.0, 0.0 }, R);
    shapes::half(double3 { -1.0, 0.0, 0.0 }, double3 { 1.0, 0.0, 0.0 });
    shapes::body(matter::matt_even(1.0), double3 { 0.0, 0.0, 0.0 }, -1.0);
    let n = 1.51680;
    var focus = 0.0;
    for k in 200 {
        light::forget();
        light::fly(r, double3 { -2.0, 0.002, 0.0 }, double3 { 1.0, 0.0, 0.0 }, 587.56, 1.0, 0);
        if light::photons.len == 1 && abs(light::photons[0].p.y) < 0.002 { focus = 1.0 / (1.0 - light::photons[0].p.y / 0.002); break; }
    }
    near("ball lens, metres to its focus", focus, n * R / (2.0 * (n - 1.0)), 0.0003);
}

fn shadow_edge(r: rng&) {
    empty();
    let tall = 2.0;
    let up = radians(35.0);
    bare_sun(double3 { cos(up), sin(up), 0.0 });
    let white = matter::matt_even(1.0);
    scenes::ground(white);
    shapes::add_box(white, double3 { 0.5, tall / 2.0, 0.0 }, double3 { 1.0, tall, 50.0 }, 0.0);
    let radius = asin(air::SUN_RADIUS);
    let lit = 0.0;
    fn shows(r: rng&, x: f64) -> f64 {
        var open = 0;
        for i in 40000 {
            let s, part = light::toward_sun(r);
            if !shapes::blocked(double3 { x, 0.0, 0.0 }, s) { open++; }
        }
        return open / 40000.0;
    }
    let begins = -tall / tan(up + radius);
    let ends = -tall / tan(up - radius);
    near("shadow edge, all dark where it begins", shows(r, begins + 0.0001), 0.0, 0.0002);
    near("shadow edge, half the sun in the middle", shows(r, -tall / tan(up)), 0.5, 0.01);
    near("shadow edge, all lit where it ends", shows(r, ends - 0.0001), 1.0, 0.0002);
    print("     that edge is ", (begins - ends) * 1000.0, " mm wide");
}

// Light through a pane onto the ground: what is gathered there must be what a pane lets through
fn pane(r: rng&) {
    empty();
    let up = radians(50.0);
    bare_sun(double3 { cos(up), sin(up), 0.0 });
    let nothing = [0.0; tables::COUNT];
    scenes::ground(matter::matt_even(1.0));
    shapes::add_box(matter::clear(tables::CROWN_N, nothing), double3 { 0.0, 0.1, 0.0 }, double3 { 1.0, 0.02, 1.0 }, 0.0);
    light::reach = 0.02;
    light::send(r, 6000000);
    var sum = 0.0;
    let nm: light::Four = [420.0, 500.0, 587.56, 660.0];
    for i in 200 {
        let p = double3 { 0.3 * rand_flt(r) - 0.25, 0.0, 0.4 * rand_flt(r) - 0.2 };
        for v in light::gather(p, 0, nm, 4) { sum += v / 800.0; }
    }
    let back, other = matter::boundary(sin(up), 1.0, 1.5168);
    near("sun through a pane, on level ground", sum, sin(up) * (1.0 - back) / (1.0 + back), 0.008);
    near("  all light is accounted for", (light::told[1] + light::told[2] + light::told[3]) / light::told[0], 1.0, 0.000001);
    light::reach = 0.004;
}

fn colors() {
    empty();
    for c in [double3 { 0.8, 0.8, 0.78 }, double3 { 0.62, 0.045, 0.035 }, double3 { 0.05, 0.16, 0.5 }, double3 { 0.02, 0.3, 0.05 }] {
        let m = matter::matt(c.x, c.y, c.z);
        var x = 0.0;
        var y = 0.0;
        var z = 0.0;
        var all = 0.0;
        for i in tables::COUNT {
            let v = matter::rows[matter::matters[m].first][i] * tables::D65[i];
            x += v * tables::CIE_X[i];
            y += v * tables::CIE_Y[i];
            z += v * tables::CIE_Z[i];
            all += tables::D65[i] * tables::CIE_Y[i];
        }
        near(str("colour ", c.x, " ", c.y, " ", c.z, " comes back"), length(matter::to_rgb(x / all, y / all, z / all) - c), 0.0, 0.0001);
    }
}

// The sky's light from this way with no table at all: light is followed back through the air from one scattering to the
// next, `times` of them at most
fn wander(r: rng&, way: double3, nm: f64, times: i64) -> f64 {
    let takes = air::takes_at(nm);
    let most = takes.air + takes.haze + takes.ozone * 0.05;
    var p = double3 { 0.0, air::GROUND + 0.000001, 0.0 };
    var d = way;
    var share = 1.0;
    var sum = 0.0;
    var turns = 0;
    while turns < times {
        let h = length(p) - air::GROUND;
        let up = dot(p, d) / length(p);
        let left, ground = air::far(h, up);
        // (the ozone lies high up, where the rest is thin: a bound that holds everywhere)
        let bound = most + takes.ozone;
        let far = -log(1.0 - rand_flt(r)) / bound;
        if far >= left {
            guard ground else { break; }
            p = p + d * left;
            let n = normalize(p);
            p = n * (air::GROUND + 0.000001);
            share *= air::GROUND_ALBEDO;
            let sine = dot(n, air::sun_way);
            let sun, lit = air::to_sun(0.0, sine, 40);
            if lit && sine > 0.0 { sum += share * sine / PI * exp(-air::depth(sun, takes)); }
            d = ways::onward(r, n);
            turns++;
        } else {
            p = p + d * far;
            let there = max(0.0, length(p) - air::GROUND);
            let thin = air::thinned(there);
            let whole = air::depth(thin, takes);
            assert(whole <= bound * 1.000001);
            if rand_flt(r) * bound >= whole { continue; }
            let by_air = thin.air * takes.air;
            let by_haze = thin.haze * takes.haze * air::HAZE_ALBEDO;
            share *= (by_air + by_haze) / whole;
            let c = dot(d, air::sun_way);
            let sun, lit = air::to_sun(there, dot(p, air::sun_way) / length(p), 40);
            if lit {
                sum += share * (by_air * air::air_phase(c) + by_haze * air::haze_phase(c)) / (by_air + by_haze) * exp(-air::depth(sun, takes));
            }
            turns++;
            if rand_flt(r) * (by_air + by_haze) < by_air {
                var turn = 0.0;
                loop {
                    turn = 2.0 * rand_flt(r) - 1.0;
                    if rand_flt(r) * air::air_phase(1.0) < air::air_phase(turn) { break; }
                }
                d = ways::turned(r, d, turn);
            } else {
                let g = air::HAZE_G;
                let q = (1.0 - g * g) / (1.0 - g + 2.0 * g * rand_flt(r));
                d = ways::turned(r, d, clamp((1.0 + g * g - q * q) / (2.0 * g), -1.0, 1.0));
            }
        }
        if share < 0.05 {
            if rand_flt(r) < 0.5 { break; }
            share *= 2.0;
        }
    }
    return sum * air::at(tables::SUN, nm);
}

// The sky's table beside light that wanders, for a high and a low sun. First without what is scattered more than once,
// where both must be the same: that tests the wandering itself.
fn sky_by_wandering(r: rng&, times: i64, within: f64) {
    for up in [50.0, 10.0] {
        scenes::sun_at(up, 0.0);
        if times == 1 { air::fill_sky(false); }
        for ways in [[80.0, 90.0], [45.0, 180.0], [30.0, 60.0], [8.0, 120.0], [2.0, 90.0]] {
            let e = radians(ways[0]);
            let a = radians(ways[1]);
            let way = double3 { cos(e) * cos(a), sin(e), cos(e) * sin(a) };
            var line: u8[>..] = [];
            var off = 0.0;
            for nm in [430.0, 550.0, 650.0] {
                var sum = 0.0;
                var squares = 0.0;
                let N = 30000;
                for i in N { let v = wander(r, way, nm, times); sum += v; squares += v * v; }
                let mean = sum / N;
                let ratio = air::sky(way, nm) / mean;
                format(line, " ", nm as i64, " nm ");
                format_flt(line, ratio, 3);
                format(line, " (+-");
                format_flt(line, sqrt(max(0.0, squares / N - mean * mean) / N) / mean, 3);
                format(line, ")");
                off = max(off, abs(ratio - 1.0));
            }
            let ok = off < within;
            if !ok { good = false; }
            print(if ok { "ok   " } else { "BAD  " }, if times == 1 { "scattered once" } else { "scattered at will" }, ", sky beside wandering light, sun ", up, " up, looking ", ways[0], " up and ", ways[1], " around:", line);
        }
    }
}

fn run() -> bool {
    var r = rng { 12345 };
    sky_by_wandering(r, 1, 0.035);
    sky_by_wandering(r, 1000, 0.045);
    colors();
    prism(r);
    ball_lens(r);
    shadow_edge(r);
    white_room(r);
    pane(r);
    sunlight(r);
    print(if good { "all checks passed" } else { "SOME CHECKS FAILED" });
    return good;
}
