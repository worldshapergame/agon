// Ported from Specter (MIT, Copyright (c) 2026 Specter contributors) — crates/specter-core/src/eye.rs, appearance.rs
//
// src/render/display.goose (WS6): how the viewer's eye gets used to the light, from how brightly what it sees is lit. The
// picture is metered on the graphics chip (shaders/render/tone.comp); a few frames later the counts are here. And what the
// colour model of shaders/render/appearance.glsl needs to know of an eye in that state, and of one that looks at the screen.
import vec;
import std;
import math;
import .spectral;
namespace render;

let METER_STEPS: i64 = 128;                            // of brightness: the first is everything darker than 2^-22 cd/m2, ...
let METER_DARKEST: f32 = -22.0;
let METER_BRIGHTEST: f32 = 20.0;                       // ... the last all that is brighter than 2^20
// Counted for each step: how much of the picture is so bright; how much of it is lit so brightly (as bright as a white
// surface would be there); and of the latter, of red, green and blue, the light that came back, over the step's own
// brightness, and what of white light would have.
let METERED: i64 = 1024;
let METER_SHADES: f32 = 256.0;

struct Sight {                                         // light/: `eye`
    exposure: f32 = 0.0,                               // brighter than the eye wants it, as powers of two
    nerves: f32[2] = [1.5, 3.0],                       // seconds until most of it is used to more light, and to less: really it is minutes to all of the dark
    pupil: f32[2] = [1.0, 3.0],
    colors: f32 = 0.5,                                 // how much of the light's color it gets used to. All of it would make the sky teal and sunlit stones yellow where the ground lies in shade
}

let FAINTEST: f32 = 1.0e-4;                            // darker than this, an eye gets no more used to it (cd/m2)
let WHITE_FROM: f64 = 0.6;                             // of the light falling on what is seen, an eye takes as white what falls ...
let WHITE_TO: f64 = 0.9;                               // ... on the brighter part, but not the few brightest places
let USUAL: f32 = 0.2;                                  // where nothing lit is seen, as the sky alone: this share of white is usual

// Something that goes where it has to be: slowly at first, then fast, then slowly again
struct Slow { at: f32 = 0.0, speed: f32 = 0.0, moves: bool = false }
fn go(s: Slow&, to: f32, seconds: f32, takes: f32[2]) {
    let way = s.at - to;
    s.moves = abs(way) > (if s.moves { 0.02 } else { 0.2 });                // powers of two: left alone when this near
    if !s.moves { s.speed = 0.0; return; }
    let pace = 2.15 / (if way < 0.0 { takes[1] } else { takes[0] });        // a weight on a spring that does not swing
    let passed = max(seconds, 0.0);
    let left = exp(-pace * passed);
    let push = (s.speed + pace * way) * passed;
    s.speed = (s.speed - pace * push) * left;
    s.at = to + (way + push) * left;
}

struct Eye {
    nerves: Slow = Slow { at: -14.6096 - 3.4 }, pupil: Slow = Slow { at: 3.4 },     // powers of two; used to a bright day, until it has seen something: both together are `wants`
    wants: f32 = -14.6096,
    quick: float2 = float2 { 0.0, 0.0 }, slow: float2 = float2 { 0.0, 0.0 },        // colour of the light it is used to: red and blue beside its brightness
    opens: bool = true,                                // it has not seen anything yet of what it looks at now
}

fn pupil_opens(bright: f32) -> f32 {                   // how much light the pupil lets in (Stanley and Davies, 1995), as a power of two
    let closes = raised(max(bright, 0.0) * 5000.0 / 846.0, 0.41);
    return 2.0 * log2(7.75 - 5.75 * closes / (closes + 2.0));
}
fn meter_middle(step: i64) -> f32 { return METER_DARKEST + (step - 0.5) * (METER_BRIGHTEST - METER_DARKEST) / (METER_STEPS - 2.0); }

// How much of `counts` lies in each step between the shares `from` and `to` of all, from the darkest
fn between(counts: const u32[:], from: f64, to: f64) -> f64[128] {
    var all = 0.0;
    for c in counts { all += c; }
    var within = [0.0; 128];
    var below = 0.0;
    for c, i in counts {
        within[i] = max(0.0, min(below + c, to * all) - max(below, from * all));
        below += c;
    }
    return within;
}
fn mean_level(counts: const u32[:], from: f64, to: f64) -> f32, bool {      // how bright it is there on average, as a power of two
    var total = 0.0;
    var weight = 0.0;
    for w, i in between(counts, from, to) { total += w * max(meter_middle(i), log2(FAINTEST)); weight += w; }
    return (total / max(weight, 1.0e-9)) as f32, weight > 0.0;
}

