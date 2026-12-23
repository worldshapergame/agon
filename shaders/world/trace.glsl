// shaders/world/trace.glsl (WS3): rays through the pages: one way for all of them, from the eye, to the sun, to lamps, after a bounce.
// Plan: docs/plans/ws3-pages.md §4. Places are metres from the anchor of core::View, `along` has length 1.
//
//   TraceMet met;
//   if (trace_find(from, along, begin, end, wide, inside, met)) { vec3 n = trace_normal(from, along, met.far, wide * met.far, inside); ... }
//
// `wide`: how wide a ray is at a metre; for the eye a pixel. It needs nothing finer than that. `inside`: the clear recipe the ray goes
// through, 0: air. A ray asks for pages that are missing and takes coarser ones meanwhile, so call these functions from a shader that
// may write (the buffer of the pages is not `readonly`). In a fragment shader, define TRACE_TURN: any number that differs between
// neighbouring pixels.
//
// A ray looks at a coarse page first. What it is told there is a plate, two parallel planes that all of the surface lies between
// (`p_plate` in pages.glsl). If the ray passes beside it, it leaves the whole page behind with one look, and tries a coarser one next. If it
// meets the plate, it goes to that place at once and looks finer there. Only on the finest level it needs it asks for distances. So air
// costs next to nothing, neither steps nor pages. Where edits lie that a level is too coarse for, it takes levels up to TRACE_UP coarser
// than it needs.
#ifndef AGON_WORLD_TRACE
#define AGON_WORLD_TRACE
#include "pages.glsl"
layout(binding = AT_POOL) uniform sampler3D trace_pool;
#ifndef TRACE_TURN
#define TRACE_TURN ((gl_GlobalInvocationID.x >> 3) * 3u + (gl_GlobalInvocationID.y >> 1))         // 16 rays that run together ask together
#endif
const int TRACE_STEPS = 96, TRACE_UP = 3;      // 3: what is two pixels thick is still in the world of that level
const int TRACE_BEGIN = 2;                     // so much coarser than it needs a ray begins
#ifndef T_TRY
#define T_TRY(which, usual) (usual)            // tests try other values
#endif
const float TRACE_FINE = 0.3;                  // a surface may be off by so much of a ray's width: then no finer page is needed

struct TraceMet {
    float far;                                 // metres along the ray
    float left;                                // so far it still is from there to the surface
    uint recipe;                               // what is there; 0: air, so the ray leaves what it was in
    uint clear;                                // the same, if light goes through it; else 0
};

// ── One place on one level ──────────────────────────────────────────────────────────────
// From here on places count from the eye: so everything near it is exact, wherever the anchor lies.

struct TraceIn { uint word, plate; bool page; int level; float size, cell; vec3 at; };  // a page, or a block that is all the same: its word, width in metres; at: where in it, 0 to 1
TraceIn t_in;
bool t_ready = false, t_notes;                 // t_notes: this ray asks for what is missing and tells what is still needed; one in eight does
uint t_now, t_records, t_owners, t_wide;
float t_reach, t_ball, t_sharp, t_top;
int t_first;
vec3 t_eye, t_per;

