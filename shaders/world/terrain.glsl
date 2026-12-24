// shaders/world/terrain.glsl (WS3): the endless landscape as a formula: the second half of src/world/terrain.goose for the chip.
// Every function here does the same as the one of that name there, operation by operation; tests/world/halves compares the bits.
#ifndef AGON_WORLD_TERRAIN
#define AGON_WORLD_TERRAIN
#include "layout.glsl"
#include "number.glsl"

const float W_TINY = 0.000000059604644775390625;               // 1/2^24
const float W_LEAST = 0.00000000023283064365386962890625;      // 1/2^32

struct WSplit { uvec2 q; float d; };           // a value: q / 2^46 at the reference, and d for the way from there
float w_value(WSplit s) { return w_wide(s.q) * W_PER46 + s.d; }
WSplit w_times_split(WSplit a, WSplit b) {
    return WSplit(w_mul46(a.q, b.q), (w_wide(a.q) * W_PER46) * b.d + ((w_wide(b.q) * W_PER46) * a.d + a.d * b.d));
}
bool w_held(uvec2 q, float d, out WSplit r) {  // brought into the range 0 to 1; true: it was inside
    uvec2 t = int(q.y) < 0 ? uvec2(0u) : w_less(W_ONE, q) ? W_ONE : q;
    float off = w_wide(w_minus(q, t)) * W_PER46 + d;
    float low = -(w_wide(t) * W_PER46);
    float top = w_wide(w_minus(W_ONE, t)) * W_PER46;
    r = WSplit(t, off <= low ? low : off >= top ? top : off);
    return off > low && off < top;
}
WSplit w_soft(WSplit s, out float steep) {     // 3 t^2 - 2 t^3, and how steep it is
    float f = w_wide(s.q) * W_PER46;
    float v = f + s.d;
    steep = 6.0 * v * (1.0 - v);
    uvec2 rest = w_minus(uvec2(0u, 49152u), w_left(s.q, 1));   // 3 - 2 t
    return WSplit(w_mul46(w_mul46(s.q, s.q), rest), s.d * (6.0 * f * (1.0 - f) + s.d * ((3.0 - 6.0 * f) - 2.0 * s.d)));
}

struct WMark { uvec2 cell; uint part; int rest; };             // place in a lattice: cell, 1/2^32, 1/2^47

uvec2 w_finer(uint lo, int hi, int sub, int fine, out int rest) {
    rest = (sub << fine) & 32767;
    return w_plus(w_left(uvec2(lo, uint(hi)), fine), w_long(sub >> (15 - fine)));
}
WMark w_turned(uvec2 p, int r, int a, uvec2 q, int s, int b, uint from) {      // p a + q b; r and s: below one step
    uvec3 pw = w_scaled(p, a);
    uvec3 qw = w_scaled(q, b);
    uvec2 small = w_plus(w_times(r, a), w_times(s, b));
    uvec2 sum = w_plus(w_plus(w_plus(uvec2(pw.x, 0u), uvec2(qw.x, 0u)), w_right(small, 15)), uvec2(w_mem[from], 0u));
    uvec2 begin = uvec2(w_mem[from + 1u], w_mem[from + 2u]);
    return WMark(w_plus(w_plus(pw.yz, qw.yz), w_plus(begin, w_long(int(sum.y)))), sum.x, int(small.x & 32767u));
}
WMark w_mark_u(uint l, Spot at) {
    int fine = w_i(l + N_FINE), rx, rz;
    uvec2 px = w_finer(at.lo.x, at.hi.x, at.sub.x, fine, rx), pz = w_finer(at.lo.z, at.hi.z, at.sub.z, fine, rz);
    return w_turned(px, rx, w_i(l + N_A), pz, rz, w_i(l + N_B), l + N_FROM);
}
WMark w_mark_v(uint l, Spot at) {
    int fine = w_i(l + N_FINE), rx, rz;
    uvec2 px = w_finer(at.lo.x, at.hi.x, at.sub.x, fine, rx), pz = w_finer(at.lo.z, at.hi.z, at.sub.z, fine, rz);
    return w_turned(pz, rz, w_i(l + N_A), px, rx, -w_i(l + N_B), l + N_FROM + 3u);
}
WMark w_mark_w(uint l, Spot at) {
    int fine = w_i(l + N_FINE), ry;
    uvec2 py = w_finer(at.lo.y, at.hi.y, at.sub.y, fine, ry);
    return w_turned(py, ry, w_i(l + N_C), uvec2(0u), 0, 0, l + N_FROM + 6u);
}

struct WAxis { uvec2 cell; uint t; float at, step, bend; };
WAxis w_axis(WMark m, float way) {             // way: from the mark to the place, in lattice cells
    float s = (float(m.part & 1048575u) * W_LEAST + float(m.rest) * 0.00000000000000710542735760100185871124267578125) + way;
    int j = w_floor(s * 4096.0);
    float w = s - float(j) * 0.000244140625;   // from the reference to the place: below 1/4096
    int n = int(m.part >> 20) + j;
    uint k = uint(n & 4095);
    float f = float(k) * 0.000244140625;
    float g = f * (1.0 - f);
    float v = f + w;
    float h = v * (1.0 - v);
    // 6 f^5 - 15 f^4 + 10 f^3 at the reference: exact in 1/2^60, the upper 32 bits of that are kept.
    uint hi, lo, top;
    umulExtended(k * k, 167772160u - k * 61440u + k * k * 6u, hi, lo);
    top = hi * k;
    umulExtended(lo, k, hi, lo);
    uint t = (lo >> 28) | ((hi + top) << 4);
    return WAxis(w_plus(m.cell, w_long(n >> 12)), t, w_decimal(t) * W_LEAST,
        w * (30.0 * g * g + w * (30.0 * g * (1.0 - 2.0 * f) + w * (10.0 - 60.0 * g))), 30.0 * h * h);
}

