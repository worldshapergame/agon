// shaders/matter/particle.glsl (WS4): one particle as decimals, its numbers of the law, and how it enters the grid.
#ifndef AGON_MATTER_PARTICLE
#define AGON_MATTER_PARTICLE
#include "rest.glsl"
#include "law.glsl"

// ---- a particle as decimals -------------------------------------------------------------------------------------------
struct Bit {
    ivec3 pos; int mass, kind, wear, extra;
    vec3 v; float heat; Mat G; Sym b; float J;
    int charge;
};
Bit bit_load(int i) {
    int s = value_of(i, 0);
    ivec4 a = state[s], b = state[s + 16], c = state[s + 32], d = state[s + 48], e = state[s + 64], f = state[s + 80], g = state[s + 96];
    Bit o;
    o.pos = a.xyz; o.J = float(a.w) * P22; o.v = vec3(b.xyz) * P24; o.heat = float(b.w) * P8;
    o.G.a = vec3(c.xyz) * P23; o.G.b = vec3(d.xyz) * P23; o.G.c = vec3(e.xyz) * P23;
    o.b.d = vec3(f.xyz) * P22; o.b.o = vec3(float(c.w), float(d.w), float(e.w)) * P22;
    o.charge = f.w; o.mass = g.x; o.kind = g.y; o.wear = g.z; o.extra = g.w;
    return o;
}
// A liquid or a gas has no shape, and how its motion changes from place to place comes anew from the grid in every step. So between the steps of a tick it needs only three of its seven
// values: place and volume, motion and heat, and what it is. Half of what a drop moved through the big memory in a step was the rest.
Bit bit_load_some(int i) {
    int s = value_of(i, 0);
    ivec4 a = state[s], b = state[s + 16], g = state[s + 96];
    Bit o;
    o.pos = a.xyz; o.J = float(a.w) * P22; o.v = vec3(b.xyz) * P24; o.heat = float(b.w) * P8;
    o.G.a = vec3(0.0); o.G.b = vec3(0.0); o.G.c = vec3(0.0); o.b.d = vec3(1.0); o.b.o = vec3(0.0);
    o.charge = 0; o.mass = g.x; o.kind = g.y; o.wear = g.z; o.extra = g.w;
    return o;
}
void bit_load_rest(int i, inout Bit o) {
    int s = value_of(i, 0);
    ivec4 c = state[s + 32], d = state[s + 48], e = state[s + 64], f = state[s + 80];
    o.G.a = vec3(c.xyz) * P23; o.G.b = vec3(d.xyz) * P23; o.G.c = vec3(e.xyz) * P23;
    o.b.d = vec3(f.xyz) * P22; o.b.o = vec3(float(c.w), float(d.w), float(e.w)) * P22;
    o.charge = f.w;
}
float within(float x, float most) { return x < -most ? -most : x > most ? most : x; }
int whole(float x, float most, float unit) { return near(within(x, most) * unit); }
ivec3 whole(vec3 v, float most, float unit) { return ivec3(whole(v.x, most, unit), whole(v.y, most, unit), whole(v.z, most, unit)); }
void bit_store_some(int i, Bit o, int wear) {            // wear: as it was
    int s = value_of(i, 0);
    state[s] = ivec4(o.pos, whole(o.J, 3.9, 4194304.0));
    state[s + 16] = ivec4(whole(o.v, 0.99, 16777216.0), whole(o.heat, 65535.0, 256.0));
    if (o.wear != wear) state[s + 96].z = o.wear;
}
void bit_store(int i, Bit o) {
    int s = value_of(i, 0);
    state[s] = ivec4(o.pos, whole(o.J, 3.9, 4194304.0));
    state[s + 16] = ivec4(whole(o.v, 0.99, 16777216.0), whole(o.heat, 65535.0, 256.0));
    state[s + 32] = ivec4(whole(o.G.a, 1.9, 8388608.0), whole(o.b.o.x, 3.9, 4194304.0));
    state[s + 48] = ivec4(whole(o.G.b, 1.9, 8388608.0), whole(o.b.o.y, 3.9, 4194304.0));
    state[s + 64] = ivec4(whole(o.G.c, 1.9, 8388608.0), whole(o.b.o.z, 3.9, 4194304.0));
    state[s + 80] = ivec4(whole(o.b.d, 3.9, 4194304.0), o.charge);
    state[s + 96] = ivec4(o.mass, o.kind, o.wear, o.extra);
}
float damage_of(int wear) { return float(wear & 0xffff) * P16; }
int wear_of(float damage, int before) { return whole(damage, 0.99999, 65536.0) | (before & 0xffff0000); }
bool held(int wear) { return wear < 0; }                // the highest bit: held in place by something else; it carries but never moves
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
    return Law(a.x, a.y, a.z, a.w, b.x, b.y, b.z, b.w, c.x, c.y, c.z, c.w, d.x, d.y, d.z, d.w, e.x, e.y, e.z, e.w, 0.0);
}

