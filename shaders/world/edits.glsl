// shaders/world/edits.glsl (WS3): how far the next solid surface is, and what it is made of: the exact world for every shader.
// Plan: docs/plans/ws3-exact-edits-terrain-regions.md.
//
//   WorldFrame f = world_frame(cell_lo, cell_hi, sub, level);     // the frame of 8 x 8 x 8 cells of a level that holds a place
//   world_find(f);                                                // once per frame: from now on it is about this one
//   float d = world_distance(at, recipe);                         // at: from the corner of the frame, in cells of the level, 0 to 8
//
// The answer is in cells of the level: right up to 4, and 4 when it is farther. Negative inside of matter.
//
// If all invocations of a group work on the same frame, `#define WORLD_GROUP` before the include: then all of them call
// world_distance together. For several places each, it is faster to keep a WMix for every place:
//
//   world_find(f);
//   bool first = true;
//   do {
//       world_ready();                                            // collects what lies near the frame
//       for (places) { if (first) m[i] = world_start(at[i]); world_apply(m[i], at[i]); }
//       first = false;
//   } while (world_more());                                       // the next part of a very long list of edits
//   for (places) d = world_end(m[i], recipe);
//
// A chip copies a function to every place that calls it, and this one is large: call it from as few places as possible.
//
// `#define WORLD_PICTURE`: for shaders that make pages. A WMix then also knows how far its answer holds, and there is a search
// that costs the same however much lies near. Nothing of the exact answer changes.
//
// The second half of src/world/index.goose, shape.goose and ask.goose, operation by operation; tests/world/halves compares the
// bits. Any number of edits can touch a frame: W_MOST of them at a time, the oldest first.
#ifndef AGON_WORLD_EDITS
#define AGON_WORLD_EDITS
#include "layout.glsl"
#include "number.glsl"
#include "terrain.glsl"

#ifdef WORLD_GROUP
const int W_MOST = 256, W_ITEMS = 64;          // entries that are kept at a time; so many items are made ready, the others when they are needed
#else
const int W_MOST = 64, W_ITEMS = 12;
#endif
const float W_FAR = 1267650600228229401496703205376.0;
const float W_PER28 = 0.0000000037252902984619140625, W_PER30 = 0.000000000931322574615478515625;

// ── The entries near a frame ────────────────────────────────────────────────────────────

W_STORE uint w_list[W_MOST], w_key[W_MOST];    // entry | number of its range; its place in the order of the edits
W_STORE int w_count;
#ifdef WORLD_PICTURE
W_STORE int w_dust;                            // near this frame are edits that are too small for its detail: the largest of them needs so many levels finer; 0: none
#endif
#ifdef WORLD_DUST
// Who makes pages also wants to know where. The frame and a bit around it are cut into WORLD_DUST ^ 3 cubes, each as wide as 2^W_CUBE cells of the
// frame's level. The first one lies before the frame, the last one after it.
shared uint w_little[WORLD_DUST * WORLD_DUST * WORLD_DUST];    // for each cube: in which of its 8 parts dust lies, and << 8 one bit for every number of levels
shared uint w_thins[24];                       // entries whose box can be larger than a cube
shared int w_thin;
shared bool w_wide_dust;                       // there are cubes, and larger things, with nothing but dust in them: `w_look_for_dust` has to look closer
#endif
W_STORE bool w_rest;                           // later ones follow that found no room
W_STORE bool w_grouped;                        // there are pieces
uint w_after_group, w_after, w_after_part;                    // everything up to this one was in an earlier part of the list
W_STORE int w_ranges[8];                       // how far around the frame matter counts: 4 cells, or more when a later fillet asks for it
uint w_need_order[8];                          // an entry with a lower order than this counts up to w_ranges[same number]
int w_needs;
bool w_asking;                                 // the first search: 4 cells for everything

void w_needed(uint order, int range) {
    for (int j = 1; j <= w_needs; j++) if (w_need_order[j] >= order && w_ranges[j] >= range) return;
    int k = 1;
    for (int j = 1; j <= w_needs; j++) {
        if (w_need_order[j] <= order && w_ranges[j] <= range) continue;                // the new one says more
        w_need_order[k] = w_need_order[j];
        w_ranges[k] = w_ranges[j];
        k++;
    }
    if (k == 8) {                              // no room: one that is enough for both
        k = 7;
        order = max(order, w_need_order[7]);
        range = max(range, w_ranges[7]);
    }
    w_need_order[k] = order;
    w_ranges[k] = range;
    w_needs = k;
}
int w_range_for(uint order) {                  // number of the range
    int n = 0;
    if (!w_asking) for (int j = 1; j <= w_needs; j++) if (w_need_order[j] > order && w_ranges[j] > w_ranges[n]) n = j;
    return n;
}

struct WSeen {                                 // an entry from the corner of a frame
    ivec3 whole; vec3 rest;                    // steps of 2^(unit - 15) cells, and what is left in cells of the frame's level
    int down; float k;                         // by how many bits its sizes are shifted; cells of the frame's level per step
    int thin, near, across;                    // steps: half a cell of the detail, the distance that matters around the frame, the frame itself
};
int w_steps_in(int n) { return n < 0 ? 0 : 1 << n; }

// How an entry lies to a frame. False: it changes nothing at places less than `range` cells away from the frame.
bool w_see(WorldFrame f, uint e, int range, out WSeen s) {
    uint what = w_mem[e + E_WHAT];
    if (f.detail > int(what >> 24) - 64) return false;
    int op = int(what & 255u), level = int((what >> 16) & 255u) - 64;
    int unit = max(max(level, f.level - 6), f.level - 13 + w_bits(range));
    if (unit - level > 31) return false;
    if (!w_offset(f.at, uvec3(w_mem[e + E_LO], w_mem[e + E_LO + 1u], w_mem[e + E_LO + 2u]), ivec3((w_i(e + E_HI) << 20) >> 20, w_i(e + E_HI + 1u), w_i(e + E_HI + 2u)),
        ivec3(w_i(e + E_SUB), w_i(e + E_SUB + 1u), w_i(e + E_SUB + 2u)), unit, f.level, s.whole, s.rest)) return false;
    s.down = unit - level;
    s.k = w_power(unit - 15 - f.level);
    s.thin = op == W_ADD || op == W_PAINT ? w_steps_in(f.detail + 14 - unit) : 0;
    int n = f.level + 15 - unit;
    s.near = w_shifted(range, n) + 1;
    s.across = w_steps_in(n + 3) + 1;
    for (int k = 0; k < 3; k++) {
        int most = (w_i(e + E_HALF + uint(k)) >> s.down) + 1 + s.thin + s.near;
        if (s.whole[k] > most || s.whole[k] < -(most + s.across)) return false;
    }
    return true;
}

// Up to which distance an entry asks for the matter before it, in cells of a level.
int w_cells_of(int n, int by) {                // n * 2^by, rounded up, not more than 2^29
    if (n <= 0) return 0;
    if (by <= 0) return ((n - 1) >> (by < -31 ? 31 : -by)) + 1;
    return by >= 29 || n > (536870912 >> by) ? 536870912 : n << by;
}
int w_works_to(uint e) {                       // Flatten: 2^n cells of level 0, at least 1.5 times the brush
    uint what = w_mem[e + E_WHAT];
    if (int((what >> 8) & 255u) == W_STROKE) return w_i(e + E_TURN + 7u);
    int most = max(max(w_i(e + E_HALF), w_i(e + E_HALF + 1u)), w_i(e + E_HALF + 2u));
    return int((what >> 16) & 255u) - 79 + w_bits(most + (most >> 1));
}
int w_need_of(uint e, int level) {
    uint what = w_mem[e + E_WHAT];
    int op = int(what & 255u);
    if (op <= W_REMOVE) return w_cells_of(w_i(e + E_BLEND), int((what >> 16) & 255u) - 79 - level);
    if (op == W_FLATTEN) return w_cells_of(1, w_works_to(e) - level);
    return 0;
}

