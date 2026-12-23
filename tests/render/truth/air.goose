// What the sun and the air send down, by wavelength: the truth that the game's sky is measured with.
//
// Air, haze and ozone as Hillaire has them (A Scalable and Production Ready Sky and Atmosphere Rendering Technique,
// EGSR 2020). Light that is scattered once is followed exactly; all that is scattered more often comes from his table.
// Lengths in here are kilometres, y is up, the eye is at the ground. Light is in watts per square metre and nanometre.
namespace air;

import std;
import math;
import vec;
import tables;

let GROUND = 6360.0;
let TOP = 6460.0;
// How high air and haze go before they are thinner by e. The air's is what makes its known depth straight up (0.097 at
// 550 nm) out of its known density at the ground.
let AIR_HEIGHT = 8.43;
let HAZE_HEIGHT = 1.2;
let AIR_MOLECULES = 2.546899e19;          // in a cubic centimetre at the ground: 15 C, 1013.25 hPa
let OZONE_MOLECULES = 5.374e12;           // and of ozone at 25 km, thinning out to none at 10 and at 40: 300 Dobson units
// A clear day's haze: depth straight up at 550 nm, how that grows towards blue, how much of what it meets it scatters
// and how far forward (AERONET's land aerosols, Dubovik et al. 2002)
let HAZE_DEPTH = 0.06;
let ANGSTROM = 1.3;
let HAZE_ALBEDO = 0.9;
let HAZE_G = 0.7;
let GROUND_ALBEDO = 0.3;
// The sun's radius in the sky: 0.26656 degrees
let SUN_RADIUS = 0.0046524;

let WAVES = 36;                           // the sky is kept every 10 nm
let ROWS = 49;                            // by height, close together at the horizon
let AROUND = 33;                          // and by the way around from the sun's, close together there
let HEIGHTS = 16;
let SUNS = 17;
let SUN_REACH = 0.24;                     // how far from the sun's own the cosines of the many-times table go

struct Columns { air: f64, haze: f64, ozone: f64 }

var takes: Columns[WAVES] = [Columns { 0.0, 0.0, 0.0 }; WAVES];    // what a kilometre at the ground takes
var often: f64[HEIGHTS * SUNS * WAVES] = [0.0; HEIGHTS * SUNS * WAVES];
var plain: f64[ROWS * AROUND * WAVES] = [0.0; ROWS * AROUND * WAVES];   // the sky but for what the haze scattered once
var hazy: f64[ROWS * AROUND * WAVES] = [0.0; ROWS * AROUND * WAVES];    // that, before its phase
var sun_here: f64[tables::COUNT] = [0.0; tables::COUNT];                // the sun after the air, on a surface facing it
var sun_way = double3 { 0.0, 1.0, 0.0 };
var even = -1.0;                          // from 0 on: no sun, and this much light from everywhere, to test with

fn at(table: const f64[:], nm: f64) -> f64 {
    let x = clamp((nm - tables::FIRST) / tables::STEP, 0.0, tables::COUNT - 1.0001);
    let i = x as i64;
    let f = x - i;
    return table[i] * (1.0 - f) + table[i + 1] * f;
}

fn wave(i: i64) -> f64 { tables::FIRST + 10.0 * i }

fn takes_at(nm: f64) -> Columns {
    Columns { at(tables::AIR, nm) * AIR_MOLECULES * 1.0e5, HAZE_DEPTH / HAZE_HEIGHT * pow(nm / 550.0, -ANGSTROM),
              at(tables::OZONE, nm) * OZONE_MOLECULES * 1.0e5 }
}

fn depth(c: Columns, t: Columns) -> f64 { c.air * t.air + c.haze * t.haze + c.ozone * t.ozone }

fn thinned(h: f64) -> Columns {
    Columns { exp(-h / AIR_HEIGHT), exp(-h / HAZE_HEIGHT), max(0.0, 1.0 - abs(h - 25.0) / 15.0) }
}

// How far from height `h` along a way of this sine it is to the top, or to the ground if that comes first
fn far(h: f64, up: f64) -> f64, bool {
    let r = GROUND + h;
    let bend = r * r * (up * up - 1.0);
    if up < 0.0 && bend + GROUND * GROUND >= 0.0 { return max(0.0, -r * up - sqrt(bend + GROUND * GROUND)), true; }
    return sqrt(max(0.0, bend + TOP * TOP)) - r * up, false;
}

fn height_after(h: f64, up: f64, t: f64) -> f64 {
    let r = GROUND + h;
    return max(0.0, sqrt(r * r + t * t + 2.0 * r * t * up) - GROUND);
}