#if defined(BRUSHES) || (defined(HEAT) && HEAT == 1)
// ---- what heat does to it (once per tick) ------------------------------------------------------------------------------------
struct Warmth {
    float spread, capacity;   // share of a difference in temperature that is gone after a tick; heat it holds, relative to water
    float ignite, gain;       // K, 0: does not burn; K per tick while it burns with all the air it wants
    float burn, keep;         // chance per tick to be burned out then; share of its mass that stays
    int into, gas;            // recipe of what stays and of the gas it gives off; -1: none
    float cool, melt, boil, calm;   // loss to the air per tick at 1000 K (radiation) | K that melting and boiling take | loss by moving air
};
Warmth warmth_load(int level, int recipe) {
    int i = law_at(level, recipe) + 5;
    vec4 a = real(rule[i]), b = real(rule[i + 1]), c = real(rule[i + 2]);
    return Warmth(a.x, a.y, a.z, a.w, b.x, b.y, int(rule[i + 1].z) - 1, int(rule[i + 1].w) - 1, c.x, c.y, c.z, c.w);
}
// Its temperature after it got the heat of d kelvin. Melting and freezing take and give heat without a change of temperature.
float warmed(Law l, Warmth w, float t, float d) {
    if (w.melt <= 0.0) return t + d;
    float width = exact_rcp(l.melt_range), from = (t - l.melt) * l.melt_range;
    from = from < 0.0 ? 0.0 : from > 1.0 ? 1.0 : from;
    float whole_ = t + from * w.melt + d, low = l.melt, high = l.melt + width + w.melt;         // heat content in K
    return whole_ <= low ? whole_ : whole_ >= high ? whole_ - w.melt : low + (whole_ - low) * width * exact_rcp(width + w.melt);
}
// Temperature is kept in steps of 1/256 K. While something melts, a kelvin's worth of heat moves it by a hundredth of that, and small heat would be rounded away: snow on a
// warm stone would stay at 0 degrees for ever. So there it goes to the next step by chance, as often as is right on average. chance: 0 to 1, from place and time.
float fairly(Law l, Warmth w, float t, float chance) {
    float from = (t - l.melt) * l.melt_range;
    return w.melt > 0.0 && from > 0.0 && from < 1.0 ? t + (chance - 0.5) * 0.0038 : t;
}
// A gas particle stands for all the gas that streams through its place while it is there. It gives as much heat as they.
const float CARRIES = 200.0, MOST_CONDUCT = 0.012;
float holds_heat(Warmth w, float mass, bool gas) { return mass * w.capacity * (gas ? CARRIES : 1.0); }
float conducts(Warmth w, float holds) { float k = w.spread * holds; return k > MOST_CONDUCT ? MOST_CONDUCT : k; }
#endif