uint w_line(uvec2 cell, uint step, int axis) { // one axis of a corner; the sum over the axes names the corner
    uvec2 c = w_plus(cell, uvec2(step, 0u));
    return axis == 0 ? c.x * 0x973f7987u + c.y * 0x85ebca77u : axis == 1 ? c.x * 0xe7a46309u + c.y * 0x27d4eb2fu : c.x * 0x77216e9fu + c.y * 0xd3a2646du;
}
int w_corner(uint h) { return int(exact_calm(h)) >> 1; }       // from -1 to 1, in 1/2^30
float w_corner_f(int c) { return float(c >> 6) * W_TINY; }
uvec2 w_between30(int a, int b, uint t) {      // in 1/2^62
    int d = b - a;
    uint hi, lo;
    umulExtended(uint(d), t, hi, lo);
    if (d < 0) hi -= t;
    return uvec2(lo, hi + uint(a));
}

struct WNoise { WSplit v; float x, z; };       // a value from -1 to 1, and its change per cell of level 0
WNoise w_noise(uint l, Spot at, float x, float z, int level) {
    float cell = w_power(level), fa = w_f(l + N_FA), fb = w_f(l + N_FB);
    WAxis u = w_axis(w_mark_u(l, at), (x * fa + z * fb) * cell);
    WAxis v = w_axis(w_mark_v(l, at), (z * fa - x * fb) * cell);
    uint seed = w_mem[l + N_SEED];
    uint hu0 = seed + w_line(u.cell, 0u, 0), hu1 = seed + w_line(u.cell, 1u, 0);
    uint hv0 = w_line(v.cell, 0u, 1), hv1 = w_line(v.cell, 1u, 1);
    int ca = w_corner(hu0 + hv0), cb = w_corner(hu1 + hv0), cc = w_corner(hu0 + hv1), cd = w_corner(hu1 + hv1);
    float va = w_corner_f(ca), vb = w_corner_f(cb), vc = w_corner_f(cc), vd = w_corner_f(cd);
    float k = ((va - vb) - vc) + vd;
    float bu = (vb - va) + v.at * k;
    float bv = (vc - va) + u.at * k;
    float su = u.bend * (bu + v.step * k);
    float sv = v.bend * (bv + u.step * k);
    return WNoise(WSplit(w_right(w_between(w_between30(ca, cb, u.t), w_between30(cc, cd, u.t), v.t), 16), u.step * bu + (v.step * bv + u.step * v.step * k)),
        su * fa - sv * fb, su * fb + sv * fa);
}
struct WNoise3 { WSplit v; float x, y, z; };
WNoise3 w_noise3(uint l, Spot at, vec3 p, int level) {
    float cell = w_power(level), fa = w_f(l + N_FA), fb = w_f(l + N_FB);
    float up = w_decimal(w_i(l + N_C)) * w_power(w_i(l + N_FINE) - 32);
    WAxis u = w_axis(w_mark_u(l, at), (p.x * fa + p.z * fb) * cell);
    WAxis v = w_axis(w_mark_v(l, at), (p.z * fa - p.x * fb) * cell);
    WAxis w = w_axis(w_mark_w(l, at), p.y * up * cell);
    uint seed = w_mem[l + N_SEED];
    uint hu0 = seed + w_line(u.cell, 0u, 0), hu1 = seed + w_line(u.cell, 1u, 0);
    uint hv0 = w_line(v.cell, 0u, 1), hv1 = w_line(v.cell, 1u, 1);
    uint hw0 = w_line(w.cell, 0u, 2), hw1 = w_line(w.cell, 1u, 2);
    int c0 = w_corner(hu0 + hv0 + hw0), c1 = w_corner(hu1 + hv0 + hw0), c2 = w_corner(hu0 + hv1 + hw0), c3 = w_corner(hu1 + hv1 + hw0);
    int c4 = w_corner(hu0 + hv0 + hw1), c5 = w_corner(hu1 + hv0 + hw1), c6 = w_corner(hu0 + hv1 + hw1), c7 = w_corner(hu1 + hv1 + hw1);
    float v0 = w_corner_f(c0), v1 = w_corner_f(c1), v2 = w_corner_f(c2), v3 = w_corner_f(c3);
    float v4 = w_corner_f(c4), v5 = w_corner_f(c5), v6 = w_corner_f(c6), v7 = w_corner_f(c7);
    float kuv = ((v3 - v2) - v1) + v0;
    float kuw = ((v5 - v4) - v1) + v0;
    float kvw = ((v6 - v4) - v2) + v0;
    float k = (((v7 - v6) - v5) + v4) - kuv;
    float cuv = kuv + w.at * k;                // how the value changes in two directions at once, at the reference
    float cuw = kuw + v.at * k;
    float cvw = kvw + u.at * k;
    float bu = (v1 - v0) + (v.at * kuv + w.at * cuw);
    float bv = (v2 - v0) + (u.at * kuv + w.at * cvw);
    float bw = (v4 - v0) + (u.at * kuw + v.at * cvw);
    float su = u.bend * (bu + (v.step * cuv + w.step * (cuw + v.step * k)));
    float sv = v.bend * (bv + (u.step * cuv + w.step * (cvw + u.step * k)));
    float sw = w.bend * (bw + (u.step * cuw + v.step * (cvw + u.step * k)));
    uvec2 low = w_between(w_between30(c0, c1, u.t), w_between30(c2, c3, u.t), v.t);
    uvec2 top = w_between(w_between30(c4, c5, u.t), w_between30(c6, c7, u.t), v.t);
    return WNoise3(WSplit(w_right(w_between(low, top, w.t), 16),
        u.step * bu + (v.step * (bv + u.step * cuv) + w.step * (bw + (u.step * cuw + v.step * (cvw + u.step * k))))),
        su * fa - sv * fb, sw * up, su * fb + sv * fa);
}