void t_setup() {
    if (t_ready) return;
    t_ready = true;
    t_now = p_mem[P_NOW];
    t_records = p_mem[P_AT_RECORDS];
    t_owners = p_mem[P_AT_OWNERS];
    t_wide = p_mem[P_POOL];
    t_reach = 1024.0 / p_f(P_REACH);
    t_first = p_i(P_FIRST);
    t_sharp = 65536.0 * p_f(P_SHARP);
    t_eye = vec3(p_f(P_EYE), p_f(P_EYE + 1u), p_f(P_EYE + 2u));
    t_ball = p_f(P_BALL);
    t_top = p_f(P_TOP);
    t_per = 1.0 / vec3(textureSize(trace_pool, 0));
#ifdef TRACE_ALL
    t_notes = true;
#else
    t_notes = ((TRACE_TURN + t_now) & 7u) == 0u;
#endif
}
int t_power(float x) { return (floatBitsToInt(x) >> 23) - 127; }       // x > 0: 2^this <= x < twice that
// The finest level that is needed at a place: its window holds the place, and its cells are about as wide as the ray.
int t_level_of(vec3 q, float width) {
    vec3 e = abs(q);
    return max(max(t_power(max(e.x, max(e.y, e.z)) * t_reach + 1.0e-9) + 1, t_power(width * t_sharp + 1.0e-9)), t_first);
}
#ifdef TRACE_COUNT
int t_looks = 0, t_samples = 0;                // for tests: how much a ray costs
float t_ended;                                 // and how far it came
vec4 t_log[TRACE_STEPS];                       // every step: metres, level + 100 if it is the last one to look at, kind (or 10 + kind of a page), distance in cells
int t_logged = 0;
const int TRACE_LINES = 128;
uvec2 t_lines[TRACE_LINES];                    // every look: in which 64 bytes of memory the words of the block and of the page lie, and << 27 the level
#endif
// What this level knows about a place; P_NOTHING: not yet. ask: then somebody has to find out: T_ASK, or before everything else: T_FIRST.
const uint T_NOT = 0u, T_ASK = 1u, T_FIRST = 2u;
uint t_look(vec3 q, int level, uint ask) {
    if (level >= P_LEVELS) return P_NOTHING;
    uint l = P_LEVEL + uint(level) * P_LEVEL_WORDS;
    vec3 g = q * p_pages(level) + vec3(p_f(l + V_RING), p_f(l + V_RING + 1u), p_f(l + V_RING + 2u)), f = floor(g);
    ivec3 i = ivec3(f);                        // the page, counted on the ring of 32 blocks
    uvec3 c = uvec3(i >> 3) & 31u, o = uvec3(i) & 7u;
    uint at = P_WINDOWS + ((((uint(level) << 5) | c.z) << 5 | c.y) << 5 | c.x), word = p_mem[at], kind = word & P_KIND;
#ifdef TRACE_COUNT
    if (t_looks < TRACE_LINES) t_lines[t_looks] = uvec2((at >> 4) | (uint(level) << 27), 0u);
    t_looks++;
#endif
    if (t_notes && (kind == P_NOTHING ? ask != T_NOT : (word & P_STALE) != 0u)) p_ask(at, word, ask == T_FIRST ? Q_BLOCKS_NOW : Q_BLOCKS);
    t_in.level = level;
    t_in.cell = p_cell(level);
    t_in.at = g - f;
    if (kind != P_HERE) {
        t_in.size = t_in.cell * 64.0;
        t_in.page = false;
        t_in.word = word;
        t_in.at = (vec3(o) + t_in.at) * 0.125;
        return kind;
    }
    uint list = word & P_NUMBER;
    if (t_notes && p_mem[t_owners + list * 2u + 1u] != t_now) p_mem[t_owners + list * 2u + 1u] = t_now;
    at = P_AT_LISTS + (list << 10) + ((o.x | (o.y << 3) | (o.z << 6)) << 1);
#ifdef TRACE_COUNT
    if (t_looks <= TRACE_LINES) t_lines[t_looks - 1].y = at >> 4;
#endif
    word = p_mem[at];
    kind = word & P_KIND;
    t_in.plate = p_mem[at + 1u];
    if (t_notes && (kind == P_NOTHING ? ask != T_NOT : (word & P_STALE) != 0u)) p_ask(at, word, ask == T_FIRST ? Q_PAGES_NOW : Q_PAGES);
    t_in.size = t_in.cell * 8.0;
    t_in.page = true;
    t_in.word = word;
    if (kind == P_HERE && t_notes) { uint r = t_records + (word & P_BRICK) * R_WORDS + R_SEEN; if (p_mem[r] != t_now) p_mem[r] = t_now; }
    return kind;
}

