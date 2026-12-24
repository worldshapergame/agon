// src/render/sky.goose (WS6): the air and the sun above it, for shaders/render/sky.comp, and the sunlight that is left at the
// ground. Air, haze and ozone lie in layers as Hillaire has them ("A Scalable and Production Ready Sky and Atmosphere
// Rendering Technique", 2020).
//
// The numbers are measured ones at the eight wavelengths: the sun by ASTM E490, air by Bucholtz (1995), ozone by Serdyuchenko
// and others (2014); tests/render/truth/tables.py has them all. Eight wavelengths stand for all of them, so they were moved a
// little (sun at most 1.5 parts in 100, air 0.7, ozone 7) until sunlight and sky have the colours that all wavelengths give,
// from a sun straight above to one that sets. The study is tests/render/golden/eight.py.
import vec;
import std;
import math;
import .spectral;
namespace render;

let SUN_ABOVE: Bands = [137.6, 128.97, 126.81, 129.36, 130.33, 143.13, 139.47, 138.42];         // above the air: shares of daylight, 1,000 lux
// What a kilometre at the ground takes, as e^-this; ozone: at 25 km, where most of it is
let AIR_TAKES: Bands = [0.035745, 0.029369, 0.023217, 0.016892, 0.012148, 0.008841, 0.007038, 0.005442];
let OZONE_TAKES: Bands = [1.94e-05, 5.77e-05, 0.0001677, 0.0006626, 0.001598, 0.0026001, 0.0021632, 0.0010609];
let HAZE_TAKES: Bands = [0.07155, 0.06742, 0.06246, 0.05652, 0.05090, 0.04599, 0.04279, 0.03945];                // a clear day's: 0.06 straight up at 550 nm
let EARTH: f64 = 6360.0;                               // kilometres to the ground, and to where the air counts as ended
let AIR_ENDS: f64 = 6460.0;

struct Sky {                                           // light/: `sky`
    haze: f32 = 1.0,                                   // times what a clear day has
    haze_height: f32 = 1200.0,                         // metres until it is thinner by e
    haze_forward: f32 = 0.7,                           // how far forward it sends light: 0 all around, 1 straight on
    haze_keeps: f32 = 0.9,                             // the share of light it sends on; the rest it swallows
    ozone: f32 = 1.0,                                  // times 300 Dobson units
    air: f32 = 1.0,                                    // times the air of the Earth
    ground: f32 = 0.3,                                 // how much light the land all around gives back to the sky
    sun_size: f32 = 0.5331,                            // degrees across
}
struct Sun {                                           // light/: `sun`
    up: f32 = 38.0,                                    // degrees above the horizon, in pictures without a world's day
    around: f32 = 215.0,                               // degrees around, from +x towards +z
    strength: f32 = 1.0,                               // times the real sun
    color: f32[3] = [1.0; 3],                          // times the real sun's, red, green and blue
}

// Where the sun of a world stands in a tick, by the world's rules (rules/world.json): it rises in +x, is highest, 60 degrees, towards +z, and sets
// in -x. This is matter::sun_way of WS4 word for word, whose sensors of light ask there: shadow and sensor have to agree. That function is on WS4's branch and
// not in the base yet. As soon as it is, frame() asks it, and this one goes. (spectral_test.goose holds numbers that WS4's own code gave.)
let DAY_LENGTH: f64 = 1200.0;                          // seconds from noon to noon; 0: the sun stands still
let DAY_START: f64 = 0.35;                             // time of day at tick 0: 0 midnight, 0.5 noon
fn sun_of_day(length: f64, start: f64, tick: i64) -> f64[3] {
    var day = start;
    if length > 0.0 { day += tick / 60.0 / length; }
    day = day - floor(day);
    let turn = 6.283185307179586 * (day - 0.25);
    let high = 0.017453292519943295 * 60.0;
    let up = core::exact_sin(turn);
    return [core::exact_cos(turn), up * core::exact_sin(high), up * core::exact_cos(high)];
}
fn sun_way(s: const Sun&) -> float3 {
    let up = radians(s.up);
    let turn = radians(s.around);
    return float3 { cos(up) * cos(turn), sin(up), cos(up) * sin(turn) };
}
fn sun_above(s: const Sun&) -> Bands {
    return SUN_ABOVE * light_bands(float3 { s.color[0], s.color[1], s.color[2] }) * s.strength;
}

struct Air { air: Bands, haze: Bands, ozone: Bands }   // what a kilometre of each takes
fn air_of(s: const Sky&) -> Air { return Air { AIR_TAKES * s.air, HAZE_TAKES * (s.haze * 1200.0 / max(s.haze_height, 1.0)), OZONE_TAKES * s.ozone }; }

// How high it is after `t` km from the ground, along a way that climbs with this sine
fn height_after(sine: f64, t: f64) -> f64 { return t * (2.0 * EARTH * sine + t) / (sqrt(EARTH * EARTH + t * (2.0 * EARTH * sine + t)) + EARTH); }

// The sunlight that is left at the ground, on a surface that faces it
fn sunlight(s: const Sky&, sun: const Sun&, sine: f32) -> Bands {
    // As much of the disc as is above the horizon
    let half = radians(s.sun_size) / 2.0;
    let over = clamp(asin(clamp(sine, -1.0, 1.0)) / half, -1.0, 1.0) as f64;
    let share = 0.5 + (over * sqrt(1.0 - over * over) + asin(over)) / PI;
    if share <= 0.0 { return NONE; }
    let up = max(sine, 0.0) as f64;
    let far = sqrt(EARTH * EARTH * (up * up - 1.0) + AIR_ENDS * AIR_ENDS) - EARTH * up;
    var layers = double3 { 0.0, 0.0, 0.0 };
    let steps = 200;
    for i in 0..steps {
        let q = (i + 0.5) / steps;
        let h = height_after(up, far * q * q);
        let piece = 2.0 * q * far / steps;
        layers = layers + double3 { exp(-h / 8.43), exp(-h * 1000.0 / max(s.haze_height, 1.0)), max(0.0, 1.0 - abs(h - 25.0) / 15.0) } * piece;
    }
    let air = air_of(s);
    let above = sun_above(sun);
    var left = NONE;
    for i in 0..8 { left[i] = (above[i] * exp(-(air.air[i] * layers.x + air.haze[i] * layers.y + air.ozone[i] * layers.z)) * share) as f32; }
    return left;
}
