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
        for v in light::gather(p, 0, nm, 4, matter::matters[0], double3 { 0.0, 1.0, 0.0 }, double3 { 0.0, -1.0, 0.0 }) { sum += v * PI / 800.0; }
    }
    let back, other = matter::boundary(sin(up), 1.0, 1.5168);
    near("sun through a pane, on level ground", sum, sin(up) * (1.0 - back) / (1.0 + back), 0.008);
    near("  all light is accounted for", (light::told[1] + light::told[2] + light::told[3]) / light::told[0], 1.0, 0.000001);
    light::reach = 0.004;
}

// Suns that stand everywhere in the sky, one after the other, must add up to the light of an even sky. The even sky is
// found from the eye alone, a sun's light partly from the sun: so light that is counted twice, or never, shows.
struct Suns { sums: f64[] }

let LOOKS = [double3 { 0.35, 0.0, 0.5 }, double3 { 0.3, 0.0, 1.35 }, double3 { -0.05, 0.25, 1.35 }, double3 { -0.65, 0.7, -1.1 },
             double3 { 1.75, 0.3, -0.9 }, double3 { -0.25, 0.0, 0.95 }];
let BATCHES = 10;

thread_fn suns(seed: u64, count: i64) {
    var r = rng { seed };
    var sums: f64[>..] = [];
    for b in BATCHES {
        var sum = [0.0; 6];
        for i in count {
            let up = (i + rand_flt(r)) / count;
            let turn = TAU * rand_flt(r);
            bare_sun(double3 { sqrt(1.0 - up * up) * cos(turn), up, sqrt(1.0 - up * up) * sin(turn) });
            light::send(r, 12000);
            for to, k in LOOKS {
                let way = normalize(to - scenes::eye.at);
                for n in 24 {
                    for v in light::follow(r, scenes::eye.at, way, light::four(rand_flt(r))) { sum[k] += v * TAU / (4.0 * 24.0 * count); }
                }
            }
        }
        for v in sum { sums.push(v); }
    }
    qput(Suns { sums: copy(sums) });
}