float t_brick(uint number, vec3 at) {          // cells
#ifdef TRACE_COUNT
    t_samples++;
#endif
    uint mask = (1u << t_wide) - 1u;
    return textureLod(trace_pool, (vec3(uvec3(number, number >> t_wide, number >> (2u * t_wide)) & uvec3(mask, mask, 0xffffffffu)) * 9.0 + 0.5 + at * 8.0) * t_per, 0.0).x;
}
uint t_kind_at(uint number, vec3 at) {         // the recipe at the nearest place that is stored
    uvec3 g = uvec3(clamp(at * 8.0 + 0.5, 0.0, 8.0));
    uint r = t_records + number * R_WORDS, i = g.x + g.y * 9u + g.z * 81u;
    return p_mem[r + R_RECIPES + ((p_mem[r + R_KINDS + (i >> 4)] >> ((i & 15u) * 2u)) & 3u)];
}
// In a page with a brick: cells to the next surface as seen from `inside`; below 0: beyond it. what: the clear recipe this surface belongs
// to, 0: light does not go through it.
float t_value(vec3 at, uint inside, bool through, out uint what) {
    uint number = t_in.word & P_BRICK, more = (t_in.word >> 24) & 3u;
    float d = t_brick(number, at);
    what = 0u;
    if (more == 0u) return inside == 0u ? d : -4.0;
    uint r = t_records + number * R_WORDS + R_MORE;
    for (uint i = 0u; i < more; i++) {
        uint n = p_mem[r + i] & P_BRICK, recipe = p_mem[t_records + n * R_WORDS + R_RECIPES];
        if (through && inside == 0u) continue;
        float e = t_brick(n, at);
        if (inside == recipe) { what = recipe; return -e; }
        if (e < d) { d = e; what = recipe; }
    }
    return inside == 0u ? d : -4.0;
}
// The distance in what `t_look` found, in metres. In free blocks not more than is sure.
float t_far(uint kind, uint inside, bool through, out uint what) {
    what = 0u;
    if (kind == P_HERE) return t_value(t_in.at, inside, through, what) * t_in.cell;
    if (kind == P_FREE) {
        if (inside != 0u) return -4.0 * t_in.cell;
        vec3 off = (t_in.at - 0.5) * t_in.size;
        if (!t_in.page) return max(p_free_blocks(t_in.word) * t_in.size - length(off), 4.0 * t_in.cell);
        return max(p_page_far(t_in.word) * t_in.cell + dot(p_page_away(t_in.word), off), 0.0);         // it grows evenly from the middle on
    }
    uint recipe = t_in.word & P_REST;
    return recipe == inside && inside != 0u || through && p_is_clear(recipe) ? 4.0 * t_in.cell : -4.0 * t_in.cell;
}

// ── One place on the level that counts ──────────────────────────────────────────────────

bool t_final;                                  // no finer level is needed, or none is there yet
int t_level = P_LEVELS;                        // where the last place ended: the next one begins there
float t_margin;                                // on a coarse level: so much nearer than it says the surface can be, in metres

// Goes from coarse to fine until it is clear that nothing is nearer than `enough` metres, or as fine as `width`. Returns the kind; P_NOTHING:
// no level knows this place.
uint t_near(vec3 q, float width, float enough, uint inside, bool through, out float d, out uint what) {
    int lowest = t_level_of(q, width), top = min(lowest + TRACE_UP, P_LEVELS - 1);
    bool known = false, up = false, first = true;
    TraceIn kept;
    float kept_d = 0.0;
    uint kept_what = 0u;
    t_level = t_level >= P_LEVELS ? top : max(t_level, lowest);
    int highest = max(t_level, top);
    t_final = false;
    d = 0.0;
    what = 0u;
    for (int i = 0; i < 3 * P_LEVELS; i++) {
        uint kind = t_look(q, t_level, up ? T_FIRST : known || first ? T_ASK : T_NOT);         // in open air nobody needs the finer ones; where nothing is known there would be a hole
        first = false;
        if (kind == P_NOTHING) {
            if (known) {                       // finer ones are still on the way: the last one that is there
                t_in = kept;
                d = kept_d;
                what = kept_what;
                t_level = kept.level;
                t_final = true;
                return P_HERE;
            }
            if (!up && t_level > lowest) { t_level--; continue; }
            t_level = up ? t_level + 1 : highest + 1;          // then coarser ones than it began with
            up = true;
            if (t_level >= P_LEVELS) return P_NOTHING;
            continue;
        }
        if (t_level > top && !up && (kind == P_FREE ? (t_in.word & P_DUST) != 0u : kind == P_HERE && (t_in.word & P_ERROR) == 0u)) {
            t_level = highest = top;           // something can be here that this level is too coarse for
            first = true;
            continue;
        }
        d = t_far(kind, inside, through, what);
        t_final = up || t_level <= lowest || kind == P_HERE && p_page_error(t_in.word) * t_in.cell < TRACE_FINE * width;
        if (kind != P_HERE || t_final) return kind;
        t_margin = min(4.0 * p_page_error(t_in.word) + 0.06, 1.0) * t_in.cell;
        if (d > enough + t_margin + 0.75 * t_in.cell) return kind;             // enough for a good step; else a finer level knows more
        known = true;
        kept = t_in;
        kept_d = d;
        kept_what = what;
        t_level--;
    }
    return P_NOTHING;
}

