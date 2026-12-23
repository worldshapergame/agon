// Ported from Specter (MIT, Copyright (c) 2026 Specter contributors) — shaders/caustic_cells.slang: the idea, not the lines
//
// shaders/render/caustics.glsl (WS6): sunlight that comes to a matt surface by way of glass, water or a mirror. Paths of light
// from the sun (caustics.comp) land in small cells that lie on the surfaces; a pixel reads the cells at its place. Cells are kept in the world, not
// in the picture, so what is seen through water or in a mirror has its caustics too.
//
// A cell is a column along the axis the surface faces most, 4 cells high. On a plane its share of the surface is known exactly:
// its size squared, over how much the surface faces that axis. There are three sizes: 1 to 2 pixels wide where the light is
// sharp, 2 and 4 times that where a single path is wider; and one of 16 times that which holds all light, for places whose
// small cells are still new, and for seeing quickly that there is none.
// Water all over the picture needs more such cells than there are: then all of them get twice as wide, until there is room again.
#ifndef AGON_RENDER_CAUSTICS
#define AGON_RENDER_CAUSTICS
#include "common.glsl"
#include "random.glsl"

const uint CELLS = 131072u, NO_CELL = 0xFFFFFFFFu;
const int ALL_LIGHT = 3;                       // the kind that holds all light; 0, 1, 2: the light of narrow, wider, widest paths
const float FAINT = 0.01;                      // light below this share of the sun's is read from the largest cells
const float LIGHT_STEPS = 256.0;               // light that lands is counted in so many parts of 1,000 lux
layout(std430, binding = AT_CELLS) buffer Cells {
    uint cells_used, cells_counted;            // in the last frame; so far in this one
    int cells_coarser;                         // all cells are wider by this power of two, so that the table has room for them
    uint cells_since;                          // the frame in which that changed
    uvec4 cell_keys[CELLS / 4u];               // four of them are searched together; 0: free
    uvec4 cell_light[CELLS];                   // red and green, blue and frames as numbers of 16 bits; how lately what came (4 x 4 bits) and when it was last needed (16); how bright it was in the last few frames
    ivec4 cell_sum[CELLS];                     // what came in this frame: red, green, blue; which kinds
};

// How large the smallest cells are at this distance from the eye, as a power of two of metres: 1 to 2 pixels of a phone's inner
// picture, 1,200 along its longer side; in smaller pictures half of one at least. (Twice as wide, lines of light under water lose a fifth of their strength.)
int cell_power(float far) { return clamp(cells_coarser + int(ceil(log2(max(far, 0.01) * frame.eye.w * max(float(max(frame.size.x, frame.size.y)) / 1200.0, 0.5)))), -9, 6); }
int kind_power(int kind) { return min(kind, 2) + (kind == ALL_LIGHT ? 2 : 0); }
// Cells are counted from the world's origin, so they stay where they are when the anchor moves
ivec3 cell_at(vec3 p, int power) {
    if (power >= -4) return (frame.anchor.xyz + ivec3(floor(p * 16.0))) >> (power + 4);
    return (frame.anchor.xyz << (-4 - power)) + ivec3(floor(p * exp2(-float(power))));
}
vec3 in_cell(vec3 p, int power) {               // where in that cell, 0 to 1
    if (power >= -4) return (vec3((frame.anchor.xyz + ivec3(floor(p * 16.0))) & ((1 << (power + 4)) - 1)) + fract(p * 16.0)) * exp2(-float(power + 4));
    return fract(p * exp2(-float(power)));
}
// Its key, and a second number out of the same: that says where the cell may lie. So two cells are only taken for one if both are the same.
// (With 32 bits alone that happens about once in each picture: light from elsewhere, a bright dot.)
uvec2 cell_key(ivec3 at, int axis, bool below, int kind, int power, int higher) {
    int up = at[axis] + higher;
    at[axis] = up >> 2;
    uint what = uint(axis * 2 + (below ? 1 : 0) + kind * 8 + (power + 16) * 32), h = uint(at.x) * 0x9e3779b1u + what;
    h = (h ^ (h >> 16)) * 0x85ebca6bu + uint(at.y);
    h = (h ^ (h >> 15)) * 0xc2b2ae35u + uint(at.z);
    h = (h ^ (h >> 16)) * 0x27d4eb2fu;
    return uvec2(key_from(uvec3(at), what), h ^ (h >> 15));
}
// A cell lies in one of two places of four, so that nearly all of the table can be used
uint four_of(uvec2 key) { return key.y >> 17; }
uint other_four_of(uvec2 key) { return key.y & (CELLS / 4u - 1u); }
uint find_cell(uvec2 key) {
    uint four = four_of(key);
    bvec4 is = equal(cell_keys[four], uvec4(key.x));
    if (!any(is)) { four = other_four_of(key); is = equal(cell_keys[four], uvec4(key.x)); }
    return is.x ? four * 4u : is.y ? four * 4u + 1u : is.z ? four * 4u + 2u : is.w ? four * 4u + 3u : NO_CELL;
}
uint make_cell(uvec2 key) {                     // finds it, or takes a free place where more are free
    uint slot = find_cell(key);
    if (slot != NO_CELL) return slot;
    uint four = four_of(key), other = other_four_of(key);
    uvec4 free_ = uvec4(equal(cell_keys[four], uvec4(0u))), free2 = uvec4(equal(cell_keys[other], uvec4(0u)));
    if (free2.x + free2.y + free2.z + free2.w > free_.x + free_.y + free_.z + free_.w) { four = other; free_ = free2; }
    if (free_ == uvec4(0u)) return NO_CELL;
    uint i = free_.x != 0u ? 0u : free_.y != 0u ? 1u : free_.z != 0u ? 2u : 3u, before = atomicCompSwap(cell_keys[four][i], 0u, key.x);
    if (before != 0u && before != key.x) return NO_CELL;                       // (another was quicker: in the next frame)
    if (before == 0u) cell_light[four * 4u + i] = uvec4(0u, 0u, (frame.count.x & 0xFFFFu) << 16, 0u);
    return four * 4u + i;
}

