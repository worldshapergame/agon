// shaders/matter/particle.glsl (WS4): one particle as decimals, its numbers of the law, and how it enters the grid.
#ifndef AGON_MATTER_PARTICLE
#define AGON_MATTER_PARTICLE
#include "layout.glsl"
#include "law.glsl"

// ---- a particle as decimals -------------------------------------------------------------------------------------------
struct Bit {
    ivec3 pos; int mass, kind, wear, extra;
    vec3 v; float heat; Mat G; Sym b; float J;
    int charge;
};
Bit bit_load(int i) {
    int s = (i + base_) * 7;
    ivec4 a = state[s], b = state[s + 1], c = state[s + 2], d = state[s + 3], e = state[s + 4], f = state[s + 5], g = state[s + 6];
    Bit o;
    o.pos = a.xyz; o.J = float(a.w) * P22; o.v = vec3(b.xyz) * P24; o.heat = float(b.w) * P8;
    o.G.a = vec3(c.xyz) * P23; o.G.b = vec3(d.xyz) * P23; o.G.c = vec3(e.xyz) * P23;
    o.b.d = vec3(f.xyz) * P22; o.b.o = vec3(float(c.w), float(d.w), float(e.w)) * P22;
    o.charge = f.w; o.mass = g.x; o.kind = g.y; o.wear = g.z; o.extra = g.w;
    return o;
}
float within(float x, float most) { return x < -most ? -most : x > most ? most : x; }
int whole(float x, float most, float unit) { return near(within(x, most) * unit); }
ivec3 whole(vec3 v, float most, float unit) { return ivec3(whole(v.x, most, unit), whole(v.y, most, unit), whole(v.z, most, unit)); }
void bit_store(int i, Bit o) {
    int s = (i + base_) * 7;
    state[s] = ivec4(o.pos, whole(o.J, 3.9, 4194304.0));
    state[s + 1] = ivec4(whole(o.v, 0.99, 16777216.0), whole(o.heat, 65535.0, 256.0));
    state[s + 2] = ivec4(whole(o.G.a, 1.9, 8388608.0), whole(o.b.o.x, 3.9, 4194304.0));
    state[s + 3] = ivec4(whole(o.G.b, 1.9, 8388608.0), whole(o.b.o.y, 3.9, 4194304.0));
    state[s + 4] = ivec4(whole(o.G.c, 1.9, 8388608.0), whole(o.b.o.z, 3.9, 4194304.0));
    state[s + 5] = ivec4(whole(o.b.d, 3.9, 4194304.0), o.charge);
    state[s + 6] = ivec4(o.mass, o.kind, o.wear, o.extra);
}
float damage_of(int wear) { return float(wear & 0xffff) * P16; }
int wear_of(float damage, int age) { return whole(damage, 0.99999, 65536.0) | age << 16; }
int age_of(int wear) { return wear >> 16 & 0xffff; }
// The fibre lies in three times 10 bits.
vec3 fibre_of(int extra) {
    vec3 f = vec3(float(extra << 22 >> 22), float(extra << 12 >> 22), float(extra << 2 >> 22));
    return exact_rsq(exact_dot(f, f) + 0.0001) * f;
}
int fibre_bits(vec3 f) { ivec3 i = whole(f, 1.0, 511.0) & 1023; return i.x | i.y << 10 | i.z << 20; }

int recipes() { return int(rule[R_HEAD + 3].x); }
int law_at(int level, int recipe) { return R_RECIPES + (level * recipes() + recipe) * LAW; }
Law law_load(int level, int recipe) {
    int i = law_at(level, recipe);
    vec4 a = real(rule[i]), b = real(rule[i + 1]), c = real(rule[i + 2]), d = real(rule[i + 3]), e = real(rule[i + 4]);
    return Law(a.x, a.y, a.z, a.w, b.x, b.y, b.z, b.w, c.x, c.y, c.z, c.w, d.x, d.y, d.z, d.w, e.x, e.y, e.z, e.w);
}