// What lies along that way, as kilometres of what there is at the ground
fn columns(h: f64, up: f64, length: f64, steps: i64) -> Columns {
    var sum = Columns { 0.0, 0.0, 0.0 };
    for i in steps {
        let s = (i + 0.5) / steps;
        sum += thinned(height_after(h, up, length * s * s)) * (2.0 * s * length / steps);
    }
    return sum;
}

// What the sun's light has behind it at height `h` where it stands at this sine; none gets there from below the ground
fn to_sun(h: f64, up: f64, steps: i64) -> Columns, bool {
    let length, blocked = far(h, up);
    if blocked { return Columns { 0.0, 0.0, 0.0 }, false; }
    return columns(h, up, length, steps), true;
}

fn air_phase(c: f64) -> f64 { 3.0 / (16.0 * PI * 1.0284) * (1.0426 + 0.9858 * c * c) }
fn haze_phase(c: f64) -> f64 { (1.0 - HAZE_G * HAZE_G) / (4.0 * PI * pow(1.0 + HAZE_G * HAZE_G - 2.0 * HAZE_G * c, 1.5)) }

// Light scattered more than once, for a sun of 1 and per steradian, at a height and a sine of the sun's
fn many_times(h: f64, up: f64, w: i64) -> f64 {
    let y = sqrt(clamp(h / (TOP - GROUND), 0.0, 1.0)) * (HEIGHTS - 1);
    let x = clamp((up - sun_way.y + SUN_REACH) / (2.0 * SUN_REACH), 0.0, 1.0) * (SUNS - 1);
    let i = min(y as i64, HEIGHTS - 2);
    let j = min(x as i64, SUNS - 2);
    let fy = y - i;
    let fx = x - j;
    let a = (i * SUNS + j) * WAVES + w;
    return (often[a] * (1.0 - fx) + often[a + WAVES] * fx) * (1.0 - fy)
         + (often[a + SUNS * WAVES] * (1.0 - fx) + often[a + (SUNS + 1) * WAVES] * fx) * fy;
}

fn fill_many_times() {
    let WAYS = 24;
    let TURNS = 8;
    let STEPS = 24;
    for i in HEIGHTS {
        let part = i / (HEIGHTS - 1.0);
        let h = part * part * (TOP - GROUND);
        for j in SUNS {
            let up_sun = clamp(sun_way.y - SUN_REACH + 2.0 * SUN_REACH * j / (SUNS - 1), -1.0, 1.0);
            let flat_sun = sqrt(1.0 - up_sun * up_sun);
            var second = [0.0; WAVES];
            var kept = [0.0; WAVES];
            for a in WAYS {
                let up = 1.0 - 2.0 * (a + 0.5) / WAYS;
                let flat = sqrt(1.0 - up * up);
                let length, ground = far(h, up);
                for b in TURNS {
                    let along = flat * cos(PI * (b + 0.5) / TURNS);        // (the other half is the same)
                    var behind = [0.0; WAVES];
                    for s in STEPS {
                        let q = (s + 0.5) / STEPS;
                        let t = length * q * q;
                        let dt = 2.0 * q * length / STEPS;
                        let there = height_after(h, up, t);
                        // the sun's sine where that step is, from the planet's middle
                        let sine = ((GROUND + h) * up_sun + t * (up * up_sun + along * flat_sun)) / (GROUND + there);
                        let sun, lit = to_sun(there, sine, 16);
                        let d = thinned(there);
                        for w in WAVES {
                            let k = takes[w];
                            let scatters = d.air * k.air + d.haze * k.haze * HAZE_ALBEDO;
                            let took = depth(d, k) * dt;
                            let through = exp(-behind[w] - 0.5 * took);
                            behind[w] += took;
                            kept[w] += scatters * through * dt;
                            if lit { second[w] += scatters * through * exp(-depth(sun, k)) * dt / (4.0 * PI); }
                        }
                    }
                    if ground {
                        let sine = ((GROUND + h) * up_sun + length * (up * up_sun + along * flat_sun)) / GROUND;
                        let sun, lit = to_sun(0.0, sine, 16);
                        if lit && sine > 0.0 {
                            for w in WAVES { second[w] += exp(-behind[w] - depth(sun, takes[w])) * sine * GROUND_ALBEDO / PI; }
                        }
                    }
                }
            }
            for w in WAVES {
                let share = 1.0 / (WAYS * TURNS);
                often[(i * SUNS + j) * WAVES + w] = second[w] * share / (1.0 - kept[w] * share);
            }
        }
    }
}