uint w_part(uint v) {                          // which part of its stroke
    uint e = v & ~7u;
    return int((w_mem[e + E_WHAT] >> 8) & 255u) == W_STROKE ? w_mem[e + E_SIZE + 3u] >> 8 : 0u;
}
uint w_group_of(uint v) { return w_grouped ? w_mem[(v & ~7u) + E_HI] >> 12 : 0u; }    // the piece an entry belongs to, 0: the ground
bool w_later(int i, uint group, uint order, uint part) {
    if (w_grouped) { uint g = w_group_of(w_list[i]); if (g != group) return g > group; }
    return w_key[i] > order || (w_key[i] == order && w_part(w_list[i]) > part);
}
void w_keep(uint v, uint order) {              // into the list: piece by piece, then by the order of the edits, the parts of a stroke by their number
    uint part = w_part(v), group = w_group_of(v);
    if (group < w_after_group || (group == w_after_group && (order < w_after || (order == w_after && part <= w_after_part)))) return;
    int k = w_count;
    if (k == W_MOST) {                         // full: the latest one has to wait
        w_rest = true;
        if (!w_later(k - 1, group, order, part)) return;
        k--;
    } else w_count++;
    for (; k > 0 && w_later(k - 1, group, order, part); k--) { w_key[k] = w_key[k - 1]; w_list[k] = w_list[k - 1]; }
    w_key[k] = order;
    w_list[k] = v;
}

uvec2 w_grid_cell(Spot s, int k, int g) {
    uvec2 c = uvec2(s.lo[k], uint(s.hi[k]));
    return g >= 0 ? w_right(c, g) : w_plus(w_left(c, -g), w_long(s.sub[k] >> (15 + g)));
}
uint w_cell_at(int g, uvec2 c[3]) {            // its place in the memory; 0: there is nothing
    uint a = exact_calm(c[0].x * 0x3fa79ee1u + c[1].x * 0x5ccf7279u + c[2].x * 0xe4636ccfu + c[0].y * 0x9e3779b1u + c[1].y * 0x85ebca77u + c[2].y * 0xc2b2ae3du + uint(g) * 0x27d4eb2fu);
    uint b = exact_calm(c[0].x * 0x8d43d05du + c[1].x * 0x35961c51u + c[2].x * 0x442205aau + c[0].y * 0x165667b1u + c[1].y * 0xd3a2646du + c[2].y * 0xfd7046c5u + uint(g) * 0xb55a4f09u) | 1u;
    uint segment = a >> 26, size = w_mem[W_SEGMENTS + 64u + segment], base = w_mem[W_SEGMENTS + segment];
    for (uint n = 0u; n < size; n++) {
        uint at = base + ((a + n) & (size - 1u)) * 4u, name = w_mem[at];
        if (name == 0u) return 0u;
        if (name == b && w_mem[at + 1u] == a) return at;
    }
    return 0u;
}
bool w_touches(uvec2 c[3], Spot lo, Spot hi, int g) {
    for (int k = 0; k < 3; k++) if (int(w_minus(c[k], w_grid_cell(lo, k, g)).y) < 0 || int(w_minus(w_grid_cell(hi, k, g), c[k]).y) < 0) return false;
    return true;
}
#ifdef WORLD_PICTURE
bool w_leaping = false;                        // see below
void w_note_dust(int levels) { if (w_dust == 0 || levels < w_dust) w_dust = levels; }
#ifdef WORLD_DUST
int w_cube_of(WorldFrame f, uvec2 c[3], int g, out uint parts) {           // number of the cube that holds a cell which is not larger; -1: too far away
    ivec3 at;
    int by = f.level + W_CUBE - g;
    uint half_ = 0u;
    for (int k = 0; k < 3; k++) {
        uvec2 n = w_minus(w_right(c[k], by), w_grid_cell(f.at, k, f.level + W_CUBE));
        at[k] = int(n.x) + 1;
        if (int(n.y) != int(n.x) >> 31 || at[k] < 0 || at[k] >= WORLD_DUST) return -1;
        if (by > 0) half_ |= ((c[k].x >> (by - 1)) & 1u) << k;
    }
    parts = by > 0 ? 1u << half_ : 255u;
    return at.x + (at.y + at.z * WORLD_DUST) * WORLD_DUST;
}
void w_mark_dust(WorldFrame f, uvec2 c[3], int g, int levels) {
    uint parts;
    int at = w_cube_of(f, c, g, parts);
    if (at >= 0) atomicOr(w_little[at], parts | (128u << min(levels, 15)));
}
#endif
// Parts of a cell in which everything is too small.
void w_find_dust(WorldFrame f, uvec2 c[3], Spot lo, Spot hi, int g, uint codes) {
    for (int n = 0; n < 8; n++) {
        int code = int((codes >> (n * 4)) & 15u), levels = f.detail - (g + 1 - code);
        if (code == 0 || levels <= 0) continue;
        uvec2 d[3] = uvec2[3](w_left(c[0], 1), w_left(c[1], 1), w_left(c[2], 1));
        for (int k = 0; k < 3; k++) d[k].x |= uint((n >> k) & 1);
        if (!w_touches(d, lo, hi, g - 1)) continue;
        w_note_dust(levels);
#ifdef WORLD_DUST
        if (w_leaping) continue;
        if (g - 1 < f.level + W_CUBE) w_mark_dust(f, d, g - 1, levels);
        else w_wide_dust = true;
#endif
    }
}
#endif
void w_take_from(WorldFrame f, uint cell, uvec2 c[3], Spot lo, int g) {
    uint what = w_mem[cell + 2u];
    if (what == 0u) return;
    bool only = (what & W_ONLY) != 0u;
    uint count = only ? 1u : w_mem[what] & 134217727u;
    // An entry lies in up to 8 cells. It is taken only from the first one of them that the question looks at.
    uint later = (c[0] == w_grid_cell(lo, 0, g) ? 0u : 1u) | (c[1] == w_grid_cell(lo, 1, g) ? 0u : 2u) | (c[2] == w_grid_cell(lo, 2, g) ? 0u : 4u);
    WSeen s;
    for (uint i = 1u; i <= count; i++) {
        uint v = only ? what & ~W_ONLY : w_mem[what + i], e = v & ~7u;
        if ((v & later) != 0u) continue;
        uint order = w_mem[e + E_ORDER];
#ifdef WORLD_PICTURE
        int levels = f.detail + 64 - int(w_mem[e + E_WHAT] >> 24);
        if (levels > 0) {
            w_note_dust(levels);
#ifdef WORLD_DUST
            if (w_leaping) continue;
            if (g <= f.level + W_CUBE) w_mark_dust(f, c, g, levels);
            else if (w_thin < 24) w_thins[w_thin++] = e;
            else w_thin = 25;                  // too many: then it can be anywhere
#endif
            continue;
        }
#endif
        int n = int(w_mem[e + E_WHAT] & 255u) <= W_REMOVE ? w_range_for(order) : 0;
        if (w_see(f, e, w_ranges[n], s)) w_keep(e | uint(n), order);
    }
}
uvec2[3] w_part_cell(Spot lo, int g, int n) {  // one of the 8 cells from the lowest corner on
    return uvec2[3](w_plus(w_grid_cell(lo, 0, g), uvec2(uint(n & 1), 0u)), w_plus(w_grid_cell(lo, 1, g), uvec2(uint((n >> 1) & 1), 0u)), w_plus(w_grid_cell(lo, 2, g), uvec2(uint(n >> 2), 0u)));
}

