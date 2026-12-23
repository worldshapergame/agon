// shaders/render/random.glsl (WS6): numbers that look random, without a state. The mixing is pcg3d (Jarzynski and Olano,
// "Hash Functions for GPU Rendering", 2020), as Specter has it in random.slang.
#ifndef AGON_RENDER_RANDOM
#define AGON_RENDER_RANDOM
#include "common.glsl"

uvec3 mixed(uvec3 v) {
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z; v.y += v.z * v.x; v.z += v.x * v.y;
    return v;
}
uint hashed(uint x) {                      // one number from one (murmur3's end)
    x = (x ^ (x >> 16)) * 0x85ebca6bu;
    x = (x ^ (x >> 13)) * 0xc2b2ae35u;
    return x ^ (x >> 16);
}
// One number from four, for tables: other places nearly never get the same (each goes in after the one before it is mixed)
uint key_from(uvec3 at, uint what) {
    uint h = at.x * 0x8da6b343u;
    h = (h ^ (h >> 15) ^ at.y) * 0xd8163841u;
    h = (h ^ (h >> 14) ^ at.z) * 0xcb1ab31fu;
    h = (h ^ (h >> 15) ^ what) * 0x9e3779b1u;
    h = (h ^ (h >> 13)) * 0xc2b2ae35u;
    return max(h ^ (h >> 16), 1u);
}
vec3 random3(uvec3 seed) { return vec3(mixed(seed) >> 8) * (1.0 / 16777216.0); }
// Light as an image of 11, 11 and 10 bits can hold it, rounded up or down by luck. Without it, an average over many frames never
// gets where it should: the steps towards it are smaller than what the image can tell apart, blue above all.
vec3 dithered(vec3 c, uint luck) {
    const uvec3 BELOW = uvec3((1u << 17) - 1u, (1u << 17) - 1u, (1u << 18) - 1u);
    uvec3 by = (uvec3(luck) + uvec3(0u, 0x55555555u, 0xAAAAAAAAu)) >> uvec3(15u, 15u, 14u);
    return uintBitsToFloat((floatBitsToUint(clamp(c, 1.0e-4, 6.0e4)) + by) & ~BELOW);
}
// A number for each pixel and frame that is far from those of its neighbours in both (Roberts' R2 over the picture, the golden ratio over time)
uint even_luck(ivec2 at) { return uint(at.x) * 0xC13FA9A9u + uint(at.y) * 0x91E10DA5u + frame.count.x * 0x9E3779B9u; }
// Points that fill a square evenly, however many of them are taken (Roberts' R2); `i` counts them
vec2 spread(uint i) { return fract(vec2(0.5) + vec2(uvec2(i * 3242174889u, i * 2447445414u) >> 8) * (1.0 / 16777216.0)); }

// A way over the half sphere above n, as matt surfaces send light: more often steep than flat
vec3 matt_way(vec2 u) {
    float r = sqrt(u.x), a = 6.2831853 * u.y;
    return vec3(r * cos(a), r * sin(a), sqrt(max(1.0 - u.x, 0.0)));
}
#endif