// The eye sees this much of each brightness for so many seconds
fn see(e: Eye&, counts: const u32[:], seconds: f32, speeds: const Sight&) {
    let bright = counts[0..METER_STEPS];
    let lit = counts[METER_STEPS..2 * METER_STEPS];
    var all = 0.0;
    var mean = 0.0;
    for c, i in bright { all += c; if i > 0 { mean += c * exp2(meter_middle(i)); } }
    if all <= 0.0 { return; }
    var seen = 0.0;
    for c in lit { seen += c; }
    // The light falling on what is seen, as long as enough of that is seen; else what is usual
    var white, known = mean_level(lit, WHITE_FROM, WHITE_TO);
    if !known || seen < 0.01 * all { let level, any = mean_level(bright, 0.4, 0.8); white = level - log2(USUAL); }
    white = max(white, log2(FAINTEST / USUAL));
    var color = float2 { 0.0, 0.0 };
    if seen >= 0.01 * all {
        // Of red, green and blue, all that came back over all that white light would have
        var came = [0.0; 3];
        var back = [0.0; 3];
        for w, i in between(lit, WHITE_FROM, WHITE_TO) {
            if w <= 0.0 { continue; }
            for k in 0..3 {
                came[k] += w / lit[i] * counts[(2 + k) * METER_STEPS + i] * exp2(meter_middle(i));
                back[k] += w / lit[i] * counts[(5 + k) * METER_STEPS + i];
            }
        }
        var light = float3 { 0.0, 0.0, 0.0 };
        if back[0] > 0.0 && back[1] > 0.0 && back[2] > 0.0 { light = float3 { (came[0] / back[0]) as f32, (came[1] / back[1]) as f32, (came[2] / back[2]) as f32 }; }
        let b = 0.2126 * light.x + 0.7152 * light.y + 0.0722 * light.z;
        if b > 0.0 { color = float2 { log2(clamp(light.x / b, 0.0625, 16.0)), log2(clamp(light.z / b, 0.0625, 16.0)) } * clamp(speeds.colors, 0.0, 1.0); }
    }
    let nerves = -white - pupil_opens(exp2(white) * USUAL);
    let pupil = pupil_opens(max((mean / all) as f32, FAINTEST));
    e.wants = nerves + pupil;
    if e.opens {
        e.opens = false;
        e.nerves = Slow { at: nerves };
        e.pupil = Slow { at: pupil };
        e.quick = color;
        e.slow = color;
    }
    go(e.nerves, nerves, seconds, speeds.nerves);
    go(e.pupil, pupil, seconds, speeds.pupil);
    // Most of the way to the colour of light in seconds, the rest within a minute or so (Fairchild and Reniff, 1995)
    e.quick = e.quick + (color - e.quick) * (1.0 - exp(-max(seconds, 0.0) / 2.0));
    e.slow = e.slow + (color - e.slow) * (1.0 - exp(-max(seconds, 0.0) / 43.0));
}

// An eye never gets used to the dark so well that night looks like day: how bright white is shown to one used to so many
// candela per square metre
fn shown(adapting: f32) -> f32 { return min(raised(max(adapting, 1.0e-6) / 366.0, 0.11), 1.0); }
fn shown_times(power: f32) -> f32 { let times = exp2(power); return times * shown(USUAL / times); }

fn exposure(e: const Eye&) -> f32 { return shown_times(e.nerves.at + e.pupil.at); }     // what light is multiplied by for the screen, whose white is 1
fn exposure_wanted(e: const Eye&) -> f32 { return shown_times(e.wants); }               // the same once it is used to the light there is
fn eye_white(e: const Eye&) -> float3 {                // the colour of the light it takes as white, as bright as 1
    let red = exp2(0.6 * e.quick.x + 0.4 * e.slow.x);
    let blue = exp2(0.6 * e.quick.y + 0.4 * e.slow.y);
    return float3 { red, max((1.0 - 0.2126 * red - 0.0722 * blue) / 0.7152, 0.0), blue };
}

