// Ported from Specter (MIT, Copyright (c) 2026 Specter contributors) — crates/specter-core/src/optics.rs, metals.rs, gloss.rs
//
// src/render/optics.goose (WS6): how light goes through clear things and comes back from metals, by what was measured of
// real ones at the eight wavelengths. Nothing here is shaped to look nice: every number is a measurement, or follows from
// one. Air is taken to slow light not at all (it does by 3 parts in 10,000, which no eye sees).
import vec;
import std;
import math;
import .spectral;
namespace render;

struct Clear { n: Bands, takes: Bands }                // how many times slower light goes in it; what a metre takes, as e^-this
struct Metal { n: Bands, k: Bands }                    // light hardly gets in; what comes back follows from these two

let WATER = Clear {                                     // (takes: Pope and Fry, 1997, as the eight numbers that give the right colours: tests/render/study/water.py)
    [1.34201, 1.34050, 1.33876, 1.33677, 1.33497, 1.33344, 1.33245, 1.33142],
    [0.0042, 0.0115, 0.0053, 0.0285, 0.0471, 0.1195, 0.3098, 0.3120] };
let ICE = Clear {
    [1.31790, 1.31651, 1.31489, 1.31298, 1.31130, 1.30981, 1.30880, 1.30780],
    [9.0640e-04, 0.0016, 0.0041, 0.0150, 0.0445, 0.0995, 0.1739, 0.3161] };
let WINDOW = Clear {
    [1.53518, 1.53314, 1.53076, 1.52802, 1.52553, 1.52343, 1.52209, 1.52072],
    [6.7854, 6.7817, 4.5542, 3.7469, 4.7231, 8.2343, 12.1043, 17.3416] };
let CROWN = Clear {
    [1.52867, 1.52657, 1.52414, 1.52138, 1.51891, 1.51684, 1.51554, 1.51421],
    [0.2810, 0.3195, 0.2771, 0.2397, 0.1653, 0.2065, 0.2407, 0.2407] };
let DIAMOND = Clear {
    [2.45671, 2.44957, 2.44140, 2.43225, 2.42419, 2.41763, 2.41358, 2.40956],
    [0.0; 8] };
let SILVER = Metal {
    [0.0476, 0.0400, 0.0461, 0.0500, 0.0578, 0.0513, 0.0593, 0.0499],
    [2.3193, 2.5225, 2.7854, 3.1343, 3.5266, 3.8941, 4.1759, 4.4868] };
let GOLD = Metal {
    [1.4576, 1.4277, 1.3370, 0.9627, 0.4718, 0.2799, 0.2048, 0.1399],
    [1.9556, 1.9371, 1.8738, 1.8763, 2.3673, 2.9119, 3.3021, 3.7013] };
let COPPER = Metal {
    [1.2727, 1.2468, 1.2461, 1.2126, 1.0552, 0.6493, 0.2940, 0.2199],
    [2.2305, 2.3339, 2.4495, 2.5720, 2.5838, 2.7629, 3.2427, 3.7518] };
let ALUMINIUM = Metal {
    [0.5337, 0.5909, 0.6807, 0.8144, 0.9834, 1.1921, 1.3664, 1.6270],
    [5.0517, 5.2935, 5.6134, 6.0496, 6.5351, 7.0301, 7.4059, 7.8031] };
let IRON = Metal {
    [2.3825, 2.5130, 2.6400, 2.7616, 2.9291, 2.9323, 2.8829, 2.9187],
    [2.6649, 2.7279, 2.8011, 2.8854, 2.9253, 2.9976, 3.0535, 3.1020] };
let CHROME = Metal {
    [2.1075, 2.2320, 2.4425, 2.7842, 3.1243, 3.2136, 3.1643, 3.0891],
    [2.9571, 3.0697, 3.2021, 3.3054, 3.3300, 3.3000, 3.3028, 3.3411] };
let TITANIUM = Metal {
    [2.1575, 2.2280, 2.3013, 2.3744, 2.5168, 2.6090, 2.6764, 2.7622],
    [2.9875, 3.0190, 3.0774, 3.2095, 3.3994, 3.5977, 3.7284, 3.8426] };
let BRASS = Metal {
    [1.3638, 1.2171, 0.9611, 0.6837, 0.5435, 0.4628, 0.4490, 0.4450],
    [1.7880, 1.7931, 1.9086, 2.2553, 2.6919, 3.1236, 3.4340, 3.7780] };

// ── A smooth face (Fresnel) ─────────────────────────────────────────────────────────────

// What a face between two clear things gives back of light that comes to it at `upright`, the cosine of its angle to the
// normal. `eta`: how many times slower light is on the far side. Light that cannot get out comes back whole.
fn dielectric(upright: f32, eta: f32) -> f32 {
    let c = clamp(upright, 0.0, 1.0);
    let sideways = (1.0 - c * c) / (eta * eta);
    if sideways >= 1.0 { return 1.0; }
    let on = sqrt(1.0 - sideways);
    let along = (c - eta * on) / (c + eta * on);
    let across = (eta * c - on) / (eta * c + on);
    return 0.5 * (along * along + across * across);
}