// Which of the 8 parts of a cell have a number from 1 to `most`: bit 4 of every byte for the even parts, bit 5 for the odd ones.
uint w_parts_for(uint parts, int most) {
    if (most < 1) return 0u;
    uint m = (16u + uint(min(most, 15))) * 0x01010101u, x = parts & 0x0f0f0f0fu, y = (parts >> 4) & 0x0f0f0f0fu;
    return ((m - x) & (x + 0x0f0f0f0fu) & 0x10101010u) | (((m - y) & (y + 0x0f0f0f0fu) & 0x10101010u) << 1);
}
#ifdef WORLD_PICTURE
// How far one place is from everything, for shaders that make pages. What lies in cells smaller than those of the grid `w_lowest`
// is not looked at one by one: its cell counts as a box. So the answer costs the same in a town of a million things.
Spot w_leap_from; int w_lowest;
W_STORE float w_boxes;                         // how far the nearest of those boxes is, in cells of level 0
void w_box(uvec2 c[3], int g) {
    float all = 0.0;
    for (int k = 0; k < 3; k++) {
        int far = int(w_minus(c[k], w_grid_cell(w_leap_from, k, g)).x);
        float part = w_decimal(w_part_of(w_leap_from.lo[k], w_leap_from.sub[k], 0u, 0, g)) * W_LEAST;
        float x = far > 0 ? float(far) - part : far < 0 ? part - float(far + 1) : 0.0;
        all += x * x;
    }
    w_boxes = min(w_boxes, sqrt(all) * w_power(g));
}
#endif
#ifdef WORLD_DUST
// Every invocation takes some of the cubes, one in `by`.
void w_look_for_dust(WorldFrame f, uint me, uint by) {
    int g = f.level + W_CUBE;
    for (uint i = me; i < uint(w_little.length()); i += by) {
        uvec3 at = uvec3(i, i / uint(WORLD_DUST), i / uint(WORLD_DUST * WORLD_DUST)) % uint(WORLD_DUST);
        uvec2 c[3];
        for (int k = 0; k < 3; k++) c[k] = w_plus(w_grid_cell(f.at, k, g), w_long(int(at[k]) - 1));
        uint cell = w_cell_at(g, c);
        if (cell == 0u) continue;
        uint codes = w_mem[cell + 3u], what = w_mem[cell + 2u], found = 0u;
        int least = 16;
        for (int n = 0; n < 8; n++) {
            int code = int((codes >> (n * 4)) & 15u), levels = f.detail - (g + 1 - code);
            if (code == 0) continue;
            least = min(least, levels);
            found |= (1u << n) | (128u << clamp(levels, 1, 15));
        }
        if (what != 0u) {
            bool only = (what & W_ONLY) != 0u;
            uint count = only ? 1u : w_mem[what] & 134217727u;
            for (uint n = 1u; n <= min(count, 32u); n++) {
                int levels = f.detail + 64 - int(w_mem[((only ? what & ~W_ONLY : w_mem[what + n]) & ~7u) + E_WHAT] >> 24);
                least = min(least, levels);
                found |= 255u | (128u << clamp(levels, 1, 15));
            }
            if (count > 32u) found |= 256u;
        }
        if (least > 0) atomicOr(w_little[i], found);           // with something larger in it `w_gather` has been here
    }
}
// The box of one of `w_thins`, in cells of the frame. Returns how many levels finer it is, 1 to 15; 0: far away.
int w_thin_box(WorldFrame f, uint e, out vec3 lo, out vec3 hi) {
    int coarsest = int(w_mem[e + E_WHAT] >> 24) - 64;
    WSeen s;
    if (!w_see(WorldFrame(f.at, f.level, coarsest), e, 4, s)) return 0;
    vec3 middle = -(vec3(s.whole) * s.k + s.rest), wide = (vec3(ivec3(w_i(e + E_HALF), w_i(e + E_HALF + 1u), w_i(e + E_HALF + 2u)) >> s.down) + float(1 + s.thin)) * s.k;
    lo = middle - wide;
    hi = middle + wide;
    return min(f.detail - coarsest, 15);
}
#endif
uint w_left_parts[64];                         // on the way down through the grids: parts of the cell that are still to look into
void w_gather(WorldFrame f, int range) {
#ifdef WORLD_PICTURE
    w_boxes = 1.0e30;
    w_dust = 0;
#ifdef WORLD_DUST
    if (!w_leaping) { w_thin = 0; w_wide_dust = false; }
#endif
#endif
    w_grouped = w_mem[W_PIECES] != 0u;
    uvec2 used = uvec2(w_mem[W_GRIDS], w_mem[W_GRIDS + 1u]);
    if (used == uvec2(0u)) return;
    uvec2 near = w_left(uvec2(uint(range), 0u), f.level + 15);                         // 1/32768 cell
    uvec2 far = w_plus(near, w_left(uvec2(8u, 0u), f.level + 15)), back = w_minus(uvec2(0u), near);
    Spot lo = w_moved(f.at, uvec2[3](back, back, back)), hi = w_moved(f.at, uvec2[3](far, far, far));
#ifdef WORLD_PICTURE
    if (w_leaping) { lo = w_moved(w_leap_from, uvec2[3](back, back, back)); hi = w_moved(w_leap_from, uvec2[3](near, near, near)); }
#endif
    int top = min(f.level + w_bits(8 + 2 * range), 43);
    // Grids with cells at least as large as the frame and its surroundings: at most 8 cells each.
    for (int g = top; g < 44; g++) {
        if ((w_right(used, g - W_GRIDS_FROM).x & 1u) == 0u) continue;
        for (int n = 0; n < 8; n++) {
            uvec2 c[3] = w_part_cell(lo, g, n);
            if (!w_touches(c, lo, hi, g)) continue;
            uint cell = w_cell_at(g, c);
            if (cell != 0u) w_take_from(f, cell, c, lo, g);
        }
    }
    // Smaller ones: only where a larger cell says that something counts.
    for (int n = 0; n < 8; n++) {
        uvec2 c[3] = w_part_cell(lo, top, n);
        if (!w_touches(c, lo, hi, top)) continue;
        uint cell = w_cell_at(top, c);
        if (cell == 0u) continue;
        int g = top;
        w_left_parts[g - W_GRIDS_FROM] = w_parts_for(w_mem[cell + 3u], g + 1 - f.detail);
#ifdef WORLD_PICTURE
        if (w_parts_for(w_mem[cell + 3u], 15) != w_left_parts[g - W_GRIDS_FROM]) w_find_dust(f, c, lo, hi, g, w_mem[cell + 3u]);
#endif
        while (true) {
            uint parts = w_left_parts[g - W_GRIDS_FROM];
            if (parts == 0u) {                 // done here: back to the larger cell
                if (g == top) break;
                g++;
                c = uvec2[3](w_right(c[0], 1), w_right(c[1], 1), w_right(c[2], 1));
                continue;
            }
            w_left_parts[g - W_GRIDS_FROM] = parts & (parts - 1u);
            uint bit = uint(findLSB(parts)), part = ((bit >> 3) << 1) | (bit & 1u);
            uvec2 d[3] = uvec2[3](w_left(c[0], 1), w_left(c[1], 1), w_left(c[2], 1));
            d[0].x |= part & 1u;
            d[1].x |= (part >> 1) & 1u;
            d[2].x |= part >> 2;
            if (!w_touches(d, lo, hi, g - 1)) continue;
#ifdef WORLD_PICTURE
            if (w_leaping && g - 1 < w_lowest) { w_box(d, g - 1); continue; }
#endif
            uint inner = w_cell_at(g - 1, d);
            if (inner == 0u) continue;
            w_take_from(f, inner, d, lo, g - 1);
            g--;
            c = d;
            w_left_parts[g - W_GRIDS_FROM] = w_parts_for(w_mem[inner + 3u], g + 1 - f.detail);
#ifdef WORLD_PICTURE
            if (w_parts_for(w_mem[inner + 3u], 15) != w_left_parts[g - W_GRIDS_FROM]) w_find_dust(f, c, lo, hi, g, w_mem[inner + 3u]);
#endif
        }
    }
}