// ── How it looks ────────────────────────────────────────────────────────────────────────
// Colours are told as CIE's model CAM16 has it (Li and others, 2017; CIE 248:2022): there with what a viewer in the scene is
// used to, and back with what a viewer at the screen is used to.
enum Room { Dark, Dim, Daylight }                      // light around a screen: none; less than what it shows, as at home; as much, or more
struct ScreenLook {                                    // light/: `look`
    screen: f32 = 250.0,                               // how bright the screen's white is, cd/m2
    room: Room = Room.Dim,                             // where it is looked at
    saturation: f32 = 1.0,                             // 1: as the model says
    lively: f32 = 0.12,                                // by so much middling colours are more colourful than that, as Specter shows them
    knee: f32 = 70.0,                                  // lightness from here on is rolled into the screen's white
}

type Matrix = f32[3][3];                               // by rows
fn rows_times(m: const Matrix&, v: f32[3]) -> f32[3] { var r: f32[3] = [0.0; 3]; for i in 0..3 { r[i] = m[i][0] * v[0] + m[i][1] * v[1] + m[i][2] * v[2]; } return r; }
fn product(a: const Matrix&, b: const Matrix&) -> Matrix {
    var r: Matrix = [[0.0; 3]; 3];
    for i in 0..3 { for j in 0..3 { for k in 0..3 { r[i][j] += a[i][k] * b[k][j]; } } }
    return r;
}
fn inverse(m: const Matrix&) -> Matrix {
    fn cofactor(m: const Matrix&, row: i64, column: i64) -> f32 {
        let r0 = (row + 1) % 3;
        let r1 = (row + 2) % 3;
        let c0 = (column + 1) % 3;
        let c1 = (column + 2) % 3;
        return m[r0][c0] * m[r1][c1] - m[r0][c1] * m[r1][c0];
    }
    var whole: f32 = 0.0;
    for c in 0..3 { whole += m[0][c] * cofactor(m, 0, c); }
    var r: Matrix = [[0.0; 3]; 3];
    for i in 0..3 { for j in 0..3 { r[i][j] = cofactor(m, j, i) / whole; } }
    return r;
}
let TO_XYZ: Matrix = [[0.4124564, 0.3575761, 0.1804375], [0.2126729, 0.7151522, 0.072175], [0.0193339, 0.119192, 0.9503041]];
let FROM_XYZ: Matrix = [[3.2404542, -1.5371385, -0.4985314], [-0.969266, 1.8760108, 0.041556], [0.0556434, -0.2040259, 1.0572252]];
let CONES: Matrix = [[0.401288, 0.650173, -0.051461], [-0.250268, 1.204414, 0.045854], [-0.002079, 0.048952, 0.953127]];
let D65: f32[3] = [95.047, 100.0, 108.883];
// What cones and rods take of a screen's red, green and blue; the colour rods see for each gain of the three cones, and how those gains
// fall with light (Cao and others, 2008; how the numbers are found says Specter's appearance.rs)
let ROD_TAKES: f32[3] = [0.00415449, 0.6122969, 0.3699998];
let ROD_LIGHT: Matrix = [[21.353115, -23.230042, 0.6770056], [5.496369, 17.311902, -0.5902032], [42.13811, 41.5582, 3.853196]];
let ROD_GAINS: Matrix = [[0.09378048, 0.385905, 0.11402973], [0.03016228, 0.4876724, 0.1853325], [0.00419518, 0.11285737, 0.23078706]];

struct Viewer { lit: f32, bright: f32, power: f32, white: f32, tint: f32, pale: f32, surround: f32, lit_root: f32 }
struct Viewing { gains: f32[3], v: Viewer }
fn viewing(adapting: f32, room: Room) -> Viewing {      // of one used to daylight white, all the way, in light of so many cd/m2
    let c: f32 = if room == Room.Dark { 0.525 } else if room == Room.Dim { 0.59 } else { 0.69 };
    let nc: f32 = if room == Room.Dark { 0.8 } else if room == Room.Dim { 0.9 } else { 1.0 };
    let k = 1.0 / (5.0 * adapting + 1.0);
    let k4 = k * k * k * k;
    let lit = 0.2 * k4 * (5.0 * adapting) + 0.1 * (1.0 - k4) * (1.0 - k4) * raised(5.0 * adapting, 1.0 / 3.0);
    let n: f32 = 0.2;
    let bright = 0.725 * raised(n, -0.2);
    let cones = rows_times(CONES, D65);
    var gains: f32[3] = [0.0; 3];
    var sent: f32[3] = [0.0; 3];
    for i in 0..3 {
        gains[i] = D65[1] / cones[i];
        let f = raised(lit * cones[i] * gains[i] / 100.0, 0.42);
        sent[i] = 400.0 * f / (f + 27.13) + 0.1;
    }
    return Viewing { gains, Viewer {
        lit: lit, bright: bright, power: c * (1.48 + sqrt(n)), white: (2.0 * sent[0] + sent[1] + sent[2] / 20.0 - 0.305) * bright,
        tint: 50000.0 / 13.0 * nc * bright, pale: raised(1.64 - raised(0.29, n), 0.73), surround: c, lit_root: raised(lit, 0.25) } };
}