fn fill_sky() {
    let STEPS = 64;
    let flat_sun = sqrt(1.0 - sun_way.y * sun_way.y);
    for i in ROWS {
        let up = (i / (ROWS - 1.0)) * (i / (ROWS - 1.0));
        let flat = sqrt(1.0 - up * up);
        let length, ground = far(0.0, up);
        for j in AROUND {
            let turn = PI * (j / (AROUND - 1.0)) * (j / (AROUND - 1.0));
            let along = flat * cos(turn);
            let towards = up * sun_way.y + along * flat_sun;
            var behind = [0.0; WAVES];
            for s in STEPS {
                let q = (s + 0.5) / STEPS;
                let t = length * q * q;
                let dt = 2.0 * q * length / STEPS;
                let there = height_after(0.0, up, t);
                let sine = (GROUND * sun_way.y + t * towards) / (GROUND + there);
                let sun, lit = to_sun(there, sine, 40);
                let d = thinned(there);
                for w in WAVES {
                    let k = takes[w];
                    let took = depth(d, k) * dt;
                    let through = exp(-behind[w] - 0.5 * took) * dt * at(tables::SUN, wave(w));
                    behind[w] += took;
                    let direct = if lit { exp(-depth(sun, k)) } else { 0.0 };
                    let cell = (i * AROUND + j) * WAVES + w;
                    let hazes = d.haze * k.haze * HAZE_ALBEDO;
                    plain[cell] += through * (d.air * k.air * direct * air_phase(towards)
                        + (d.air * k.air + hazes) * many_times(there, sine, w));
                    hazy[cell] += through * hazes * direct;
                }
            }
        }
    }
}

// Sets the sun, by its way in the sky, and works out the light of the sky it makes. Takes about a second.
fn prepare(toward_sun: double3) {
    sun_way = normalize(toward_sun);
    for w in WAVES { takes[w] = takes_at(wave(w)); }
    let behind, lit = to_sun(0.0, sun_way.y, 400);
    for i in tables::COUNT {
        let nm = tables::FIRST + tables::STEP * i;
        sun_here[i] = tables::SUN[i] * exp(-depth(behind, takes_at(nm)));
    }
    for &c in plain { c = 0.0; }
    for &c in hazy { c = 0.0; }
    fill_many_times();
    fill_sky();
}

// The light that comes from this way in the sky, without the sun itself, per steradian
fn sky(way: double3, nm: f64) -> f64 {
    if even >= 0.0 { return even; }
    if way.y <= 0.0 { return 0.0; }
    let y = sqrt(min(way.y, 1.0)) * (ROWS - 1);
    let turn = atan2(abs(sun_way.x * way.z - sun_way.z * way.x), sun_way.x * way.x + sun_way.z * way.z);
    let x = sqrt(clamp(turn / PI, 0.0, 1.0)) * (AROUND - 1);
    let z = clamp((nm - tables::FIRST) / 10.0, 0.0, WAVES - 1.0001);
    let i = min(y as i64, ROWS - 2);
    let j = min(x as i64, AROUND - 2);
    let w = z as i64;
    let fy = y - i;
    let fx = x - j;
    let fz = z - w;
    let c = (i * AROUND + j) * WAVES + w;
    let phase = haze_phase(dot(way, sun_way));
    var sum = 0.0;
    for k in 8 {
        let cell = c + (k % 2) + (k / 2 % 2) * WAVES + (k / 4) * AROUND * WAVES;
        let share = (if k % 2 == 1 { fz } else { 1.0 - fz }) * (if k / 2 % 2 == 1 { fx } else { 1.0 - fx }) * (if k / 4 == 1 { fy } else { 1.0 - fy });
        sum += share * (plain[cell] + phase * hazy[cell]);
    }
    return sum;
}

// How bright the sun's disc is at this part of its radius, beside its mean: darker at the edge, for blue more than for
// red (Hestroffer and Magnan 1998)
fn edge(part: f64, nm: f64) -> f64 {
    let power = 292.0 / nm - 0.023;
    return pow(max(0.0, 1.0 - part * part), 0.5 * power) * (0.5 * power + 1.0);
}

// The light of the sun's own disc from this way, per steradian
fn disc(way: double3, nm: f64) -> f64 {
    if even >= 0.0 { return 0.0; }
    let off = length(cross(way, sun_way)) / SUN_RADIUS;
    if off >= 1.0 || dot(way, sun_way) < 0.0 { return 0.0; }
    return at(sun_here, nm) * edge(off, nm) / (PI * SUN_RADIUS * SUN_RADIUS);
}