// The distance at any place, in metres, as fine as `width`. Close to a surface it is that of the world; far from it, it is not more than that.
float t_distance(vec3 q, float width, uint inside, bool through) {
    float d;
    uint what;
    t_level = P_LEVELS;
    return t_near(q, width, 1.0e30, inside, through, d, what) == P_NOTHING ? 1.0e9 : d;
}
float trace_distance(vec3 p, float width, uint inside) { t_setup(); return t_distance(p - t_eye, width, inside, false); }

// ── What the picture asks ───────────────────────────────────────────────────────────────

float t_out_of_ball(vec3 o, vec3 along, float t) {             // around the eye there is a ball without any matter
    vec3 v = o + along * t;
    float b = dot(v, along), c = dot(v, v) - t_ball * t_ball;
    return c < 0.0 ? t + sqrt(b * b - c) - b : t;
}
// ── Along a ray ─────────────────────────────────────────────────────────────────────────

int r_level, r_least, r_known, r_way;          // the level it looks at next; no finer one is there up to r_till; the last coarser page it came from; 1: it looks for finer ones, 2: for coarser ones, because nobody knows the place
float r_till, r_known_till, r_go;              // metres along the ray; r_go: to the border of the page
void r_start() { r_level = -1; r_least = 0; r_known = -1; r_way = 0; r_till = 0.0; r_known_till = 0.0; }
// Looks at the place `t` metres along the ray. False: nobody knows it yet on this level, look again; or, when r_level is P_LEVELS, on none.
bool r_look(vec3 o, vec3 along, vec3 per, float t, float width, out uint kind, out int lowest) {
    vec3 q = o + along * t;
    if (t >= r_till) r_least = 0;
    lowest = max(t_level_of(q, width), r_least);
    r_level = r_level < 0 ? min(lowest + int(T_TRY(0, float(TRACE_BEGIN))), P_LEVELS - 1) : clamp(r_level, lowest, P_LEVELS - 1);
    kind = t_look(q, r_level, r_way == 0 ? T_ASK : r_way == 1 ? T_NOT : T_FIRST);
    if (kind == P_NOTHING) {
        if (r_known_till > t) { r_least = r_known; r_till = r_known_till; r_level = r_known; return false; }           // finer ones are still on the way
        if (r_way == 0) { r_way = 1; r_known = r_level; }
        if (r_way == 1 && r_level > lowest) { r_level--; return false; }
        r_level = r_way == 1 ? r_known + 1 : r_level + 1;      // then coarser ones than it began with
        r_way = 2;
        return false;
    }
    vec3 way = (step(vec3(0.0), per) - t_in.at) * per;
    r_go = max(min(way.x, min(way.y, way.z)), 0.0) * t_in.size;
    if (r_way == 2) { r_least = r_level; r_till = t + r_go; }
    r_way = 0;
    if (r_level > lowest + TRACE_UP && (t_in.word & (kind == P_FREE ? P_DUST : kind == P_HERE ? P_LITTLE : 0u)) != 0u) { r_level = lowest + TRACE_UP; return false; }           // something can be here that this level is too coarse for
    return true;
}
void r_deeper(float t) { r_known = r_level; r_known_till = t + r_go; r_level -= int(T_TRY(3, 1.0)); }
// Where the ray is between the two planes of the plate, in metres from here. wide: so far around the ray it counts as well.
struct Between { float enter, leave, thick; int side; float above; };  // thick: of the plate, in metres; side: 1: the ray begins above it, -1: below, 0: inside; above: cells from it to the ray where it leaves the page
Between r_between(vec3 along, float wide) {
    vec3 up = p_plate_up(t_in.plate);
    vec2 ends = p_plate_ends(t_in.plate) + vec2(-wide, wide) / t_in.cell;
    float h = dot(up, t_in.at * 8.0 - 4.0), rise = dot(up, along), per = t_in.cell / (abs(rise) < 1.0e-6 ? 1.0e-6 : rise);
    vec2 way = (ends - h) * per;
    Between b;
    b.enter = max(min(way.x, way.y), 0.0);
    b.leave = min(max(way.x, way.y), r_go);
    b.thick = (ends.y - ends.x) * t_in.cell;
    b.side = ends.y < ends.x || h > ends.y ? 1 : h < ends.x ? -1 : 0;
    if (ends.y < ends.x) b.leave = -1.0;
    h += rise * r_go / t_in.cell;
    b.above = ends.y < ends.x ? 0.5 : max(h - ends.y, ends.x - h);
    return b;
}
void r_climb(float above, float t) {          // t: where the ray goes on
    if (t < r_known_till) return;              // still in the coarser page that said: look closer
    r_level += above > T_TRY(2, 4.0) ? 2 : above > T_TRY(1, 1.0) ? 1 : 0;
}

