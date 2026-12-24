// shaders/world/trace.glsl (WS3): rays through the pages: one way for all of them, from the eye, to the sun, to lamps, after a bounce.
// Plan: docs/plans/ws3-pages.md §4. Places are metres from the anchor of core::View, `along` has length 1.
//
//   TraceMet met;
//   if (trace_find(from, along, begin, end, wide, inside, met)) { vec3 n = trace_normal(from, along, met.far, wide * met.far, inside); ... }
//
// `wide`: how wide a ray is at a metre; for the eye a pixel. It needs nothing finer than that. `inside`: the clear recipe the ray goes
// through, 0: air. A ray asks for pages that are missing and takes coarser ones meanwhile, so call these functions from a shader that
// may write (the buffer of the pages is not `readonly`). Through water or glass: call `trace_find` again with inside = met.clear and
// begin = met.next, until met.clear is 0 and met.recipe is not. In a fragment shader, define TRACE_TURN: any number that differs between
// neighbouring pixels.
//
// Every cell has one material, and far away a cell is about two pixels wide: so borders of materials are made of small squares. Whoever takes the mean
// of many frames defines TRACE_LUCK: three random numbers from 0 to 1, others for every pixel and frame. Then a pixel takes one of the eight cells around
// it, a near one more often, and the mean is the exact blend of them. It costs nothing else.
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
#ifndef TRACE_LUCK
#define TRACE_LUCK 0.5                         // or a vec3 from 0 to 1, another one for every pixel and frame: see above
#endif
const int TRACE_STEPS = 96, TRACE_UP = 1;      // where edits lie that are too small for a level, a ray takes this much coarser ones than it needs: then what is two to four of its widths thick is always there
const int TRACE_BEGIN = 2;                     // so much coarser than it needs a ray begins, if it does not begin at a surface
#ifndef T_TRY
#define T_TRY(which, usual) (usual)            // tests try other values
#endif
const float TRACE_FINE = 0.3;                  // a surface may be off by so much of a ray's width: then no finer page is needed

