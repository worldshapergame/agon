// Ported from Specter (MIT, Copyright (c) 2026 Specter contributors) — shaders/caustic_cells.slang: the idea, not the lines
//
// shaders/render/caustics.glsl (WS6): sunlight that comes to a matt surface by way of glass, water or a mirror. Paths of light
// from the sun (caustics.comp) land in small cells that lie on the surfaces; a pixel reads the cells at its place. Cells are kept in the world, not
// in the picture, so what is seen through water or in a mirror has its caustics too.
//
// A cell is a column along the axis the surface faces most, 4 cells high. On a plane its share of the surface is known exactly:
// its size squared, over how much the surface faces that axis. There are three sizes: 2 to 4 pixels wide where the light is
// sharp, 2 and 4 times that where a single path is wider (seen from near by, water spreads one path over thousands of pixels); and
// one of 16 times that which holds all light, for places whose small cells are still new, and for seeing quickly that there is none,
// or of which kinds.
// Water all over the picture needs more such cells than there are: then all of them get twice as wide, until there is room again.
#ifndef AGON_RENDER_CAUSTICS
#define AGON_RENDER_CAUSTICS
#include "common.glsl"
#include "random.glsl"

const uint CELLS = 131072u, NO_CELL = 0xFFFFFFFFu;
const int ALL_LIGHT = 3;                       // the kind that holds all light; 0, 1, 2: the light of narrow, wider, widest paths
const int SOFT_FROM = 1;                        // from this kind on a pixel reads the three nearest cells and not one
const float FAINT = 0.01;                      // light below this share of the sun's is read from the largest cells
const float LIGHT_STEPS = 256.0;               // light that lands is counted in so many parts of 1,000 lux
const float LEAN_STEPS = 16.0;                 // and how it rises over a cell in so many
layout(std430, binding = AT_CELLS) buffer Cells {
    uint cells_used, cells_counted;            // in the last frame; so far in this one
    int cells_coarser;                         // all cells are wider by this power of two, so that the table has room for them
    uint cells_since;                          // the frame in which that changed
    uvec4 cell_keys[CELLS / 4u];               // four of them are searched together; 0: free
    // Red and green; blue and how many frames count in it, as numbers of 16 bits; facts; how bright it was in the last few frames (16),
    // and by how much of itself the light rises from one side of the cell to the other (2 x 8). The facts: how lately each kind of light came,
    // and changed (4 x 4 bits); somebody looks at it (3, counts down); its small cells hold all their light (1); so many frames without light (8)
    uvec4 cell_light[CELLS];
    ivec4 cell_sum[CELLS];                     // what came in this frame: red, green, blue; which kinds
    int cell_lean[CELLS];                      // and by how much it rises over the cell, in x and y as turned: two numbers of 16 bits in one
};