#ifdef WORLD_PICTURE
// Doubt: w_ground says how far the ground is if it goes on as steep as it is at one place. How far can it leave that slope within
// a reach around the place? From what every layer does right there: how large its noise is, how steep, how much of it there is. A page
// is free only if that is not enough to bring the ground into it. Two reaches at once. No part of the exact answer.
vec2 w_away = vec2(0.0);                       // cells of level 0; 0: nobody wants to know
vec2 w_doubt;                                  // the answer of w_ground: cells of the frame's level
vec2 w_column_doubt, w_column_away;            // the same from the layers of a column, in cells of level 0; the reach as `warp` leaves it
vec2 w_share_moves, w_share_bends;             // how much the share of a layer can change within the reach, and how far it can leave its slope

float w_length(float x, float y, float z) { return sqrt(x * x + y * y + z * z); }
// A noise within the reach. along: how much it changes with its slope; bends: how far it can leave that slope.
void w_swing(float per, float slope, vec2 away, out vec2 along, out vec2 bends) {      // per: lattice cells in one cell of level 0
    vec2 s = away * per;
    along = slope * away;
    bends = min(4.0 * s * s, 2.0 + along);
}
vec2 w_soft_f(vec2 t) { t = clamp(t, 0.0, 1.0); return t * t * (3.0 - 2.0 * t); }
void w_share_swing(uint l, WNoise n) {
    float sharp = w_f(l + L_PATCH_SHARP);
    vec2 along, bends;
    w_swing(w_length(w_f(l + L_OTHER + N_FA), w_f(l + L_OTHER + N_FB), 0.0), w_length(n.x, n.z, 0.0), w_column_away, along, bends);
    vec2 t = vec2((w_value(n.v) - float(w_i(l + L_PATCH_FROM)) * 0.000000000931322574615478515625) * sharp), c = min(along + bends, 2.0) * sharp, s = w_soft_f(t);
    w_share_moves = max(w_soft_f(t + c) - s, s - w_soft_f(t - c));
    w_share_bends = min(w_share_moves + 1.5 * sharp * along, 3.0 * c * c + 1.5 * sharp * bends);
    w_share_bends = mix(w_share_bends, vec2(0.0), greaterThan(vec2(1.0e-6), w_share_moves));
}
void w_share_by(float is, float share, vec2 by) {              // `where`: it is `is` here and can change by `by`
    w_share_bends = w_share_bends * is + (share + w_share_moves) * by;
    w_share_moves = w_share_moves * is + (share + w_share_moves) * by;
}
#endif
struct WShare { WSplit v; float x, z; };       // how much of a layer is there: `patch` and `where`
WShare w_patch(uint l, WNoise n) {               // n: the noise L_OTHER of the layer
#ifdef WORLD_PICTURE
    if (w_away.x > 0.0) w_share_swing(l, n);
#endif
    WSplit t;
    bool inside = w_held(w_right(w_by(w_minus(n.v.q, w_left(w_long(w_i(l + L_PATCH_FROM)), 16)), w_i(l + L_PATCH_BY)), 8), n.v.d * w_f(l + L_PATCH_SHARP), t);
    float steep;
    WSplit s = w_soft(t, steep);
    float by = inside ? steep * w_f(l + L_PATCH_SHARP) : 0.0;
    return WShare(s, by * n.x, by * n.z);
}
float w_look(int table, float slope, float high) {
    float s = w_clamp01(slope * exact_rcp(1.0 + slope)) * 16.0;
    float h = w_clamp01((high - w_f(W_TABLE_FROM)) * w_f(W_TABLE_BY) * 0.0625) * 16.0;
    int i = s >= 15.0 ? 15 : w_floor(s);
    int k = h >= 15.0 ? 15 : w_floor(h);
    float a = s - float(i);
    float b = h - float(k);
    uint at = w_mem[W_AT_TABLES] + uint(table + i * 17 + k);
    float v0 = w_f(at) + b * (w_f(at + 1u) - w_f(at));
    float v1 = w_f(at + 17u) + b * (w_f(at + 18u) - w_f(at + 17u));
    return v0 + a * (v1 - v0);
}
#ifdef WORLD_PICTURE
vec2 w_look_away(int table, float slope, float high, vec2 turns, float is) {           // turns: how much the slope can change
    return vec2(max(abs(w_look(table, slope + turns.x, high) - is), abs(w_look(table, max(slope - turns.x, 0.0), high) - is)),
        max(abs(w_look(table, slope + turns.y, high) - is), abs(w_look(table, max(slope - turns.y, 0.0), high) - is)));
}
#endif
struct WEven { uvec2 q; float x, z, xz; };     // the value of `where` at the corner of the frame; change per cell of the frame's level
W_STORE WEven w_evens[24];

struct WColumn {                               // the ground along one upright line of a frame
    uvec2 whole; float low;                    // how far the corner of the frame lies above the ground here: 1/2^20 cell, minus cells of the frame's level
    float x, z;                                // how the ground rises along x and z
    float slope, high;                         // 1: 45 degrees; height of the ground in cells of level 0
    float rag;                                 // -1 to 1
};

// Only where a wide fillet asks for the distance to ground that is far away: what every layer adds along one upright line, so
// that small ones can fade out with the distance. From far a landscape is smooth.
W_STORE bool w_from_far;
float w_part_rise[24], w_part_x[24], w_part_z[24];             // cells of the frame's level; slopes
float w_fade(float d, float size) {            // how much shapes of this size still matter at the distance d; both in cells of the frame's level
    return w_clamp01(2.0 - (d - 4.0) * exact_rcp(size > 8.0 ? size * 0.5 : 4.0));
}