// The next surface along the ray, between `begin` and `end` metres. False: there is none.
bool trace_find(vec3 from, vec3 along, float begin, float end, float wide, uint inside, out TraceMet met) {
    t_setup();
    met = TraceMet(end, 0.0, 0u, 0u);
    vec3 o = from - t_eye, per = 1.0 / mix(along, vec3(1.0e-9), lessThan(abs(along), vec3(1.0e-9)));
    float t = inside == 0u ? t_out_of_ball(o, along, begin) : begin;
    float round_ = (abs(o.x) + abs(o.y) + abs(o.z)) * 2.4e-7;  // places are not known better than that
    if (along.y > 0.0 && inside == 0u) end = min(end, (t_top - o.y) * per.y);                  // above everything there is
    uint kind = P_NOTHING;
    r_start();
    for (int step_ = 0; step_ < TRACE_STEPS && t < end; step_++) {
        float width = wide * t;
        int lowest;
        bool sure = r_look(o, along, per, t, width * exp2(max(float(step_) - T_TRY(4, 24.0), 0.0) * T_TRY(5, 0.0625)), kind, lowest);             // one that skims over ground for long takes coarser and coarser pages, so it always arrives
#ifdef TRACE_COUNT
        t_ended = kind == P_NOTHING ? -t : t;
        if (t_logged < TRACE_STEPS) t_log[t_logged++] = vec4(t, float(t_in.level) + (t_in.level <= lowest ? 100.0 : 0.0), float(kind >> 28) + (t_in.page ? 10.0 : 0.0) + (kind == P_HERE ? float((t_in.word >> 20) & 15u) * 0.01 : 0.0), 0.0);
#endif
        if (!sure) { if (r_level >= P_LEVELS) return false; continue; }
        float cell = t_in.cell, a = 0.0, v = 0.0, above;
        uint what = 0u;
        bool there = false;
        if (kind == P_FREE) {
            there = inside != 0u;              // it left what it was in between two places that were looked at
            vec3 off = (t_in.at - 0.5) * t_in.size;
            float r = t_in.page ? p_page_sure(t_in.word) * cell : p_free_blocks(t_in.word) * t_in.size, b = dot(off, along), c = b * b - dot(off, off) + r * r;
            if (c > 0.0) r_go = max(r_go, sqrt(c) - b);        // the ball around its middle that is free reaches farther than its border
            above = t_in.page ? 2.0 : 5.0;
        } else if (kind == P_SOLID) {
            there = (t_in.word & P_REST) != inside;
            above = 2.0;
        } else {
            Between b = r_between(along, 0.0);
            bool finest = r_level <= lowest || p_page_error(t_in.word) * cell < TRACE_FINE * width;
            above = b.above;
            vec3 start = t_in.at, slope = along / t_in.size;
            float enough = max(width * 0.25, cell * 0.004);
            if (b.enter >= b.leave) {
                if (b.side < 0 && t_value(start, inside, false, what) < 0.0) {         // below the plate can be matter: then the surface lies behind the ray, between two pages
                    if (!finest) { r_deeper(t); continue; }
                    there = true;
                }
            } else if (!finest) { r_deeper(t); t += b.enter; continue; }
            else {
                // Here distances count. Both ends of the way through the plate say whether the ray meets the surface, if that cannot leave the
                // line between them by much: as much as the page bends, and not more than the plate is thick.
                a = b.enter;
                v = t_value(clamp(start + slope * a, 0.0, 1.0), inside, false, what) * cell;
                there = v < enough;
                if (!there) {
                    float n = (b.leave - a) / cell, off = min(p_page_error(t_in.word) * cell * n * n, b.thick), before = a, had = v;
                    uint what_last;
                    float last = t_value(clamp(start + slope * b.leave, 0.0, 1.0), inside, false, what_last) * cell;
                    bool even = off < max(0.4 * width, 0.25 * cell);
                    if (last > 0.0 && (even || min(v, last) > off + enough)) a = b.leave;
                    else {
                        bool through = even;
                        if (even) { a = b.leave; v = last; what = what_last; }
                        for (int i = 0; i < 24; i++) {
                            if (through) {     // the surface lies between the last place and here
                                if (v > -enough || i > 20) { there = true; break; }
                                a = before + (a - before) * clamp(had / (had - v), 0.02, 0.98);
                                v = t_value(clamp(start + slope * a, 0.0, 1.0), inside, false, what) * cell;
                                if (v > enough) { before = a; had = v; a = b.leave; v = last; what = what_last; }
                                continue;
                            }
                            if (a >= b.leave) break;
                            // A long step, and back to a short one if the free balls around both places do not touch: then something could lie between them.
                            before = a;
                            had = v;
                            a = min(before + max(had * 1.8, enough), b.leave);
                            v = t_value(clamp(start + slope * a, 0.0, 1.0), inside, false, what) * cell;
                            if (v + had < a - before && a - before > enough) {
                                a = min(before + max(had * 0.95, enough), b.leave);
                                v = t_value(clamp(start + slope * a, 0.0, 1.0), inside, false, what) * cell;
                            }
                            if (v < enough) { if (v >= -enough) { there = true; break; } last = v; b.leave = a; what_last = what; through = true; }
                        }
                    }
                }
            }
        }
        if (there) {
            vec3 at = clamp(t_in.at + along * (a / t_in.size), 0.0, 1.0);
            t_level = t_in.level;
            met.far = t + a;
            met.left = v;
            if (kind == P_FREE) return true;
            if (kind == P_SOLID) met.recipe = t_in.word & P_REST;
            else if (inside != 0u && t_brick(t_in.word & P_BRICK, at) > 0.5) {         // out of what it was in: into air, or into another clear thing
                uint r = t_records + (t_in.word & P_BRICK) * R_WORDS + R_MORE;
                for (uint i = 0u; i < ((t_in.word >> 24) & 3u); i++) {
                    uint n = p_mem[r + i] & P_BRICK, recipe = p_mem[t_records + n * R_WORDS + R_RECIPES];
                    if (recipe != inside && t_brick(n, at) < 0.5) met.recipe = recipe;
                }
            } else met.recipe = inside == 0u && what != 0u ? what : t_kind_at(t_in.word & P_BRICK, at);
            met.clear = p_is_clear(met.recipe) ? met.recipe : 0u;
            return true;
        }
        t += r_go + cell * 0.001 + round_ + t * 2.4e-7;
        r_climb(above, t);
    }
    if (t >= end || kind != P_HERE) return false;
    t_level = t_in.level;
    met.far = t;                               // out of steps beside a surface: it skims over it, so that is what one sees there. Never a hole
    met.recipe = t_kind_at(t_in.word & P_BRICK, clamp(t_in.at, 0.0, 1.0));
    met.clear = p_is_clear(met.recipe) ? met.recipe : 0u;
    return true;
}

