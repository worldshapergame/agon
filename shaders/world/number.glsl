// shaders/world/number.glsl (WS3): exact places, and the whole-number mathematics between them: src/world/number.goose for the
// chip. A 64-bit number is a uvec2, the lower half first.
#ifndef AGON_WORLD_NUMBER
#define AGON_WORLD_NUMBER
#include "../common/exact.glsl"

const float W_REACH = 4.0;                     // an answer is right up to this many cells of its level

struct Spot { uvec3 lo; ivec3 hi; ivec3 sub; };                // a place: cell of level 0 in two halves, and 1/32768 cell
struct WorldFrame { Spot at; int level; int detail; };         // 8 x 8 x 8 cells of a level

uvec2 w_plus(uvec2 a, uvec2 b) { uint c, lo = uaddCarry(a.x, b.x, c); return uvec2(lo, a.y + b.y + c); }
uvec2 w_minus(uvec2 a, uvec2 b) { uint c, lo = usubBorrow(a.x, b.x, c); return uvec2(lo, a.y - b.y - c); }
uvec2 w_long(int a) { return uvec2(uint(a), uint(a >> 31)); }
uvec2 w_times(int a, int b) { int hi, lo; imulExtended(a, b, hi, lo); return uvec2(uint(lo), uint(hi)); }
uvec2 w_square(int a) { uint m = uint(abs(a)), hi, lo; umulExtended(m, m, hi, lo); return uvec2(lo, hi); }
uvec2 w_left(uvec2 v, int n) {                 // n from 0 to 63
    uvec2 a = n >= 32 ? uvec2(0u, v.x) : v;
    n &= 31;
    return uvec2(a.x << n, (a.y << n) | ((a.x >> 1) >> (31 - n)));             // in two steps: by 32 at once is not defined
}
uvec2 w_right(uvec2 v, int n) {                // keeps the sign
    uvec2 a = n >= 32 ? uvec2(v.y, uint(int(v.y) >> 31)) : v;
    n &= 31;
    return uvec2((a.x >> n) | ((a.y << 1) << (31 - n)), uint(int(a.y) >> n));
}

float w_power(int n) { return intBitsToFloat((n + 127) << 23); }                       // 2^n, n from -126 to 127
float w_root(float x) { return x * exact_rsq(x); }                                     // square root; 0 gives 0
int w_floor(float x) { int i = int(x); return float(i) > x ? i - 1 : i; }
float w_clamp01(float x) { return x < 0.0 ? 0.0 : x > 1.0 ? 1.0 : x; }
float w_decimal(int v) { return float(v >> 8) * 256.0 + float(v & 255); }              // both parts are exact, so only the sum is rounded
float w_decimal(uint v) { return float(v >> 8) * 256.0 + float(v & 255u); }
float w_wide(uvec2 v) {
    float high = float(int(v.y) >> 8) * 16777216.0 + float(((v.y & 255u) << 16) | (v.x >> 16));
    return high * 65536.0 + float(v.x & 65535u);
}
uint w_high(uint a, uint b) { uint hi, lo; umulExtended(a, b, hi, lo); return hi; }
int w_bits(int n) { return n < 2 ? 0 : findMSB(n - 1) + 1; }                           // smallest b with 2^b >= n
int w_shifted(int v, int n) { return n >= 0 ? v << n : n < -31 ? 0 : v >> -n; }
bool w_less(uvec2 a, uvec2 b) { return int(a.y) < int(b.y) || (a.y == b.y && a.x < b.x); }                             // with sign
uvec2 w_by(uvec2 x, int m) {                   // x * m, the lower 64 bits
    uint hi, lo;
    umulExtended(x.x, uint(m), hi, lo);
    return uvec2(lo, hi + x.y * uint(m) - (m < 0 ? x.x : 0u));
}