// ---- walls --------------------------------------------------------------------------------------------------------------
// Up to three planes per cell: normal in 1/16384, distance from the middle of the cell in 1/4096 cell.
struct Wall { vec3 n; float at; };
Wall wall_of(uint a, uint b) {
    return Wall(vec3(float(int(a) >> 16), float(int(a << 16) >> 16), float(int(b) >> 16)) * 0.00006103515625, float(int(b << 16) >> 16) * 0.000244140625);
}
struct Around { Wall w[3]; float dist[3]; };            // the walls around a place; far ones have a large distance
bool brick_has_walls(int cell) { return brick[(cell >> 9) * BRICK].w != 0u; }
Around walls_at(int cell, vec3 f) {
    uvec4 a = wall[cell * 2], b = wall[cell * 2 + 1];
    vec3 from = vec3(f.x - 0.5, f.y - 0.5, f.z - 0.5);
    Around o;
    o.w[0] = wall_of(a.x, a.y); o.w[1] = wall_of(a.z, a.w); o.w[2] = wall_of(b.x, b.y);
    for (int i = 0; i < 3; i++) o.dist[i] = exact_dot(o.w[i].n, from) + o.w[i].at;
    return o;
}
// Never come closer to a wall than it is far; friction for what was taken away. What is inside is let out slowly.
vec3 wall_stop(vec3 v, Wall w, float dist, float slip) {
    float vn = exact_dot(v, w.n), free = dist > 0.0 ? -dist : dist < -0.05 ? 0.05 : -dist;
    if (vn >= free) return v;
    float took = free - vn;
    v = v + took * w.n;
    vec3 t = v - free * w.n;
    float t2 = exact_dot(t, t);
    if (slip > 0.0 && t2 > 1.0e-12) { float k = slip * took * exact_rsq(t2); v = v - (k > 1.0 ? 1.0 : k) * t; }
    return v;
}

#ifdef ENTERS
// ---- into the grid -------------------------------------------------------------------------------------------------------
struct Seen { vec3 p, v; Mat D; float mass, room, warm, conduct; };     // p: counted from the first cell of the brick