// How large the smallest cells are at this distance from the eye, as a power of two of metres: 2 to 4 pixels of a phone's inner
// picture, 1,200 along its longer side; in smaller pictures one of their pixels at least. (Half as wide is three times as many cells for lines
// of light under water that are 1 to 3 in 100 stronger: tests/render/study/phone.py)
int cell_power(float far) { return clamp(cells_coarser + int(ceil(log2(max(far, 0.01) * frame.eye.w * max(float(max(frame.size.x, frame.size.y)) / 600.0, 1.0)))), -9, 6); }
int kind_power(int kind) { return kind == ALL_LIGHT ? 4 : kind; }              // 1, 2, 4 and 16 times as wide
// Cells are counted from the world's origin, so they stay where they are when the anchor moves
ivec3 cell_at(vec3 p, int power) {
    if (power >= -4) return (frame.anchor.xyz + ivec3(floor(p * 16.0))) >> (power + 4);
    return (frame.anchor.xyz << (-4 - power)) + ivec3(floor(p * exp2(-float(power))));
}
vec3 in_cell(vec3 p, int power) {               // where in that cell, 0 to 1
    if (power >= -4) return (vec3((frame.anchor.xyz + ivec3(floor(p * 16.0))) & ((1 << (power + 4)) - 1)) + fract(p * 16.0)) * exp2(-float(power + 4));
    return fract(p * exp2(-float(power)));
}
// Turned so that the axis the surface faces is z. (To pick x, y or z by a number only known then takes a phone's chip a way through memory.)
vec3 turned(vec3 v, int axis) { return axis == 0 ? v.yzx : axis == 1 ? v.xzy : v; }
ivec3 turned(ivec3 v, int axis) { return axis == 0 ? v.yzx : axis == 1 ? v.xzy : v; }
vec3 turned_back(vec3 v, int axis) { return axis == 0 ? v.zxy : axis == 1 ? v.xzy : v; }
// The place whose cell holds the light of a surface at p: a little above it, so that floors at whole heights do not lie between two cells
vec3 above(vec3 p, int axis, bool below, int power) { return p + turned_back(vec3(0.0, 0.0, below ? -0.3 : 0.3), axis) * exp2(float(power)); }
// The key of the cell with this turned place, and a second number out of the same: that says where the cell may lie. So two cells are only taken for
// one if both are the same. (With 32 bits alone that happens about once in each picture: light from elsewhere, a bright dot.)
uvec2 cell_key(ivec3 at, int axis, bool below, int kind, int power) {
    at.z >>= 2;
    uint what = uint(axis * 2 + (below ? 1 : 0) + kind * 8 + (power + 16) * 32), h = uint(at.x) * 0x9e3779b1u + what;
    h = (h ^ (h >> 16)) * 0x85ebca6bu + uint(at.y);
    h = (h ^ (h >> 15)) * 0xc2b2ae35u + uint(at.z);
    h = (h ^ (h >> 16)) * 0x27d4eb2fu;
    return uvec2(key_from(uvec3(at), what), h ^ (h >> 15));
}
// A cell lies in one of two places of four. (With half of the table in use, one cell in 250 finds no place; with a quarter, one in 65,000)
uint four_of(uvec2 key) { return key.y >> 17; }
uint other_four_of(uvec2 key) { return key.y & (CELLS / 4u - 1u); }
uint find_cell(uvec2 key) {
    uint four = four_of(key);
    uvec4 keys = cell_keys[four];
    bvec4 is = equal(keys, uvec4(key.x));
    if (!any(is)) {
        if (any(equal(keys, uvec4(0u)))) return NO_CELL;                    // (there is room: it would lie here. One that was put elsewhere when there was none is made anew here)
        four = other_four_of(key);
        is = equal(cell_keys[four], uvec4(key.x));
    }
    return is.x ? four * 4u : is.y ? four * 4u + 1u : is.z ? four * 4u + 2u : is.w ? four * 4u + 3u : NO_CELL;
}
uint make_cell(uvec2 key) {                     // finds it, or takes the first free place
    uint slot = find_cell(key);
    if (slot != NO_CELL) return slot;
    uvec2 fours = uvec2(four_of(key), other_four_of(key));
    for (uint i = 0u; i < 8u; ++i) {
        uint four = i < 4u ? fours.x : fours.y, before = atomicCompSwap(cell_keys[four][i & 3u], 0u, key.x);
        if (before == 0u) cell_light[four * 4u + (i & 3u)] = uvec4(0u);
        if (before == 0u || before == key.x) return four * 4u + (i & 3u);
    }
    return NO_CELL;
}