// ---- walls --------------------------------------------------------------------------------------------------------------
// Up to three planes per cell: normal in 1/16384, distance from the middle of the cell in 1/4096 cell.
struct Wall { vec3 n; float at; };
Wall wall_of(uint a, uint b) {
    return Wall(vec3(float(int(a) >> 16), float(int(a << 16) >> 16), float(int(b) >> 16)) * 0.00006103515625, float(int(b << 16) >> 16) * 0.000244140625);
}
const float HOLDS = 48.0;       // cells: what is held says it is this large; on the coarser grid 6. Nothing else says more than 4 (announce): that is the mark
// The middle of a drop never lies closer to a wall than this, in cells. Exactly on a mirror everything stands still, however hard it is
// pushed: water that a wave had pressed onto the ground would never get away again, and more and more of it would gather there.
const float GAP = 0.1;
// A bed holds back what streams over it: stress = c x density x speed x speed (recipes.goose, bed_of: Manning and Strickler, for water one cell deep; c grows
// with 1 / depth^(1/3)). It acts on the lowest cell of the water, or on all of it where it is shallower. It never is more than on coarse gravel just covered.
const float BED_MOST = 0.03;
float bed_at(int level, int recipe) { return real(rule[law_at(level, recipe) + 8].x); }
// Not nature, but against an error of the grid: under water deeper than about a cell a slow layer at the bed (below 1/100 cell per step) loses this share of its
// speed in 1/360 s. Shallow water and what lies on dry land never does: it has to run back.
const float CLINGS = 0.016666668;
// The surface of a solid in one piece lies this far in front of the middle of its outermost bits: bits stand half a cell apart, so that is a quarter of a cell.
const float REST = 0.25;
bool brick_has_walls(int cell) { return brick[(cell >> 9) * BRICK].w != 0u; }
// No arrays with a changing index here: on phones they live in slow memory and push everything else out there too.
struct Planes { uvec4 a; uvec2 b; int have, recipe; uint thick; };
Planes walls_of(int cell) { uvec4 b = wall[cell * 2 + 1]; return Planes(wall[cell * 2], b.xy, int(b.w & 3u), int(b.z), b.w >> 2); }
float wall_far(Wall w, vec3 f) { return exact_dot(w.n, vec3(f.x - 0.5, f.y - 0.5, f.z - 0.5)) + w.at; }     // f: place in the cell
// Something thin, a board or a pane, has a back too: how thick it is stands beside `have`, in 1/256 cell, ten bits for each wall; 0: it has none that is near. Who is beyond its middle sees the back.
Wall wall_in(Planes w, int k, vec3 f) {
    uvec2 u = k == 0 ? w.a.xy : k == 1 ? w.a.zw : w.b;
    Wall o = wall_of(u.x, u.y);
    if (w.thick == 0u) return o;                        // nearly always: only few things are thin
    float thick = float(w.thick >> (10 * k) & 1023u) * 0.00390625;
    if (thick > 0.0 && wall_far(o, f) < -0.5 * thick) o = Wall(-o.n, -o.at - thick);
    return o;
}
// How near a solid comes to this wall, for the nodes that will move it (step.comp, PASS 2). One of seven bits says it, and all above are set too: when cells put
// theirs together (or), the lowest one left is that of the nearest bit. Bit 0: nearer than 1/128 cell (half a millimetre), bit k: nearer than 2^k / 128. Seven
// bits per axis: a wall counts for the axis that it faces most, so a block that lies on the ground still gets close to a wall beside it.
int axis_of(vec3 n) { float x = abs(n.x), y = abs(n.y), z = abs(n.z); return y >= x && y >= z ? 1 : x >= z ? 0 : 2; }
int nearness(Wall w, vec3 f) {
    float room = wall_far(w, f) - REST;
    int k = room < 0.0078125 ? 0 : int(floatBitsToUint(room) >> 23) - 119;
    return k > 6 ? 0 : (127 << k & 127) << (4 + 7 * axis_of(w.n));
}
// Never come closer to a wall than it is far. What is inside is let out slowly. Friction for what was taken away there and
// for the pressure (push, as in law_ask) with which the lowest layer lies on the wall. What friction holds back along the
// wall is also taken out of the gradient: else the shape would remember a stretch that never happened, and grow forever.
void wall_stop(inout vec3 v, inout Mat G, vec3 was, Wall w, float dist, float rest, float slip, float push, float cling, float full, float bed) {
    vec3 n = w.n;
    float room = dist - rest, vn = exact_dot(v, n), free = room < -0.05 ? 0.05 : -room, took = 0.0;
    if (vn < free) { took = free - vn; v = v + took * n; vn = free; }
    if (slip == 0.0) {                                  // a liquid
        // What the wall stopped did not move away from it either. Else a layer that lies pressed on the ground would believe that it
        // expands, forget that it is pressed together, and never push back: more and more water would gather in it.
        float grows = n.x * exact_dot(G.a, n) + n.y * exact_dot(G.b, n) + n.z * exact_dot(G.c, n);
        if (took > 0.0 && grows > 0.0) { G.a = G.a - (grows * n.x) * n; G.b = G.b - (grows * n.y) * n; G.c = G.c - (grows * n.z) * n; }
        if (dist >= 1.0) return;
        vec3 along = v - vn * n;
        // over: 0 in shallow water, 1 where it is as full as under more than a cell of water
        float u2 = exact_dot(along, along), slow = 1.0 - exact_dot(v, v) * CALM_BELOW, over = 5.0 * full - 3.5;
        if (slow > 0.0 && over > 0.0) v = v - (cling * slow * (over > 1.0 ? 1.0 : over)) * along;
        if (u2 > 1.0e-10) {
            float deep = 0.85 * full * exact_rcp(1.0 - 0.55 * (full > 1.0 ? 1.0 : full * full));        // cells
            deep = deep < 0.125 ? 0.125 : deep > 1.0 ? 1.0 : deep;       // one drop spread over one cell is an eighth of a cell deep
            float thin = exact_rsq(deep) - 1.0, c = bed * (1.0 + thin * (0.6128 - 0.03435 * thin));      // 1 / depth^(1/3), within 1 %
            float k = (c > BED_MOST ? BED_MOST : c) * (u2 * exact_rsq(u2)) * exact_rcp(deep);
            v = v - (k > 0.5 ? 0.5 : k) * along;
        }
        return;
    }
    if (rest != REST && dist < 1.0) {                   // grains; a solid in one piece rubs on the ground in the nodes (step.comp, PASS 2), where the ground carries it
        float load = 0.5 * push, own = vn - exact_dot(was, n);
        if (own > load) load = own;
        if (load > 0.0) took = took + load * (dist < 0.5 ? 1.0 : 2.0 - 2.0 * dist);
    }
    vec3 t = v - vn * n;
    float t2 = exact_dot(t, t);
    if (took <= 0.0 || t2 <= 1.0e-14) return;
    float k = slip * took * exact_rsq(t2);
    if (k > 1.0) k = 1.0;
    v = v - k * t;
    vec3 up = n.x * G.a + n.y * G.b + n.z * G.c, off = vec3(exact_dot(G.a, n), exact_dot(G.b, n), exact_dot(G.c, n));
    up = up - exact_dot(off, n) * n;
    G.a = G.a - k * (G.a - n.x * up - off.x * n); G.b = G.b - k * (G.b - n.y * up - off.y * n); G.c = G.c - k * (G.c - n.z * up - off.z * n);
}