int floor_of(float x) { int i = int(x); return float(i) > x ? i - 1 : i; }
// Into the list of its cell for one of the steps of this tick. The only atomic operations of a step are here.
void put(int j, Seen s, Corner c, int target) {
    ivec3 cell = ivec3(floor_of(s.p.x), floor_of(s.p.y), floor_of(s.p.z));
    int i = cell_at(c, cell);
    if (i < 0) return;
    uint stamp = stamp_of(tick_, target), old = atomicExchange(list[i].x, stamp | uint(j)), next = INDEX;
    if ((old & ~INDEX) == stamp) next = old & INDEX;
    else {
        int q = int(atomicAdd(work[W_USED + target], 1u));
        if (q < USED) {
            work[W_CELLS + (target % 3) * USED + q] = uint(i);
            atomicMax(work[W_ARGS_CELLS + target * 3], uint(q * 9 + 72) >> 6);
        } else atomicOr(work[W_FAULT], FAULT_USED);
        list[i].y = stamp | uint(q < USED ? q : 0);
    }
    vec3 f = s.p - vec3(cell);
    j = j * 5;
    entry[j] = floatBitsToUint(vec4(f, s.mass));
    entry[j + 1] = floatBitsToUint(vec4(s.v, s.room));
    entry[j + 2] = uvec4(floatBitsToUint(s.D.a), next);
    entry[j + 3] = floatBitsToUint(vec4(s.D.b, s.warm));
    entry[j + 4] = floatBitsToUint(vec4(s.D.c, s.conduct));
}
int extra_entry(int target) {
    int n = int(atomicAdd(work[W_POOL + target], 1u));
    if (n >= POOL - 1) { atomicOr(work[W_FAULT], FAULT_POOL); return -1; }
    return MOST + (target % 3) * POOL + n;
}
// Place, motion and wish, all reflected at a wall. The image also carries what lies between it and the particle.
Seen mirrored(Seen s, Wall w, float dist, float weight) {
    s.p = s.p - (2.0 * dist) * w.n;
    s.v = s.v - (2.0 * exact_dot(s.v, w.n)) * w.n;
    vec3 r = 2.0 * (w.n.x * s.D.a + w.n.y * s.D.b + w.n.z * s.D.c);
    s.D.a = s.D.a - w.n.x * r; s.D.b = s.D.b - w.n.y * r; s.D.c = s.D.c - w.n.z * r;
    s.D.a = s.D.a - (2.0 * exact_dot(s.D.a, w.n)) * w.n;
    s.D.b = s.D.b - (2.0 * exact_dot(s.D.b, w.n)) * w.n;
    s.D.c = s.D.c - (2.0 * exact_dot(s.D.c, w.n)) * w.n;
    s.D = plus(s.D, 8.0 * dist * w.n.y * weight);
    return s;
}
// One thing and its mirror images behind up to three walls; for corners also the images of images.
void put_with_images(int j, Seen s, int cell, int target, float weight) {
    Corner c = corner_of(cell >> 9, cell_local(cell));
    put(j, s, c, target);
    if (!brick_has_walls(cell)) return;
    Around a = walls_at(cell, s.p - vec3(cell_local(cell)));
    for (int m = 1; m < 8; m++) {
        Seen q = s;
        bool there = true;
        for (int k = 0; k < 3; k++) {
            if ((m >> k & 1) == 0) continue;
            if (a.dist[k] >= 1.5) there = false;
            for (int l = 0; l < k; l++) if ((m >> l & 1) != 0) {       // images of images only where walls stand square
                float t = exact_dot(a.w[k].n, a.w[l].n);
                if (t > 0.1 || t < -0.1) there = false;
            }
            if (there) q = mirrored(q, a.w[k], a.dist[k], weight);
        }
        if (!there) continue;
        int e = extra_entry(target);
        if (e >= 0) put(e, q, c, target);
    }
}
// Tells the grid about a particle for the step `target`: on its own grid and, near a coarser level, also on that one.
// Its share grows from 0 to 1 across the band; the pressure is the same on both grids (plan §5).
void announce(int i, Bit o, uvec4 place, Law l, int level, int target) {
    float mass = float(o.mass) * P16, slow = exact_dot(o.v, o.v), damage = damage_of(o.wear), a = real(place.z);
    Level here = level_of(level);
    float room = mass * l.room, weight = here.weight * law_weight(l, o.J), conduct = 0.0;
    bool shared_ = (place.w & IS_SHARED) != 0u;
    Law up = l;
    float shape = l.shape, press = l.press;
    if (shared_) {
        up = law_warm(law_load(level + 1, recipe_of(o.kind)), o.heat);
        shape = l.shape + a * (up.shape * here.stiffer - l.shape);
        press = l.press + a * (up.press * here.stiffer - l.press);
    }
    if (a < 1.0) {
        Law q = l;
        q.shape = shape; q.press = press;
        ivec3 local = cell_local(int(place.x));
        Seen s = Seen(vec3(local) + part(o.pos), o.v, law_ask(o.G, o.b, o.J, damage, q, slow), (1.0 - a) * mass, room, o.heat, conduct);
        put_with_images(i, s, int(place.x), target, weight);
    }
    if (shared_ && target % level_of(level + 1).every == 0) {
        up.shape = shape * here.to_up * here.to_up; up.press = press * here.to_up * here.to_up;
        Mat G = scaled(o.G, here.to_up_grad);
        ivec3 p = o.pos + region_half(region_of(o.kind)) * 268435456, local = cell_local(int(place.y));
        vec3 f = vec3(float(p.x & 2097151), float(p.y & 2097151), float(p.z & 2097151)) * 0.000000476837158203125;
        vec3 v = here.to_up * o.v;
        Seen s = Seen(vec3(local) + f, v, law_ask(G, o.b, o.J, damage, up, exact_dot(v, v)), a * mass * 0.125, room * 0.125, o.heat, conduct);
        int e = extra_entry(target);
        if (e >= 0) put_with_images(e, s, int(place.y), target, level_of(level + 1).weight * law_weight(l, o.J));
    }
}
#endif

#endif