// How much an eye used to light of so many photopic and scotopic cd/m2 sees by its cones (CIE 191:2010): 0 all rods, 1 all cones
fn by_cones(photopic: f32, scotopic: f32) -> f32 {
    let peak: f32 = 683.0 / 1699.0;
    var m: f32 = 0.5;
    for i in 0..20 {
        let mesopic = (m * photopic + (1.0 - m) * scotopic * peak) / (m + (1.0 - m) * peak);
        m = clamp(0.767 + 0.3334 * (log2(max(mesopic, 1.0e-9)) * 0.30102999566), 0.0, 1.0);
    }
    return m;
}

struct Showing {                                       // as shaders/render/appearance.glsl has it
    to_cones: f32[4][3], from_cones: f32[4][3], scene: Viewer, screen: Viewer, rods: f32[4], how: f32[4], shown: f32[4],
}
// For an eye that takes light of this colour (as bright as 1) and so many cd/m2 as white
fn showing(color: float3, white: f32, look: const ScreenLook&) -> Showing {
    let adapting = white * USUAL;
    let c: f32[3] = [color.x, color.y, color.z];
    let takes = max(ROD_TAKES[0] * c[0] + ROD_TAKES[1] * c[1] + ROD_TAKES[2] * c[2], 0.0);
    let cones = by_cones(adapting, adapting * 1700.0 / 683.0 * takes);
    // What the rods see: of the colour Cao and others give, for the light that comes into the eye
    let trolands = adapting * 0.7853981634 * exp2(pupil_opens(adapting));
    var gains: f32[3] = [0.0; 3];
    for i in 0..3 { gains[i] = 1.0 / sqrt(1.0 + max(ROD_GAINS[i][0] * c[0] + ROD_GAINS[i][1] * c[1] + ROD_GAINS[i][2] * c[2], 0.0) * trolands); }
    let see = rows_times(ROD_LIGHT, gains);
    let see_bright = max(TO_XYZ[1][0] * see[0] + TO_XYZ[1][1] * see[1] + TO_XYZ[1][2] * see[2], 1.0e-12);
    var rods: f32[4] = [0.0; 4];
    var seen: f32[3] = [0.0; 3];
    for i in 0..3 { rods[i] = see[i] / see_bright * (1.0 - cones) * 1700.0 / 1699.0; seen[i] = cones * c[i] + rods[i] * takes; }
    rods[3] = cones;
    // The white as it looks with that; as much of its colour as the eye gets used to becomes daylight's
    let xyz = rows_times(TO_XYZ, seen);
    let light = max(xyz[1], 1.0e-12);
    let scene = viewing(adapting, Room.Daylight);
    let degree = clamp(1.0 - exp((-adapting - 42.0) / 92.0) / 3.6, 0.0, 1.0);
    let toward = rows_times(CONES, D65);
    let from = rows_times(CONES, [xyz[0] * 100.0 / light, 100.0, xyz[2] * 100.0 / light]);
    let to = product(CONES, TO_XYZ);
    let screen = viewing(0.2 * look.screen, look.room);
    let turned = inverse(CONES);
    let back = product(FROM_XYZ, turned);
    let dim = shown(adapting);
    var s = Showing { [[0.0; 4]; 3], [[0.0; 4]; 3], scene.v, screen.v, rods, [1.0 / dim, look.knee, look.saturation, look.lively], [dim, 0.0, 0.0, 0.0] };
    for i in 0..3 {
        let gain = (degree * toward[i] / from[i] + 1.0 - degree) * scene.gains[i] * 100.0 / light;
        for k in 0..3 { s.to_cones[i][k] = to[i][k] * gain; s.from_cones[i][k] = back[i][k] / screen.gains[k] / 100.0; }
    }
    return s;
}
// How bright white is for an eye whose exposure is this
fn white_for(exposure: f32) -> f32 {
    let day = 1.0 / exposure;
    if USUAL * day >= 366.0 { return day; }
    return raised(raised(USUAL / 366.0, 0.11) / exposure, 1.0 / 0.89);       // (where `shown` is below 1 it goes with the white too)
}