// Numbers around 1 that must not lose a digit when they are multiplied with the height of a mountain: whole, in 1/2^46.
const uvec2 W_ONE = uvec2(0u, 16384u);
const float W_PER46 = 0.0000000000000142108547152020037174224853515625;
uvec2 w_mul46(uvec2 a, uvec2 b) {
    int ah = int(w_right(a, 23).x), al = int(a.x & 8388607u), bh = int(w_right(b, 23).x), bl = int(b.x & 8388607u);
    return w_plus(w_times(ah, bh), w_right(w_plus(w_times(ah, bl), w_times(al, bh)), 23));
}
uvec2 w_times_height(uvec2 q, int height) {    // q in 1/2^46, height in 1/256 cell; the result in 1/2^20 cell
    int qh = int(w_right(q, 23).x), ql = int(q.x & 8388607u);
    return w_right(w_plus(w_times(qh, height), w_right(w_times(ql, height), 23)), 11);
}
uvec2 w_between(uvec2 a, uvec2 b, uint t) {    // from a to b by t / 2^32
    uvec2 d = w_minus(b, a);
    uint hi, lo;
    umulExtended(d.y, t, hi, lo);
    if (int(d.y) < 0) hi -= t;                 // the product was taken with the upper half + 2^32
    return w_plus(a, w_plus(uvec2(lo, hi), uvec2(w_high(d.x, t), 0u)));
}

// x * m / 2^32: whole part in y and z (on the ring of 2^64), fraction in x.
uvec3 w_scaled(uvec2 x, int m) {
    uint hi, lo;
    umulExtended(x.x, uint(m), hi, lo);
    if (m < 0) hi -= x.x;                      // the product was taken with m + 2^32
    uvec2 whole = w_plus(w_times(int(x.y), m), w_long(int(hi)));
    return uvec3(lo, whole);
}

Spot w_moved(Spot s, uvec2 by[3]) {            // by whole 1/32768 cells
    for (int k = 0; k < 3; k++) {
        uvec2 parts = w_plus(by[k], w_long(s.sub[k]));
        uvec2 cell = w_plus(uvec2(s.lo[k], uint(s.hi[k])), w_right(parts, 15));
        s.lo[k] = cell.x; s.hi[k] = int(cell.y); s.sub[k] = int(parts.x & 32767u);
    }
    return s;
}

// The frame that holds a place. Frames lie on a fixed grid, so every device uses the same one.
WorldFrame w_frame_of(Spot s, int level, int detail) {
    int e = level + 3;
    for (int k = 0; k < 3; k++) {
        if (e >= 0) {
            uvec2 c = w_left(w_right(uvec2(s.lo[k], uint(s.hi[k])), e), e);
            s.lo[k] = c.x; s.hi[k] = int(c.y); s.sub[k] = 0;
        } else s.sub[k] = (s.sub[k] >> (15 + e)) << (15 + e);
    }
    return WorldFrame(s, level, detail);
}
// From the corner of the frame to a place in it, in cells of its level: 0 to 8, in steps of 1/32768.
vec3 w_way(WorldFrame f, Spot s) {
    vec3 o;
    for (int k = 0; k < 3; k++) {
        uvec2 far = w_minus(uvec2(s.lo[k], uint(s.hi[k])), uvec2(f.at.lo[k], uint(f.at.hi[k])));
        uvec2 parts = w_plus(w_left(far, 15), w_long(s.sub[k] - f.at.sub[k]));
        o[k] = float(f.level >= 0 ? w_right(parts, f.level).x : parts.x << -f.level) * 0.000030517578125;
    }
    return o;
}

// From an exact place to the corner of a frame: whole steps of 2^(unit - 15) cells, and what is left over in cells of the
// frame's level. False: farther away than anything that matters.
bool w_offset(Spot corner, uvec3 lo, ivec3 hi, ivec3 sub, int unit, int level, out ivec3 whole, out vec3 rest) {
    float small = w_power(-15 - level);
    bool near = true;
    for (int k = 0; k < 3; k++) {
        uvec2 far = w_minus(uvec2(corner.lo[k], uint(corner.hi[k])), uvec2(lo[k], uint(hi[k])));
        int top = int(far.y) >> 14;
        near = near && (top == 0 || top == -1);
        uvec2 parts = w_plus(w_left(far, 15), w_long(corner.sub[k] - sub[k]));
        if (unit >= 0) {
            uvec2 steps = w_right(parts, unit);
            near = near && int(steps.y) == int(steps.x) >> 31 && (int(steps.x) >> 30 == 0 || int(steps.x) >> 30 == -1);
            whole[k] = int(steps.x);
            rest[k] = w_wide(parts & w_minus(w_left(uvec2(1u, 0u), unit), uvec2(1u, 0u))) * small;
        } else {
            int side = int(parts.x) >> (30 + unit);
            near = near && int(parts.y) == int(parts.x) >> 31 && (side == 0 || side == -1);
            whole[k] = int(parts.x << -unit);
            rest[k] = 0.0;
        }
    }
    return near;
}
#endif