#ifdef ENTERS
#ifndef EDGE
#define EDGE 0
#endif
// ---- into the grid -------------------------------------------------------------------------------------------------------
struct Seen { vec3 p, v; Mat D; float mass, room; uint warm; float conduct; };     // warm: temperature in 1/256 K (20 bits), above it the piece
// p: counted from the first cell of the brick

// Could it bring more than 1 to a node? Then step.comp rounds it the longer way (quick). For a node the weight is at most 0.42, and weight times
// distance at most 0.14 per axis: with motion v and wish D it brings mass x (0.42 v + 0.25 D), below 1 while mass x length of both together is below 2.
bool big(Seen s) {
    float all = exact_dot(s.v, s.v) + exact_dot(s.D.a, s.D.a) + exact_dot(s.D.b, s.D.b) + exact_dot(s.D.c, s.D.c);
    return s.mass > 2.3 || s.room > 2.3 || s.mass * s.mass * all > 4.0;
}
const float FAR = 2.0;          // cells: farther from a wall the image changes nothing that anyone looks at
int floor_of(float x) { int i = int(x); return float(i) > x ? i - 1 : i; }
// Into the list of its cell for one of the steps of this tick. The only atomic operations of a step are here.
void put(int j, Seen s, Corner c, int target, uint mark) {
    ivec3 cell = ivec3(floor_of(s.p.x), floor_of(s.p.y), floor_of(s.p.z));
    int i = cell_at(c, cell);
    if (i < 0) return;
    uint stamp = stamp_of(run_, target), old = atomicExchange(list[i], stamp | uint(j)), next = INDEX;
    if ((old & ~INDEX) == stamp) next = old & INDEX;
    else {
        int q = int(atomicAdd(work[W_USED + target], 1u));
        if (q < USED) {
            work[W_CELLS + (target % 3) * USED + q] = uint(i);
            atomicMax(work[W_ARGS_CELLS + target * 3], uint(q * 3 + 66) >> 6);
        } else atomicOr(work[W_FAULT], FAULT_USED);
        list[CELLS + i] = stamp | uint(q < USED ? q : 0);
    }
    vec3 f = s.p - vec3(cell);
    j = entry_of(j, 0);
    entry[j] = floatBitsToUint(vec4(f, s.mass));
    entry[j + 16] = floatBitsToUint(vec4(s.v, s.room));
    entry[j + 32] = uvec4(floatBitsToUint(s.D.a), (big(s) ? next | IS_BIG : next) | mark);
    entry[j + 48] = uvec4(floatBitsToUint(s.D.b), s.warm);
    entry[j + 64] = floatBitsToUint(vec4(s.D.c, s.conduct));
}
int extra_entry(int target) {
    int n = int(atomicAdd(work[W_POOL + target], 1u));
    if (n >= POOL - 1) { atomicOr(work[W_FAULT], FAULT_POOL); return -1; }
    return MOST + (target % 3) * POOL + n;
}
// Place, motion and wish, all reflected at a wall. The image also carries what lies between it and the particle.
Seen mirrored(Seen s, Wall w, float dist, float weight) {
    s.p = s.p - (2.0 * dist) * w.n;
    // The weight of the next step is in the motion already. It pulls the image down too: else still water would be thrown up from the ground.
    s.v = s.v - (2.0 * (exact_dot(s.v, w.n) + weight * w.n.y)) * w.n;
    vec3 r = 2.0 * (w.n.x * s.D.a + w.n.y * s.D.b + w.n.z * s.D.c);
    s.D.a = s.D.a - w.n.x * r; s.D.b = s.D.b - w.n.y * r; s.D.c = s.D.c - w.n.z * r;
    s.D.a = s.D.a - (2.0 * exact_dot(s.D.a, w.n)) * w.n;
    s.D.b = s.D.b - (2.0 * exact_dot(s.D.b, w.n)) * w.n;
    s.D.c = s.D.c - (2.0 * exact_dot(s.D.c, w.n)) * w.n;
    s.D = plus(s.D, 8.0 * dist * w.n.y * weight);
    return s;
}
// One thing and its mirror images behind up to three walls; for corners also the images of images. A wall only pushes: there
// is an image only while the thing comes nearer or presses on the wall, that is, wants to grow in that direction (G: how it
// moves now). So nothing sticks to a wall, and the force is zero at the moment it lets go. lets: a liquid comes off from this speed on.
// Not for a solid in one piece (mark): its images pushed and pulled in turn while it rang, and it hopped higher with every landing.
void put_with_images(int j, Seen s, Mat G, int cell, int target, float weight, float lets, uint mark) {
    ivec3 local = cell_local(cell);
    Corner c = corner_of(cell >> 9, local);
    put(j, s, c, target, mark);
    if ((mark & IS_WHOLE) != 0u || !brick_has_walls(cell)) return;
    Planes w = walls_of(cell);
    vec3 first = vec3(local), f = s.p - first;
    int on = 0;
    for (int k = 0; k < w.have; k++) {
        Wall a = wall_in(w, k, f);
        float d = wall_far(a, f);
        if (d >= FAR) continue;
        vec3 n = a.n;
        // In a blunt corner both walls together fill the ground behind it once, when every image counts for the wall that it lies deepest behind.
        bool mine = true;
        for (int j = 0; j < w.have; j++) {
            if (j == k) continue;
            Wall b = wall_in(w, j, f);
            float blunt = exact_dot(n, b.n);
            if (blunt > 0.1 && wall_far(b, f) - 2.0 * d * blunt < -d) mine = false;
        }
        if (!mine) continue;
        float grows = n.x * exact_dot(s.D.a - G.a, n) + n.y * exact_dot(s.D.b - G.b, n) + n.z * exact_dot(s.D.c - G.c, n);
        if (grows > 0.0 || exact_dot(s.v, n) < lets) on |= 1 << k;
    }
    for (int m = 1; m <= on; m++) {
        if ((m & on) != m) continue;
        if ((m & (m - 1)) != 0) {                       // images of images only where walls stand square
            vec3 x = wall_in(w, 0, f).n, y = wall_in(w, 1, f).n, z = wall_in(w, 2, f).n;
            float xy = exact_dot(y, x), xz = exact_dot(z, x), yz = exact_dot(z, y);
            if ((m & 3) == 3 && (xy > 0.1 || xy < -0.1)) continue;
            if ((m & 5) == 5 && (xz > 0.1 || xz < -0.1)) continue;
            if ((m & 6) == 6 && (yz > 0.1 || yz < -0.1)) continue;
        }
        Seen q = s;                                     // not read back from entry[]: whether a chip sees there already what it has just written is not something to rest on
        for (int k = 0; k < w.have; k++) if ((m >> k & 1) != 0) { Wall a = wall_in(w, k, f); q = mirrored(q, a, wall_far(a, f), weight); }
        int e = extra_entry(target);
        if (e >= 0) put(e, q, c, target, mark | IS_IMAGE);
    }
}
// Tells the grid about a particle for the step `target`: on its own grid and, near a coarser level, also on that one.
// Its share grows from 0 to 1 across the band; the pressure is the same on both grids (plan §5).
// One bit thick, a solid has no neighbour that shares its push across the board. There one step holds less of it: 2 x shape + press + 2/3 has to stay below 4, and the stiffest
// has 4.7: such a board flew apart in the air by itself. So where it is thin (its surroundings are 0.28 full, 0.57 in a board of two bits) it pushes with 0.6 of that.
float alone_ = 1.0;
float thinned(float fill) { float k = 0.6 + 2.0 * (fill - 0.35); return k < 0.6 ? 0.6 : k > 1.0 ? 1.0 : k; }
void announce(int i, Bit o, uvec4 place, Law l, int level, Level here, int target) {
    float mass = float(o.mass) * P16, slow = exact_dot(o.v, o.v), damage = damage_of(o.wear);
    // Slow water is thicker, so that a pond comes to rest (CALM). Not where a piece still moves in it: a stone would sink through it as through honey.
    if ((place.w & IS_BESIDE) != 0u && calm_of(o.wear) < SETTLES) slow = 1.0;
    float room = mass * l.room, weight = here.weight * law_weight(l, o.J), conduct = 0.0;
    if (l.shape > 0.0) weight = 0.0;                    // only a liquid gets heavier toward the wall; a solid would be lifted by it
    bool shared_ = EDGE == 1 && (place.w & IS_SHARED) != 0u;
    float a = shared_ ? real(place.z) : 0.0;
    bool still = held(o.wear);
    float lets = l.shape > 0.0 ? 0.0 : 0.01;
    uint firm = l.shape > 0.0 ? is_grains(l) ? IS_FIRM : IS_FIRM | IS_WHOLE | uint(near(1.0 + l.slip * 126.0)) << SLIPS : l.drag > 0.0 ? 0u : IS_WET;
    uint heat = uint(clamp(near(o.heat * 256.0), 0, 0xfffff)) | ((firm & IS_FIRM) != 0u ? uint(piece_of(o.kind)) << 20 : 0u);
    if (still && !tied(o.extra)) room = HOLDS;          // a nail in a cloth is no wall: beside it the cloth would seem to lie on something
    else if (room > 4.0) room = 4.0;                    // a gas that was let in much too dense: sums must not run over
#if HEAT == 1 && PASS == 0
    { Warmth w = warmth_load(level, recipe_of(o.kind)); conduct = conducts(w, holds_heat(w, mass, l.drag > 0.0)); }
#endif
    Law up = l;
    float shape = l.shape, press = l.press;
    if (shared_) {
        up = law_warm(law_load(level + 1, recipe_of(o.kind)), o.heat, mass);
        shape = l.shape + a * (up.shape * here.stiffer - l.shape);
        press = l.press + a * (up.press * here.stiffer - l.press);
    }
    if (l.shape > 0.0 && !tied(o.extra)) { shape = shape * alone_; press = press * alone_; }
    if (a < 1.0) {
        Law q = l;
        q.shape = shape; q.press = press;
        ivec3 local = cell_local(int(place.x));
        Seen s = Seen(vec3(local) + part(o.pos), o.v, law_ask(o.G, o.b, o.J, damage, q, slow), (1.0 - a) * mass, room, heat, conduct);
        put_with_images(i, s, o.G, int(place.x), target, weight, lets, firm);
    }
    if (shared_ && target % level_of(level + 1).every == 0) {
        up.shape = shape * here.to_up * here.to_up; up.press = press * here.to_up * here.to_up;
        Mat G = scaled(o.G, here.to_up_grad);
        ivec3 p = o.pos + region_half(region_of(o.kind)) * 268435456, local = cell_local(int(place.y));
        vec3 f = vec3(float(p.x & 2097151), float(p.y & 2097151), float(p.z & 2097151)) * 0.000000476837158203125;
        vec3 v = here.to_up * o.v;
        Seen s = Seen(vec3(local) + f, v, law_ask(G, o.b, o.J, damage, up, slow == 1.0 ? 1.0 : exact_dot(v, v)), a * mass * 0.125, room * 0.125, heat, conduct);
        int e = extra_entry(target);
        if (e >= 0) put_with_images(e, s, G, int(place.y), target, l.shape > 0.0 ? 0.0 : level_of(level + 1).weight * law_weight(l, o.J), lets, firm);
    }
}
#endif

#endif