// ── From entries to items ───────────────────────────────────────────────────────────────
// All large numbers are whole: the way from the entry to the corner of the frame, its square, the size. So the decimals that
// are left are as small as the frame.

struct WItem {
    uint kind;                                 // shape, operation << 4, 1 << 8 if the operation happens here, sides of a block << 12
    uint recipe; float blend, strength;        // blend in cells of the frame's level
    float g[17];
};
void w_head(uint e, WSeen s, int shape, bool last, out WItem o) {
    o.kind = uint(shape) | ((w_mem[e + E_WHAT] & 255u) << 4) | (last ? 256u : 0u);
    o.recipe = w_mem[e + E_RECIPE];
    o.blend = w_decimal(w_i(e + E_BLEND) >> s.down) * s.k;
    o.strength = w_f(e + E_STRENGTH);
}
void w_item_of(uint e, WSeen s, out WItem o) { // a shape that is one entry
    int shape = int((w_mem[e + E_WHAT] >> 8) & 255u);
    w_head(e, s, shape, int(w_mem[e + E_WHAT] & 255u) != W_FLATTEN, o);
    float k = s.k, kk = k * k;
    if (shape == W_BALL) {
        int r = max(max(w_i(e + E_SIZE) >> s.down, s.thin), 1);
        uvec2 a = w_minus(w_plus(w_plus(w_square(s.whole.x), w_square(s.whole.y)), w_square(s.whole.z)), w_square(r));
        float x = w_decimal(s.whole.x) * k, y = w_decimal(s.whole.y) * k, z = w_decimal(s.whole.z) * k;
        o.g[0] = w_wide(a) * kk + (2.0 * ((x * s.rest.x + y * s.rest.y) + z * s.rest.z) + ((s.rest.x * s.rest.x + s.rest.y * s.rest.y) + s.rest.z * s.rest.z));
        o.g[1] = x + s.rest.x;
        o.g[2] = y + s.rest.y;
        o.g[3] = z + s.rest.z;
        o.g[4] = w_decimal(r) * k;
        return;
    }
    // The corner of the frame, seen along the axes of the shape.
    ivec3 y;
    vec3 c;
    for (int i = 0; i < 3; i++) {
        uvec2 sum = uvec2(0u);
        for (int j = 0; j < 3; j++) {
            int m = w_i(e + E_TURN + uint(i * 3 + j));
            sum = w_plus(sum, w_times(m, s.whole[j]));
            o.g[i * 3 + j] = w_decimal(m) * W_PER28;
        }
        y[i] = int(w_right(sum, 28).x);
        c[i] = ((o.g[i * 3] * s.rest.x + o.g[i * 3 + 1] * s.rest.y) + o.g[i * 3 + 2] * s.rest.z) + w_decimal(sum.x & 268435455u) * W_PER28 * k;
    }
    int beyond = -2 * s.across;
    if (shape == W_BLOCK) {
        int r = w_i(e + E_SIZE + 3u) >> s.down;
        uvec2 all = w_minus(uvec2(0u), w_square(r));
        float small = 0.0;
        for (int i = 0; i < 3; i++) {
            int h = max(max(w_i(e + E_SIZE + uint(i)) >> s.down, s.thin) - r, 0);
            o.g[9 + i] = w_decimal(y[i] - h) * k + c[i];
            o.g[12 + i] = w_decimal(-y[i] - h) * k - c[i];
            bool there = y[i] >= 0;
            int far = (there ? y[i] : -y[i]) - h;
            if (far < beyond) continue;
            all = w_plus(all, w_square(far));
            small = small + (2.0 * (w_decimal(far) * k) * (there ? c[i] : -c[i]) + c[i] * c[i]);
            o.kind |= (there ? 1u : 2u) << (12 + 2 * i);
        }
        o.g[15] = w_decimal(r) * k;
        o.g[16] = w_wide(all) * kk + small;
        return;
    }
    float x = w_decimal(y.x) * k, z = w_decimal(y.z) * k;
    float over = 2.0 * (x * c.x + z * c.z) + (c.x * c.x + c.z * c.z);
    uvec2 round = w_plus(w_square(y.x), w_square(y.z));
    o.g[10] = x + c.x;
    o.g[11] = z + c.z;
    if (shape == W_TUBE) {
        int r = max(max(w_i(e + E_SIZE) >> s.down, s.thin), 1);
        int h = max((w_i(e + E_SIZE + 1u) >> s.down) - r, 0);
        o.g[12] = w_decimal(y.y - h) * k + c.y;
        o.g[13] = w_decimal(-y.y - h) * k - c.y;
        o.g[14] = w_decimal(r) * k;
        bool there = y.y >= 0;
        int far = (there ? y.y : -y.y) - h;
        if (far < beyond) {                    // between the two ends
            o.g[9] = w_wide(w_minus(round, w_square(r))) * kk + over;
            o.g[15] = 0.0;
            o.g[16] = 0.0;
            return;
        }
        float part = there ? c.y : -c.y;
        o.g[9] = w_wide(w_minus(w_plus(round, w_square(far)), w_square(r))) * kk + (over + (2.0 * (w_decimal(far) * k) * part + part * part));
        o.g[15] = there ? 1.0 : -1.0;
        o.g[16] = w_decimal(far) * k + part;
        return;
    }
    // A ring: how far the corner is from the circle in its middle, to the side, then the distance in that cross-section.
    int r = max(w_i(e + E_SIZE) >> s.down, 1);
    int t = max(max(w_i(e + E_SIZE + 1u) >> s.down, s.thin), 1);
    uvec2 far = w_minus(round, w_square(r));
    int side = int(w_wide(far) * exact_rcp(w_root(w_wide(round)) + w_decimal(r)));
    o.g[9] = w_wide(w_minus(w_minus(far, w_square(side)), w_left(w_times(side, r), 1))) * kk + over;
    o.g[12] = w_decimal(r + side) * k;
    o.g[13] = w_decimal(side) * k;
    float up = w_decimal(y.y) * k;
    o.g[14] = w_wide(w_minus(w_plus(w_square(side), w_square(y.y)), w_square(t))) * kk + (2.0 * up * c.y + c.y * c.y);
    o.g[15] = up + c.y;
    o.g[16] = w_decimal(t) * k;
}

