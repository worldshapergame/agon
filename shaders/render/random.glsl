// shaders/render/random.glsl (WS6): numbers that look random, without a state. The mixing is pcg3d (Jarzynski and Olano,
// "Hash Functions for GPU Rendering", 2020), as Specter has it in random.slang.
#ifndef AGON_RENDER_RANDOM
#define AGON_RENDER_RANDOM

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
vec3 random3(uvec3 seed) { return vec3(mixed(seed) >> 8) * (1.0 / 16777216.0); }
// Light as an image of 11, 11 and 10 bits can hold it, rounded up or down by luck. Without it, an average over many frames never
// gets where it should: the steps towards it are smaller than what the image can tell apart, blue above all.
vec3 dithered(vec3 c, uvec3 luck) {
    const uvec3 BELOW = uvec3((1u << 17) - 1u, (1u << 17) - 1u, (1u << 18) - 1u);
    return uintBitsToFloat((floatBitsToUint(clamp(c, 1.0e-4, 6.0e4)) + (luck & BELOW)) & ~BELOW);
}
// Points that fill a square evenly, however many of them are taken (Roberts' R2); `i` counts them
vec2 spread(uint i) { return fract(vec2(0.5) + vec2(uvec2(i * 3242174889u, i * 2447445414u) >> 8) * (1.0 / 16777216.0)); }

// A way over the half sphere above n, as matt surfaces send light: more often steep than flat
vec3 matt_way(vec2 u) {
    float r = sqrt(u.x), a = 6.2831853 * u.y;
    return vec3(r * cos(a), r * sin(a), sqrt(max(1.0 - u.x, 0.0)));
}
#endif