WColumn w_walk(WorldFrame f, float x, float z, uint upto, bool even, bool keep) {
    float cell = w_power(f.level), per = w_power(-f.level);
    Spot at = f.at;                            // where the lattices are asked: `warp` moves it
    float px = x, pz = z;
    float j0 = 1.0, j1 = 0.0, j2 = 0.0, j3 = 1.0;              // how that place moves when x and z move
    uvec2 high = uvec2(0u);                    // height of the ground: 1/2^20 cell,
    float low = 0.0;                           // and cells of the frame's level
    float sx = 0.0, sz = 0.0;
#ifdef WORLD_PICTURE
    bool ask = even && w_away.x > 0.0;
    vec2 doubt = vec2(0.0), warped = vec2(0.0), along = vec2(0.0), bends = vec2(0.0);
    w_column_away = w_away;
#endif
    // After the layers the noise that frays the borders of materials. Also where cells are larger than its waves: then every cell gets one of its values,
    // and from afar the share of each material is right. From cells of 128 km on it is left out: the place in the noise would not fit into 32 bits,
    // and every device makes something else of such a number.
    float frays = 0.0;
    for (uint i = 0u; i < upto + (even && f.level <= 20 ? 1u : 0u); i++) {
        bool rag = i == upto;
        uint l = w_mem[W_AT_LAYERS] + (rag ? 0u : i) * L_WORDS;
        if (keep && !rag) { w_part_rise[i] = 0.0; w_part_x[i] = 0.0; w_part_z[i] = 0.0; }
        if (!rag && f.detail > w_i(l + L_COARSEST)) continue;
#ifdef WORLD_PICTURE
        w_share_moves = vec2(0.0);
        w_share_bends = vec2(0.0);
#endif
        float bx0 = sx, bz0 = sz;
        int kind = rag ? W_SMOOTH : w_i(l + L_KIND), height = w_i(l + L_HEIGHT);
        float full = w_f(l + L_RISE);
        WShare s = WShare(WSplit(W_ONE, 0.0), 0.0, 0.0);
        // Up to two noises: where the layer is (`warp` moves with it, too), and its shape. In one loop, so that `w_noise` is in the shader once.
        bool patch_ = !rag && w_mem[l + L_PATCH_BY] != 0u;
        float share = 1.0;
        WNoise n, m;
        for (int which = patch_ || kind == W_WARP ? 0 : 1; which < 2; which++) {
            if (which == 1 && !rag) {
                if (w_i(l + L_TABLE) >= 0) {
                    WSplit t = WSplit(uvec2(0u), 0.0);
                    if (even && f.level + 3 <= w_i(l + L_GRID)) t = WSplit(w_evens[i].q, x * w_evens[i].x + (z * w_evens[i].z + x * z * w_evens[i].xz));
                    else t.d = w_look(w_i(l + L_TABLE), w_root(sx * sx + sz * sz), w_wide(high) * 0.00000095367431640625 + low * cell);
                    float v = w_value(t);
#ifdef WORLD_PICTURE
                    if (ask) w_share_by(v, w_value(s.v), even && f.level + 3 <= w_i(l + L_GRID) ? 1.25 * (abs(w_evens[i].x) + abs(w_evens[i].z)) * w_away * per
                        : w_look_away(w_i(l + L_TABLE), w_root(sx * sx + sz * sz), w_wide(high) * 0.00000095367431640625 + low * cell, 2.0 * doubt / w_away, v));
#endif
                    s = WShare(w_times_split(s.v, t), s.x * v, s.z * v);
                }
                share = w_value(s.v);
#ifdef WORLD_PICTURE
                if (ask && share <= 0.0) doubt += w_share_moves * abs(full);
#endif
                if (share <= 0.0) break;
            }
            n = w_noise(rag ? W_RAG : l + (which == 0 ? L_OTHER : L_MAIN), rag ? f.at : at, rag ? x : px, rag ? z : pz, f.level);
            if (which == 0) { m = n; if (patch_) s = w_patch(l, m); }
        }
        if (rag) { frays = w_value(n.v); break; }
        if (share <= 0.0) continue;
#ifdef WORLD_PICTURE
        if (ask) w_swing(1.0 / w_f(l + L_ACROSS), w_length(n.x, n.z, 0.0), w_column_away, along, bends);
#endif
        if (kind == W_WARP) {
            WSplit nv = w_times_split(n.v, s.v), mv = w_times_split(m.v, s.v);
            uvec2 nh = w_times_height(nv.q, height), mh = w_times_height(mv.q, height);
            at = w_moved(at, uvec2[3](w_right(nh, 5), uvec2(0u), w_right(mh, 5)));
            px = px + (float(nh.x & 31u) * 0.00000095367431640625 + nv.d * full) * per;
            pz = pz + (float(mh.x & 31u) * 0.00000095367431640625 + mv.d * full) * per;
            float rise = full * share;
            float ax = 1.0 + n.x * rise;
            float az = n.z * rise;
            float bx = m.x * rise;
            float bz = 1.0 + m.z * rise;
            float k0 = ax * j0 + az * j2;
            float k1 = ax * j1 + az * j3;
            float k2 = bx * j0 + bz * j2;
            float k3 = bx * j1 + bz * j3;
            j0 = k0; j1 = k1; j2 = k2; j3 = k3;
#ifdef WORLD_PICTURE
            if (ask) {                         // what comes after it sees a reach that is squeezed or stretched
                float all = j0 * j0 + j1 * j1 + j2 * j2 + j3 * j3, area = j0 * j3 - j1 * j2;
                warped += abs(rise) * bends;
                w_column_away = w_away * sqrt(0.5 * (all + sqrt(max(all * all - 4.0 * area * area, 0.0)))) * (1.0 + 2.0 * warped / w_away);
            }
#endif
            continue;
        }
        WSplit v = n.v;
        float turn = 1.0;                      // how the value of the layer changes with the noise
        if (kind == W_TERRACE) {
            // The height so far is cut into steps; the noise moves their edges up and down by up to half a step.
            float sharp = w_f(l + L_SHARP);
            int shift = w_i(l + L_SHIFT);
            uvec2 swing = w_plus(high, w_right(w_times_height(n.v.q, height), 1));
            float way = (low + n.v.d * full * per * 0.5) * cell * w_f(l + L_DOWN);     // in steps
            uint coarse = (w_right(swing, 12).x ^ 0x80000000u) % uint(height);
            uvec2 big, little;
            umulExtended(coarse, w_mem[l + L_PART], big.y, big.x);
            umulExtended(swing.x & 4095u, w_mem[l + L_PART], little.y, little.x);
            uvec2 t = w_plus(shift >= 14 ? w_right(big, shift - 14) : w_left(big, 14 - shift), w_right(w_left(little, 2), shift));
            int j = w_floor(w_wide(t) * W_PER46 + way);
            if (j == 0) {
                WSplit e;
                bool inside = w_held(w_right(w_by(w_minus(t, w_left(w_long(w_i(l + L_FROM)), 16)), w_i(l + L_BY)), 8), way * sharp, e);
                float steep;
                WSplit q = w_soft(e, steep);
                v = WSplit(w_minus(q.q, t), q.d - way);
                turn = (inside ? steep * sharp : 0.0) - 1.0;
            } else if (j > 0) {                // the edge of a step lies between the reference and here
                float r = w_wide(w_minus(t, w_by(W_ONE, j))) * W_PER46 + way;
                float e = w_clamp01((r - 1.0) * sharp + 1.0);
                v = WSplit(uvec2(0u), e * e * (3.0 - 2.0 * e) - r);
                turn = 6.0 * e * (1.0 - e) * sharp - 1.0;
            } else {
                float r = w_wide(w_minus(w_by(W_ONE, j + 1), t)) * W_PER46 - way;      // from here to the end of this step
                float e = w_clamp01(r * sharp);
                v = WSplit(uvec2(0u), r - e * e * (3.0 - 2.0 * e));
                turn = 6.0 * e * (1.0 - e) * sharp - 1.0;
            }
#ifdef WORLD_PICTURE
            if (ask) {
                vec2 moves = (w_root(sx * sx + sz * sz) * w_away + doubt + 0.5 * abs(full) * min(along + bends, 2.0)) * w_f(l + L_DOWN);          // in steps
                float in_step = w_wide(w_minus(t, w_by(W_ONE, j))) * W_PER46 + way;
                bvec2 flat_ = lessThan(moves, vec2(min(in_step, 1.0 - w_f(l + L_WIDTH) - in_step)));          // no edge of a step is within reach
                doubt = mix(doubt + min(vec2(1.0), moves * 1.5 / w_f(l + L_WIDTH)) * abs(full) * share, doubt * max(1.0 - share, 0.0), flat_) + w_share_moves * abs(full);
            }
#endif
            sx = sx + sx * turn * share;
            sz = sz + sz * turn * share;
            turn = turn * 0.5;
        } else if (kind != W_SMOOTH) {
            float sign = 1.0;
            if (int(v.q.y) < 0) { v = WSplit(w_minus(uvec2(0u), v.q), -v.d); sign = -1.0; }
            float m = w_wide(v.q) * W_PER46;
            if (m + v.d < 0.0) { v.d = -v.d - 2.0 * m; sign = -sign; }                 // the line where the noise is 0 lies between the reference and here
            if (kind == W_RIDGE) {             // (1 - |n|)^2
                uvec2 rest = w_minus(W_ONE, v.q);
                float top = w_wide(rest) * W_PER46;
                turn = -2.0 * (top - v.d) * sign;
                v = WSplit(w_mul46(rest, rest), v.d * (v.d - 2.0 * top));
            } else if (kind == W_VALLEY) {     // the soft step of |n| / width, minus 1
                WSplit t;
                bool inside = w_held(w_right(w_by(v.q, w_i(l + L_BY)), 8), v.d * w_f(l + L_SHARP), t);
                float steep;
                WSplit q = w_soft(t, steep);
                v = WSplit(w_minus(q.q, W_ONE), q.d);
                turn = inside ? steep * w_f(l + L_SHARP) * sign : 0.0;
            } else turn = sign;
        }
        float had = w_value(v);
        float gx = (turn * n.x * share + had * s.x) * full;
        float gz = (turn * n.z * share + had * s.z) * full;
#ifdef WORLD_PICTURE
        if (ask && kind != W_TERRACE) {
            float m = abs(w_value(n.v));
            vec2 c = min(along + bends, 2.0), over = max(c - m, 0.0);              // over: so far beyond the crease of a ridge
            along *= abs(turn);
            if (kind == W_RIDGE) bends = min(2.0 * (1.0 - m) * bends + c * c + 4.0 * over, 1.0 + along);
            else if (kind == W_BILLOW) bends = min(bends + 2.0 * over, 1.0 + along);
            else if (kind == W_VALLEY) {
                float w = w_f(l + L_WIDTH);
                bends = mix(min(1.5 * bends / w + 3.0 * c * c / (w * w), 1.0 + along), vec2(0.0), lessThan(c, vec2(m - w)));
            }
            doubt += abs(full) * (share * bends + abs(had) * w_share_bends + w_share_moves * (along + bends));
        }
#endif
        v = w_times_split(v, s.v);
        high = w_plus(high, w_times_height(v.q, height));
        low = low + v.d * full * per;
        sx = sx + (gx * j0 + gz * j2);
        sz = sz + (gx * j1 + gz * j3);
        if (keep) { w_part_rise[i] = w_value(v) * full * per; w_part_x[i] = sx - bx0; w_part_z[i] = sz - bz0; }
    }
#ifdef WORLD_PICTURE
    if (ask) w_column_doubt = doubt + warped * 1.5 * w_root(sx * sx + sz * sz);
#endif
    uvec2 y = f.at.hi.y >= 1024 ? uvec2(0u, 1024u) : f.at.hi.y < -1024 ? uvec2(0u, 4294966272u) : uvec2(f.at.lo.y, uint(f.at.hi.y));
    return WColumn(w_minus(w_plus(w_left(y, 20), w_long(f.at.sub.y << 5)), high), low, sx, sz, w_root(sx * sx + sz * sz),
        w_wide(high) * 0.00000095367431640625 + low * cell, frays);
}