ivec4 w_pen_at(uint e, uint i, ivec4 before) { // a point of a stroke in steps from the place of the entry, and its radius
    uint a = w_mem[e + E_POINTS + i * 2u], b = w_mem[e + E_POINTS + i * 2u + 1u];
    int by = w_i(e + E_TURN), r = int((b >> 16) << w_i(e + E_TURN + 1u));
    if (i == 0u) return ivec4(w_i(e + E_SIZE), w_i(e + E_SIZE + 1u), w_i(e + E_SIZE + 2u), r);
    return ivec4(before.x + ((int(a << 16) >> 16) << by), before.y + ((int(a) >> 16) << by), before.z + ((int(b << 16) >> 16) << by), r);
}
// Two balls of a stroke and everything between them, a cone that touches both. False: too far away.
bool w_link_of(uint e, WSeen s, ivec4 a, ivec4 b, out WItem o) {
    w_head(e, s, W_LINK, false, o);
    float k = s.k, kk = k * k;
    int ra = max(max(a.w >> s.down, s.thin), 1), rb = max(max(b.w >> s.down, s.thin), 1);
    int more = max(ra, rb) + (w_i(e + E_BLEND) >> s.down) + s.near;
    ivec3 from, u;
    for (int i = 0; i < 3; i++) {
        int pa = a[i] >> s.down, pb = b[i] >> s.down;
        from[i] = s.whole[i] - pa;
        u[i] = pb - pa;
        if (from[i] > more + max(u[i], 0) || from[i] < -(more + s.across + max(-u[i], 0))) return false;
        o.g[5 + i] = w_decimal(u[i]) * k;
    }
    uvec2 len = w_plus(w_plus(w_square(u.x), w_square(u.y)), w_square(u.z));
    uvec2 rest_len = w_minus(len, w_square(rb - ra));          // not above 0: one ball lies inside of the other one
    bool cone = int(rest_len.y) >= 0 && rest_len != uvec2(0u);
    o.g[8] = 0.0;
    o.g[14] = 0.0;
    int t = !cone && rb > ra ? 1073741824 : 0;                 // the ball nearest to the corner of the frame, in 1/2^30 of the link
    if (cone) {
        o.g[8] = exact_rcp(w_wide(len) * kk);
        o.g[14] = (w_decimal(rb - ra) * k) * (exact_rsq(w_wide(len) * kk) * exact_rsq(w_wide(rest_len) * kk));
        float along = w_wide(w_plus(w_plus(w_times(from.x, u.x), w_times(from.y, u.y)), w_times(from.z, u.z))) * kk * o.g[8];
        float away = 0.0;
        for (int i = 0; i < 3; i++) { float m = w_decimal(from[i]) * k - along * o.g[5 + i]; away = away + m * m; }
        t = int(w_clamp01(along + w_root(away) * o.g[14]) * 1073741824.0);
    }
    ivec3 c;
    vec3 rest, v;
    for (int i = 0; i < 3; i++) {
        uvec2 part = w_times(u[i], t);
        c[i] = from[i] - int(w_right(part, 30).x);
        rest[i] = s.rest[i] - w_decimal(part.x & 1073741823u) * W_PER30 * k;
        v[i] = w_decimal(c[i]) * k;
        o.g[1 + i] = v[i] + rest[i];
    }
    uvec2 grow = w_times(rb - ra, t);
    int r = ra + int(w_right(grow, 30).x);
    float r_rest = w_decimal(grow.x & 1073741823u) * W_PER30 * k;
    float r_whole = w_decimal(r) * k;
    o.g[0] = (w_wide(w_minus(w_plus(w_plus(w_square(c.x), w_square(c.y)), w_square(c.z)), w_square(r))) * kk
        + (2.0 * ((v.x * rest.x + v.y * rest.y) + v.z * rest.z) + ((rest.x * rest.x + rest.y * rest.y) + rest.z * rest.z))) - r_rest * (2.0 * r_whole + r_rest);
    o.g[4] = r_whole + r_rest;
    o.g[9] = cone ? -(w_decimal(t) * W_PER30) : 0.0;           // from here to both ends
    o.g[10] = cone ? w_decimal(1073741824 - t) * W_PER30 : 0.0;
    o.g[11] = w_decimal(rb - ra) * k;
    o.g[12] = w_wide(len) * kk;
    o.g[13] = w_wide(w_plus(w_plus(w_times(c.x, u.x), w_times(c.y, u.y)), w_times(c.z, u.z))) * kk + ((rest.x * o.g[5] + rest.y * o.g[6]) + rest.z * o.g[7]);
    return true;
}
void w_end_of(WorldFrame f, uint e, WSeen s, out WItem o) {    // here the operation of a stroke happens, and that of Flatten
    bool flat_ = int(w_mem[e + E_WHAT] & 255u) == W_FLATTEN;
    w_head(e, s, flat_ ? W_PLANE : W_END, true, o);
    if (!flat_) return;
    uvec2 sum = uvec2(0u);
    for (int j = 0; j < 3; j++) {
        int m = w_i(e + E_TURN + 3u + uint(j));
        sum = w_plus(sum, w_times(m, s.whole[j]));
        o.g[j] = w_decimal(m) * W_PER28;
    }
    int way = int((w_mem[e + E_WHAT] >> 8) & 255u) == W_STROKE ? w_i(e + E_TURN + 6u) >> s.down : 0;
    o.g[3] = (w_wide(w_plus(w_right(sum, 28), w_long(way))) + w_decimal(sum.x & 268435455u) * W_PER28) * s.k + ((o.g[0] * s.rest.x + o.g[1] * s.rest.y) + o.g[2] * s.rest.z);
    o.g[4] = w_power(f.level + 1 - w_works_to(e));
}

// The items of a list one after the other. A stroke gives one for every part that is near, and then one that ends it.
struct WCursor {
    int i, j;                                  // entry of the list; what comes next of it
    uint first, order;                         // of the stroke that is going on: the first piece that is near, 0: none; its place in the order
    ivec4 pen;
    uint group;                                // the piece of the last item
};
const uint W_FRESH = 1048576u;                 // in `kind`: here another piece begins
void w_mark_group(inout WCursor c, uint v, inout WItem o) {
    uint g = w_group_of(v);
    if (g != c.group) { c.group = g; o.kind |= W_FRESH; }
}
WSeen w_seen;                                  // of the entry w_seen_at - 1; the next items often come from the same one
int w_seen_at = 0;
bool w_next(WorldFrame f, inout WCursor c, out WItem o) {
    for (int guard = 0; guard < 65536; guard++) {
        bool over = c.i >= w_count;
        if (c.first != 0u && (over ? !w_rest : c.j == 0 && w_key[c.i] != c.order)) {
            uint v = c.first;
            c.first = 0u;
            WSeen s;
            if (w_see(f, v & ~7u, w_ranges[v & 7u], s)) { w_end_of(f, v & ~7u, s, o); return true; }
            continue;
        }
        if (over) return false;
        uint v = w_list[c.i], e = v & ~7u;
        if (w_seen_at != c.i + 1) {
            w_seen_at = c.i + 1;
            if (!w_see(f, e, w_ranges[v & 7u], w_seen)) { w_seen_at = 0; c.i++; c.j = 0; continue; }
        }
        if (int((w_mem[e + E_WHAT] >> 8) & 255u) != W_STROKE) {
            bool ends = c.j == 1;
            if (ends) w_end_of(f, e, w_seen, o); else { w_item_of(e, w_seen, o); w_mark_group(c, v, o); }
            if (!ends && int(w_mem[e + E_WHAT] & 255u) == W_FLATTEN) c.j = 1; else { c.i++; c.j = 0; }
            return true;
        }
        uint points = w_mem[e + E_SIZE + 3u] & 255u;
        ivec4 a = c.j == 0 ? w_pen_at(e, 0u, ivec4(0)) : c.pen;
        c.j = max(c.j, 1);
        ivec4 b = points > 1u ? w_pen_at(e, uint(c.j), a) : a;
        bool near = w_link_of(e, w_seen, a, b, o);
        if (near && c.first == 0u) { c.first = v; c.order = w_key[c.i]; }
        c.pen = b;
        c.j++;
        if (c.j >= int(max(points, 2u))) { c.i++; c.j = 0; }
        if (near) { w_mark_group(c, v, o); return true; }
    }
    return false;
}

