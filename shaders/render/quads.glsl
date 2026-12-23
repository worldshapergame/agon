// shaders/render/quads.glsl (WS6): which pixel of each 2 x 2 has the ray of light.comp PASS=0, and what for. Later passes
// work the same out again, so nothing of it has to be kept.
#ifndef AGON_RENDER_QUADS
#define AGON_RENDER_QUADS
#include "surface.glsl"
const int RAY_NONE = 0, RAY_MATT = 1, RAY_GLOSS = 2, RAY_GLASS = 3;

ivec2 pixel_of(ivec2 quad, uint when) {
    uint t = when & 3u;                                                   // each of the four in turn
    return min(quad * 2 + ivec2(t == 1u || t == 2u ? 1 : 0, t == 1u || t == 3u ? 1 : 0), frame.size.xy - 1);
}
ivec2 pixel_of(ivec2 quad) { return pixel_of(quad, frame.count.x); }
int ray_of(ivec2 quad, uint facts) {
    bool other = ((quad.x + quad.y + int(frame.count.x >> 2)) & 1) != 0;   // half of the quads each, like a chess board
    uint needs = needs_of(facts);
    if ((facts & BEHIND_GLASS) != 0u && (needs == NEEDS_NONE || other)) return RAY_GLASS;
    if (needs == NEEDS_NONE) return RAY_NONE;
    if (needs == NEEDS_GLOSS) return RAY_GLOSS;
    return needs == NEEDS_BOTH && other ? RAY_GLOSS : RAY_MATT;
}
uint facts_at(ivec2 pixel) { return uint(texelFetch(tint_image, pixel, 0).a * 255.0 + 0.5); }

// How much the light on the surface at another pixel says about the light on this one: 1 if it lies in the same plane, 0 if
// it is another. `gloss`: light that comes from where a rough mirror looks, so a small turn of the surface shows other light.
float alike(Surface s, ivec2 there, bool gloss) {
    float far = texelFetch(far_image, there, 0).x;
    if ((far < 0.0) != s.turned) return 0.0;
    vec3 n = surface_way(texelFetch(surface_image, there, 0).x), turn = n - s.n;
    float a = square(rough_of(s.facts)), off = dot(turn, turn) * (gloss ? 1.0 / square(0.5 * a + 0.01) : 8.0);
    // As far off this surface's plane as it is, beside how wide a pixel is there
    if (s.turned) off += 60.0 * abs(far / s.far + 1.0);
    else {
        vec3 q = frame.eye.xyz + normalize(way_through(ray_place(there))) * far - s.p;
        off += 0.35 * abs(dot(s.n, q)) / (frame.eye.w * s.far);
    }
    return exp(-off);
}
#endif