fn suns_everywhere(r: rng&) {
    empty();
    bare_sun(double3 { 0.7, 0.5, 0.4 });
    for &c in air::plain { c = 0.0; }
    for &c in air::hazy { c = 0.0; }
    scenes::things();
    light::reach = 0.012;
    for i in 4 { thread_spawn(suns, 7777 * (i as u64 + 1), 150); }
    var found: f64[>..] = [];
    for i in 4 { let got = qget<Suns>(); for v in got.sums { found.push(v); } }
    light::reach = 0.004;
    air::even = 1.0;
    let names = ["stone beside the glass ball", "stone beside the copper ball", "copper ball", "red box", "blue box", "stone beside the gem"];
    for to, k in LOOKS {
        var even = 0.0;
        let N = 60000;
        for n in N {
            for v in light::follow(r, scenes::eye.at, normalize(to - scenes::eye.at), light::four(rand_flt(r))) { even += v / (4.0 * N); }
        }
        var sum = 0.0;
        var squares = 0.0;
        let all = 4 * BATCHES;
        for b in all { let v = found[b * 6 + k] / even; sum += v / all; squares += v * v / all; }
        let doubt = sqrt(max(0.0, squares - sum * sum) / all);
        near(str("suns everywhere beside an even sky, ", names[k], " (+- ", doubt, ")"), sum, 1.0, 0.012 + 2.5 * doubt);
    }
    air::even = -1.0;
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
struct Met { job: i64, mean: f64, doubt: f64 }

let WAYS = [[80.0, 90.0], [45.0, 180.0], [30.0, 60.0], [8.0, 120.0], [2.0, 90.0]];
let WAVES = [430.0, 550.0, 650.0];

fn looking(ways: f64[2]) -> double3 {
    let e = radians(ways[0]);
    let a = radians(ways[1]);
    return double3 { cos(e) * cos(a), sin(e), cos(e) * sin(a) };
}

// Every fourth of 30 jobs: a way, a wavelength, and whether light is scattered once or at will
thread_fn meet_light(seed: u64, first: i64, paths: i64) {
    var r = rng { seed };
    for k in 30 {
        if k % 4 != first { continue; }
        var sum = 0.0;
        var squares = 0.0;
        for i in paths {
            let v = wander(r, looking(WAYS[k / 6]), WAVES[k / 2 % 3], if k % 2 == 0 { 1 } else { 1000 });
            sum += v;
            squares += v * v;
        }
        let mean = sum / paths;
        qput(Met { k, mean, sqrt(max(0.0, squares / paths - mean * mean) / paths) / mean });
    }
}

fn sky_by_wandering() {
    for up in [50.0, 10.0] {
        let e = radians(up);
        let sun = double3 { cos(e), sin(e), 0.0 };
        air::prepare(sun, false);
        for i in 4 { thread_spawn(meet_light, 424242 * (i as u64 + 1), i, 40000); }
        var met = [Met { 0, 0.0, 0.0 }; 30];
        for i in 30 { let m = qget<Met>(); met[m.job] = m; }
        for often in 2 {
            if often == 1 { air::prepare(sun, true); }
            for ways, w in WAYS {
                var line: u8[>..] = [];
                var off = 0.0;
                for nm, n in WAVES {
                    let m = met[w * 6 + n * 2 + often];
                    let ratio = air::sky(looking(ways), nm) / m.mean;
                    format(line, " ", nm as i64, " nm ");
                    format_flt(line, ratio, 3);
                    format(line, " (+-");
                    format_flt(line, m.doubt, 3);
                    format(line, ")");
                    off = max(off, abs(ratio - 1.0) - 2.5 * m.doubt);
                }
                let ok = off < 0.02;
                if !ok { good = false; }
                print(if ok { "ok   " } else { "BAD  " }, if often == 0 { "scattered once" } else { "scattered at will" }, ", sky beside wandering light, sun ", up, " up, looking ", ways[0], " up and ", ways[1], " around:", line);
            }
        }
    }
}

// Water with waves: rays meet it where a slow search finds it, and it lets through what Fresnel's equations say at each place
fn waves(r: rng&) {
    empty();
    let up = double3 { 0.0, 1.0, 0.0 };
    let floor_ = matter::matt_even(0.5);
    let water = matter::clear([1.33; tables::COUNT], [0.0; tables::COUNT]);
    shapes::half(up, up * -1.0);
    shapes::body(floor_, double3_0, -1.0);
    shapes::wavy(0.0);
    shapes::half(-up, up * -1.1);
    for way in [double3 { 1.0, 0.0, 0.0 }, double3 { 0.0, 0.0, 1.0 }] { shapes::half(way, way * 3.0); shapes::half(-way, way * -3.0); }
    shapes::body(water, up * -0.5, 4.5);
    shapes::seconds = 7.3;
    fn over(p: double3) -> f64 { return p.y - shapes::water(p.x, p.z); }
    var missed = 0;
    var off = 0.0;
    var met_it = 0;
    for i in 3000 {
        let o = double3 { 4.0 * rand_flt(r) - 2.0, 0.6 * rand_flt(r) - 0.3, 4.0 * rand_flt(r) - 2.0 };
        let d = normalize(double3 { rand_flt(r) - 0.5, (rand_flt(r) - 0.5) * (if i % 3 == 0 { 0.1 } else { 1.0 }), rand_flt(r) - 0.5 });
        let t, part, inside = shapes::meet(shapes::bodies[1], o, d);
        // The slow search: a step every tenth of a millimetre, as far as 1.5 m
        let under = over(o) <= 0.0;
        var slow: f64 = INF;
        for k in 1..15000 { let p = o + d * (k * 1.0e-4); if p.y < -1.1 || abs(p.x) > 3.0 || abs(p.z) > 3.0 { break; } if (over(p) <= 0.0) != under { slow = k * 1.0e-4; break; } }
        if t < 1.5 && shapes::parts[part].kind == shapes::WAVY { met_it++; off = max(off, abs(over(o + d * t))); if inside != under { missed++; } }
        if slow < INF && t > slow + 1.0e-9 { missed++; }                         // (a nearer one than the slow search finds may be thinner than its step)
    }
    near("waves: rays that went past them, of 3000", missed, 0.0, 0.0);
    near("  how far from the surface the places are, in metres", off, 0.0, 1.0e-9);
    near("  share of the rays that met them", met_it / 3000.0, 0.5, 0.35);
    let s = normalize(double3 { -0.42, 0.74, -0.525 });
    let a, b = ways::across(s);
    light::told = [0.0; 4];
    var through = 0.0;
    let many = 200000;
    for i in many {
        let start = a * (2.0 * rand_flt(r) - 1.0) + b * (2.0 * rand_flt(r) - 1.0) + s * 5.0;
        let t, part, inside = shapes::meet(shapes::bodies[1], start, -s);
        let p = start - s * t;
        let back, other = matter::boundary(dot(shapes::water_normal(p.x, p.z), s), 1.0, 1.33);
        through += (1.0 - back) / many;
        light::fly(r, start, -s, 550.0, 1.0, -1);
    }
    near("  light that lands below them, beside Fresnel's equations", light::told[1] / light::told[0] / through, 1.0, 0.001);
    near("  all light is accounted for", (light::told[1] + light::told[2] + light::told[3]) / light::told[0], 1.0, 1.0e-6);
    // A floor that lies in the water gets what the water leaves of the light on its way down, and no more
    let takes = 0.7;
    matter::rows[matter::matters[water].first + 1] = [takes; tables::COUNT];
    light::told = [0.0; 4];
    var left = 0.0;
    for i in many {
        let start = a * (2.0 * rand_flt(r) - 1.0) + b * (2.0 * rand_flt(r) - 1.0) + s * 5.0;
        let t, part, inside = shapes::meet(shapes::bodies[1], start, -s);
        let p = start - s * t;
        let n = shapes::water_normal(p.x, p.z);
        let cosine = dot(n, s);
        let back, other = matter::boundary(cosine, 1.0, 1.33);
        let d = normalize(-s / 1.33 + n * (cosine / 1.33 - other));
        left += (1.0 - back) * exp(takes * (p.y + 1.0) / d.y) / many;
        light::fly(r, start, -s, 550.0, 1.0, -1);
    }
    near("  light on a floor in water that takes some of it", light::told[1] / light::told[0] / left, 1.0, 0.002);
    near("  all light is accounted for", (light::told[1] + light::told[2] + light::told[3]) / light::told[0], 1.0, 1.0e-6);
    shapes::seconds = 0.0;
}

// Suns everywhere in the sky, one after the other, are an even sky, for a floor under water too: with clear water over a floor
// that gives back half, seen from the air. An even sky needs no photons, so it knows nothing of what becomes of theirs.
fn suns_over_water(r: rng&) {
    fn seen_of_floor(r: rng&, many: i64) -> f64 {
        var sum = 0.0;
        for i in many {
            let o = double3 { rand_flt(r) - 0.5, 1.0, rand_flt(r) - 0.5 };
            sum += light::follow(r, o, normalize(double3 { 0.3, -1.0, 0.2 }), [550.0; 4])[0] / many;
        }
        return sum;
    }
    empty();
    let up = double3 { 0.0, 1.0, 0.0 };
    let floor_ = matter::matt_even(0.5);
    let water = matter::clear([1.33; tables::COUNT], [0.0; tables::COUNT]);
    shapes::half(up, up * -1.0);
    shapes::body(floor_, double3_0, -1.0);
    shapes::wavy(0.0);
    shapes::half(-up, up * -1.1);
    for way in [double3 { 1.0, 0.0, 0.0 }, double3 { 0.0, 0.0, 1.0 }] { shapes::half(way, way * 1.4); shapes::half(-way, way * -1.4); }
    shapes::body(water, up * -0.5, 2.1);
    bare_sun(up);
    for &c in air::plain { c = 0.0; }
    for &c in air::hazy { c = 0.0; }
    air::even = 1.0;
    let wanted = seen_of_floor(r, 200000);
    air::even = -1.0;
    let far = light::reach;
    light::reach = 0.03;
    var all = 0.0;
    let suns = 100;
    for i in suns {                                // evenly in the sky's half ball, each as strong as its share of an even sky of 1
        let high = (i + 0.5) / suns;
        let turn = TAU * fract(i * 0.6180339887498949);
        let flat = sqrt(1.0 - high * high);
        bare_sun(double3 { flat * cos(turn), high, flat * sin(turn) });
        for &v in air::sun_here { v = TAU / suns; }
        light::send(r, 50000);
        all += seen_of_floor(r, 3000);
    }
    light::reach = far;
    near("a floor under water, lit by suns everywhere beside an even sky", all / wanted, 1.0, 0.03);
}

fn run() -> bool {
    var r = rng { 12345 };
    suns_everywhere(r);
    sky_by_wandering();
    colors();
    prism(r);
    ball_lens(r);
    shadow_edge(r);
    white_room(r);
    pane(r);
    waves(r);
    suns_over_water(r);
    sunlight(r);
    print(if good { "all checks passed" } else { "SOME CHECKS FAILED" });
    return good;
}
