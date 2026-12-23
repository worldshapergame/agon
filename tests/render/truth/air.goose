// What the sun and the air send down, by wavelength: the truth that the game's sky is measured with.
//
// Air, haze and ozone are laid out as Hillaire has them (A Scalable and Production Ready Sky and Atmosphere Rendering
// Technique, EGSR 2020). Light that is scattered once is added up along each way. All that is scattered more often is
// found by light that wanders from one scattering to the next. (His table for that is quick, but it is up to 28 % off
// here: too dark in the blue at the horizon, too bright in the red away from the sun.)
// Lengths in here are kilometres, y is up, the eye is at the ground. Light is in watts per square metre and nanometre.
namespace air;

import std;
import math;
import vec;
import tables;
import ways;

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
// What is scattered more than once is smooth: fewer ways and wavelengths do, with so many paths for each way
let MORE_ROWS = 13;
let MORE_AROUND = 9;
let MORE_WAVES = 12;
let PATHS = 24000;

struct Columns { air: f64, haze: f64, ozone: f64 }

var takes: Columns[WAVES] = [Columns { 0.0, 0.0, 0.0 }; WAVES];    // what a kilometre at the ground takes
type Waves = f64[MORE_WAVES];
var takes_more: Columns[MORE_WAVES] = [Columns { 0.0, 0.0, 0.0 }; MORE_WAVES];
var more: f64[MORE_ROWS * MORE_AROUND * MORE_WAVES] = [0.0; MORE_ROWS * MORE_AROUND * MORE_WAVES];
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

fn more_wave(i: i64) -> f64 { 380.0 + 350.0 * i / (MORE_WAVES - 1) }

fn sky_way(up: f64, turn: f64) -> double3 {
    // (the sun may stand anywhere around: `turn` counts from it)
    let flat = sqrt(1.0 - up * up);
    let away = max(1.0e-9, sqrt(sun_way.x * sun_way.x + sun_way.z * sun_way.z));
    let x = sun_way.x / away;
    let z = sun_way.z / away;
    return double3 { flat * (cos(turn) * x - sin(turn) * z), up, flat * (cos(turn) * z + sin(turn) * x) };
}

// Follows light back along `way` from one scattering to the next, for all twelve wavelengths at once, and adds up the
// sunlight met from the second on. Which way the path takes is drawn for one of the wavelengths; how likely each of the
// others would have drawn it says how much it counts (Veach's balance).
fn wander(r: rng&, way: double3) -> Waves {
    var sum: Waves = [0.0; MORE_WAVES];
    var light: Waves = [1.0; MORE_WAVES];       // what the path does to each wavelength
    var chance: Waves = [1.0; MORE_WAVES];      // how likely each would have made this path
    let first = rand_int(r, MORE_WAVES);
    var bound = 0.0;
    for k in takes_more { bound = max(bound, k.air + k.haze + k.ozone); }
    var p = double3 { 0.0, GROUND + 0.000001, 0.0 };
    var d = way;
    var turns = 0;
    loop {
        let high = length(p);
        let left, ground = far(high - GROUND, dot(p, d) / high);
        let step = -log(1.0 - rand_flt(r)) / bound;
        if step >= left {
            guard ground else { break; }
            let n = normalize(p + d * left);
            p = n * (GROUND + 0.000001);
            turns++;
            let sine = dot(n, sun_way);
            let sun, lit = to_sun(0.0, sine, 40);
            var mean = 0.0;
            for i in MORE_WAVES { light[i] *= GROUND_ALBEDO; mean += chance[i] / MORE_WAVES; }
            if lit && sine > 0.0 && turns > 1 {
                for i in MORE_WAVES { sum[i] += light[i] / mean * sine / PI * exp(-depth(sun, takes_more[i])); }
            }
            d = ways::onward(r, n);
        } else {
            p = p + d * step;
            let there = max(0.0, length(p) - GROUND);
            let thin = thinned(there);
            if rand_flt(r) * bound >= depth(thin, takes_more[first]) {
                for i in MORE_WAVES {
                    let none = 1.0 - depth(thin, takes_more[i]) / bound;
                    light[i] *= none;
                    chance[i] *= none;
                }
                continue;
            }
            turns++;
            let k = takes_more[first];
            let by_air = thin.air * k.air;
            let by_haze = thin.haze * k.haze * HAZE_ALBEDO;
            let before = d;
            if rand_flt(r) * (by_air + by_haze) < by_air {
                var c = 0.0;
                loop {
                    c = 2.0 * rand_flt(r) - 1.0;
                    if rand_flt(r) * air_phase(1.0) < air_phase(c) { break; }
                }
                d = ways::turned(r, d, c);
            } else {
                let q = (1.0 - HAZE_G * HAZE_G) / (1.0 - HAZE_G + 2.0 * HAZE_G * rand_flt(r));
                d = ways::turned(r, d, clamp((1.0 + HAZE_G * HAZE_G - q * q) / (2.0 * HAZE_G), -1.0, 1.0));
            }
            let to = dot(before, sun_way);
            let on = dot(before, d);
            let sun_air = air_phase(to);
            let sun_haze = haze_phase(to);
            let on_air = air_phase(on);
            let on_haze = haze_phase(on);
            let sun, lit = to_sun(there, dot(p, sun_way) / length(p), 40);
            var mean = 0.0;
            for i in MORE_WAVES { mean += chance[i] * depth(thin, takes_more[i]) / (bound * MORE_WAVES); }
            for i in MORE_WAVES {
                let t = takes_more[i];
                let a = thin.air * t.air / bound;
                let h = thin.haze * t.haze * HAZE_ALBEDO / bound;
                if lit && turns > 1 { sum[i] += light[i] / mean * (a * sun_air + h * sun_haze) * exp(-depth(sun, t)); }
                light[i] *= a * on_air + h * on_haze;
                chance[i] *= depth(thin, t) / bound * (a * on_air + h * on_haze) / (a + h);
            }
        }
        // (kept near 1, and ended by chance where little is left)
        var mean = 0.0;
        var most = 0.0;
        for i in MORE_WAVES { mean += chance[i] / MORE_WAVES; }
        for i in MORE_WAVES { chance[i] /= mean; light[i] /= mean; most = max(most, light[i]); }
        if most < 0.1 {
            if rand_flt(r) < 0.5 { break; }
            for i in MORE_WAVES { light[i] *= 2.0; }
        }
    }
    return sum;
}

