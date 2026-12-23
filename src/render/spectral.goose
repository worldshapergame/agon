// Ported from Specter (MIT, Copyright (c) 2026 Specter contributors) — crates/specter-core/src/spectral.rs
//
// src/render/spectral.goose (WS6): light by wavelength. Light is followed at eight fixed wavelengths, from the lamp to the
// eye, and only then becomes a colour. All light is told as a share of daylight (CIE D65) at the same wavelength, so white
// is eight ones. The same numbers are in shaders/render/spectral.glsl.
import vec;
import std;
import math;
namespace render;

type Bands = f32[8];
let ONES: Bands = [1.0; 8];
let NONE: Bands = [0.0; 8];

let WAVELENGTHS: Bands = [417.5, 437.0, 463.5, 500.5, 542.5, 586.5, 620.0, 660.0];       // nanometres
let DAYLIGHT: Bands = [0.92945, 0.9941, 1.16779, 1.09276, 1.04315, 0.91171, 0.87699, 0.80215];   // D65 there, 1 at 560 nm
// How much of each wavelength makes red, green and blue (linear, as sRGB has them). These eight come closest to what all
// wavelengths together would look like, over many lamps and up to four surfaces in a row.
let TO_RED: Bands = [0.01863, 0.04345, -0.00924, -0.29259, -0.14964, 0.60742, 0.62056, 0.16141];
let TO_GREEN: Bands = [-0.01591, -0.04339, -0.01728, 0.26792, 0.66945, 0.19120, -0.03549, -0.01650];
let TO_BLUE: Bands = [0.11377, 0.34914, 0.55272, 0.11049, -0.08432, -0.03156, -0.00955, -0.00069];

fn raised(x: f32, by: f32) -> f32 { return pow(x, by); }      // `pow` where one of the two is a written number

fn brightness(c: float3) -> f32 { return 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z; }     // as an eye finds it

fn color_of(light: Bands) -> float3 {
    var c = float3 { 0.0, 0.0, 0.0 };
    for v, i in light { c = c + float3 { TO_RED[i], TO_GREEN[i], TO_BLUE[i] } * v; }
    return c;
}

// What a surface of this colour gives back of each wavelength: the smooth spectrum that looks like it (Jakob and Hanika,
// "A Low-Dimensional Function Space for Efficient Spectral Upsampling", 2019: a sigmoid of a parabola), found by Gauss and
// Newton's way. Specter keeps a table of these for every colour; here only recipes and lamps need one, so each is found
// when it is needed (some microseconds).
fn surface_bands(color: float3) -> Bands {
    let wanted = [clamp(color.x, 0.0, 1.0), clamp(color.y, 0.0, 1.0), clamp(color.z, 0.0, 1.0)];
    if max(wanted) <= 0.0 { return NONE; }
    if min(wanted) >= 1.0 { return ONES; }                    // what gives back everything does so at each wavelength
    var c: f64[3] = [0.0; 3];
    var bands = NONE;
    for round in 0..60 {
        var steep = [0.0; 8];
        for nm, i in WAVELENGTHS {
            let t = (nm - 540.0) / 120.0;
            let x = (c[0] * t + c[1]) * t + c[2];
            let root = sqrt(1.0 + x * x);
            bands[i] = (0.5 + 0.5 * x / root) as f32;
            steep[i] = 0.5 / (root * root * root);
        }
        let now = color_of(bands);
        let off: f64[3] = [now.x - wanted[0], now.y - wanted[1], now.z - wanted[2]];
        if abs(off[0]) < 2.0e-5 && abs(off[1]) < 2.0e-5 && abs(off[2]) < 2.0e-5 { break; }
        // How red, green and blue change with each of the three numbers
        var change: f64[3][3] = [[0.0; 3]; 3];
        for nm, i in WAVELENGTHS {
            let t = (nm - 540.0) / 120.0;
            for share, k in [TO_RED[i], TO_GREEN[i], TO_BLUE[i]] {
                let each = share * steep[i];
                change[k][0] += each * t * t;
                change[k][1] += each * t;
                change[k][2] += each;
            }
        }
        // The step, held back a little so that it always exists
        var rows: f64[4][3] = [[0.0; 4]; 3];
        for a in 0..3 {
            for b in 0..4 { for k in 0..3 { rows[a][b] += change[k][a] * (if b == 3 { off[k] } else { change[k][b] }); } }
            rows[a][a] += 1.0e-9;
        }
        let step = solved(rows);
        let long = sqrt(step[0] * step[0] + step[1] * step[1] + step[2] * step[2]);
        let part = if long > 4.0 { 4.0 / long } else { 1.0 };
        for i in 0..3 { c[i] = clamp(c[i] - step[i] * part, -400.0, 400.0); }
    }
    return bands;
}

// Three equations with three unknowns, by elimination
fn solved(given: f64[4][3]) -> f64[3] {
    var rows = given;
    for i in 0..3 {
        var best = i;
        for k in i..3 { if abs(rows[k][i]) > abs(rows[best][i]) { best = k; } }
        let row = rows[best];
        rows[best] = rows[i];
        rows[i] = row;
        for k in 0..3 {
            if k == i { continue; }
            let by = rows[k][i] / row[i];
            for n in 0..4 { rows[k][n] -= by * row[n]; }
        }
    }
    return [rows[0][3] / rows[0][0], rows[1][3] / rows[1][1], rows[2][3] / rows[2][2]];
}

// The light of something that shines in this colour, however brightly: as of a surface half as bright as white, where
// spectra are smoothest
fn light_bands(color: float3) -> Bands {
    let strength = 2.0 * max(color.x, max(color.y, color.z));
    if strength <= 0.0 { return NONE; }
    return surface_bands(color / strength) * strength;
}
