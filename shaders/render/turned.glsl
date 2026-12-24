// shaders/render/turned.glsl (WS6): what a pixel keeps besides its images when its surface is seen through glass or water or
// in a mirror. Written and read for such pixels only: their distance has a minus sign.
#ifndef AGON_RENDER_TURNED
#define AGON_RENDER_TURNED
struct Turned {
    float x, y, z;       // where the surface is, whose light comes here
    uint way;            // the way the eye's light goes when it gets there
    float first;         // how far it is to the first face, if that mirrors something else (0: it does not)
    uint first_way;      // out of that face; from light.comp PASS=2 on: the light it mirrors (pack_light)
    uint first_look;     // 12 bits; above them what clear thing the surface lies in, plus one
};
layout(std430, binding = AT_TURNED) buffer TurnedPixels { Turned turned_pixels[]; };
// Light in 32 bits: three times 9, and a power of two for all
uint pack_light(vec3 c) {
    float power = clamp(ceil(log2(max(max(c.r, c.g), max(c.b, 1.0e-6)) * 1.002)), -15.0, 16.0);
    uvec3 q = uvec3(clamp(c * exp2(9.0 - power) + 0.5, 0.0, 511.0));
    return q.x | (q.y << 9) | (q.z << 18) | (uint(power + 15.0) << 27);
}
vec3 unpack_light(uint v) { return vec3(v & 511u, (v >> 9) & 511u, (v >> 18) & 511u) * exp2(float(v >> 27) - 24.0); }
#endif