// How far a whole beam goes before anything can be in it: `begin` or more. wide: its radius at a metre.
float trace_clear_way(vec3 from, vec3 along, float begin, float end, float wide) {
    t_setup();
    vec3 o = from - t_eye, per = 1.0 / mix(along, vec3(1.0e-9), lessThan(abs(along), vec3(1.0e-9)));
    float t = t_out_of_ball(o, along, begin);
    if (along.y > 0.0) end = min(end, (t_top - o.y) * per.y / (1.0 - min(wide * per.y, 0.5)));
    r_start();
    for (int step_ = 0; step_ < 48 && t < end; step_++) {
        uint kind;
        int lowest;
        if (!r_look(o, along, per, t, wide * t, kind, lowest)) { if (r_level >= P_LEVELS) return t; continue; }
        if (kind == P_SOLID) return t;
        float above = t_in.page ? 2.0 : 5.0;
        if (kind == P_HERE) {                  // a plate knows of what lies up to 1.5 cells beside its page, and the beam is not wider than that
            Between b = r_between(along, (t + r_go) * wide);
            above = b.above;
            if (b.side <= 0 || b.enter < b.leave) {
                if (r_level <= lowest) return t + (b.side <= 0 ? 0.0 : b.enter);
                r_deeper(t);
                if (b.side > 0) t += b.enter;
                continue;
            }
        }
        t += r_go + t_in.cell * 0.001;
        r_climb(above, t);
    }
    return min(t, end);
}