// ── From items to a distance ────────────────────────────────────────────────────────────

float w_largest(float a, float b) { return a > b ? a : b; }
float w_shape_distance(WItem i, vec3 p) {      // p: from the corner of the frame, in cells of its level
    int shape = int(i.kind & 15u);
    if (shape == W_BALL) {
        float x = i.g[1] + p.x;
        float y = i.g[2] + p.y;
        float z = i.g[3] + p.z;
        float n = i.g[0] + (2.0 * ((i.g[1] * p.x + i.g[2] * p.y) + i.g[3] * p.z) + ((p.x * p.x + p.y * p.y) + p.z * p.z));
        return n * exact_rcp(w_root((x * x + y * y) + z * z) + i.g[4]);
    }
    if (shape == W_LINK) {
        float x = i.g[1] + p.x;
        float y = i.g[2] + p.y;
        float z = i.g[3] + p.z;
        float s = i.g[13] + ((p.x * i.g[5] + p.y * i.g[6]) + p.z * i.g[7]);
        float t = s * i.g[8];
        float ax = x - t * i.g[5];
        float ay = y - t * i.g[6];
        float az = z - t * i.g[7];
        t = t + w_root((ax * ax + ay * ay) + az * az) * i.g[14];
        if (t < i.g[9]) t = i.g[9];
        if (t > i.g[10]) t = i.g[10];
        float mx = x - t * i.g[5];
        float my = y - t * i.g[6];
        float mz = z - t * i.g[7];
        float grow = t * i.g[11];
        float n = ((i.g[0] + (2.0 * ((i.g[1] * p.x + i.g[2] * p.y) + i.g[3] * p.z) + ((p.x * p.x + p.y * p.y) + p.z * p.z))) + t * (t * i.g[12] - 2.0 * s)) - grow * (2.0 * i.g[4] + grow);
        return n * exact_rcp(w_root((mx * mx + my * my) + mz * mz) + (i.g[4] + grow));
    }
    float x = (i.g[0] * p.x + i.g[1] * p.y) + i.g[2] * p.z;
    float y = (i.g[3] * p.x + i.g[4] * p.y) + i.g[5] * p.z;
    float z = (i.g[6] * p.x + i.g[7] * p.y) + i.g[8] * p.z;
    if (shape == W_BLOCK) {
        float a = w_largest(i.g[9] + x, i.g[12] - x);
        float b = w_largest(i.g[10] + y, i.g[13] - y);
        float c = w_largest(i.g[11] + z, i.g[14] - z);
        float m = w_largest(w_largest(a, b), c);
        if (m <= 0.0) return m - i.g[15];
        vec3 u = vec3(w_largest(a, 0.0), w_largest(b, 0.0), w_largest(c, 0.0)), way = vec3(x, y, z);
        float all = (u.x * u.x + u.y * u.y) + u.z * u.z;
        if (i.g[15] <= 0.0) return w_root(all);
        float n = i.g[16];
        for (int k = 0; k < 3; k++) {
            uint side = (i.kind >> (12 + 2 * k)) & 3u;
            if (side == 0u) continue;
            float from = side == 1u ? i.g[9 + k] : i.g[12 + k];
            float one = side == 1u ? way[k] : -way[k];
            float there = from + one;
            n = n + ((2.0 * from * one + one * one) + (u[k] - there) * (u[k] + there));
        }
        return n * exact_rcp(w_root(all) + i.g[15]);
    }
    float n = i.g[9] + (2.0 * (i.g[10] * x + i.g[11] * z) + (x * x + z * z));
    if (shape == W_TUBE) {
        float u = i.g[10] + x;
        float v = i.g[11] + z;
        float c = w_largest(w_largest(i.g[12] + y, i.g[13] - y), 0.0);
        float one = i.g[15] * y;
        float there = i.g[16] + one;
        return (n + ((2.0 * i.g[16] * one + one * one) + (c - there) * (c + there))) * exact_rcp(w_root((u * u + v * v) + c * c) + i.g[14]);
    }
    float e = n * exact_rcp(w_largest(i.g[12] + w_root(w_largest(i.g[12] * i.g[12] + n, 0.0)), 0.000001));   // a ring
    float u = i.g[13] + e;
    float v = i.g[15] + y;
    return (i.g[14] + (2.0 * i.g[13] * e + e * e) + (2.0 * i.g[15] * y + y * y)) * exact_rcp(w_root(u * u + v * v) + i.g[16]);
}