// What a cell holds at this place in it: its light in the middle, and how that rises. So no borders are seen, though only one cell is read
vec3 light_in(uvec4 cell, vec2 inside) {
    return vec3(unpackHalf2x16(cell.x), unpackHalf2x16(cell.y).x) * max(1.0 + dot(unpackSnorm4x8(cell.w).zw * 2.0, inside - 0.5), 0.0);
}
// What falls on a surface here of such light: 1.0 is 1,000 lux. `sharp`: as it is right here, instead of the mean around here
vec3 caustic_light(vec3 p, vec3 n, bool sharp) {
    if (cells_used == 0u) return vec3(0.0);
    vec3 m = abs(n);
    int axis = m.x >= m.y && m.x >= m.z ? 0 : m.y >= m.z ? 1 : 2, power = cell_power(distance(p, frame.eye.xyz));
    bool below = turned(n, axis).z < 0.0;
    uint whole = find_cell(cell_key(turned(cell_at(above(p, axis, below, power + 4), power + 4), axis), axis, below, ALL_LIGHT, power));
    if (whole == NO_CELL) return vec3(0.0);
    uvec4 all_ = cell_light[whole];
    vec3 light = light_in(all_, turned(in_cell(p, power + 4), axis).xy);
    if (!sharp || brightness(light) < FAINT * brightness(color_of(frame.sunlight))) return max(light, 0.0);      // no sharp light worth small cells
    if (((all_.z >> 16) & 7u) != 7u) cell_light[whole].z = all_.z | (7u << 16);      // (somebody looks: from the next frame on light makes small cells here)
    if (((all_.z >> 19) & 1u) == 0u) return max(light, 0.0);
    light = vec3(0.0);
    vec3 facing = turned(n, axis);
    vec2 slope = facing.xy / facing.z;
    for (int kind = 0; kind < 3; ++kind) {
        if (((all_.z >> (4 * kind)) & 15u) == 0u) continue;                  // (none of these came here lately)
        int size = power + kind_power(kind);
        vec2 inside = turned(in_cell(p, size), axis).xy;
        // Those of wider paths are so wide that one sees where the next one begins. There three count, whose middles lie in a triangle around this place, the
        // more the nearer they are: over a border goes no step
        bool soft = kind >= SOFT_FROM;
        vec2 first = soft ? floor(inside - 0.5) : vec2(0.0), part = inside - 0.5 - first;
        float more = max(part.x, part.y), less = min(part.x, part.y);
        vec3 at = above(p, axis, below, size), w = soft ? vec3(1.0 - more, more - less, less) : vec3(1.0);
        ivec3 cell = turned(cell_at(at, size), axis);
        float height = turned(in_cell(at, size), axis).z;
        for (int i = 0; i < (soft ? 3 : 1); ++i) {
            vec2 o = first + (i == 0 ? vec2(0.0) : i == 2 ? vec2(1.0) : part.x > part.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
            int higher = int(floor(height - dot(slope, o)));                 // (where the surface is there)
            uint slot = find_cell(cell_key(cell + ivec3(ivec2(o), higher), axis, below, kind, power));
            if (slot != NO_CELL) light += light_in(cell_light[slot], inside - o) * (i == 0 ? w.x : i == 1 ? w.y : w.z);
        }
    }
    return max(light, 0.0);
}
// The wavelengths of such light, from its colour. What water and glass take grows with the way through them, so three numbers say nearly all: behind up to
// 4 m of water, and after a coloured surface, green and blue are right within 2 in 100, red within 8 (tests/render/study/water.py)
// `share`: what is left of each of red, green and blue
Bands behind(vec3 share) {
    const mat3x4 LOW = mat3x4(0.213, 0.264, -0.109, -0.241,  -0.611, -0.583, 0.190, 1.006,  1.398, 1.320, 0.919, 0.236);
    const mat3x4 HIGH = mat3x4(-0.125, 0.579, 1.353, 1.669,  1.096, 0.406, -0.133, -0.887,  0.030, 0.014, -0.220, 0.217);
    return Bands(max(LOW * share, 0.0), max(HIGH * share, 0.0));
}
Bands caustic_bands(vec3 light) { return times(frame.sunlight, behind(light / max(color_of(frame.sunlight), 1.0e-9))); }
#endif