// Away from the surface, to the side the ray comes from. width: of the ray there, in metres.
vec3 t_normal(vec3 q, float width, uint inside) {
    float d;
    uint what;
    if (t_near(q, width, 1.0e30, inside, false, d, what) != P_HERE) return vec3(0.0);
    TraceIn here = t_in;                       // the finest level that is there; all four places are taken from it
    float e = max(width * 0.5, 0.6 * here.cell);
    const vec3 CORNER[4] = vec3[4](vec3(1, -1, -1), vec3(-1, -1, 1), vec3(-1, 1, -1), vec3(1, 1, 1));
    vec3 n = vec3(0.0);
    for (int i = 0; i < 4; i++) {
        vec3 at = here.at + CORNER[i] * (e / here.size);
        if (any(lessThan(at, vec3(0.0))) || any(greaterThan(at, vec3(1.0)))) {
            uint kind = t_look(q + CORNER[i] * e, here.level, T_ASK);                         // in the page next to it
            if (kind == P_HERE || kind == P_FREE) { n += CORNER[i] * t_far(kind, inside, false, what); continue; }
        }
        t_in = here;
        n += CORNER[i] * (t_value(clamp(at, 0.0, 1.0), inside, false, what) * here.cell);
    }
    t_in = here;
    float long_ = dot(n, n);
    return long_ > 0.0 ? n / sqrt(long_) : vec3(0.0);
}
vec3 trace_normal(vec3 from, vec3 along, float far, float width, uint inside) {        // of what trace_find met
    t_setup();
    vec3 n = t_normal(from - t_eye + along * far, width, inside);
    return n == vec3(0.0) ? -along : n;
}
vec3 trace_normal(vec3 p, float width, uint inside) {
    t_setup();
    t_level = P_LEVELS;
    vec3 n = t_normal(p - t_eye, width, inside);
    return n == vec3(0.0) ? vec3(0.0, 1.0, 0.0) : n;
}
uint trace_recipe(vec3 p, float width) {       // what is there, on a surface or in matter; 0: air
    t_setup();
    float d;
    uint what;
    t_level = P_LEVELS;
    uint kind = t_near(p - t_eye, width, 1.0e30, 0u, false, d, what);
    return kind == P_HERE ? t_kind_at(t_in.word & P_BRICK, t_in.at) : kind == P_SOLID ? t_in.word & P_REST : 0u;
}