// What the world is at a place while its edits are gone through one after the other. The parts of one edit are joined first.
#ifdef WORLD_PICTURE
struct WMix { float d; uint recipe; float part, plane, done; uint done_recipe; float free, steep; uint skin, done_skin; };      // free: the answer says nothing about places farther away than this; steep: how quickly it changes, at least 1; skin: what one sees at the surface next to it
#else
struct WMix { float d; uint recipe; float part, plane, done; uint done_recipe; };       // done: the smallest value of the pieces that are over
#endif
float w_joined(float a, float b, float r) {    // two surfaces that meet, with a round fillet of radius r: farther away nothing changes
    float lo = b < a ? b : a;
    float hi = b < a ? a : b;
    if (hi >= r || r <= 0.0) return lo;
    float u = r - lo;
    float t = r - hi;
    return lo - t * t * exact_rcp(w_root(u * u + t * t) + u);
}
#ifdef WORLD_CLEAR
// One distance that is negative in water and in stone alike cannot tell a ray in the water where the stone begins. So as soon as an edit with
// clear matter comes, the distance to every clear recipe is kept apart, and that to everything light does not go through. All places of a
// group see the same edits, so they all name the recipes alike. A fillet is made only between matter of the same sort.
bool p_is_clear(uint recipe);
uint w_clear[WORLD_CLEAR];                     // which recipes; more than these count as not clear
int w_clears = 0, w_here = 0;                  // how many; which of the places of this invocation comes now: set it before world_start and world_apply
float w_apart[WORLD_PLACES][WORLD_CLEAR + 1];  // for every place: what is not clear, and each of them
uint w_dull[WORLD_PLACES];                     // what lies at the surface of what is not clear
bool w_kept[WORLD_PLACES];                     // are the numbers of this place there already?
int w_sort_of(uint recipe) {                   // 0: not clear, or one too many
    for (int i = 0; i < w_clears; i++) if (w_clear[i] == recipe) return i + 1;
    return 0;
}
void w_apart_start(float d, uint skin) {       // so far nothing here was clear
    w_apart[w_here][0] = d;
    for (int j = 1; j <= WORLD_CLEAR; j++) w_apart[w_here][j] = W_FAR;
    w_dull[w_here] = skin;
    w_kept[w_here] = true;
}
void w_meet(WMix m, WItem i, int op) {         // for every edit, wherever the place lies
    if (op != W_REMOVE && i.recipe != 0u && w_clears < WORLD_CLEAR && p_is_clear(i.recipe) && w_sort_of(i.recipe) == 0) w_clear[w_clears++] = i.recipe;
    if (w_clears > 0 && !w_kept[w_here]) w_apart_start(m.d, m.skin);
}
float w_nearest() {                            // to any surface, also those between water and stone
    float d = W_FAR;
    for (int j = 0; j <= w_clears; j++) d = min(d, abs(w_apart[w_here][j]));
    return d;
}
// Before the edit changes the place. now: Flatten: what the distance will be.
void w_keep_apart(WMix m, WItem i, int op, float b, float now) {
    int k = w_sort_of(op == W_FLATTEN && i.recipe == 0u ? m.recipe : i.recipe);
    float dull = w_apart[w_here][0], taken = W_FAR;
    if (op == W_FLATTEN) {
        for (int j = 0; j <= w_clears; j++) w_apart[w_here][j] = max(w_apart[w_here][j], now);
        if (now < m.d - 0.05) w_apart[w_here][k] = min(w_apart[w_here][k], max(now, -m.d));           // the ground it adds
        return;
    }
    for (int j = 0; j <= w_clears; j++) {
        float d = w_apart[w_here][j];
        if (op == W_REMOVE) { w_apart[w_here][j] = -w_joined(-d, b, i.blend); continue; }
        if (j == k) continue;
        taken = min(taken, max(d, b));
        w_apart[w_here][j] = max(d, -b);
    }
    if (op == W_REMOVE) { if (-b > dull && !p_is_clear(m.recipe)) w_dull[w_here] = m.recipe; return; }
    w_apart[w_here][k] = op == W_ADD ? w_joined(w_apart[w_here][k], b, i.blend) : min(w_apart[w_here][k], taken);
    if (k == 0 && b <= abs(dull)) w_dull[w_here] = i.recipe;
}
#endif
#ifdef WORLD_PICTURE
// Flatten lifts or cuts the ground only inside of its brush, so close to its rim the value outside says nothing about what is behind it.
// The same as `watch` in src/world/shape.goose.
void w_watch(inout WMix m, WItem i, float b) {
    float there = abs(m.plane - m.d), d = abs(m.d);
    if ((m.plane > 0.0) == (m.d > 0.0)) {      // ground and plane on the same side: the sign changes only where one of them does
        if (b < 0.0) {                         // what was there before is still there beside the brush. Well inside of a brush of full strength only the plane is left of it
            float known = d / m.steep;
            if (i.strength >= 1.0) known = max(known, min(-b - i.blend, 1.0 / i.g[4] - d));
            m.free = min(m.free, known);
            m.steep = max(m.steep, there * i.g[4]);
        }
        m.free = min(m.free, abs(m.plane));
        return;
    }
    if (b >= 0.0) { m.free = min(m.free, b); return; }
    bool soft_ = i.blend > -b;
    float steep = 1.0 + there * (i.g[4] + (soft_ ? 1.5 / i.blend : 0.0));
    m.steep = max(m.steep, steep);
    if (!soft_) m.free = min(m.free, -b);
    float far = d - 2.0 / i.g[4];              // beyond this distance it does nothing
    if (far > 0.0) m.free = min(m.free, max(far, d / steep));
}
// Where two surfaces run nearly the same way, a fillet sticks out beyond both of them, so its surface can be nearer than a and b say. The same
// as `round_off` in src/world/shape.goose.
void w_round_off(inout WMix m, float a, float b, float r, float d) {
    if (a > 0.0) a = min(a / m.steep, m.free);
    float lo = min(a, b), hi = max(a, b);
    if (lo < 0.0) { if (hi < r) m.free = min(m.free, -lo); }
    else if (d < 0.0) m.free = min(m.free, d * -0.7071);
    else if (hi - lo < r) m.free = min(m.free, 0.5 * (sqrt(2.0 * r * r - (hi - lo) * (hi - lo)) - (r - lo) - (r - hi)));
}
#endif
// Pieces (docs/plans/ws3-pieces.md): the ground and every piece have a sum of their own, and the smallest value is the world. Where a place is as deep
// in two of them, the smaller number of the recipe counts, so the answer does not depend on which piece came first.
const float W_AIR = 536870912.0;               // a piece begins with this
#ifdef WORLD_CLEAR
float w_apart_done[WORLD_PLACES][WORLD_CLEAR + 1];
uint w_dull_done[WORLD_PLACES];
bool w_done_kept[WORLD_PLACES];
void w_apart_over(WMix m) {                    // before m.done changes
    if (!w_kept[w_here]) w_apart_start(m.d, m.skin);
    if (!w_done_kept[w_here]) {
        w_done_kept[w_here] = true;
        w_apart_done[w_here][0] = m.done;
        w_dull_done[w_here] = m.done_skin;
        for (int j = 1; j <= WORLD_CLEAR; j++) w_apart_done[w_here][j] = W_FAR;
    }
    if (w_apart[w_here][0] < w_apart_done[w_here][0]) { w_apart_done[w_here][0] = w_apart[w_here][0]; w_dull_done[w_here] = w_dull[w_here]; }
    for (int j = 1; j <= WORLD_CLEAR; j++) w_apart_done[w_here][j] = min(w_apart_done[w_here][j], w_apart[w_here][j]);
}
#endif
void w_over(inout WMix m) {                    // a piece is over: the smallest value so far; deeper than W_REACH all are as deep
    if (m.d < -W_REACH) m.d = -W_REACH;
    if (m.d < m.done || (m.d == m.done && m.recipe < m.done_recipe)) {
        m.done = m.d;
        m.done_recipe = m.recipe;
#ifdef WORLD_PICTURE
        m.done_skin = m.skin;
#endif
    }
}
void w_next_group(inout WMix m) {
#ifdef WORLD_CLEAR
    if (w_clears > 0) { w_apart_over(m); w_apart_start(W_AIR, 0u); }
#endif
    w_over(m);
    m.d = W_AIR;
    m.recipe = 0u;
#ifdef WORLD_PICTURE
    m.skin = 0u;
#endif
}
void world_join(inout WMix m) {                // after the last edit, for who reads a WMix himself: all pieces together
    if (m.done >= W_FAR) return;
#ifdef WORLD_CLEAR
    if (w_clears > 0) {
        w_apart_over(m);
        w_apart[w_here] = w_apart_done[w_here];
        w_dull[w_here] = w_dull_done[w_here];
        for (int j = 1; j <= WORLD_CLEAR; j++) w_apart[w_here][j] = max(w_apart[w_here][j], -w_apart[w_here][0]);   // where something stands in the water there is no water
    }
#endif
    w_over(m);
    m.d = m.done;
    m.recipe = m.done_recipe;
#ifdef WORLD_PICTURE
    m.skin = m.done_skin;
#endif
}
void w_mix_in(inout WMix m, WItem i, vec3 p) {
    if ((i.kind & W_FRESH) != 0u) w_next_group(m);
    int shape = int(i.kind & 15u), op = int((i.kind >> 4) & 15u);
    if (shape == W_PLANE) m.plane = i.g[3] + ((i.g[0] * p.x + i.g[1] * p.y) + i.g[2] * p.z);
    else if (shape != W_END) {
        float s = w_shape_distance(i, p);
        if (s < m.part) m.part = s;
    }
    if ((i.kind & 256u) == 0u) return;
    float b = m.part;
    m.part = W_FAR;
#ifdef WORLD_CLEAR
    w_meet(m, i, op);
    if (w_clears > 0 && op != W_FLATTEN) w_keep_apart(m, i, op, b, 0.0);
#endif
    if (op == W_ADD) {
        if (b < 0.0 || b < m.d) m.recipe = i.recipe;           // the newer one wins where it is; in a fillet the nearer one
#ifdef WORLD_PICTURE
        if (b <= abs(m.d)) m.skin = i.recipe;                  // it lies over the surface that was next to this place
#endif
        float d = w_joined(m.d, b, i.blend);
#ifdef WORLD_PICTURE
        if (i.blend > 0.0) w_round_off(m, m.d, b, i.blend, d);
#endif
        m.d = d;
    } else if (op == W_REMOVE) {
#ifdef WORLD_PICTURE
        if (-b > m.d) m.skin = m.recipe;
#endif
        float d = w_joined(-m.d, b, i.blend);
#ifdef WORLD_PICTURE
        if (i.blend > 0.0) w_round_off(m, -m.d, b, i.blend, d);
#endif
        m.d = -d;
    } else if (op == W_PAINT) {
        if (b < 0.0) m.recipe = i.recipe;
#ifdef WORLD_PICTURE
        if (b <= abs(m.d)) m.skin = i.recipe;
#endif
    } else if (op == W_FLATTEN) {
        if (m.d >= W_AIR) return;              // a piece with nothing in it yet
#ifdef WORLD_PICTURE
        w_watch(m, i, b);
#endif
        if (b >= 0.0) return;
        float t = i.blend > 0.0 ? w_clamp01(-b * exact_rcp(i.blend)) : 1.0;            // soft towards the rim of the brush
        float near = w_clamp01(2.0 - abs(m.d) * i.g[4]);
        float k = i.strength * (t * t * (3.0 - 2.0 * t)) * near;
        float d = m.d * (1.0 - k) + m.plane * k;
        if (d < 0.0 && m.d >= 0.0 && i.recipe != 0u) m.recipe = i.recipe;
#ifdef WORLD_PICTURE
        if (abs(d - m.d) > 0.25) m.skin = d < m.d && i.recipe != 0u ? i.recipe : m.recipe;
#endif
#ifdef WORLD_CLEAR
        if (w_clears > 0) w_keep_apart(m, i, op, b, d);
#endif
        m.d = d;
    }
}

