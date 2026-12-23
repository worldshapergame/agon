// shaders/world/trace.glsl (WS3): rays through the pages: one way for all of them, from the eye, to the sun, to lamps, after a bounce.
// Plan: docs/plans/ws3-pages.md §4. Places are metres from the anchor of core::View, `along` has length 1.
//
//   TraceMet met;
//   if (trace_find(from, along, begin, end, wide, inside, met)) { vec3 n = trace_normal(from + along * met.far, wide * met.far, inside); ... }
//
// `wide`: how wide a ray is at a metre; for the eye a pixel. It needs nothing finer than that. `inside`: the clear recipe the ray goes
// through, 0: air. A ray asks for pages that are missing and takes coarser ones meanwhile, so call these functions from a shader that
// may write (the buffer of the pages is not `readonly`). In a fragment shader, define TRACE_TURN: any number that differs between
// neighbouring pixels.
#ifndef AGON_WORLD_TRACE
#define AGON_WORLD_TRACE
#include "pages.glsl"
layout(binding = AT_POOL) uniform sampler3D trace_pool;
#ifndef TRACE_TURN
#define TRACE_TURN (gl_GlobalInvocationID.x + gl_GlobalInvocationID.y * 3u)
#endif

struct TraceMet {
    float far;                                 // metres along the ray
    float left;                                // so far it still is from there to the surface
    uint recipe;                               // what is there; 0: air, so the ray leaves what it was in
    uint clear;                                // the same, if light goes through it; else 0
};

// ── Where a ray is ──────────────────────────────────────────────────────────────────────

struct TraceIn { uint word; bool page; int level; float size, cell; vec3 at; };        // a page, or a block that is all the same: its word, width in metres; at: where in it, 0 to 1
TraceIn t_in;
bool t_ready = false, t_notes;                 // t_notes: this ray tells which pages are still needed; one in eight does
uint t_now, t_records, t_owners, t_wide;
float t_reach, t_ball;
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
    t_eye = vec3(p_f(P_EYE), p_f(P_EYE + 1u), p_f(P_EYE + 2u));
    t_ball = p_f(P_BALL);
    t_per = 1.0 / vec3(textureSize(trace_pool, 0));
    t_notes = ((TRACE_TURN + t_now) & 7u) == 0u;
}
int t_power(float x) { return (floatBitsToInt(x) >> 23) - 127; }       // x > 0: 2^this <= x < twice that
// The finest level that is needed at a place: its window holds the place, and its cells are not finer than the ray is wide.
int t_level_of(vec3 p, float width) {
    vec3 e = abs(p - t_eye);
    return max(max(t_power(max(e.x, max(e.y, e.z)) * t_reach + 1.0e-9) + 1, t_power(width * 65536.0 + 1.0e-9)), t_first);
}
void t_enter(vec3 p, int level) {
    for (; level < P_LEVELS; level++) {
        uint l = P_LEVEL + uint(level) * P_LEVEL_WORDS;
        float scale = p_f(l + V_SCALE);
        vec3 q = p * scale + vec3(p_f(l + V_PART), p_f(l + V_PART + 1u), p_f(l + V_PART + 2u)), b = floor(q);
        uint at = p_block_word(level, ivec3(b)), word = p_mem[at], kind = word & P_KIND;
        if (kind == P_NOTHING || (word & P_STALE) != 0u) p_ask(at, word, Q_BLOCKS);
        if (kind == P_NOTHING) continue;       // the next coarser one
        t_in.level = level;
        t_in.cell = p_f(l + V_CELL);
        t_in.size = t_in.cell * 64.0;
        t_in.page = false;
        t_in.word = word;
        t_in.at = q - b;
        if (kind != P_HERE) return;
        uint list = word & P_NUMBER;
        if (t_notes && p_mem[t_owners + list * 2u + 1u] != t_now) p_mem[t_owners + list * 2u + 1u] = t_now;
        vec3 g = min(floor(t_in.at * 8.0), 7.0);
        at = p_page_word(list, ivec3(g));
        word = p_mem[at];
        kind = word & P_KIND;
        if (kind == P_NOTHING || (word & P_STALE) != 0u) p_ask(at, word, Q_PAGES);
        if (kind == P_NOTHING) continue;
        t_in.size = t_in.cell * 8.0;
        t_in.page = true;
        t_in.word = word;
        t_in.at = t_in.at * 8.0 - g;
        if (kind == P_HERE && t_notes) { uint r = t_records + (word & P_NUMBER) * R_WORDS + R_SEEN; if (p_mem[r] != t_now) p_mem[r] = t_now; }
        return;
    }
    t_in.word = P_NOTHING;                     // no level knows this place yet, or it is beyond the last one
    t_in.level = P_LEVELS;
}

