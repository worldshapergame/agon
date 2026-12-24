// shaders/matter/rest.glsl (WS4): matter that rests. docs/plans/ws4-sea-and-rest.md §2.
//
// A particle counts how long nothing has moved around it (calm). Its count is full after a second. Then it is
//   held:    something awake is within a brick or two. It stays exactly where it is, but still presses on others, so it enters the grid
//   asleep:  nothing awake is near. It lies behind the list of particles, and no pass of a tick touches it
// What it does depends only on the counts of the particles around it, never on where it is stored. So "held" may last longer than
// needed without any change of the result; but whoever is needed has to be back before the steps of the tick begin.
#ifndef AGON_MATTER_REST
#define AGON_MATTER_REST
#include "layout.glsl"

// The upper half of wear: age (10 bits), calm (5 bits), held in place by something else (1 bit).
// calm 0: it did something itself in the last tick: it is new, or gets warmer, or cracks. 1: something near it moves. Then up, every second tick
const int CALM_AT = 26, CALM_FULL = 31, CALM_BITS = CALM_FULL << CALM_AT, AGE_MOST = 1023;
int age_of(int wear) { return wear >> 16 & AGE_MOST; }  // ticks, stops at 1023
int calm_of(int wear) { return wear >> CALM_AT & CALM_FULL; }
int with_calm(int wear, int calm) { return (wear & ~CALM_BITS) | calm << CALM_AT; }

// What counts as moving, in cells per second: one particle alone, or all particles of a brick together in one direction. Two limits,
// because water at rest still trembles a little, each drop in another direction, while honey creeps: slower, but all of it the same way.
const float MOVES_ALONE = 1.5, MOVES_TOGETHER = 0.12;
const float MOVES_TIED = 4.0;           // so many times more together where something is tied: a weight on a rope trembles by hundredths of a millimetre, but within a few steps
const int SETTLES = 8;        // from this count on (16 ticks) friction takes away what trembles:
const int SETTLES_LIQUID = 24;                          // water later (48 ticks): at its highest place a wave stands still for a moment, and there it must not freeze
const float SETTLING = 0.1;   // this share of its motion in every step
const float WARMS = 0.01;     // K per tick: what changes faster is awake

// In the table of bricks, beside the 27 directions
const uint AWAKE_HERE = 1u << 27, MOVES_HERE = 1u << 28, HAS_OWN = 1u << 29, TIED_HERE = 1u << 30;
// In the head of a brick, for the brick and its 26 neighbours
const uint AROUND_AWAKE = 1u, AROUND_MOVES = 2u, AROUND_PIECES = 4u;       // the last: two solids that are not one piece

const int S_FREE = W_SLEEP;   // free places for sleepers
const int S_TOP = W_SLEEP + 1;                          // behind the last place that is in use
const int S_BEDS = W_SLEEP + 2;                         // free beds
const int S_HASH = W_SLEEP + 4;                         // 2: their part of the hash
const int S_WANT = W_SLEEP + 6;                         // 2: what sleepers count in F_WANT and F_LESS: the size of cells must not depend on who sleeps
const int S_LEVELS = W_SLEEP + 8;                       // per level: sleepers

