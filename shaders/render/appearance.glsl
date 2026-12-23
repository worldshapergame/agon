// Ported from Specter (MIT, Copyright (c) 2026 Specter contributors) — shaders/appearance.slang, crates/specter-core/src/appearance.rs
//
// shaders/render/appearance.glsl (WS6): how light looks to one who stands in it, and what a screen has to show so that it looks the
// same there. How light, how colourful and of what hue a colour looks tells CIE's model CAM16 (Li and others, 2017; CIE 248:2022).
// In the dark the eye sees partly by its rods: as much as CIE 191:2010 says, in the colour Cao and others (2008) give.
// What depends on the eye's state is found once in a frame, in src/render/display.goose.
#ifndef AGON_RENDER_APPEARANCE
#define AGON_RENDER_APPEARANCE
#include "common.glsl"

struct Viewer { vec4 a, b; };                  // CAM16's F_L, N_bb, c z, A_w; 50000 / 13 N_c N_cb, (1.64 - 0.29^n)^0.73, c, F_L^0.25
layout(std430, binding = AT_WORK) readonly buffer Showing {
    vec4 to_cones[3], from_cones[3];           // rows: from light where 1 is the white the eye is used to, to what CAM16 adapts in; and from that to the screen's light
    Viewer scene, screen;
    vec4 rods;                                 // what the rods see, for each of what they take; w: how much of what the eye sees the cones see
    vec4 how;                                  // 1 / the exposure's share for the dark; from which lightness on it is rolled into white; saturation; how much livelier middling colours are
    vec4 shown;                                // the exposure's share for the dark
} showing;

vec3 by_rows(vec4 m[3], vec3 c) { return vec3(dot(m[0].xyz, c), dot(m[1].xyz, c), dot(m[2].xyz, c)); }
// What the cones send on, and the other way
vec3 answer(float lit, vec3 adapted) { vec3 f = pow(lit * abs(adapted) / 100.0, vec3(0.42)); return 400.0 * sign(adapted) * f / (f + 27.13) + 0.1; }
vec3 unanswer(float lit, vec3 sent) {
    vec3 y = sent - 0.1, a = min(abs(y), 399.99);
    return sign(y) * (100.0 / lit) * pow(27.13 * a / (400.0 - a), vec3(1.0 / 0.42));
}
struct Looks { float light, colourful; vec2 hue; };       // CAM16's J and M; cosine and sine of h
float eccentric(vec2 hue) { return (hue.x * -0.41614684 - hue.y * 0.9092974 + 3.8) * 0.25; }

Looks looks_to(Viewer v, vec3 adapted) {
    vec3 s = answer(v.a.x, adapted);
    vec2 ab = vec2(s.r - 12.0 * s.g / 11.0 + s.b / 11.0, (s.r + s.g - 2.0 * s.b) / 9.0);
    float grey = (2.0 * s.r + s.g + s.b / 20.0 - 0.305) * v.a.y, off = length(ab);
    Looks l;
    l.light = 100.0 * pow(max(grey / v.a.w, 0.0), v.a.z);
    l.hue = off > 0.0 ? ab / off : vec2(1.0, 0.0);
    float t = v.b.x * eccentric(l.hue) * off / (s.r + s.g + 21.0 * s.b / 20.0);
    l.colourful = pow(max(t, 0.0), 0.9) * sqrt(l.light / 100.0) * v.b.y * v.b.w;
    return l;
}
vec3 looks_from(Viewer v, Looks l) {
    if (l.light <= 0.0) return vec3(0.0);
    float t = pow(l.colourful / (v.b.w * sqrt(l.light / 100.0) * v.b.y), 1.0 / 0.9), p2 = v.a.w * pow(l.light / 100.0, 1.0 / v.a.z) / v.a.y + 0.305;
    float leaning = eccentric(l.hue), lean = 11.0 * l.hue.x + 108.0 * l.hue.y;
    if (lean < 0.0) t = min(t, 0.9 * 23.0 * v.b.x * leaning / -lean);        // (so colourful a colour is none: as colourful as can be, then)
    vec2 ab = 23.0 * p2 * t / (23.0 * v.b.x * leaning + t * lean) * l.hue;
    return unanswer(v.a.x, vec3(460.0 * p2 + 451.0 * ab.x + 288.0 * ab.y, 460.0 * p2 - 891.0 * ab.x - 261.0 * ab.y, 460.0 * p2 - 220.0 * ab.x - 6300.0 * ab.y) / 1403.0);
}

const vec3 SCREEN_BRIGHT = vec3(0.2126729, 0.7151522, 0.072175);
// Lightness above what a screen holds comes nearer and nearer to its white
float rolled(float light, float knee) {
    if (light <= knee) return light;
    float room = 100.0 - knee, t = clamp((light - knee) / (2.5 * room), 0.0, 1.0);
    return knee + room * t * (2.5 + t * (0.5 * t - 2.0));
}
// What is brighter in one colour than the screen can show loses of how intense it is what it has to; it stays as light and of its hue
vec3 fitted(vec3 c) {
    float most = max(c.r, max(c.g, c.b)), bright = dot(c, SCREEN_BRIGHT);
    if (most <= 1.0) return c;
    return bright < 1.0 ? bright + (c - bright) * (1.0 - bright) / (most - bright) : vec3(1.0);
}

// What the screen is to show, 1 its white, of light in the screen's red, green and blue as the exposure has it
vec3 shown_for(vec3 c) {
    c *= showing.how.x;
    c = showing.rods.w * c + max(dot(vec3(0.00415449, 0.6122969, 0.3699998), c), 0.0) * showing.rods.xyz;
    Looks l = looks_to(showing.scene, by_rows(showing.to_cones, c));
    l.colourful *= showing.how.z * showing.how.z;
    l.colourful *= 1.0 + showing.how.w * smoothstep(5.0, 35.0, l.light) * (1.0 - smoothstep(70.0, 100.0, l.light)) * smoothstep(1.0, 8.0, l.colourful) * (1.0 - smoothstep(28.0, 62.0, l.colourful));
    float light = l.light, knee = showing.how.y;
    l.light = rolled(light, knee);
    if (l.light < light) l.colourful *= sqrt(l.light / light);               // (as saturated as it was)
    c = by_rows(showing.from_cones, looks_from(showing.screen, l)) * showing.shown.x;
    // A bright light may use all the screen has, even at night; what is lit stays darker then
    float neutral = smoothstep(0.5, 1.0, showing.shown.x) * (1.0 - smoothstep(3.0, 21.0, l.colourful)), shoulder = 100.0 - knee;
    return mix(fitted(c), vec3(1.0), smoothstep(100.0 - 0.32 * neutral * shoulder, 100.0 + (1.5 - 0.85 * neutral) * shoulder, light));
}
#endif
