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
// In open air a ray looks at coarser and coarser levels and leaps; it goes finer only where a surface is near. So air costs next to
// nothing, neither steps nor pages. Where edits lie that a level is too coarse for, it takes levels up to TRACE_UP coarser than it needs.
#ifndef AGON_WORLD_TRACE
#define AGON_WORLD_TRACE
#include "pages.glsl"
layout(binding = AT_POOL) uniform sampler3D trace_pool;
#ifndef TRACE_TURN
#define TRACE_TURN (gl_GlobalInvocationID.x + gl_GlobalInvocationID.y * 3u)
#endif
const int TRACE_STEPS = 160, TRACE_UP = 3;     // 3: what is two pixels thick is still in the world of that level
const float TRACE_FINE = 0.3;                  // a surface may be off by so much of a ray's width: then no finer page is needed

struct TraceMet {
    float far;                                 // metres along the ray
    float left;                                // so far it still is from there to the surface
    uint recipe;                               // what is there; 0: air, so the ray leaves what it was in
    uint clear;                                // the same, if light goes through it; else 0
};

// ── One place on one level ──────────────────────────────────────────────────────────────
// From here on places count from the eye: so everything near it is exact, wherever the anchor lies.

struct TraceIn { uint word; bool page; int level; float size, cell; vec3 at; };        // a page, or a block that is all the same: its word, width in metres; at: where in it, 0 to 1
TraceIn t_in;
bool t_ready = false, t_notes;                 // t_notes: this ray asks for what is missing and tells what is still needed; one in eight does
uint t_now, t_records, t_owners, t_wide;
float t_reach, t_ball, t_sharp;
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
#endif
// What this level knows about a place; P_NOTHING: not yet. ask: then somebody has to find out: T_ASK, or before everything else: T_FIRST.
const uint T_NOT = 0u, T_ASK = 1u, T_FIRST = 2u;
uint t_look(vec3 q, int level, uint ask) {
#ifdef TRACE_COUNT
    t_looks++;
#endif
    if (level >= P_LEVELS) return P_NOTHING;
    uint l = P_LEVEL + uint(level) * P_LEVEL_WORDS;
    vec3 g = q * p_f(l + V_SCALE) + vec3(p_f(l + V_PART), p_f(l + V_PART + 1u), p_f(l + V_PART + 2u)), b = floor(g);
    uint at = p_block_word(level, ivec3(b)), word = p_mem[at], kind = word & P_KIND;
    if (t_notes && (kind == P_NOTHING ? ask != T_NOT : (word & P_STALE) != 0u)) p_ask(at, word, ask == T_FIRST ? Q_BLOCKS_NOW : Q_BLOCKS);
    t_in.level = level;
    t_in.cell = p_f(l + V_CELL);
    t_in.size = t_in.cell * 64.0;
    t_in.page = false;
    t_in.word = word;
    t_in.at = g - b;
    if (kind != P_HERE) return kind;
    uint list = word & P_NUMBER;
    if (t_notes && p_mem[t_owners + list * 2u + 1u] != t_now) p_mem[t_owners + list * 2u + 1u] = t_now;
    vec3 c = min(floor(t_in.at * 8.0), 7.0);
    at = p_page_word(list, ivec3(c));
    word = p_mem[at];
    kind = word & P_KIND;
    if (t_notes && (kind == P_NOTHING ? ask != T_NOT : (word & P_STALE) != 0u)) p_ask(at, word, ask == T_FIRST ? Q_PAGES_NOW : Q_PAGES);
    t_in.size = t_in.cell * 8.0;
    t_in.page = true;
    t_in.word = word;
    t_in.at = t_in.at * 8.0 - c;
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
void t_climb(int by) { t_level = min(t_level + by, P_LEVELS - 1); }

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
// Through a free page or block: to its border, or to the end of the ball around its middle that is free. In metres.
float t_leap(vec3 at, vec3 along, vec3 per) {
    vec3 way = mix(-at, 1.0 - at, greaterThan(along, vec3(0.0))) * per;
    float go = max(min(way.x, min(way.y, way.z)), 0.0) * t_in.size;
    if ((t_in.word & P_KIND) != P_FREE) return go;
    vec3 off = (at - 0.5) * t_in.size;
    float r = t_in.page ? p_page_sure(t_in.word) * t_in.cell : p_free_blocks(t_in.word) * t_in.size, b = dot(off, along), c = b * b - dot(off, off) + r * r;
    return c > 0.0 ? max(go, sqrt(c) - b) : go;
}

// The next surface along the ray, between `begin` and `end` metres. False: there is none.
bool trace_find(vec3 from, vec3 along, float begin, float end, float wide, uint inside, out TraceMet met) {
    t_setup();
    met = TraceMet(end, 0.0, 0u, 0u);
    vec3 o = from - t_eye, per = 1.0 / mix(along, vec3(1.0e-9), lessThan(abs(along), vec3(1.0e-9)));
    float t = inside == 0u ? t_out_of_ball(o, along, begin) : begin, before = t, had = 0.0;
    float round_ = (abs(o.x) + abs(o.y) + abs(o.z)) * 2.4e-7;  // places are not known better than that
    int back = 0;
    t_level = P_LEVELS;
    t_in.word = P_NOTHING;
    for (int step = 0; step < TRACE_STEPS && t < end; step++) {
        float d;
        uint what, kind = t_near(o + along * t, wide * t, 0.0, inside, false, d, what);
#ifdef TRACE_COUNT
        t_ended = kind == P_NOTHING ? -t : t;
        if (t_logged < TRACE_STEPS) t_log[t_logged++] = vec4(t, float(t_in.level) + (t_final ? 100.0 : 0.0), float(kind >> 28) + (t_in.page ? 10.0 : 0.0) + (kind == P_HERE ? float((t_in.word >> 20) & 15u) * 0.01 : 0.0), d / t_in.cell);
#endif
        if (kind == P_NOTHING) return false;
        if (kind != P_HERE) {
            if (d < 0.0) {                     // the surface lay between two places that were looked at
                met.far = t;
                met.recipe = kind == P_FREE ? 0u : t_in.word & P_REST;
                met.clear = p_is_clear(met.recipe) ? met.recipe : 0u;
                return true;
            }
            before = t;
            had = t_in.cell * 0.01;
            t += t_leap(t_in.at, along, per) + t_in.cell * 0.001 + round_ + t * 2.4e-7;
            t_climb(t_in.page ? 1 : 2);
            continue;
        }
        if (!t_final) {                        // near enough to go on from here, too far to look closer
            before = t;
            had = d - t_margin;
            t += d - t_margin;
            if (d > 3.0 * t_in.cell) t_climb(1);
            continue;
        }
        // The level that counts: along the ray through this page, as far as it goes.
        vec3 start = t_in.at;
        float since = t, cell = t_in.cell, size = t_in.size, v = d, last = t + t_leap(start, along, per);
        // If the surface in here is nearly flat, two places say whether the ray meets it.
        float n = (last - t) / cell, bend = p_page_error(t_in.word) * cell * n * n, enough = max(wide * t * 0.25, cell * 0.004);
        uint what_last;
        if (v > enough && bend < cell) {
            float out_ = t_value(clamp(start + along * ((last - t) / size), 0.0, 1.0), inside, false, what_last) * cell;
            if (min(v, out_) > bend + enough) { v = out_; t = last; }
            else if (out_ < 0.0 && bend < 0.25 * cell) { had = v; before = t; v = out_; t = last; what = what_last; }
        }
        for (; step < TRACE_STEPS; step++) {
            enough = max(wide * t * 0.25, cell * 0.004);
            if (v < -enough && had > 0.0 && back < 6) {        // through it: the surface lies between the last place and here
                t = before + (t - before) * clamp(had / (had - v), 0.02, 0.98);
                back++;
                if (t < since) break;          // that is in the page before
                v = t_value(clamp(start + along * ((t - since) / size), 0.0, 1.0), inside, false, what) * cell;
                continue;
            }
            if (v < enough || step == TRACE_STEPS - 1) {       // out of steps so close to a surface: as good as met
                vec3 at = clamp(start + along * ((t - since) / size), 0.0, 1.0);
                met.far = t;
                met.left = v;
                if (inside == 0u) met.clear = what;
                else if (t_brick(t_in.word & P_BRICK, at) > 0.5) {             // out of what it was in: into air, or into another clear thing
                    uint r = t_records + (t_in.word & P_BRICK) * R_WORDS + R_MORE;
                    for (uint i = 0u; i < ((t_in.word >> 24) & 3u); i++) {
                        uint n = p_mem[r + i] & P_BRICK, recipe = p_mem[t_records + n * R_WORDS + R_RECIPES];
                        if (recipe != inside && t_brick(n, at) < 0.5) met.clear = recipe;
                    }
                    met.recipe = met.clear;
                    return true;
                }
                met.recipe = met.clear != 0u ? met.clear : t_kind_at(t_in.word & P_BRICK, at);
                return true;
            }
            had = v;
            before = t;
            if (t >= last) break;
            // A long step, and back to a short one if the free balls around both places do not touch: then something could lie between them.
            float to = min(t + max(v * 1.8, enough), last);
            v = t_value(clamp(start + along * ((to - since) / size), 0.0, 1.0), inside, false, what) * cell;
            if (v + had < to - t && to - t > enough) {
                to = min(t + max(had * 0.95, enough), last);
                v = t_value(clamp(start + along * ((to - since) / size), 0.0, 1.0), inside, false, what) * cell;
            }
            t = to;
        }
        if (t >= last) t = last + cell * 0.001 + round_ + t * 2.4e-7;
        if (had > 2.5 * cell) t_climb(1);
    }
    if (t >= end || (t_in.word & P_KIND) != P_HERE) return false;
    met.far = t;                               // out of steps beside a surface: it skims over it, so that is what one sees there. Never a hole
    met.recipe = t_kind_at(t_in.word & P_BRICK, clamp(t_in.at, 0.0, 1.0));
    met.clear = p_is_clear(met.recipe) ? met.recipe : 0u;
    return true;
}

// How far a whole beam goes before anything can be in it: `begin` or more. wide: its radius at a metre.
float trace_clear_way(vec3 from, vec3 along, float begin, float end, float wide) {
    t_setup();
    vec3 o = from - t_eye;
    float t = t_out_of_ball(o, along, begin);
    t_level = P_LEVELS;
    for (int step = 0; step < 64 && t < end; step++) {
        float width = wide * t, d;
        uint what, kind = t_near(o + along * t, width * 0.5, width, 0u, false, d, what);
        if (kind == P_NOTHING || kind == P_SOLID) return t;
        if (kind == P_FREE) {
            vec3 off = abs(t_in.at - 0.5);
            float border = (0.5 - max(off.x, max(off.y, off.z))) * t_in.size;
            d = max(border, (t_in.page ? p_page_sure(t_in.word) * t_in.cell : p_free_blocks(t_in.word) * t_in.size) - length(off) * t_in.size);
            t_climb(t_in.page ? 1 : 2);
        } else if (!t_final) d -= t_margin;
        float free = d - width;
        if (free < 0.05 * width + 0.02 * t_in.cell) {
            if (t_level <= t_level_of(o + along * t, width * 0.5)) return t;
            t_level--;                         // a border is near, not a surface: a finer level may know more
            continue;
        }
        t += free / (1.0 + wide);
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
    float t = begin, lowest = 1.0, d_before = -1.0, t_before = t;
    for (int step = 0; step < 96 && t < end; step++) {
        float wide = max(t * disc, 1.0e-6), d;
        uint what, kind = t_near(o + along * t, max(wide * 0.3, begin), wide, 0u, through, d, what);           // 4 cells have to be wider than the cone
#ifdef TRACE_COUNT
        if (t_logged < TRACE_STEPS) t_log[t_logged++] = vec4(-t, float(t_in.level) + (t_final ? 100.0 : 0.0), float(kind >> 28) + (t_in.page ? 10.0 : 0.0) + (kind == P_HERE ? float((t_in.word >> 20) & 15u) * 0.01 : 0.0), d / t_in.cell);
#endif
        if (kind == P_NOTHING) break;
        float m = d / wide, s = t - t_before;
        // Between two places that were looked at, an edge can be nearer than from both: where two circles around them meet.
        if (d > 0.0 && d_before > 0.0 && s > 0.0) {
            float y = 0.5 * (s + (d_before * d_before - d * d) / s), q = d_before * d_before - y * y;
            if (y > 0.0 && y < s && q > 0.0) m = min(m, sqrt(q) / ((t_before + y) * disc));
        }
        lowest = min(lowest, m);
        if (lowest <= -0.98) return 0.0;
        d_before = kind == P_FREE ? -1.0 : d;
        t_before = t;
        float go = d;
        if (kind == P_FREE) { go = t_leap(t_in.at, along, per) + t_in.cell * 0.001; t_climb(t_in.page ? 1 : 2); }
        else if (!t_final) go = d - t_margin;
        t += max(go, 0.3 * wide + 0.05 * t_in.cell);
    }
    float m = clamp(lowest, -1.0, 1.0);
    return 0.5 + (m * sqrt(1.0 - m * m) + asin(m)) / 3.14159265;       // how much of a disc is on this side of a straight edge
}
#endif