uint w_part_of(uint lo, int sub, uint corner_lo, int corner_sub, int grid) {   // how far into a cell of 2^grid, in 1/2^32
    uvec2 far = uvec2(lo - corner_lo, 0u);     // less than 2^32 cells
    uvec2 parts = w_plus(w_left(far, 15), w_long(sub - corner_sub));
    return (grid <= 17 ? w_left(parts, 17 - grid) : w_right(parts, grid - 17)).x;
}
W_STORE uvec2 w_corners[24 * 4];               // `where` of every layer at the 4 corners of its wide cell
// The ground along an upright line of a frame. For a new frame first what `w_walk` and `w_ground` need of it: how much of every layer with `where`
// there is, straight from corner to corner of a wide cell. The invocations of a group share the corners. All of it stands in one loop, because
// a chip copies `w_walk` to every place that calls it, and a phone then needs many seconds longer to translate the shader.
WColumn w_column(WorldFrame f, float x, float z, bool new_frame) {
    uint layers = w_mem[W_LAYERS], me = W_ME;
    WColumn c;
    for (uint round_ = new_frame ? (layers * 4u + W_TEAM - 1u) / W_TEAM : 0u; ; round_--) {
        bool here = round_ == 0u;
        uint n = here ? 0u : (round_ - 1u) * W_TEAM + me, i = n >> 2, l = w_mem[W_AT_LAYERS] + i * L_WORDS;
        WorldFrame at = f;
        bool corner = !here && i < layers && w_i(l + L_TABLE) >= 0 && f.detail <= w_i(l + L_COARSEST) && f.level + 3 <= w_i(l + L_GRID);
        if (corner) {
            int grid = w_i(l + L_GRID);
            uvec2 by = w_left(uvec2(1u, 0u), 15 + grid);
            at = WorldFrame(w_moved(w_frame_of(f.at, grid - 3, f.detail).at, uvec2[3]((n & 1u) != 0u ? by : uvec2(0u), uvec2(0u), (n & 2u) != 0u ? by : uvec2(0u))), f.level, f.detail);
        }
        if (here || corner) c = w_walk(at, here ? x : 0.0, here ? z : 0.0, here ? w_mem[W_COLUMNS] : min(i, w_mem[W_COLUMNS]), here, here && w_from_far);
        if (here) break;
        if (corner) w_corners[n] = w_left(w_long(int(w_look(w_i(l + L_TABLE), c.slope, c.high) * 16777216.0)), 22);
        if (round_ > 1u) continue;
        W_MEET
        for (uint j = me; j < layers; j += W_TEAM) {
            uint k = w_mem[W_AT_LAYERS] + j * L_WORDS;
            int grid = w_i(k + L_GRID);
            if (w_i(k + L_TABLE) < 0 || f.detail > w_i(k + L_COARSEST) || f.level + 3 > grid) continue;
            Spot wide_one = w_frame_of(f.at, grid - 3, f.detail).at;                   // a cell of 2^grid, as a frame
            uvec2 v0 = w_corners[j * 4u], v1 = w_corners[j * 4u + 1u], v2 = w_corners[j * 4u + 2u], v3 = w_corners[j * 4u + 3u];
            uint u = w_part_of(f.at.lo.x, f.at.sub.x, wide_one.lo.x, wide_one.sub.x, grid);
            uint w = w_part_of(f.at.lo.z, f.at.sub.z, wide_one.lo.z, wide_one.sub.z, grid);
            float bend = w_wide(w_plus(w_minus(w_minus(v0, v1), v2), v3)) * W_PER46;
            float by = w_power(f.level - grid);
            w_evens[j] = WEven(w_between(w_between(v0, v1, u), w_between(v2, v3, u), w),
                (w_wide(w_minus(v1, v0)) * W_PER46 + w_decimal(w) * W_LEAST * bend) * by, (w_wide(w_minus(v2, v0)) * W_PER46 + w_decimal(u) * W_LEAST * bend) * by, bend * by * by);
        }
        W_MEET
    }
    return c;
}

