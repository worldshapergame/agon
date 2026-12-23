// Ported from Specter (MIT, Copyright (c) 2026 Specter contributors) — crates/specter-core/src/optics.rs, gloss.rs
//
// shaders/render/optics.glsl (WS6): what surfaces and clear things do with light. The numbers and where they come from are
// in src/render/optics.goose and looks.goose; here are the same curves for the graphics chip.
// Who includes this puts the table of rough faces (render::gloss_entry) at AT_GLOSS.
#ifndef AGON_RENDER_OPTICS
#define AGON_RENDER_OPTICS
#include "common.glsl"

struct Look {                      // one recipe as light sees it; render::Look has the same fields
    Bands give;                    // matt: what comes back of each wavelength; metal: the same of light falling straight on it
    Bands more;                    // metal: how much less than Schlick's curve comes back near the edge; clear: what a metre takes, as e^-this
    vec4 body;                     // how many times slower light goes in it, at 542.5 nm; how many times as much as window glass it parts light; roughness; how much of it is metal
    vec4 face;                     // what a clear face gives back straight on; its parts of Hoffman's term and of `besides`; 1: light goes through
    Bands glow;                    // light it gives off itself
};
layout(std430, binding = AT_LOOKS) readonly buffer Looks { Look looks[]; };

bool is_clear(Look k) { return k.face.w > 0.5; }
bool is_mirror(Look k) { return k.body.w > 0.5 && k.body.z < 0.1; }      // so smooth a metal that a rough face's spread is less than a pixel sees
bool is_coated(Look k) { return k.face.x > 0.0 && k.body.w <= 0.5; }     // a clear face lies over the matt light

// ── A smooth face ───────────────────────────────────────────────────────────────────────
// What a face between two clear things gives back of light that comes to it at this cosine; `eta`: how many times slower
// light goes on the far side; `on`: the cosine it goes on with, 0 if none gets through
float dielectric(float cosine, float eta, out float on) {
    float c = clamp(cosine, 0.0, 1.0), sideways = (1.0 - c * c) / (eta * eta);
    on = 0.0;
    if (sideways >= 1.0) return 1.0;
    on = sqrt(1.0 - sideways);
    float along = (c - eta * on) / (c + eta * on), across = (eta * c - on) / (eta * c + on);
    return 0.5 * (along * along + across * across);
}
// The index at one of the eight wavelengths: window glass's course, `parts` times as strong
const Bands WINDOW_COURSE = Bands(0.018362, 0.014481, 0.009952, 0.004738, 0.0, -0.003996, -0.006546, -0.009153);
Bands index_of(Look k) {
    float part = (k.body.x - 1.0) * k.body.y;
    return Bands(k.body.x + part * WINDOW_COURSE[0], k.body.x + part * WINDOW_COURSE[1]);
}

// The curves for light that comes back, by the cosine at the tiny mirror it meets (src/render/optics.goose says from where)
const float BENT_MOST = 1.0 / (0.14285715 * 0.39656963);         // 1 / (c (1 - c)^6) at c = 1/7
Bands given_back(Look k, float cosine) {
    float c = clamp(cosine, 0.0, 1.0), d = 1.0 - c, d2 = d * d, d5 = d2 * d2 * d, bent = c * d5 * d * BENT_MOST;
    float whole = min(k.face.x / 0.0175, 1.0);                   // what gives back less than ice hides the flattest light
    float clear = k.face.x * (1.0 - d5) + whole * (d5 + k.face.y * bent + k.face.z * c * d2 * d);
    if (k.body.w <= 0.0) return bands(clear);
    Bands metal = k.give * (1.0 - d5) + bands(d5) - times(k.more, k.give) * bent;
    return bands(clear * (1.0 - k.body.w)) + metal * k.body.w;
}

// ── A rough face, made of tiny mirrors (GGX) ────────────────────────────────────────────
layout(binding = AT_GLOSS) uniform sampler2D gloss_table;
// What such a face gives back of light that is the same from everywhere, seen at this cosine
Bands given_back_all(Look k, float cosine) {
    vec4 t = textureLod(gloss_table, (vec2(sqrt(clamp(cosine, 0.0, 1.0)), k.body.z) * 31.0 + 0.5) / 32.0, 0.0);
    float whole = min(k.face.x / 0.0175, 1.0);
    float clear = k.face.x * t.x + whole * (t.y + k.face.y * t.z + k.face.z * t.w);
    if (k.body.w <= 0.0) return bands(clear);
    Bands metal = k.give * t.x + bands(t.y) - times(k.more, k.give) * t.z;
    return bands(clear * (1.0 - k.body.w)) + metal * k.body.w;
}
// How much of the light from way l it sends to way v, for each steradian and each cosine at l; `wide`: how wide the light is, as an angle
Bands gloss_from(Look k, vec3 n, vec3 v, vec3 l, float wide) {
    vec3 h = normalize(v + l);
    float nv = max(dot(n, v), 1.0e-4), nl = max(dot(n, l), 1.0e-4), nh = clamp(dot(n, h), 0.0, 1.0);
    float a2 = square(square(k.body.z)) + 0.125 * wide * wide;   // (a disc lets the tiny mirrors lean half as far as it is wide)
    float e = nh * nh * (a2 - 1.0) + 1.0, spread = a2 / (PI * e * e);
    float seen = 0.5 / (nl * sqrt(nv * nv * (1.0 - a2) + a2) + nv * sqrt(nl * nl * (1.0 - a2) + a2));
    return given_back(k, dot(v, h)) * (spread * seen);
}
// One of the tiny mirrors that are seen from v (Dupuy and Benyoub, 2023); all in the surface's own axes, z along its normal
vec3 seen_mirror(vec3 v, float rough, vec2 u) {
    float a = rough * rough;
    vec3 s = normalize(vec3(v.xy * a, v.z));
    float z = (1.0 - u.y) * (1.0 + s.z) - s.z, flat_ = sqrt(clamp(1.0 - z * z, 0.0, 1.0)), turn = 6.2831853 * u.x;
    vec3 h = vec3(flat_ * cos(turn), flat_ * sin(turn), z) + s;
    return normalize(vec3(h.xy * a, max(h.z, 1.0e-6)));
}
// Of the light one of those sends from l to v, what other tiny mirrors do not catch on the way out
float not_caught(float v, float l, float rough) {
    float a2 = square(square(rough));
    float to_v = sqrt(a2 + (1.0 - a2) * v * v), to_l = sqrt(a2 + (1.0 - a2) * l * l);
    return l * (v + to_v) / max(v * to_l + l * to_v, 1.0e-9);
}

// What of the light on it a surface sends on without a direction: what did not come back at its face
Bands matt_of(Look k, float cosine) {
    if (k.body.w >= 1.0) return bands(0.0);
    return times(k.give, bands(1.0) - given_back_all(k, cosine)) * (1.0 - k.body.w);
}

// The facts of common.glsl about a surface
uint facts_of(Look k, bool glass) {
    // (the shine of a rough coat is so wide that the rays for its matt light do for both)
    uint needs = k.body.w > 0.5 ? NEEDS_GLOSS : k.face.x > 0.0 && k.body.z < 0.5 ? NEEDS_BOTH : NEEDS_MATT;
    return needs | (glass ? BEHIND_GLASS : 0u) | (uint(clamp(k.body.z, 0.0, 1.0) * 31.0 + 0.5) << 3);
}

#endif