float t_brick(uint number, vec3 at) {          // cells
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
    uint number = t_in.word & P_NUMBER, more = (t_in.word >> 24) & 3u;
    float d = t_brick(number, at);
    what = 0u;
    if (more == 0u) return inside == 0u ? d : -4.0;
    uint r = t_records + number * R_WORDS + R_MORE;
    for (uint i = 0u; i < more; i++) {
        uint n = p_mem[r + i] & P_NUMBER, recipe = p_mem[t_records + n * R_WORDS + R_RECIPES];
        if (through && inside == 0u) continue;
        float e = t_brick(n, at);
        if (inside == recipe) { what = recipe; return -e; }
        if (e < d) { d = e; what = recipe; }
    }
    return inside == 0u ? d : -4.0;
}

// The distance anywhere, in metres. Close to a surface it is that of the world; far from it, it is not more than that.
float t_distance(vec3 p, float width, uint inside, bool through) {
    vec3 at = t_in.at;
    t_enter(p, t_level_of(p, width));
    uint kind = t_in.word & P_KIND, what;
    if (kind == P_HERE) return t_value(t_in.at, inside, through, what) * t_in.cell;
    if (kind == P_FREE) {
        if (inside != 0u) return -4.0 * t_in.cell;
        vec3 off = (t_in.at - 0.5) * t_in.size;
        if (!t_in.page) return max(p_free_blocks(t_in.word) * t_in.size - length(off), 4.0 * t_in.cell);
        return max(p_free_cells(t_in.word) * t_in.cell + dot(p_unpack(t_in.word >> 9), off), 0.0);     // it grows evenly from the middle on
    }
    if (kind == P_SOLID) return (t_in.word & P_REST) == inside && inside != 0u || through && p_is_clear(t_in.word & P_REST) ? 4.0 * t_in.cell : -4.0 * t_in.cell;
    return 1.0e9;
}

// ── What the picture asks ───────────────────────────────────────────────────────────────

float t_out_of_ball(vec3 from, vec3 along, float t) {          // around the eye there is a ball without any matter
    vec3 v = from + along * t - t_eye;
    float b = dot(v, along), c = dot(v, v) - t_ball * t_ball;
    return c < 0.0 ? t + sqrt(b * b - c) - b : t;
}
const int TRACE_STEPS = 256;

// The next surface along the ray, between `begin` and `end` metres. False: there is none.
bool trace_find(vec3 from, vec3 along, float begin, float end, float wide, uint inside, out TraceMet met) {
    t_setup();
    met = TraceMet(end, 0.0, 0u, 0u);
    vec3 per = 1.0 / mix(along, vec3(1.0e-9), lessThan(abs(along), vec3(1.0e-9)));
    float t = inside == 0u ? t_out_of_ball(from, along, begin) : begin, before = t, had = 0.0, since = t;
    float round_ = (abs(from.x) + abs(from.y) + abs(from.z)) * 2.4e-7;         // places are not known better than that
    vec3 start = vec3(0.0);
    bool in_it = false;
    int back = 0;
    for (int step = 0; step < TRACE_STEPS && t < end; step++) {
        if (!in_it) {
            vec3 p = from + along * t;
            t_enter(p, t_level_of(p, wide * t));
            if ((t_in.word & P_KIND) == P_NOTHING) return false;
            start = t_in.at;
            since = t;
            in_it = true;
        }
        vec3 at = start + along * ((t - since) / t_in.size);
        uint kind = t_in.word & P_KIND, what = 0u;
        if (kind == P_HERE) {
            float v = t_value(at, inside, false, what) * t_in.cell, enough = max(wide * t * 0.25, t_in.cell * 0.004);
            if (v < -enough && had > 0.0 && back < 6) {        // through it: the surface lies between the last place and here
                float to = before + (t - before) * clamp(had / (had - v), 0.02, 0.98);
                in_it = in_it && all(greaterThanEqual(start + along * ((to - since) / t_in.size), vec3(0.0)));
                t = to;
                back++;
                continue;
            }
            if (v < enough) {
                met.far = t;
                met.left = v;
                if (inside == 0u) met.clear = what;
                else if (t_brick(t_in.word & P_NUMBER, at) > 0.5) {            // out of what it was in: into air, or into another clear thing
                    uint r = t_records + (t_in.word & P_NUMBER) * R_WORDS + R_MORE;
                    for (uint i = 0u; i < ((t_in.word >> 24) & 3u); i++) {
                        uint n = p_mem[r + i] & P_NUMBER, recipe = p_mem[t_records + n * R_WORDS + R_RECIPES];
                        if (recipe != inside && t_brick(n, at) < 0.5) met.clear = recipe;
                    }
                    met.recipe = met.clear;
                    return true;
                }
                met.recipe = met.clear != 0u ? met.clear : t_kind_at(t_in.word & P_NUMBER, at);
                return true;
            }
            had = v;
            before = t;
            t += max(v * 0.95, enough);
            at = start + along * ((t - since) / t_in.size);
            in_it = all(greaterThanEqual(at, vec3(0.0))) && all(lessThanEqual(at, vec3(1.0)));
            continue;
        }
        bool open = kind == P_FREE ? inside == 0u : inside != 0u && (t_in.word & P_REST) == inside;
        if (!open) {                           // the surface lay between two places that were looked at
            met.far = t;
            met.recipe = kind == P_FREE ? 0u : t_in.word & P_REST;
            met.clear = p_is_clear(met.recipe) ? met.recipe : 0u;
            return true;
        }
        // To the border of this page or block, or to the end of the ball around its middle that is free.
        vec3 way = mix(-at, 1.0 - at, greaterThan(along, vec3(0.0))) * per;
        float go = max(min(way.x, min(way.y, way.z)), 0.0) * t_in.size;
        if (kind == P_FREE) {
            vec3 off = (at - 0.5) * t_in.size;
            float r = t_in.page ? p_free_cells(t_in.word) * t_in.cell : p_free_blocks(t_in.word) * t_in.size, b = dot(off, along), c = b * b - dot(off, off) + r * r;
            if (c > 0.0) go = max(go, sqrt(c) - b);
        }
        before = t;
        had = t_in.cell * 0.01;
        t += go + t_in.size * 1.0e-4 + round_ + t * 2.4e-7;
        in_it = false;
    }
    return false;
}