float w_byte(uint h, int n) { return float((h >> (n * 8)) & 255u) * 0.00392156862745098; }             // 0 to 1
int w_fraction(WMark m, float way, out float t) {              // for shapes that do not need every digit: whole lattice cells from the mark, and the rest
    float u = float(m.part >> 8) * W_TINY;
    float r = way + float(m.part & 255u) * W_LEAST;
    int i = w_floor(u + r);
    t = (u - float(i)) + r;
    return i;
}

#ifdef WORLD_PICTURE
uint w_skin;                                   // of the last place: what lies on the ground above it, however thin that is
float w_missed = 0.0;                          // the largest stone that was left out because it is too small for the detail, in its cells
#endif
uint w_cover(WColumn c, float d, float high) {
    float deep = d < 0.0 ? -d : 0.0;
    for (uint i = 0u; i < w_mem[W_COVERS]; i++) {
        uint v = w_mem[W_AT_COVERS] + i * C_WORDS;
        float wave = c.rag * w_f(v + C_RAGGED);
        if (deep > w_f(v + C_DEPTH) * (1.0 + 0.6 * c.rag)) continue;
        if (high < w_f(v + C_ABOVE) + wave || high >= w_f(v + C_BELOW) + wave) continue;
        if (c.slope > w_f(v + C_FLATTER) * (1.0 + 0.3 * c.rag) || c.slope < w_f(v + C_STEEPER) * (1.0 + 0.3 * c.rag)) continue;
        float bands = w_f(v + C_BANDS);
        if (bands > 0.0) {
            float t = (high + wave) * bands + w_f(v + C_PHASE);
            if (t - float(w_floor(t)) >= w_f(v + C_SHARE)) continue;
        }
        return w_mem[v + C_RECIPE];
    }
    return 0u;
}

