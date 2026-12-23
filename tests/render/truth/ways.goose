// Directions, and ways about them.
namespace ways;

import std;
import math;
import vec;

fn across(n: double3) -> double3, double3 {
    let side = if abs(n.y) < 0.9 { double3 { 0.0, 1.0, 0.0 } } else { double3 { 1.0, 0.0, 0.0 } };
    let a = normalize(cross(side, n));
    return a, cross(n, a);
}

// A way about `n`, as a matt surface sends light on
fn onward(r: rng&, n: double3) -> double3 {
    let a, b = across(n);
    let s = sqrt(rand_flt(r));
    let turn = TAU * rand_flt(r);
    return normalize(a * (s * cos(turn)) + b * (s * sin(turn)) + n * sqrt(max(0.0, 1.0 - s * s)));
}

// A way about `d` whose cosine with it is `c`
fn turned(r: rng&, d: double3, c: f64) -> double3 {
    let a, b = across(d);
    let turn = TAU * rand_flt(r);
    let flat = sqrt(max(0.0, 1.0 - c * c));
    return normalize(a * (flat * cos(turn)) + b * (flat * sin(turn)) + d * c);
}
