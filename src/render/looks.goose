// src/render/looks.goose (WS6): recipes as light sees them. A recipe says what a material is; a Look holds the few numbers
// shaders/render/optics.glsl needs of it, worked out once when recipes change.
import vec;
import std;
import math;
import matter;
import .spectral;
import .optics;
namespace render;

struct Look {                                          // the same fields as in shaders/render/optics.glsl
    give: Bands = NONE,                                // matt: what comes back of each wavelength; metal: the same of light falling straight on it
    more: Bands = NONE,                                // metal: how much less than Schlick's curve near the edge; clear: what a metre takes
    index: f32 = 1.0, parts: f32 = 0.0, rough: f32 = 1.0, metal: f32 = 0.0,
    straight: f32 = 0.0, hoffman: f32 = 0.0, besides: f32 = 0.0, clear: f32 = 0.0,
    glow: Bands = NONE,                                // 1,000 cd/m2
}
// As shaders/render/looks.glsl reads it: 32 numbers of 16 bits. The index less one, as that keeps more of its digits; the sign of the roughness says that it glows
fn packed_look(k: const Look&) -> u16[32] {
    var out: u16[32] = [0; 32];
    let few: f32[8] = [k.index - 1.0, k.parts, max(k.rough, 0.0), k.metal, k.straight, k.hoffman, k.besides, k.clear];
    for i in 0..8 {
        out[i] = signed_half(k.give[i]);
        out[8 + i] = signed_half(few[i]);
        out[16 + i] = signed_half(k.more[i]);
        out[24 + i] = signed_half(k.glow[i]);
    }
    if max(k.glow) > 0.0 { out[10] = out[10] | 0x8000; }
    return out;
}
fn signed_half(v: f32) -> u16 { let h = half_of(min(abs(v), 65504.0)); return if v < 0.0 { h | 0x8000 } else { h }; }
let MOST_LOOKS: i64 = 4095;                            // docs/ARCHITECTURE.md §4.2: up to 4,096 recipes; the last number says "sky"

fn face(k: Look&, index: f32, rough: f32) {
    k.index = index;
    k.rough = clamp(rough, 0.0, 1.0);
    k.straight = straight_of(index);
    let h, o = clear_parts(k.straight);
    k.hoffman = h;
    k.besides = o;
}
fn look_matt(color: float3) -> Look { return Look { give: surface_bands(color) }; }                 // like chalk: the same from everywhere, no shine
fn look_polished(color: float3, index: f32, rough: f32) -> Look { var k = look_matt(color); face(k, index, rough); return k; }
fn look_metal(m: const Metal&, rough: f32) -> Look { return Look { give: metal_back(m, 1.0), more: metal_drop(m), rough: rough, metal: 1.0 }; }
fn look_metal_like(color: float3, rough: f32) -> Look {
    let all = color.x + color.y + color.z;
    if all <= 0.0 { return Look { rough: rough, metal: 1.0 }; }
    return Look { give: metal_like(color), more: metal_like_drop(color / all, clamp(all, 0.75, 3.0)), rough: rough, metal: 1.0 };
}
fn look_clear(m: const Clear&) -> Look {
    var k = Look { give: ONES, more: m.takes, parts: parts_of(m.n), clear: 1.0 };
    face(k, m.n[4], 0.0);
    return k;
}

// Below this, what a recipe takes and scatters on a metre lets light through a thing one holds in a hand: it is drawn as
// clear. (No field of the recipe says so; the plan, §2, asks WS4 for one.)
let SEEN_THROUGH: f32 = 100.0;

// Light goes through it: its tags say "clear", or it says what a metre of it takes, and that is little. A recipe that says nothing about it is not clear.
fn is_clear(r: const matter::MaterialRecipe&) -> bool {
    let takes = r.absorption + r.scatter;              // (with a name, because Goose stops at `max` of a sum that has none)
    return r.metalness <= 0.0 && max(takes) < SEEN_THROUGH && (max(takes) > 0.0 || is_tagged(r.tags, "clear"));
}
fn is_tagged(tags: const u8[:], tag: const u8[:]) -> bool {         // words with a blank between them
    var from: i64 = 0;
    for i in 0..tags.len + 1 {
        if i < tags.len && tags[i] != ' ' { continue; }
        if tags[from..i] == tag { return true; }
        from = i + 1;
    }
    return false;
}
// The numbers of all materials light goes through. The world has to know them, or rays end at the face of water: world::clear_recipes(w, these)
fn clear_ones(m: const matter::Matter&, out: u32[>..]&) { out.clear(); for i in 0..m.recipes.len { if is_clear(m.recipes[i]) { out.push(i as! u32); } } }
fn light_of(c: u8[4]) -> float3 {                      // "#8D8A86" as a screen shows it (sRGB), in the colors of our light (BT.2020)
    fn one(v: u8) -> f64 { let x = v / 255.0; return if x <= 0.04045 { x / 12.92 } else { pow((x + 0.055) / 1.055, 2.4) }; }
    let r, g, b = one(c[0]), one(c[1]), one(c[2]);
    return float3 { (0.6274 * r + 0.3293 * g + 0.0433 * b) as f32, (0.0691 * r + 0.9195 * g + 0.0114 * b) as f32, (0.0164 * r + 0.0880 * g + 0.8956 * b) as f32 };
}
fn look_of(r: const matter::MaterialRecipe&) -> Look {
    // Most recipes only say the color people see on a button; then that is what their light is made of
    let unsaid: f32[3] = [0.5; 3];
    let color = if r.albedo == unsaid { light_of(r.color) } else { float3 { r.albedo[0], r.albedo[1], r.albedo[2] } };
    if is_clear(r) {
        var k = Look { give: ONES, more: r.absorption + r.scatter, parts: 1.0, clear: 1.0 };
        face(k, r.ior, r.roughness);
        return k;
    }
    var k = if r.metalness >= 0.5 { look_metal_like(color, r.roughness) } else { look_polished(color, r.ior, r.roughness) };
    if max(r.reflectance) > 0.0 { k.give = r.reflectance; }
    k.metal = r.metalness;
    // What it glows with at 20 degrees, in 1,000 cd/m2 (hot matter's light comes with WS4's temperatures)
    k.glow = k.give * (r.ambient_emissivity / 1000.0);
    return k;
}