// Which share of a round light is seen from here: its middle lies along `along`, its radius is the angle `disc`. One ray, without
// luck: on its way to the middle it keeps how near anything comes, beside how wide the light's cone is there. begin: where it begins, in
// metres; it looks at nothing finer than that, so take about the width of a pixel there. through: what is clear does not stand in the way.
float trace_open(vec3 from, vec3 along, float begin, float end, float disc, bool through) {
    t_setup();
    vec3 o = from - t_eye, per = 1.0 / mix(along, vec3(1.0e-9), lessThan(abs(along), vec3(1.0e-9)));
    float t = begin, lowest_ = 1.0, d_before = -1.0, t_before = t;
    if (along.y > 0.0) end = min(end, (t_top - o.y) * per.y);
    r_start();
    for (int step_ = 0; step_ < 64 && t < end; step_++) {
        float wide = max(t * disc, 1.0e-6);    // of the cone, from its middle
        uint kind;
        int lowest;
        bool sure = r_look(o, along, per, t, max(wide, begin) * T_TRY(6, 1.0) * exp2(max(float(step_) - T_TRY(4, 24.0), 0.0) * T_TRY(5, 0.0625)), kind, lowest);
#ifdef TRACE_COUNT
        if (t_logged < TRACE_STEPS) t_log[t_logged++] = vec4(-t, float(t_in.level) + (t_in.level <= lowest ? 100.0 : 0.0), float(kind >> 28) + (t_in.page ? 10.0 : 0.0) + (kind == P_HERE ? float((t_in.word >> 20) & 15u) * 0.01 : 0.0), 0.0);
#endif
        if (!sure) { if (r_level >= P_LEVELS) break; continue; }
        if (kind == P_SOLID) { if (through && p_is_clear(t_in.word & P_REST)) { t += r_go + t_in.cell * 0.001; continue; } return 0.0; }
        float above = t_in.page ? 2.0 : 5.0;
        if (kind == P_HERE) {
            Between b = r_between(along, (t + r_go) * disc);
            above = b.above;
            uint what;
            if (b.enter >= b.leave) { if (b.side < 0 && t_value(t_in.at, 0u, through, what) < 0.0) { if (r_level <= lowest) return 0.0; r_deeper(t); continue; } }
            else if (r_level > lowest && p_page_error(t_in.word) * t_in.cell > 0.3 * max(wide, begin)) { r_deeper(t); t += b.enter; continue; }
            else {
                float a = b.enter;
                for (int i = 0; i < 12 && a < b.leave; i++) {
                    float d = t_value(clamp(t_in.at + along * (a / t_in.size), 0.0, 1.0), 0u, through, what) * t_in.cell, x = t + a, s = x - t_before;
                    wide = max(x * disc, 1.0e-6);
                    float m = d / wide;
                    // Between two places that were looked at, an edge can be nearer than from both: where two circles around them meet.
                    if (d > 0.0 && d_before > 0.0 && s > 0.0) {
                        float y = 0.5 * (s + (d_before * d_before - d * d) / s), r = d_before * d_before - y * y;
                        if (y > 0.0 && y < s && r > 0.0) m = min(m, sqrt(r) / ((t_before + y) * disc));
                    }
                    lowest_ = min(lowest_, m);
                    if (lowest_ <= -0.98) return 0.0;
                    d_before = d;
                    t_before = x;
                    a += max(d, 0.3 * wide + 0.05 * t_in.cell);
                }
            }
        }
        if (kind != P_HERE || above > 0.0) d_before = -1.0;
        t += r_go + t_in.cell * 0.001;
        r_climb(above, t);
    }
    float m = clamp(lowest_, -1.0, 1.0);
    return 0.5 + (m * sqrt(1.0 - m * m) + asin(m)) / 3.14159265;       // how much of a disc is on this side of a straight edge
}
#endif
