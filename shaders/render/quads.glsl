// shaders/render/quads.glsl (WS6): which pixel of each 2 x 2 has the ray of light.comp PASS=1, and what for. filter.comp
// works the same out again, so nothing of it has to be kept.
#ifndef AGON_RENDER_QUADS
#define AGON_RENDER_QUADS
const int RAY_NONE = 0, RAY_MATT = 1, RAY_GLOSS = 2, RAY_GLASS = 3;

ivec2 pixel_of(ivec2 quad) {
    uint t = frame.count.x & 3u;                                          // each of the four in turn
    return min(quad * 2 + ivec2(t == 1u || t == 2u ? 1 : 0, t == 1u || t == 3u ? 1 : 0), frame.size.xy - 1);
}
int ray_of(ivec2 quad, Look k, bool sky, bool glass) {
    bool other = ((quad.x + quad.y + int(frame.count.x >> 2)) & 1) != 0;   // half of the quads each, like a chess board
    if (glass && (sky || other)) return RAY_GLASS;
    if (sky) return RAY_NONE;
    if (k.body.w > 0.5) return RAY_GLOSS;
    return k.face.x > 0.0 && other ? RAY_GLOSS : RAY_MATT;
}
// What the light of such a ray is kept without: about the share of it that this surface sends on, red, green and blue
vec3 without(int how, Look k, float cosine) {
    if (how == RAY_MATT) return max(color_of(k.give), 0.004);
    if (how == RAY_GLOSS) return max(color_of(given_back_all(k, cosine)), 0.004);
    return vec3(1.0);
}
#endif
