// Ported from Specter (MIT, Copyright (c) 2026 Specter contributors) — crates/specter-core/src/eye.rs, appearance.rs
//
// src/render/display.goose (WS6): how the viewer's eye gets used to the light, from how brightly what it sees is lit. The
// picture is metered on the graphics chip (shaders/render/filter.comp); a few frames later the counts are here.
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

struct EyeSpeeds {                                     // seconds until most of it is used to more light, and to less
    nerves: f32[2] = [1.5, 3.0],                       // really it is minutes to all of the dark
    pupil: f32[2] = [1.0, 3.0],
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
    nerves: Slow = Slow { at: -14.6096 + 3.4 }, pupil: Slow = Slow { at: 0.0 },     // powers of two; the day, until it has seen something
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
fn see(e: Eye&, counts: const u32[:], seconds: f32, speeds: const EyeSpeeds&) {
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
        if b > 0.0 { color = float2 { log2(clamp(light.x / b, 0.0625, 16.0)), log2(clamp(light.z / b, 0.0625, 16.0)) }; }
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
