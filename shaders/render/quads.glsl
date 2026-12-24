// shaders/render/quads.glsl (WS6): the light of the bounce rays is found once for each 2 x 2 pixels, a quad. One of its pixels
// has the ray, each of the four in turn; which one, and what for, later passes work out again. What they need to know of
// the surface there, to see whether its light is of use to theirs, light.comp PASS=0 keeps in one word.
#ifndef AGON_RENDER_QUADS
#define AGON_RENDER_QUADS
#include "surface.glsl"
const float SUN_FAR = 6.5e4;                 // metres: a ray to the sun that has to look so far looks all the way
const int RAY_NONE = 0, RAY_MATT = 1, RAY_GLOSS = 2, RAY_GLASS = 3;

ivec2 turn_of(uint when) { uint t = when & 3u; return ivec2(t == 1u || t == 2u ? 1 : 0, t == 1u || t == 3u ? 1 : 0); }
ivec2 pixel_of(ivec2 quad) { return quad * 2 + turn_of(frame.count.x); }      // (the inner size is even)
bool outside(ivec2 quad) { return any(greaterThanEqual(uvec2(quad), uvec2(frame.size.xy >> 1))); }
// Half of the quads, like one colour of a chess board, look for what a coat or glass mirrors where there is such a thing; in the next four frames the others do
bool is_other(ivec2 quad) { return ((quad.x + quad.y + int(frame.count.x >> 2)) & 1) != 0; }
int ray_of(ivec2 quad, uint facts) {
    uint needs = needs_of(facts);
    if ((facts & BEHIND_GLASS) != 0u && (needs == NEEDS_NONE || is_other(quad))) return RAY_GLASS;
    if (needs == NEEDS_NONE) return RAY_NONE;
    if (needs == NEEDS_GLOSS) return RAY_GLOSS;
    return needs == NEEDS_BOTH && is_other(quad) ? RAY_GLOSS : RAY_MATT;
}
uint facts_at(ivec2 pixel) { return uint(texelFetch(tint_image, pixel, 0).a * 255.0 + 0.5); }

// The word of a quad: how far its pixel's surface is along the middle of the view, as a number of 16 bits (below 0: seen through
// glass or in a mirror; 0: only sky); the way out of the surface in 14 bits; whether the other colour of the chess board has
// other rays there; whether its light is what rough metal mirrors
const uint QUAD_SPLIT = 1u << 30, QUAD_GLOSS = 1u << 31;
uint pack_quad(float ahead, vec3 n, uint facts) {
    uint needs = needs_of(facts);
    if (needs == NEEDS_NONE) return 0u;
    return (packHalf2x16(vec2(clamp(ahead, -6.0e4, 6.0e4), 0.0)) & 0xFFFFu) | (pack_way(n, 7u) << 16)
         | (needs == NEEDS_BOTH || (facts & BEHIND_GLASS) != 0u ? QUAD_SPLIT : 0u) | (needs == NEEDS_GLOSS ? QUAD_GLOSS : 0u);
}

// Is the light at a quad of use here? What is asked is how far its surface is off this one's plane, measured in pixels, and
// whether it faces the same way. How far a place is off a plane is its distance times a sum of its place in the picture,
// plus something, so little is left to do for each quad.
struct Near {
    vec3 way;            // out of the surface, on the octahedron instead of the ball
    float turn;          // what facing another way counts
    vec4 plane;          // for the quad's column and row, for its distance, and alone
};
// `gloss`: how rough the metal here is, whose light comes from where it mirrors, so that a small turn shows other light; below 0: matt
Near near_of(vec3 n, float ahead, ivec2 pixel, float gloss) {
    Near k;
    k.way = n / (abs(n.x) + abs(n.y) + abs(n.z));
    k.turn = gloss < 0.0 ? 4.4 : 0.55 / square(0.5 * gloss * gloss + 0.01);
    vec3 across = vec3(dot(n, frame.right.xyz), dot(n, frame.down.xyz), dot(n, frame.ahead.xyz));
    vec2 each_ = across.xy * 2.0 / vec2(frame.size.xy);
    float first = across.z - across.x - across.y + dot(each_, 0.5 + frame.jitter.xy);
    k.plane = vec4(each_ * 2.0, first + dot(each_, vec2(turn_of(frame.count.x))), -ahead * (first + dot(each_, vec2(pixel)))) * (0.12 / (frame.eye.w * ahead));
    if (ahead < 0.0) k.plane = vec4(0.0, 0.0, 20.0 / ahead, -20.0);            // (what is mirrored lies on no such plane: only how far it is)
    return k;
}
// 0: the same surface; 1 and more: another
float apart(Near k, uint word, ivec2 quad) {
    float z = unpackHalf2x16(word).x;
    vec2 p = vec2(bitfieldExtract(word, 16, 7), bitfieldExtract(word, 23, 7)) * (2.0 / 126.0) - 1.0;
    float up = 1.0 - abs(p.x) - abs(p.y);
    p -= sign(p) * max(-up, 0.0);
    vec3 off = vec3(p, up) - k.way;
    return k.turn * dot(off, off) + abs(z * (dot(k.plane.xy, vec2(quad)) + k.plane.z) + k.plane.w);
}
// The same for four words at once; `places`: the bracket above for each of them
vec4 apart(Near k, uvec4 words, vec4 places) {
    vec4 z = vec4(unpackHalf2x16(words.x).x, unpackHalf2x16(words.y).x, unpackHalf2x16(words.z).x, unpackHalf2x16(words.w).x);
    vec4 x = vec4((words >> 16u) & 127u) * (2.0 / 126.0) - 1.0, y = vec4((words >> 23u) & 127u) * (2.0 / 126.0) - 1.0, up = 1.0 - abs(x) - abs(y), fold = max(-up, 0.0);
    x -= sign(x) * fold + k.way.x; y -= sign(y) * fold + k.way.y; up -= k.way.z;
    return k.turn * (x * x + y * y + up * up) + abs(z * places + k.plane.w);
}
#endif