// And what a smooth metal gives back, from air
fn conductor(upright: f32, n: f32, k: f32) -> f32 {
    let c = clamp(upright, 0.0, 1.0);
    let c2 = c * c;
    let s2 = 1.0 - c2;
    let first = n * n - k * k - s2;
    let both = sqrt(first * first + 4.0 * n * n * k * k);
    let a = sqrt(max(0.5 * (both + first), 0.0));
    let side = 2.0 * a * c;
    let along = (both + c2 - side) / (both + c2 + side);
    let top = c2 * both + s2 * s2;
    let across = along * (top - side * s2) / (top + side * s2);
    return 0.5 * (along + across);
}
fn metal_back(m: const Metal&, upright: f32) -> Bands {
    var b = NONE;
    for i in 0..8 { b[i] = conductor(upright, m.n[i], m.k[i]); }
    return b;
}

// The curves the graphics chip uses instead, because they can be summed over the tiny mirrors of a rough face once for all
// surfaces: Schlick's (1994), Hoffman's term ("Generalization of Adobe's Fresnel model", 2023), and for clear things one
// more. Metals: within 3 parts in 100 of what was measured; clear things: within 2.
let BENT: f32 = 0.14285715;                            // the cosine at which Hoffman's term is most: 82 degrees from straight
fn schlick(upright: f32, straight: f32) -> f32 { return straight + (1.0 - straight) * raised(1.0 - clamp(upright, 0.0, 1.0), 5.0); }
fn hoffman_term(upright: f32) -> f32 {
    let c = clamp(upright, 0.0, 1.0);
    return c * raised(1.0 - c, 6.0) / (BENT * raised(1.0 - BENT, 6.0));
}
fn besides(upright: f32) -> f32 {
    let c = clamp(upright, 0.0, 1.0);
    return c * raised(1.0 - c, 3.0);
}

// How much of Hoffman's term and of `besides` a clear thing has that gives back `straight` of light falling straight on it
fn clear_parts(straight: f32) -> f32, f32 {
    let root = sqrt(clamp(straight, 0.0, 1.0));
    let at = clamp(root, 0.13228757, 0.5);             // fitted between these; beyond, less and less towards a perfect mirror
    let fade = min((1.0 - root) / 0.5, 1.0);
    return fade * (((1.2604402 * at - 2.4040767) * at + 0.90295152) * at - 0.16723004),
           fade * (((13.162666 * at - 18.852907) * at + 7.9199964) * at - 0.45414694);
}
// What gives back less than ice (1.75 %), the least of all solids and fluids, is made of small things with gaps between,
// as grass, which hide the flattest light among them.
fn flattest(straight: f32) -> f32 { return min(straight / 0.0175, 1.0); }
fn clear_back(upright: f32, straight: f32) -> f32 {
    let h, o = clear_parts(straight);
    let c = clamp(upright, 0.0, 1.0);
    let more = raised(1.0 - c, 5.0);
    return straight * (1.0 - more) + flattest(straight) * (more + h * hoffman_term(c) + o * besides(c));
}
fn straight_of(index: f32) -> f32 { return (index - 1.0) * (index - 1.0) / ((index + 1.0) * (index + 1.0)); }

// How much less than Schlick's curve a metal gives back at BENT, for each part it gives back straight
fn metal_drop(m: const Metal&) -> Bands {
    let straight = metal_back(m, 1.0);
    let bent = metal_back(m, BENT);
    var b = NONE;
    for i in 0..8 { b[i] = (schlick(BENT, straight[i]) - bent[i]) / straight[i]; }
    return b;
}

// ── Wavelengths part ────────────────────────────────────────────────────────────────────

// How far the index at each wavelength lies from that at 542.5 nm, for each 1 the index there is above 1: window glass's
// measured course. Where nothing says more, clear things part light as it does; `parts` times as much where something does.
fn window_course(i: i64) -> f32 { return (WINDOW.n[i] - WINDOW.n[4]) / (WINDOW.n[4] - 1.0); }
fn parted(index: f32, parts: f32, i: i64) -> f32 { return index + (index - 1.0) * parts * window_course(i); }
// How many times as much as window glass this one parts light: from its index at both ends of the eight
fn parts_of(n: Bands) -> f32 { return (n[0] - n[7]) / (n[4] - 1.0) / (window_course(0) - window_course(7)); }

// ── Metal in any colour ─────────────────────────────────────────────────────────────────
// What a metal gives back depends on the wavelength, and it has no colour besides that. Six were measured; any other
// colour that metal has is made of those that look most like it.