struct TraceMet {
    float far;                                 // metres along the ray
    float left;                                // so far it still is from there to the surface
    uint recipe;                               // what is there; 0: air, so the ray leaves what it was in
    uint clear;                                // the same, if light goes through it; else 0
    float next;                                // where a ray that goes on behind this surface begins, metres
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
int t_dust() {                                 // the level that shows the largest thing which is too small for the page or block of the last look
    uint kind = t_in.word & P_KIND;
    if ((t_in.word & (kind == P_FREE ? P_DUSTY : P_DUSTY_BAKED)) == 0u) return -100;           // nearly always
    uint n = p_dust(t_in.word, t_in.plate, t_in.page);
    return n == 0u ? -100 : t_in.level - int(n);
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
uint t_look(vec3 q, int level, uint ask) {     // level: below P_LEVELS
    uint l = P_LEVEL + uint(level) * P_LEVEL_WORDS;
    float pages = p_f(l + V_PAGES);
    // The page, counted on the ring of 32 blocks. Adding 1.5 x 2^23 leaves a decimal no room for a fraction: its lowest bits are then the whole number.
    // So the multiplying units do what the slower units for whole numbers would do.
    precise vec3 g = q * pages + vec3(p_f(l + V_RING), p_f(l + V_RING + 1u), p_f(l + V_RING + 2u)), whole = g - 0.5 + 12582912.0, f = whole - 12582912.0;
    uvec3 i = floatBitsToUint(whole);
    uint at = P_WINDOWS + (uint(level) << 15) + (((i.z & 248u) << 7) | ((i.y & 248u) << 2) | ((i.x >> 3) & 31u)), word = p_mem[at], kind = word & P_KIND;
#ifdef TRACE_COUNT
    if (t_looks < TRACE_LINES) t_lines[t_looks] = uvec2((at >> 4) | (uint(level) << 27), 0u);
    t_looks++;
#endif
    if (t_notes && (kind == P_NOTHING ? ask != T_NOT : (word & P_STALE) != 0u)) p_ask(at, word, ask == T_FIRST ? Q_BLOCKS_NOW : Q_BLOCKS);
    t_in.level = level;
    t_in.cell = 0.125 / pages;
    t_in.at = g - f;
    if (kind != P_HERE) {
        t_in.size = t_in.cell * 64.0;
        t_in.page = false;
        t_in.word = word;
        t_in.at = (vec3(i & 7u) + t_in.at) * 0.125;
        return kind;
    }
    uint list = word & P_NUMBER;
    if (t_notes && p_mem[t_owners + list * 2u + 1u] != t_now) p_mem[t_owners + list * 2u + 1u] = t_now;
    at = P_AT_LISTS + (list << 10) + (((i.x & 7u) << 1) | ((i.y & 7u) << 4) | ((i.z & 7u) << 7));
#ifdef TRACE_COUNT
    if (t_looks <= TRACE_LINES) t_lines[t_looks - 1].y = at >> 4;
#endif
    uvec2 both = p_pair[at >> 1];
    word = both.x;
    kind = word & P_KIND;
    t_in.plate = both.y;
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
uint t_kind_at(uint number, vec3 at) {         // the recipe at the nearest place that is stored, or, with TRACE_LUCK, at one of the eight around it
    uvec3 g = uvec3(clamp(at * 8.0 + TRACE_LUCK, 0.0, 8.0));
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
        if (t_level >= P_LEVELS) return P_NOTHING;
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
            continue;
        }
        if (t_level > top && !up && t_dust() >= top) {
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
// Above `t_top` there is no matter at all. From where on, and up to where, can a ray meet something? falls: how much it goes down in a metre; a
// beam: its steepest part.
void t_below_top(float height, float falls, inout float t, inout float end) {              // height: of its beginning, from the eye
    if (height > t_top) { if (falls > 0.0) t = max(t, (height - t_top) / falls); else end = t; }
    else if (falls < 0.0) end = min(end, (t_top - height) / -falls);
}
// ── Along a ray ─────────────────────────────────────────────────────────────────────────

vec3 r_from, r_along, r_per, r_ahead;           // the ray: from the eye; 1 / along; 1 where it goes to the larger side
float r_near;                                  // how far from the eye it begins, at most
int r_level, r_least, r_known, r_way;          // the level it looks at next; no finer one is there up to r_till; the last coarser page it came from; 1: it looks for finer ones, 2: for coarser ones, because nobody knows the place
float r_till, r_known_till, r_go;              // metres along the ray; r_go: to the border of the page
void r_start(vec3 o, vec3 along, int coarser) {                // coarser: how much, than it needs, it begins
    r_from = o;
    r_along = along;
    r_per = 1.0 / mix(along, vec3(1.0e-9), lessThan(abs(along), vec3(1.0e-9)));
    r_ahead = step(vec3(0.0), r_per);
    vec3 e = abs(o);
    r_near = max(e.x, max(e.y, e.z));
    r_level = -1 - coarser;
    r_least = 0;
    r_known = -1;
    r_way = 0;
    r_till = 0.0;
    r_known_till = 0.0;
}
void r_deeper(float t) { r_known = r_level; r_known_till = t + r_go; r_level -= int(T_TRY(3, 1.0)); }
// Where the ray is between the two planes of the plate, in metres from here. wide: so far around the ray it counts as well.
struct Between { float enter, leave, thick; int side; float above; };  // thick: of the plate, in metres; side: 1: the ray begins above it, -1: below, 0: inside; above: cells from it to the ray where it leaves the page
Between r_between(float wide) {
    vec3 up = p_plate_up(t_in.plate);
    vec2 ends = p_plate_ends(t_in.plate) + vec2(-wide, wide) / t_in.cell;
    float h = dot(up, t_in.at * 8.0 - 4.0), rise = dot(up, r_along), per = t_in.cell / (abs(rise) < 1.0e-6 ? 1.0e-6 : rise);
    vec2 way = (ends - h) * per;
    Between b;
    b.enter = max(min(way.x, way.y), 0.0);
    b.leave = min(max(way.x, way.y), r_go);
    b.thick = (ends.y - ends.x) * t_in.cell / length(up);      // the three parts of `up` are 1 together, so its length is less than 1
    b.side = ends.y < ends.x || h > ends.y ? 1 : h < ends.x ? -1 : 0;
    if (ends.y < ends.x) b.leave = -1.0;
    h += rise * r_go / t_in.cell;
    b.above = ends.y < ends.x ? 0.5 : max(h - ends.y, ends.x - h);
    return b;
}
// In something free with dust: how far it is to the first of its 8 parts where that lies, in metres; r_go: the ray meets none.
float r_to_dust() {
    uint parts = (t_in.page ? t_in.plate >> 4 : t_in.word >> 16) & 255u;
    bvec3 far = greaterThan(t_in.at, vec3(0.5));
    uint at = (far.x ? 1u : 0u) | (far.y ? 2u : 0u) | (far.z ? 4u : 0u);
    vec3 way = (0.5 - t_in.at) * r_per * t_in.size;            // to the three planes between the parts
    way = mix(way, vec3(r_go), lessThanEqual(way, vec3(0.0)));
    float a = 0.0;
    for (int i = 0; i < 4 && a < r_go; i++) {
        if (((parts >> at) & 1u) != 0u) return a;
        a = min(way.x, min(way.y, way.z));
        if (way.x == a) { at ^= 1u; way.x = r_go; } else if (way.y == a) { at ^= 2u; way.y = r_go; } else { at ^= 4u; way.z = r_go; }
    }
    return r_go;
}
// Looks at the place `t` metres along the ray. False: nobody knows it yet on this level, look again; or, when r_level is P_LEVELS, on none.
bool r_look(inout float t, float width, out uint kind, out int lowest) {
    // The finest level whose window reaches so far, or whose cells are as wide as the ray: as `t_level_of`, from one number.
    lowest = max(t_power(max(width * t_sharp, (r_near + t) * (2.0 * t_reach)) + 1.0e-9), max(t_first, t < r_till ? r_least : 0));
    r_level = r_level < 0 ? min(lowest - 1 - r_level, P_LEVELS - 1) : clamp(r_level, lowest, P_LEVELS - 1);
    kind = t_look(r_from + r_along * t, r_level, r_way == 0 ? T_ASK : r_way == 1 ? T_NOT : T_FIRST);
    if (kind == P_NOTHING) {
        vec3 way = (r_ahead - t_in.at) * r_per;
        r_go = (max(min(way.x, min(way.y, way.z)), 0.0) + 0.001) * t_in.size;
        if (r_known_till > t) {                // finer ones are still on the way: the coarser one stands in, but only where this one is missing. The next can be there, with something in it that the coarser one does not show
            r_till = min(t + r_go, r_known_till);
            r_least = r_level = r_known;
            return false;
        }
        if (r_way == 0) { r_way = 1; r_known = r_level; }
        if (r_way == 1 && r_level > lowest) { r_level--; return false; }
        r_level = r_way == 1 ? r_known + 1 : r_level + 1;      // then coarser ones than it began with
        r_way = 2;
        return false;
    }
    vec3 way = (r_ahead - t_in.at) * r_per;
    float missing = r_go;                      // here the next finer one is missing
    r_go = max(min(way.x, min(way.y, way.z)), 0.0) * t_in.size;
    bool dusty = (t_in.word & (kind == P_FREE ? P_DUSTY : P_DUSTY_BAKED)) != 0u;
    if (r_way == 2) { r_least = r_level; r_till = t + (kind == P_HERE || dusty ? min(missing, r_go) : r_go); }
    if (t < r_till) r_go = min(r_go, r_till - t);
    r_way = 0;
    if (dusty && t_dust() >= lowest + TRACE_UP) {              // something can be here that this level is too coarse for
        uint out_ = (t_in.word >> 18) & 3u;
        float a = 0.0;
        if (kind == P_FREE) a = r_to_dust();
        else if (out_ < 3u) { Between b = r_between(float(out_) * t_in.cell); a = b.enter < b.leave ? b.enter : r_go; }
        if (a < r_go) { r_deeper(t); if (a > 0.0) t += a + t_in.cell * 0.001; return false; }
    }
    return true;
}
void r_climb(float above, float t) {          // t: where the ray goes on
    if (t < r_known_till) return;              // still in the coarser page that said: look closer
    r_level += above > T_TRY(2, 4.0) ? 2 : above > T_TRY(1, 1.0) ? 1 : 0;
}

// Is there matter just below a surface that is `v` metres away? Where a cut ends exactly at a surface, the value is 0 in the middle of the open
// air. A ray that comes close to such a place goes on: without this, a door as thick as its wall is filled with a skin.
bool t_behind(vec3 at, float v) {
    uint what;
    return t_value(clamp(at - p_plate_up(t_in.plate) * ((max(v, 0.0) + 0.25 * t_in.cell) / t_in.size), 0.0, 1.0), 0u, false, what) < 0.0;
}

// The next surface along the ray, between `begin` and `end` metres. False: there is none.
bool trace_find(vec3 from, vec3 along, float begin, float end, float wide, uint inside, out TraceMet met) {
    t_setup();
    met = TraceMet(end, 0.0, 0u, 0u, end);
    vec3 o = from - t_eye;
    float t = inside == 0u ? t_out_of_ball(o, along, begin) : begin;
    float round_ = (abs(o.x) + abs(o.y) + abs(o.z)) * 2.4e-7;  // places are not known better than that
    if (inside == 0u) t_below_top(o.y, -along.y, t, end);
    uint kind = P_NOTHING;
    r_start(o, along, int(T_TRY(0, float(TRACE_BEGIN))));
    for (int step_ = 0; step_ < TRACE_STEPS && t < end; step_++) {
        float width = wide * t;
        int lowest;
        bool sure = r_look(t, width * exp2(max(float(step_) - T_TRY(4, 24.0), 0.0) * T_TRY(5, 0.0625)), kind, lowest);             // one that skims over ground for long takes coarser and coarser pages, so it always arrives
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
            Between b = r_between(0.0);
            bool finest = r_level <= lowest || p_page_error(t_in.word) * cell < TRACE_FINE * width;
            above = b.above;
            vec3 start = t_in.at, slope = along / t_in.size;
            float enough = max(width * 0.25, cell * 0.004);
            float real = -0.02 * cell;         // light goes past a glass that it nearly touches, and through two that touch: with clear matter only what is really beyond the surface counts
            if (b.enter >= b.leave) {
                if (b.side < 0 && t_value(start, inside, false, what) < -0.001) {      // below the plate can be matter: then the surface lies behind the ray, between two pages
                    if (!finest) { r_deeper(t); continue; }
                    there = true;
                }
            } else if (!finest) { r_deeper(t); t += b.enter; continue; }
            else {
                // Here distances count. Both ends of the way through the plate say whether the ray meets the surface, if that cannot leave the
                // line between them by much: as much as the page bends, and not more than the plate is thick.
                a = b.enter;
                v = t_value(clamp(start + slope * a, 0.0, 1.0), inside, false, what) * cell;
                there = v < real || v < enough && inside == 0u && what == 0u && t_behind(start + slope * a, v);
                if (!there) {
                    // How the page bends is only known up to 1.5 cells beside a surface. A plate thicker than twice that can hold both sides of a wall, with air
                    // at both ends of the way: then nothing is sure, and the ray goes on in steps.
                    float n = (b.leave - a) / cell, off = b.thick > 3.0 * cell ? b.thick : min(p_page_error(t_in.word) * cell * n * n, b.thick), before = a, had = v;
                    uint what_last;
                    float last = t_value(clamp(start + slope * b.leave, 0.0, 1.0), inside, false, what_last) * cell;
                    bool even = off < max(0.4 * width, 0.25 * cell);
                    if ((last > (inside == 0u && what_last == 0u ? 0.0 : real) || last > real && !t_behind(start + slope * b.leave, last)) && (even || min(v, last) > off + enough)) a = b.leave;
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
                            if (v < real || v < enough && inside == 0u && what == 0u && t_behind(start + slope * a, v)) { if (v >= -enough) { there = true; break; } last = v; b.leave = a; what_last = what; through = true; }
                        }
                        if (!there && a < b.leave) { r_go = a; above = 0.0; }          // not through yet: goes on from there
                    }
                }
            }
        }
        if (there) {
            vec3 at = clamp(t_in.at + along * (a / t_in.size), 0.0, 1.0);
            t_level = t_in.level;
            met.far = t + a;
            met.left = v;
            met.next = met.far + max(v, 0.0) + max(width, 0.15 * cell);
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
    met.next = t + wide * t;
    met.far = t;                               // out of steps beside a surface: it skims over it, so that is what one sees there. Never a hole
    uint what = 0u;
    if (((t_in.word >> 24) & 3u) != 0u) t_value(clamp(t_in.at, 0.0, 1.0), inside, false, what);
    met.recipe = what != 0u ? what : t_kind_at(t_in.word & P_BRICK, clamp(t_in.at, 0.0, 1.0));
    met.clear = p_is_clear(met.recipe) ? met.recipe : 0u;
    return true;
}

// How far a whole beam goes before anything can be in it: `begin` or more. wide: its radius at a metre.
float trace_clear_way(vec3 from, vec3 along, float begin, float end, float wide) {
    t_setup();
    vec3 o = from - t_eye;
    float t = t_out_of_ball(o, along, begin);
    t_below_top(o.y, wide - along.y, t, end);
    r_start(o, along, int(T_TRY(0, float(TRACE_BEGIN))));
    for (int step_ = 0; step_ < 48 && t < end; step_++) {
        uint kind;
        int lowest;
        if (!r_look(t, wide * t, kind, lowest)) { if (r_level >= P_LEVELS) return t; continue; }
        if (kind == P_SOLID) return t;
        if (t_dust() > lowest - 3) { if (r_level <= lowest) return t; r_deeper(t); continue; }             // the rays after this beam are up to 8 times as thin
        float above = t_in.page ? 2.0 : 5.0;
        if (kind == P_HERE) {                  // a plate knows of what lies up to 1.5 cells beside its page, and the beam is not wider than that
            Between b = r_between((t + r_go) * wide);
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

// From where on nothing stands between a small part of the picture and a round light: metres from its middle along `along`; `end`: somewhere
// all the way. One ray for 8 x 8 pixels: `from` is the middle of the places they see, `round_` the radius of a ball around these. Then the
// ray of each pixel ends there (`trace_open`, end). What its last half would find out again and again is found out once.
float trace_open_from(vec3 from, float round_, vec3 along, float begin, float end, float disc) {
    t_setup();
    vec3 o = from - t_eye;
    float t = begin, last = begin;
    t_below_top(o.y - round_, -along.y, t, end);
    r_start(o, along, int(T_TRY(0, float(TRACE_BEGIN))));
    for (int step_ = 0; step_ < 48 && t < end; step_++) {
        uint kind;
        int lowest;
        if (!r_look(t, max(round_ + t * disc, begin), kind, lowest)) { if (r_level >= P_LEVELS) return end; continue; }
        float above = t_in.page ? 2.0 : 5.0;
        if (t_dust() >= max(t_power(max(max(t * disc, begin) * t_sharp, (r_near + t) * (2.0 * t_reach)) + 1.0e-9), t_first)) {       // the ray of a pixel would see it
            if (r_level > lowest) { r_deeper(t); continue; }
            last = t + r_go;
        } else if (kind == P_SOLID) last = t + r_go;
        else if (kind == P_HERE) {
            Between b = r_between(round_ + (t + r_go) * disc);
            above = b.above;
            if (b.side < 0 || b.enter < b.leave) {
                if (r_level > lowest) { r_deeper(t); if (b.side >= 0) t += b.enter; continue; }
                last = t + (b.side < 0 ? r_go : b.leave);      // from here on it is free again
            }
        }
        t += r_go + t_in.cell * 0.001;
        r_climb(above, t);
    }
    return t < end ? end : min(last + 0.001 * round_, end);
}

// Away from the surface, to the side the ray comes from. width: of the ray there, in metres. through: only what light does not go through counts.
vec3 t_normal(vec3 q, float width, uint inside, bool through) {
    float d;
    uint what;
    if (t_near(q, width, 1.0e30, inside, through, d, what) != P_HERE) return vec3(0.0);
    // The finest level that is there. All four places are moved into its page if one would lie beside it, by half a cell at most: the pages next to
    // it can be free, and then know only roughly how far the surface is.
    TraceIn here = t_in;
    float e = max(width * 0.5, 0.6 * here.cell) / here.size;
    vec3 middle = clamp(here.at, vec3(min(e, 0.5)), vec3(max(1.0 - e, 0.5)));
    const vec3 CORNER[4] = vec3[4](vec3(1, -1, -1), vec3(-1, -1, 1), vec3(-1, 1, -1), vec3(1, 1, 1));
    vec3 n = vec3(0.0);
    for (int i = 0; i < 4; i++) n += CORNER[i] * t_value(clamp(middle + CORNER[i] * e, 0.0, 1.0), inside, through, what);
    float long_ = dot(n, n);
    return long_ > 0.0 ? n / sqrt(long_) : vec3(0.0);
}
vec3 trace_normal(vec3 from, vec3 along, float far, float width, uint inside) {        // of what trace_find met
    t_setup();
    vec3 n = t_normal(from - t_eye + along * far, width, inside, false);
    return n == vec3(0.0) ? -along : n;
}
vec3 trace_normal(vec3 from, vec3 along, TraceMet met, float wide, uint inside) {      // the same after a way through clear matter
    t_setup();
    float far = met.far + met.left;
    bool dull = met.recipe != 0u && met.clear == 0u;           // of the stone in the water, not of the water: where stone, water and glass meet, the water has a corner and the stone has none
    vec3 n = t_normal(from - t_eye + along * far, wide * far, dull ? 0u : inside, dull);
    return n == vec3(0.0) ? -along : n;
}
vec3 trace_normal(vec3 p, float width, uint inside) {
    t_setup();
    t_level = P_LEVELS;
    vec3 n = t_normal(p - t_eye, width, inside, false);
    return n == vec3(0.0) ? vec3(0.0, 1.0, 0.0) : n;
}
uint trace_recipe(vec3 p, float width) {       // what lies there; 0: air. For the eye: is it in water?
    t_setup();
    float d;
    uint what;
    t_level = P_LEVELS;
    uint kind = t_near(p - t_eye, width, 1.0e30, 0u, false, d, what);
    return kind == P_HERE ? d > 0.0 ? 0u : what != 0u ? what : t_kind_at(t_in.word & P_BRICK, t_in.at) : kind == P_SOLID ? t_in.word & P_REST : 0u;
}

// Something comes near a ray of light at `q`, that is `at` in the page of the last look: is there matter, or did a cut only end there exactly at a
// surface? Then the value is 0 in the open air, and that throws no shadow. d: the value there, in cells.
bool t_shades(vec3 q, vec3 at, float d, bool through) {
    uint what;
    vec3 middle = clamp(at, vec3(0.08), vec3(0.92)), n = vec3(0.0);
    const vec3 CORNER[4] = vec3[4](vec3(1, -1, -1), vec3(-1, -1, 1), vec3(-1, 1, -1), vec3(1, 1, 1));
    for (int i = 0; i < 4; i++) n += CORNER[i] * t_value(middle + CORNER[i] * 0.075, 0u, through, what);
    float long_ = dot(n, n);
    n = long_ > 0.0001 ? n / sqrt(long_) : p_plate_up(t_in.plate);
    TraceIn here = t_in;
    uint kind = t_look(q - n * ((max(d, 0.0) + 0.3) * here.cell), here.level, T_NOT);           // it can lie in the page beside this one
    bool is_ = kind == P_NOTHING || kind == P_SOLID && !(through && p_is_clear(t_in.word & P_REST)) || kind == P_HERE && t_value(t_in.at, 0u, through, what) < 0.0;
    t_in = here;
    return is_;
}

// Which share of a round light is seen from here: its middle lies along `along`, its radius is the angle `disc`. One ray, without
// luck: on its way to the middle it keeps how near anything comes, beside how wide the light's cone is there. begin: where it begins, in
// metres; it looks at nothing finer than that, so take about the width of a pixel there. through: what is clear does not stand in the way.
float trace_open(vec3 from, vec3 along, float begin, float end, float disc, bool through) {
    t_setup();
    vec3 o = from - t_eye;
    float t = begin, lowest_ = 1.0, d_before = -1.0, t_before = t;
    t_below_top(o.y, -along.y, t, end);
    r_start(o, along, int(T_TRY(7, 0.0)));
    for (int step_ = 0; step_ < 64 && t < end; step_++) {
        float wide = max(t * disc, 1.0e-6);    // of the cone, from its middle
        uint kind;
        int lowest;
        bool sure = r_look(t, max(wide, begin) * T_TRY(6, 1.0) * exp2(max(float(step_) - T_TRY(4, 24.0), 0.0) * T_TRY(5, 0.0625)), kind, lowest);
#ifdef TRACE_COUNT
        if (t_logged < TRACE_STEPS) t_log[t_logged++] = vec4(-t, float(t_in.level) + (t_in.level <= lowest ? 100.0 : 0.0), float(kind >> 28) + (t_in.page ? 10.0 : 0.0) + (kind == P_HERE ? float((t_in.word >> 20) & 15u) * 0.01 : 0.0), 0.0);
#endif
        if (!sure) { if (r_level >= P_LEVELS) break; continue; }
        if (kind == P_SOLID) { if (through && p_is_clear(t_in.word & P_REST)) { t += r_go + t_in.cell * 0.001; continue; } return 0.0; }
        float above = t_in.page ? 2.0 : 5.0;
        if (kind == P_HERE) {
            Between b = r_between((t + r_go) * disc);
            above = b.above;
            uint what;
            if (b.enter >= b.leave) { if (b.side < 0 && t_value(t_in.at, 0u, through, what) < -0.001) { if (r_level <= lowest) return 0.0; r_deeper(t); continue; } }
            else if (r_level > lowest && p_page_error(t_in.word) * t_in.cell > 0.3 * max(wide, begin)) { r_deeper(t); t += b.enter; continue; }
            else {
                float a = b.enter;
                for (int i = 0; i < 12 && a < b.leave; i++) {
                    float d = t_value(clamp(t_in.at + along * (a / t_in.size), 0.0, 1.0), 0u, through, what) * t_in.cell, x = t + a, s = x - t_before;
                    wide = max(x * disc, 1.0e-6);
                    float m = d / wide, near_ = a, near_d = d;
                    // Between two places that were looked at, an edge can be nearer than from both: where two circles around them meet.
                    if (d > 0.0 && d_before > 0.0 && s > 0.0) {
                        float y = 0.5 * (s + (d_before * d_before - d * d) / s), r = d_before * d_before - y * y;
                        if (y > 0.0 && y < s && r > 0.0 && sqrt(r) < m * (t_before + y) * disc) { m = sqrt(r) / ((t_before + y) * disc); near_ = a - s + y; near_d = sqrt(r); }
                    }
                    if (m < lowest_ && near_d > -0.02 * t_in.cell && !t_shades(r_from + along * (t + near_), t_in.at + along * (near_ / t_in.size), near_d / t_in.cell, through)) m = lowest_;
                    lowest_ = min(lowest_, m);
                    if (lowest_ <= -0.98) return 0.0;
                    d_before = d;
                    t_before = x;
                    a += max(d, 0.3 * wide + 0.05 * t_in.cell);
                }
                if (a < b.leave) { r_go = a; above = 0.0; }    // not through yet: goes on from there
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