// Distance to the ground at a place of the frame, in cells of its level, and what is there.
float w_ground(WorldFrame f, WColumn c, vec3 p, out uint recipe) {
    float cell = w_power(f.level), per = w_power(-f.level), scale = w_power(-20 - f.level);
    uvec2 whole = c.whole;
    float low = c.low;
    float above = (w_wide(whole) * scale - low) + p.y;         // straight up from the ground
    float up = c.high + above * cell;          // height of the place in cells of level 0
    float lean = exact_rsq(1.0 + (c.x * c.x + c.z * c.z));     // 1 / steepness
    float gx = c.x, gy = 0.0, gz = c.z;
    float d = above * lean;
    if (w_from_far && abs(d) > 4.0) {
        float away = abs(d);
        for (uint i = 0u; i < w_mem[W_COLUMNS]; i++) {
            float gone = 1.0 - w_fade(away, w_f(w_mem[W_AT_LAYERS] + i * L_WORDS + L_ACROSS) * per);
            if (gone <= 0.0) continue;
            low = low - w_part_rise[i] * gone;
            gx = gx - w_part_x[i] * gone;
            gz = gz - w_part_z[i] * gone;
        }
        above = (w_wide(whole) * scale - low) + p.y;
        lean = exact_rsq(1.0 + (gx * gx + gz * gz));
        d = above * lean;
    }
    float solid = d;                           // before stones and caves: how deep a place lies in the ground
    bool stone = false;
    recipe = 0u;
#ifdef WORLD_PICTURE
    bool cut = false;                          // the nearest surface is that of a cave
    vec2 doubt = w_column_doubt, behind = vec2(0.0), along, bends;             // cells of level 0; behind: stones and caves that were not looked at
    w_column_away = w_away;                    // `warp` does not move what follows
#endif
    for (uint i = w_mem[W_COLUMNS]; i < w_mem[W_LAYERS]; i++) {
        uint l = w_mem[W_AT_LAYERS] + i * L_WORDS;
        if (f.detail > w_i(l + L_COARSEST)) continue;
        int kind = w_i(l + L_KIND);
        float full = w_f(l + L_RISE);
        float high = full * per;
        bool cave = kind == W_CAVE;
        float left = 1.0;
#ifdef WORLD_PICTURE
        w_share_moves = vec2(0.0);
        w_share_bends = vec2(0.0);
#endif
        if (cave) {
            bool off = up > w_f(l + L_BELOW) || up < w_f(l + L_ABOVE);
#ifdef WORLD_PICTURE
            if (w_away.x > 0.0 && off && d < 4.0 && up < w_f(l + L_BELOW) + w_away.y && up > w_f(l + L_ABOVE) - w_away.y) behind = vec2(1.0e9);
#endif
            if (d >= 4.0 || off) continue;
        } else {
            if (w_from_far) left = w_fade(abs(d), w_f(l + L_ACROSS) * per);
            if (left <= 0.0 || (!w_from_far && abs(d) - abs(high) >= 24.0)) continue;
        }
        WShare s = WShare(WSplit(W_ONE, 0.0), 0.0, 0.0);
        if (w_mem[l + L_PATCH_BY] != 0u) s = w_patch(l, w_noise(l + L_OTHER, f.at, p.x, p.z, f.level));
        float share = 1.0;
        if (!cave) {
            if (w_i(l + L_TABLE) >= 0) {
                WSplit t = WSplit(uvec2(0u), 0.0);
                if (f.level + 3 <= w_i(l + L_GRID)) t = WSplit(w_evens[i].q, p.x * w_evens[i].x + (p.z * w_evens[i].z + p.x * p.z * w_evens[i].xz));
                else t.d = w_look(w_i(l + L_TABLE), c.slope, c.high);
                float v = w_value(t);
#ifdef WORLD_PICTURE
                if (w_away.x > 0.0) w_share_by(v, w_value(s.v), f.level + 3 <= w_i(l + L_GRID) ? 1.25 * (abs(w_evens[i].x) + abs(w_evens[i].z)) * w_away * per
                    : w_look_away(w_i(l + L_TABLE), c.slope, c.high, 2.0 * w_column_doubt / w_away, v));
#endif
                s = WShare(w_times_split(s.v, t), s.x * v, s.z * v);
            }
            if (left < 1.0) s = WShare(WSplit(uvec2(0u), w_value(s.v) * left), s.x * left, s.z * left);
            share = w_value(s.v);
#ifdef WORLD_PICTURE
            if (w_away.x > 0.0) {
                if (kind == W_ROUGH) { if (share <= 0.0) doubt += w_share_moves * abs(full); }
                else for (int k = 0; k < 2; k++) if (share + w_share_moves[k] > 0.0 && w_f(l + L_ACROSS) < 2.2 * w_away[k]) behind[k] = max(behind[k], abs(full));             // stones next to a place are known, those behind them are not
            }
#endif
            if (share <= 0.0) continue;
        }
        WNoise3 a, b;                          // of a cave two noises, of `rough` one
        if (cave || kind == W_ROUGH) for (int k = cave ? 0 : 1; k < 2; k++) {
            a = b;
            b = w_noise3(l + (k == 0 || !cave ? L_MAIN : L_OTHER), f.at, p, f.level);
        }
        if (cave) {
            float radius = full * (1.0 + 0.4 * c.rag);
            if (w_mem[l + L_PATCH_BY] != 0u) radius = radius * w_value(s.v);
#ifdef WORLD_PICTURE
            if (w_away.x > 0.0) {              // a cave runs where both noises are 0: can that be within reach?
                vec2 far = w_away + full * 1.4, sa = far * w_length(w_f(l + L_MAIN + N_FA), w_f(l + L_MAIN + N_FB), 0.0), sb = far * w_length(w_f(l + L_OTHER + N_FA), w_f(l + L_OTHER + N_FB), 0.0);
                bvec2 can = lessThan(vec2(abs(w_value(a.v))), w_length(a.x, a.y, a.z) * far + 4.0 * sa * sa), too = lessThan(vec2(abs(w_value(b.v))), w_length(b.x, b.y, b.z) * far + 4.0 * sb * sb);
                for (int k = 0; k < 2; k++) if (can[k] && too[k] && radius + w_share_moves[k] * full * 1.4 > 0.0) behind[k] = 1.0e9;
            }
#endif
            float fa = w_f(l + L_MAIN + N_FA), fb = w_f(l + L_MAIN + N_FB);
            float least = 0.04 * (fa * fa + fb * fb);
            float da = w_value(a.v) * exact_rsq(a.x * a.x + a.y * a.y + a.z * a.z + least);
            float db = w_value(b.v) * exact_rsq(b.x * b.x + b.y * b.y + b.z * b.z + least);
            float hole = (w_root(da * da + db * db) - radius) * per * 0.7;
#ifdef WORLD_PICTURE
            cut = cut || -hole > d;
#endif
            if (-hole > d) d = d - (hole + d) * (w_from_far && hole > 4.0 ? w_fade(hole, w_f(l + L_ACROSS) * per) : 1.0);
            continue;
        }
        if (kind == W_ROUGH) {                 // moves the ground up and down, at every place differently: so it can hang over
            WNoise3 n = b;
            float had = w_value(n.v);
#ifdef WORLD_PICTURE
            if (w_away.x > 0.0) {
                w_swing(1.0 / w_f(l + L_ACROSS), w_length(n.x, n.y, n.z), w_away, along, bends);
                doubt += abs(full) * (share * bends + abs(had) * w_share_bends + w_share_moves * min(along + bends, 2.0));
            }
#endif
            WSplit v = w_times_split(n.v, s.v);
            whole = w_minus(whole, w_times_height(v.q, w_i(l + L_HEIGHT)));
            low = low + v.d * high;
            gx = gx + (n.x * share + had * s.x) * full;
            gy = gy + n.y * share * full;
            gz = gz + (n.z * share + had * s.z) * full;
            above = (w_wide(whole) * scale - low) + p.y;
            float steep = gx * gx + gz * gz + (1.0 - gy) * (1.0 - gy);
            lean = exact_rsq(steep < 0.25 ? 0.25 : steep);
            d = above * lean;
            solid = d;
            continue;
        }
        // Stones: one in every lattice cell, or none, and never beyond its border. Close to a border the one behind it counts too.
        float fa = w_f(l + L_MAIN + N_FA), fb = w_f(l + L_MAIN + N_FB), tu, tv;
        WMark mu = w_mark_u(l + L_MAIN, f.at), mv = w_mark_v(l + L_MAIN, f.at);
        int cu = w_fraction(mu, (p.x * fa + p.z * fb) * cell, tu);
        int cv = w_fraction(mv, (p.z * fa - p.x * fb) * cell, tv);
        float across = w_f(l + L_ACROSS) * per;                // size of the lattice in cells of this level
        float beside = (w_from_far ? 8.0 : W_REACH) * exact_rcp(across);
        int du = tu < 0.5 ? (tu < beside ? -1 : 0) : (1.0 - tu < beside ? 1 : 0);
        int dv = tv < 0.5 ? (tv < beside ? -1 : 0) : (1.0 - tv < beside ? 1 : 0);
        float q = d;
        for (int n = 0; n < 4; n++) {
            if (((n & 1) != 0 && du == 0) || (n > 1 && dv == 0)) continue;
            int su = (n & 1) * du, sv = (n >> 1) * dv;
            uint h = exact_calm(w_mem[l + L_MAIN + N_SEED] + w_line(w_plus(mu.cell, w_long(cu + su)), 0u, 0) + w_line(w_plus(mv.cell, w_long(cv + sv)), 0u, 1));
            float grow = w_clamp01((share * 0.75 - w_byte(h, 0)) * 8.0);               // towards the rim of a patch they get smaller
            if (grow <= 0.0) continue;
            float size = 0.35 + 0.65 * w_byte(h, 1) * w_byte(h, 2);
            float reach = 0.5 * w_f(l + L_WIDTH) * size;       // radius in lattice cells
            h = exact_calm(h + 0x9e3779b9u);
            float r = reach * grow * across;
#ifdef WORLD_PICTURE
            if (r * w_power(f.level - f.detail) < 0.35) { w_missed = max(w_missed, r * w_power(f.level - f.detail)); continue; }
#endif
            float tall = high * size * grow * (0.7 + 0.3 * w_byte(h, 2));
            float q0 = ((tu - float(su)) - (reach + w_byte(h, 0) * (1.0 - 2.0 * reach))) * across;
            float q1 = (above + tall * 0.25) * (r * exact_rcp(tall));
            float q2 = ((tv - float(sv)) - (reach + w_byte(h, 1) * (1.0 - 2.0 * reach))) * across;
            float e = w_root(q0 * q0 + q1 * q1 + q2 * q2) - r;
            for (int k = 0; k < 5; k++) {      // flat faces
                h = exact_calm(h + 0x9e3779b9u);
                float n0 = w_byte(h, 0) - 0.5;
                float n1 = w_byte(h, 1) - 0.35;
                float n2 = w_byte(h, 2) - 0.5;
                float face = (q0 * n0 + q1 * n1 + q2 * n2) * exact_rsq(n0 * n0 + n1 * n1 + n2 * n2 + 0.0001) - r * (0.62 + 0.3 * w_byte(h, 3));
                if (face > e) e = face;
            }
            e = e * lean * (tall < r ? tall * exact_rcp(r) : 1.0);
            if (w_from_far && e > W_REACH) e = e + (d - e) * w_clamp01((e - W_REACH) * 0.25);          // the next stones are not known farther away
            if (e < q) q = e;
        }
        if (q >= d) continue;
        d = q;
        stone = true;
        recipe = w_mem[l + L_RECIPE];
    }
    if (!stone) recipe = w_cover(c, solid * cell, up);
#ifdef WORLD_PICTURE
    // What one sees next to here lies on the ground, not at the height of this place: that can be a large cell above or below it.
    if (abs(d) < 4.0) w_skin = w_cover(c, 0.0, c.high);
#endif
#ifdef WORLD_PICTURE
    if (stone || cut) w_skin = recipe;
    w_doubt = (doubt * lean + behind) * per;
#endif
    return d;
}

#endif