let METALS = [IRON, COPPER, GOLD, ALUMINIUM, BRASS, CHROME];
let METALS_BACK: Bands[6] = [
    [0.486, 0.492, 0.499, 0.509, 0.512, 0.520, 0.527, 0.533], [0.498, 0.525, 0.549, 0.579, 0.613, 0.748, 0.903, 0.943],
    [0.409, 0.408, 0.404, 0.483, 0.755, 0.889, 0.933, 0.963], [0.924, 0.923, 0.921, 0.919, 0.916, 0.913, 0.910, 0.904],
    [0.379, 0.402, 0.487, 0.655, 0.774, 0.844, 0.871, 0.891], [0.542, 0.551, 0.558, 0.559, 0.555, 0.551, 0.552, 0.557] ];

// How much each measured metal counts for one whose colour's parts are 1 together (and as bright as `all`, if that is not
// below 0), and how bright each is itself
fn metal_weights(wanted: float3, all: f32) -> f32[6], f32[6] {
    var weight: f32[6] = [0.0; 6];
    var bright: f32[6] = [0.0; 6];
    for back, i in METALS_BACK {
        let looks = color_of(back);
        bright[i] = looks.x + looks.y + looks.z;
        let off = looks / bright[i] - wanted;
        var apart = dot(off, off);
        if all >= 0.0 { apart += (bright[i] - all) * (bright[i] - all) * 0.01; }
        weight[i] = 1.0 / ((apart + 1.0e-5) * (apart + 1.0e-5));
    }
    return weight, bright;
}

// What metal in this colour gives back of light falling straight on it
fn metal_like(color: float3) -> Bands {
    let all = color.x + color.y + color.z;
    if all <= 0.0 { return NONE; }
    let wanted = color / all;
    let weight, bright = metal_weights(wanted, -1.0);
    var like = NONE;
    for back, i in METALS_BACK { like = like + back * (weight[i] / bright[i] / sum(weight)); }
    // What it looks else than those do is a thin layer on it: of light that gets through, some is gone
    let looks = color_of(like);
    let layer = light_bands(float3 { wanted.x / max(looks.x, 1.0e-3), wanted.y / max(looks.y, 1.0e-3), wanted.z / max(looks.z, 1.0e-3) });
    for i in 0..8 { like[i] = clamp(like[i] * layer[i] * all, 0.0, 1.0); }
    return like;
}
// And how much less than Schlick's curve near the edge, for one as bright as `all`: its red, green and blue together
fn metal_like_drop(wanted: float3, all: f32) -> Bands {
    let weight, bright = metal_weights(wanted, all);
    var drop = NONE;
    for metal, i in METALS { drop = drop + metal_drop(metal) * (weight[i] / sum(weight)); }
    return drop;
}

// ── A rough face ────────────────────────────────────────────────────────────────────────
// Made of tiny mirrors that lean as GGX has it and stand in each other's light (Walter and others, 2007; Heitz, 2014).
// How much comes back of evenly bright surroundings, for each roughness a row, and in it for each square root of the cosine
// of the angle looked from: for each part given back straight, how much besides (Schlick), of Hoffman's term, of `besides`.

let GLOSS_STEPS: i64 = 32;

fn gloss_entry(row: i64, column: i64) -> f32[4] {
    let turns = 16;
    let depths = 32;
    let rough = row / (GLOSS_STEPS - 1.0);
    let a = max(rough * rough, 1.0e-4);
    let root = column / (GLOSS_STEPS - 1.0);
    let upright = max(root * root, 1.0e-5);
    let flat = sqrt(1.0 - upright * upright);
    var sums = [0.0; 4];
    for i in 0..turns {
        let turn = PI * (i + 0.5) / turns;
        for j in 0..depths {
            // Leaning as those do that can be seen from there (Dupuy and Benyoub, 2023); the other side is the same
            let s = normalize(double3 { flat * a, 0.0, upright });
            let z = (1.0 - (j + 0.5) / depths) * (1.0 + s.z) - s.z;
            let around = sqrt(max(1.0 - z * z, 0.0));
            let h = normalize(double3 { (around * cos(turn) + s.x) * a, around * sin(turn) * a, max(z + s.z, 0.0) });
            let met = h.x * flat + h.z * upright;
            let out = 2.0 * met * h.z - upright;
            if out <= 0.0 || met <= 0.0 { continue; }
            let hidden_in = sqrt(a * a + (1.0 - a * a) * upright * upright);
            let hidden_out = sqrt(a * a + (1.0 - a * a) * out * out);
            let through = out * (upright + hidden_in) / (upright * hidden_out + out * hidden_in) / (turns * depths);
            let more = pow(1.0 - met, 5.0);
            sums[0] += through * (1.0 - more);
            sums[1] += through * more;
            sums[2] += through * met * pow(1.0 - met, 6.0) / (BENT * pow(1.0 - BENT as f64, 6.0));
            sums[3] += through * met * pow(1.0 - met, 3.0);
        }
    }
    return [sums[0] as f32, sums[1] as f32, sums[2] as f32, sums[3] as f32];
}