int bed_place(uint key) {                               // of a brick or of its eight finer bricks, or -1
    int h = first_place(key);
    for (int i = 0; i < 128; i++) {
        uint k = work[W_BED_TABLE + h * 3];
        if (k == key + 1u) return h;
        if (k == 0u) return -1;
        h = (h + 1) & (BED_TABLE - 1);
    }
    return -1;
}
// The table is made new only when somebody falls asleep. So who woke since then is still in it; the bed itself knows better.
int bed_in(int h, uint key) {
    int bed = int(work[W_BED_TABLE + h * 3 + 1]) - 1;
    return bed >= 0 && work[W_BEDS + bed * BED] == key + 1u && work[W_BEDS + bed * BED + 1] != 0u ? bed : -1;
}
// Is there matter in this brick that does not act, with nothing awake beside it? The same answer whether it is held or asleep.
bool brick_rests(uint key) {
    int h = find(key, side());
    if (h >= 0 && (work[table_at(side(), h) + 2] & HAS_OWN) != 0u) return (brick[int(work[table_at(side(), h) + 1]) * BRICK + 1].x & AROUND_AWAKE) == 0u;
    if (work[S_TOP] == 0u) return false;
    h = bed_place(key);
    return h >= 0 && bed_in(h, key) >= 0;
}
void bed_call(int bed) {                                // its particles come back in this tick
    uint now = uint(tick_) + 1u;
    int at_ = W_BEDS + bed * BED + 2;
    if (work[at_] == now || atomicExchange(work[at_], now) == now) return;
    atomicMax(work[W_ARGS_LOAD], (work[S_TOP] + 63u) >> 6);
}
// Everything that sleeps in this brick, and in the finer bricks inside it: they touch the same coarse cells.
void beds_call(uint key) {
    int h = bed_place(key);
    if (h < 0) return;
    int bed = bed_in(h, key), region = int(key >> 15);
    if (bed >= 0) bed_call(bed);
    uint finer = work[W_BED_TABLE + h * 3 + 2];
    for (int e = 0; e < 8; e++) {
        if ((finer >> e & 1u) == 0u) continue;
        ivec3 b = ivec3(key >> 10 & 31u, key >> 5 & 31u, key & 31u) * 2 + ivec3(e >> 2, e >> 1 & 1, e & 1);
        int r = region_down(region, b >> 5);
        if (r < 0) continue;
        uint k = brick_key(r, b & 31);
        int h2 = bed_place(k);
        if (h2 >= 0) { bed = bed_in(h2, k); if (bed >= 0) bed_call(bed); }
    }
}
// Which neighbours of its region something there could reach within 48 cells: more than five ticks at full speed. 27 bits
uint regions_near(ivec3 pos) {
    uint near_ = 0u;
    for (int k = 0; k < 8; k++) {
        ivec3 cell = (pos >> 20) + (ivec3(k >> 2, k >> 1 & 1, k & 1) * 2 - 1) * 48;
        ivec3 d = ivec3(cell.x < 0 ? -1 : cell.x > 255 ? 1 : 0, cell.y < 0 ? -1 : cell.y > 255 ? 1 : 0, cell.z < 0 ? -1 : cell.z > 255 ? 1 : 0);
        near_ |= 1u << ((d.x + 1) * 9 + (d.y + 1) * 3 + d.z + 1);
    }
    return near_;
}
uint costs_split(int level) { return uint(STEPS / level_of(level - 1).every) * 4096u; }     // eight particles of the finer level
// The part of one particle in the hash of everything. It names regions by their place in the world, not by their number.
uvec2 hash_of(int place) {
    int s = value_of(place, 0);
    ivec4 g = state[s + 96];
    int region = region_of(g.y);
    uint a = 7u, b = 77u, level = uint(region_level(region));
    for (int k = 0; k < 6; k++) for (int c = 0; c < 4; c++) { uint w = uint(state[s + k * 16][c]); a = exact_stir(a, w); b = exact_stir(b, w ^ 0x9e3779b9u); }
    for (int c = 0; c < 3; c++) { uvec2 w = region_key(region, c); a = exact_stir(exact_stir(a, w.x), w.y); b = exact_stir(exact_stir(b, w.y), w.x); }
    uvec4 rest = uvec4(uint(g.x), uint(recipe_of(g.y)), uint(g.z), uint(g.w));
    for (int c = 0; c < 4; c++) { a = exact_stir(a, rest[c]); b = exact_stir(b, rest[c] ^ 0x9e3779b9u); }
    return uvec2(exact_calm(exact_stir(a, level)), exact_calm(exact_stir(b, level)));
}
#endif
