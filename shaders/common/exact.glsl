// shaders/common/exact.glsl (WS1): replacements for what Vulkan leaves open, equal to the last bit on every chip.
// docs/ARCHITECTURE.md §11. Include it in every simulation shader; the exact pass (native/exact/) refuses / sqrt dot and
// the like there and points here. All of it is + - * on 32-bit decimals and whole numbers.
#ifndef AGON_EXACT
#define AGON_EXACT

float exact_dot(vec2 a, vec2 b) { return a.x * b.x + a.y * b.y; }
float exact_dot(vec3 a, vec3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
float exact_dot(vec4 a, vec4 b) { return a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w; }

// 1 / x for x > 0: a start value from whole numbers, then three Newton steps.
float exact_rcp(float x) {
    float r = intBitsToFloat(0x7EF311C7 - floatBitsToInt(x));
    r = r * (2.0 - x * r);
    r = r * (2.0 - x * r);
    return r * (2.0 - x * r);
}
// 1 / square root of x for x > 0. The square root itself is x * exact_rsq(x).
float exact_rsq(float x) {
    float h = 0.5 * x, r = intBitsToFloat(0x5F3759DF - (floatBitsToInt(x) >> 1));
    r = r * (1.5 - h * r * r);
    r = r * (1.5 - h * r * r);
    return r * (1.5 - h * r * r);
}

// Random numbers without a running state: the same function as core::rand in src/core/core.goose. 64-bit values come in
// two halves, the lower one first.
uint exact_stir(uint h, uint value) {
    uint k = value * 0xcc9e2d51u;
    uint m = h ^ (((k << 15) | (k >> 17)) * 0x1b873593u);
    return ((m << 13) | (m >> 19)) * 5u + 0xe6546b64u;
}
uint exact_calm(uint h) {
    uint x = (h ^ (h >> 16)) * 0x85ebca6bu;
    x = (x ^ (x >> 13)) * 0xc2b2ae35u;
    return x ^ (x >> 16);
}
uint exact_rand(uvec2 seed, uvec2 tick, uvec2 x, uvec2 y, uvec2 z, uint purpose) {
    uint h = exact_stir(exact_stir(purpose, seed.x), seed.y);
    h = exact_stir(exact_stir(h, tick.x), tick.y);
    h = exact_stir(exact_stir(h, x.x), x.y);
    h = exact_stir(exact_stir(h, y.x), y.y);
    h = exact_stir(exact_stir(h, z.x), z.y);
    return exact_calm(h);
}

#endif