// What falls on a surface here of such light: 1.0 is 1,000 lux. Cells are read up to half a cell away, so that they are not seen; `seed`: another one for each pixel
vec3 caustic_light(vec3 p, vec3 n, uint seed) {
    if (cells_used == 0u) return vec3(0.0);
    vec3 m = abs(n);
    int axis = m.x >= m.y && m.x >= m.z ? 0 : m.y >= m.z ? 1 : 2, power = cell_power(distance(p, frame.eye.xyz));
    bool below = n[axis] < 0.0;
    // (over the frames these places fill the square evenly)
    uint h = hashed(seed);
    vec2 luck = fract(spread(frame.count.x & 1023u) + vec2(h & 0xFFFFu, h >> 16) * (1.0 / 65536.0)) - 0.5;
    vec3 off = axis == 0 ? vec3(0.0, luck) : axis == 1 ? vec3(luck.x, 0.0, luck.y) : vec3(luck, 0.0);
    off[axis] = -dot(n, off) / n[axis];                                     // (along the surface)
    float size = exp2(float(power));
    uint now = frame.count.x & 0xFFFFu, whole = find_cell(cell_key(cell_at(p + off * (size * 16.0), power + 4), axis, below, ALL_LIGHT, power, 0));
    if (whole == NO_CELL) return vec3(0.0);
    uvec4 all_ = cell_light[whole];
    cell_light[whole].z = (all_.z & 0xFFFFu) | (now << 16);
    vec3 light = vec3(unpackHalf2x16(all_.x), unpackHalf2x16(all_.y).x), sum = vec3(0.0);
    if (brightness(light) < FAINT * brightness(color_of(frame.sunlight))) return max(light, 0.0);      // no sharp light worth small cells
    float known = 1.0;
    for (int kind = 0; kind < 3; ++kind) {
        if (((all_.z >> (4 * kind)) & 15u) == 0u) continue;                  // (none of these came here lately)
        int up = kind_power(kind);
        uint slot = make_cell(cell_key(cell_at(p + off * (size * exp2(float(up))), power + up), axis, below, kind, power, 0));
        if (slot == NO_CELL) { known = 0.0; continue; }
        uvec4 mine = cell_light[slot];
        cell_light[slot].z = (mine.z & 0xFFFFu) | (now << 16);
        vec2 more = unpackHalf2x16(mine.y);
        sum += vec3(unpackHalf2x16(mine.x), more.x);
        known = min(known, more.y);                                        // (one frame of paths is nearly complete)
    }
    return max(mix(light, sum, clamp(known, 0.0, 1.0)), 0.0);
}
#endif