struct Found { sum: f64[] }

thread_fn find_more(seed: u64, paths: i64) {
    var r = rng { seed };
    var all: f64[MORE_ROWS * MORE_AROUND * MORE_WAVES] = [0.0; MORE_ROWS * MORE_AROUND * MORE_WAVES];
    for i in MORE_ROWS {
        for j in MORE_AROUND {
            let up = (i / (MORE_ROWS - 1.0)) * (i / (MORE_ROWS - 1.0));
            let way = sky_way(up, PI * pow(j / (MORE_AROUND - 1.0), 1.5));
            for n in paths {
                let got = wander(r, way);
                for w in MORE_WAVES { all[(i * MORE_AROUND + j) * MORE_WAVES + w] += got[w] / paths; }
            }
        }
    }
    qput(Found { sum: copy(all) });
}

fn fill_more() {
    for i in MORE_WAVES { takes_more[i] = takes_at(more_wave(i)); }
    for &v in more { v = 0.0; }
    let workers = max(1, hardware_threads());
    for i in workers { thread_spawn(find_more, 0xD1B54A32D192ED03 * (i as u64 + 1), PATHS / workers); }
    for i in workers {
        let found = qget<Found>();
        for v, k in found.sum { more[k] += v / workers; }
    }
}

// What is scattered more than once, for a sun of 1 and per steradian. Between its places it changes by even shares.
fn more_at(up: f64, turn: f64, nm: f64) -> f64 {
    let y = sqrt(clamp(up, 0.0, 1.0)) * (MORE_ROWS - 1);
    let x = pow(clamp(turn / PI, 0.0, 1.0), 2.0 / 3.0) * (MORE_AROUND - 1);
    let z = clamp((nm - 380.0) / 350.0, 0.0, 1.0) * (MORE_WAVES - 1);
    let i = min(y as i64, MORE_ROWS - 2);
    let j = min(x as i64, MORE_AROUND - 2);
    let w = min(z as i64, MORE_WAVES - 2);
    var sum = 0.0;
    for k in 8 {
        let a = i + k / 4;
        let b = j + k / 2 % 2;
        let c = w + k % 2;
        let share = (if k / 4 == 1 { y - i } else { 1.0 - y + i }) * (if k / 2 % 2 == 1 { x - j } else { 1.0 - x + j }) * (if k % 2 == 1 { z - w } else { 1.0 - z + w });
        sum += share * log(max(1.0e-30, more[(a * MORE_AROUND + b) * MORE_WAVES + c]));
    }
    return exp(sum);
}

// The sky's light by way and wavelength; without what is scattered more than once if not `often`
fn fill_sky(often: bool) {
    for &c in plain { c = 0.0; }
    for &c in hazy { c = 0.0; }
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
                    plain[cell] += through * d.air * k.air * direct * air_phase(towards);
                    hazy[cell] += through * d.haze * k.haze * HAZE_ALBEDO * direct;
                }
            }
            if often {
                for w in WAVES { plain[(i * AROUND + j) * WAVES + w] += at(tables::SUN, wave(w)) * more_at(up, turn, wave(w)); }
            }
        }
    }
}

// Sets the sun, by its way in the sky, and works out the light of the sky it makes; without what is scattered more than
// once if not `often`
fn prepare(toward_sun: double3, often: bool) {
    sun_way = normalize(toward_sun);
    for w in WAVES { takes[w] = takes_at(wave(w)); }
    let behind, lit = to_sun(0.0, sun_way.y, 400);
    for i in tables::COUNT {
        let nm = tables::FIRST + tables::STEP * i;
        sun_here[i] = tables::SUN[i] * exp(-depth(behind, takes_at(nm)));
    }
    if often { fill_more(); }
    fill_sky(often);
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