// ── The questions ───────────────────────────────────────────────────────────────────────

W_STORE WorldFrame w_frame;
W_STORE WItem w_items[W_ITEMS];
W_STORE int w_item_count, w_range_most;
W_STORE bool w_again;                          // the list is not the first part any more
W_STORE WCursor w_more;                        // where the items go on that found no room
WorldFrame w_wanted;
const int W_NOTHING = 0, W_NEW = 1, W_FIRST = 2, W_NEXT = 3;
int w_to_do = W_NOTHING;                       // before the next answer: a new frame, the list from its beginning, its next part
WCursor w_end;                                 // where the items ended at the last place
WColumn w_last;                                // places above each other share it
vec2 w_last_at = vec2(-1.0);

WorldFrame world_frame(uvec3 cell_lo, ivec3 cell_hi, ivec3 sub, int level) { return w_frame_of(Spot(cell_lo, cell_hi, sub), level, level); }
void world_find(WorldFrame f) { w_wanted = f; w_to_do = W_NEW; w_last_at = vec2(-1.0); }

void w_work() {
    WCursor c = WCursor(0, 0, 0u, 0u, ivec4(0), 0u);
    bool later = w_to_do == W_NEXT;            // the list goes on after the part that is there
    if (later) { c.first = w_end.first; c.order = w_end.order; c.group = w_end.group; }
    w_asking = w_to_do == W_NEW;
    if (w_asking) {                            // the first search only asks how far around the frame matter counts
        w_frame = w_wanted;
        w_even_out(w_frame);
        w_needs = 0;
        w_ranges[0] = int(W_REACH);
        w_range_most = w_ranges[0];
    }
    w_after_group = 0u;
    w_after = 0u;
    w_after_part = 0u;
    while (true) {
        if (later) {
            w_after_group = w_group_of(w_list[w_count - 1]);
            w_after = w_key[w_count - 1];
            w_after_part = w_part(w_list[w_count - 1]);
        }
        w_count = 0;
        w_rest = false;
        w_gather(w_frame, w_range_most);
        if (!w_asking) break;
        for (int i = 0; i < w_count; i++) {
            int n = w_need_of(w_list[i] & ~7u, w_frame.level);
            if (n > int(W_REACH)) w_needed(w_key[i], n);
        }
        if (w_rest) { later = true; continue; }
        w_asking = false;
        w_from_far = w_needs > 0;
        for (int j = 1; j <= w_needs; j++) w_range_most = max(w_range_most, w_ranges[j]);
        if (w_needs == 0 && !later) break;     // this list is the right one already
        later = false;
        w_after_group = 0u;
        w_after = 0u;
        w_after_part = 0u;
    }
    w_again = later;
    w_seen_at = 0;
    int n = 0;
    WItem o;
    while (n < W_ITEMS && w_next(w_frame, c, o)) w_items[n++] = o;
    w_item_count = n;
    w_more = c;
}
void world_ready() {
    if (w_to_do == W_NOTHING) return;
#ifdef WORLD_GROUP
    barrier();
    if (gl_LocalInvocationIndex == 0u) w_work();
    memoryBarrierShared();
    barrier();
#else
    w_work();
#endif
    w_to_do = W_NOTHING;
}
WMix world_start(vec3 at) {                    // the landscape
    if (at.x != w_last_at.x || at.z != w_last_at.y) { w_last = w_column(w_frame, at.x, at.z); w_last_at = at.xz; }
    WMix m;
    m.d = w_ground(w_frame, w_last, at, m.recipe);
    m.part = W_FAR;
    m.plane = 0.0;
    m.done = W_FAR;
    m.done_recipe = 0u;
#ifdef WORLD_PICTURE
    m.done_skin = 0u;
    m.free = W_FAR;
    m.steep = 1.0;
    m.skin = w_skin;
#endif
#ifdef WORLD_CLEAR
    w_kept[w_here] = false;
    w_done_kept[w_here] = false;
    if (w_clears > 0) w_apart_start(m.d, m.skin);
#endif
    return m;
}
void world_apply(inout WMix m, vec3 at) {      // the edits in the list, one after the other
    WCursor c = w_more;
    w_seen_at = 0;
    for (int i = 0; ; i++) {
        WItem o;
        if (i < w_item_count) o = w_items[i];
        else if (w_item_count < W_ITEMS || !w_next(w_frame, c, o)) break;
        w_mix_in(m, o, at);
    }
    w_end = c;
}
bool world_more() {                            // is there a next part of the list?
    if (w_rest) w_to_do = W_NEXT;
    else if (w_again) w_to_do = W_FIRST;       // for the next question in this frame
    return w_rest;
}
float world_end(WMix m, out uint recipe) {
    world_join(m);
    recipe = m.d >= W_REACH ? 0u : m.recipe;
    return m.d > W_REACH ? W_REACH : m.d < -W_REACH ? -W_REACH : m.d;
}
float world_distance(vec3 at, out uint recipe) {
    WMix m;
    bool first = true;
    do {
        world_ready();
        if (first) m = world_start(at);
        first = false;
        world_apply(m, at);
    } while (world_more());
    return world_end(m, recipe);
}
#endif
