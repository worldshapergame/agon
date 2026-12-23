// What surfaces and clear bodies do with light, by wavelength.
namespace matter;

import std;
import math;
import vec;
import tables;
import air;

let MATT = 0;
let METAL = 1;
let CLEAR = 2;
// Below this roughness a metal is a perfect mirror
let SMOOTH = 0.02;

// `first` and the row after it: for matt, what it gives back; for metal n and k; for clear n and what a metre takes.
// `color`: what a matt one was made to look like
struct Matter { kind: i32, first: i32, rough: f64, color: double3 }

var rows: f64[tables::COUNT][>..] = [];
var matters: Matter[>..] = [];

fn row(i: i32, nm: f64) -> f64 { air::at(rows[i], nm) }

fn add(kind: i32, a: const f64[:], b: const f64[:], rough: f64, color: double3) -> i32 {
    let first = rows.len as i32;
    for t in [a, b] {
        var copied = [0.0; tables::COUNT];
        for i in tables::COUNT { copied[i] = t[i]; }
        rows.push(copied);
    }
    matters.push(Matter { kind, first, rough, color });
    return (matters.len - 1) as i32;
}

fn metal(n: const f64[:], k: const f64[:], rough: f64) -> i32 { add(METAL, n, k, rough, double3_0) }
fn clear(n: const f64[:], takes: const f64[:]) -> i32 { add(CLEAR, n, takes, 0.0, double3_0) }

fn matt_even(share: f64) -> i32 {
    let same = [share; tables::COUNT];
    return add(MATT, same, same, 0.0, double3 { share, share, share });
}

fn smooth_at(c: double3, i: i64) -> f64 {
    let t = (i * tables::STEP - 175.0) / 175.0;
    let x = c.x * t * t + c.y * t + c.z;
    return 0.5 + x / (2.0 * sqrt(1.0 + x * x));
}

fn to_rgb(x: f64, y: f64, z: f64) -> double3 {
    double3 { 3.2404542 * x - 1.5371385 * y - 0.4985314 * z, -0.9692660 * x + 1.8760108 * y + 0.0415560 * z,
              0.0556434 * x - 0.2040259 * y + 1.0572252 * z }
}

fn color_of(c: double3) -> double3 {
    var x = 0.0;
    var y = 0.0;
    var z = 0.0;
    var all = 0.0;
    for i in tables::COUNT {
        let light = smooth_at(c, i) * tables::D65[i];
        x += light * tables::CIE_X[i];
        y += light * tables::CIE_Y[i];
        z += light * tables::CIE_Z[i];
        all += tables::D65[i] * tables::CIE_Y[i];
    }
    return to_rgb(x / all, y / all, z / all);
}

// A matt surface that looks like this in daylight (red, green and blue without a curve), with the smooth spectrum that
// Jakob and Hanika found for it: three numbers, by Newton's way
fn matt(red: f64, green: f64, blue: f64) -> i32 {
    let wanted = double3 { red, green, blue };
    var c = double3 { 0.0, 0.0, 0.0 };
    for round in 60 {
        let now = color_of(c);
        let off = now - wanted;
        guard length(off) > 1.0e-9 else { break; }
        let a = (color_of(double3 { c.x + 1.0e-5, c.y, c.z }) - now) * 1.0e5;
        let b = (color_of(double3 { c.x, c.y + 1.0e-5, c.z }) - now) * 1.0e5;
        let d = (color_of(double3 { c.x, c.y, c.z + 1.0e-5 }) - now) * 1.0e5;
        let whole = dot(a, cross(b, d));
        guard abs(whole) > 1.0e-30 else { break; }
        var step = double3 { dot(off, cross(b, d)), dot(a, cross(off, d)), dot(a, cross(b, off)) } / whole;
        step *= min(1.0, 3.0 / max(length(step), 1.0e-12));
        c -= step;
    }
    var made = [0.0; tables::COUNT];
    for i in tables::COUNT { made[i] = smooth_at(c, i); }
    return add(MATT, made, made, 0.0, wanted);
}

// How much light a boundary between two clear bodies sends back, whatever its polarization, and the cosine on the other
// side (none if all of it is sent back)
fn boundary(cosine: f64, from: f64, into: f64) -> f64, f64 {
    let ratio = from / into;
    let square = 1.0 - ratio * ratio * (1.0 - cosine * cosine);
    if square <= 0.0 { return 1.0, 0.0; }
    let other = sqrt(square);
    let a = (from * cosine - into * other) / (from * cosine + into * other);
    let b = (into * cosine - from * other) / (into * cosine + from * other);
    return 0.5 * (a * a + b * b), other;
}

// And how much a bare metal gives back (Fresnel's equations for n + ik, from air)
fn metal_back(cosine: f64, n: f64, k: f64) -> f64 {
    let c2 = cosine * cosine;
    let s2 = 1.0 - c2;
    let t0 = n * n - k * k - s2;
    let ab = sqrt(t0 * t0 + 4.0 * n * n * k * k);
    let a = sqrt(max(0.0, 0.5 * (ab + t0)));
    let t1 = ab + c2;
    let t2 = 2.0 * a * cosine;
    let across = (t1 - t2) / (t1 + t2);
    let t3 = c2 * ab + s2 * s2;
    let t4 = t2 * s2;
    return 0.5 * across * (1.0 + (t3 - t4) / (t3 + t4));
}

// Rough metal: GGX's facets. `z` is along the surface's normal.
fn facets(z: f64, rough: f64) -> f64 {
    let a2 = rough * rough;
    let d = z * z * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d);
}

fn slope(v: double3, rough: f64) -> f64 {
    let z2 = max(v.z * v.z, 1.0e-12);
    return 0.5 * (sqrt(1.0 + rough * rough * (1.0 - min(z2, 1.0)) / z2) - 1.0);
}

fn seen_one(v: double3, rough: f64) -> f64 { 1.0 / (1.0 + slope(v, rough)) }
fn seen_both(v: double3, l: double3, rough: f64) -> f64 { 1.0 / (1.0 + slope(v, rough) + slope(l, rough)) }

// One of the facets that are seen from `v` (Dupuy and Benyoub 2023)
fn seen_facet(v: double3, rough: f64, u: f64, w: f64) -> double3 {
    let s = normalize(double3 { v.x * rough, v.y * rough, v.z });
    let z = (1.0 - w) * (1.0 + s.z) - s.z;
    let flat = sqrt(clamp(1.0 - z * z, 0.0, 1.0));
    let h = double3 { flat * cos(TAU * u), flat * sin(TAU * u), z } + s;
    return normalize(double3 { h.x * rough, h.y * rough, max(h.z, 1.0e-9) });
}