// How far a whole beam goes before anything can be in it: `begin` or more. wide: its radius at a metre.
float trace_clear_way(vec3 from, vec3 along, float begin, float end, float wide) {
    t_setup();
    float t = t_out_of_ball(from, along, begin);
    for (int step = 0; step < 96 && t < end; step++) {
        vec3 p = from + along * t;
        float width = wide * t, d;
        t_enter(p, t_level_of(p, width));
        uint kind = t_in.word & P_KIND, what;
        if (kind == P_HERE) d = t_value(t_in.at, 0u, false, what) * t_in.cell;
        else if (kind == P_FREE) {
            float off = length(t_in.at - 0.5) * t_in.size;
            d = t_in.page ? p_free_cells(t_in.word) * t_in.cell - off : max(p_free_blocks(t_in.word) * t_in.size - off, 4.0 * t_in.cell);
        } else return t;                       // solid, or not known
        float free = d - width;
        if (free < 0.05 * width + 0.02 * t_in.cell) return t;
        t += free / (1.0 + wide);
    }
    return min(t, end);
}

// Away from the surface at `p`, to the side the ray comes from. width: of the ray there, in metres.
vec3 trace_normal(vec3 p, float width, uint inside) {
    t_setup();
    int level = max(t_level_of(p, width), 0);
    float e = max(width * 0.5, 0.6 * p_f(P_LEVEL + uint(min(level, P_LEVELS - 1)) * P_LEVEL_WORDS + V_CELL));
    const vec3 CORNER[4] = vec3[4](vec3(1, -1, -1), vec3(-1, -1, 1), vec3(-1, 1, -1), vec3(1, 1, 1));
    vec3 n = vec3(0.0);
    for (int i = 0; i < 4; i++) n += CORNER[i] * t_distance(p + CORNER[i] * e, width, inside, false);
    float long_ = dot(n, n);
    return long_ > 0.0 ? n / sqrt(long_) : vec3(0.0, 1.0, 0.0);
}
uint trace_recipe(vec3 p, float width) {       // what is there, on a surface or in matter; 0: air
    t_setup();
    t_enter(p, t_level_of(p, width));
    uint kind = t_in.word & P_KIND;
    return kind == P_HERE ? t_kind_at(t_in.word & P_NUMBER, t_in.at) : kind == P_SOLID ? t_in.word & P_REST : 0u;
}

// Which share of a round light is seen from here: its middle lies along `along`, its radius is the angle `disc`. One ray, without
// luck: on its way to the middle it keeps how near anything comes, beside how wide the light's cone is there. through: what is
// clear does not stand in the way.
float trace_open(vec3 from, vec3 along, float begin, float end, float disc, bool through) {
    t_setup();
    float t = begin, lowest = 1.0, d_before = -1.0, t_before = t;
    for (int step = 0; step < 128 && t < end; step++) {
        vec3 p = from + along * t;
        float wide = max(t * disc, 1.0e-6);
        float d = t_distance(p, wide * 0.3, 0u, through);      // 4 cells have to be wider than the cone
        if (d >= 1.0e9) break;
        float m = d / wide, s = t - t_before;
        // Between two places that were looked at, an edge can be nearer than from both: where two circles around them meet.
        if (d > 0.0 && d_before > 0.0 && s > 0.0) {
            float y = 0.5 * (s + (d_before * d_before - d * d) / s), q = d_before * d_before - y * y;
            if (y > 0.0 && y < s && q > 0.0) m = min(m, sqrt(q) / ((t_before + y) * disc));
        }
        lowest = min(lowest, m);
        if (lowest <= -0.98) return 0.0;
        d_before = d;
        t_before = t;
        float go = d;
        if ((t_in.word & P_KIND) == P_FREE) go = max(go, (t_in.page ? p_free_cells(t_in.word) * t_in.cell : p_free_blocks(t_in.word) * t_in.size) - length(t_in.at - 0.5) * t_in.size);
        t += max(go, 0.3 * wide + 0.05 * t_in.cell);
    }
    float m = clamp(lowest, -1.0, 1.0);
    return 0.5 + (m * sqrt(1.0 - m * m) + asin(m)) / 3.14159265;       // how much of a disc is on this side of a straight edge
}
#endif
