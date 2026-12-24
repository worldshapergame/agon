// shaders/world/pages.glsl (WS3): pages: ready distances for the rays, fine near the eye and coarse far away. This file is what lies
// in their memory, and the small things everybody does with it. src/world/pages.goose has the same numbers.
// Plan: docs/plans/ws3-pages.md. How rays use it: trace.glsl.
//
//   level   cells of 2^(level - 8) / 256 metres here: levels are counted from 0 for cells of 15 micrometres; 8 is "level 0" of
//           docs/ARCHITECTURE.md §6.1. The same cells as those of the exact world's level `level - 12`.
//   page    8 x 8 x 8 cells of a level. Distances at its 9 x 9 x 9 corners lie in the pool: 16-bit decimals, in cells.
//   block   8 x 8 x 8 pages.
//   window  32 x 32 x 32 blocks around the eye. A block lies at its place on the ring of 32, so nothing moves when the eye does.
#ifndef AGON_WORLD_PAGES
#define AGON_WORLD_PAGES
#include "../common/bindings.glsl"

layout(std430, binding = AT_WORLD + 1) buffer Pages { uint p_mem[]; };
layout(std430, binding = AT_WORLD + 1) readonly buffer PagePairs { uvec2 p_pair[]; };    // the same memory: both words of a page are read at once
#define AT_POOL (AT_WORLD + 2)                 // the bricks: a sampler3D for rays, an image3D for who fills them

const int P_LEVELS = 32, P_FINEST = -8, P_TO_WORLD = -12;      // level here + P_TO_WORLD: level of the exact world

// ── The head ────────────────────────────────────────────────────────────────────────────
// Words that the processor writes in every frame.
const uint P_NOW = 0u;                         // number of the frame, from 1 on
const uint P_BRICKS = 1u, P_LISTS = 2u;        // how many there are
const uint P_AT_RECORDS = 3u, P_AT_OWNERS = 4u;                // where the records of the bricks begin; two words for every list: whose it is, when it was seen
const uint P_POOL = 5u;                        // the pool is 2^this bricks wide and high
const uint P_REACH = 6u;                       // decimal: a level is used up to so many of its blocks away from the eye
const uint P_FIRST = 7u;                       // the finest level that is kept: finer ones would lie in the free ball
const uint P_EYE = 8u, P_BALL = 11u;           // metres from the anchor; metres around the eye without any matter
const uint P_SHARP = 12u;                      // decimal: a ray takes cells of up to 1 / P_SHARP of its width at least, and at most twice that; larger when bricks run short
const uint P_TOP = 13u;                        // metres from the eye up to a height above which there is no matter at all
// Words of the chip.
const uint P_QUEUES = 32u;                     // 4 queues of 8 words, then two sets of numbers for indirect work
const uint Q_BLOCKS = 0u, Q_PAGES = 1u;        // asked for by rays
const uint Q_BLOCKS_NOW = 2u, Q_PAGES_NOW = 3u;                // changed by an edit: done in the same frame
const uint Q_GROUPS = 0u, Q_HEAD = 3u, Q_TAIL = 4u, Q_ROOM = 5u, Q_AT = 6u, Q_MOST = 7u;    // groups of this frame (3 words); places in the ring; its size - 1; where it lies; limit per frame
const uint P_SWEEP = 72u, P_SWEEP_ONCE = 75u;                  // groups for sweep.comp
const uint P_SPARE = 80u;                      // 2 stores of 8 words: bricks and lists that are free
const uint S_COUNT = 0u, S_NEXT = 1u, S_ROOM = 2u, S_AT = 3u, S_AGE = 4u, S_LIVE = 5u;      // how many are in it; how many were taken; its size; where it lies; from this age on they were taken away; seen lately
const uint P_COUNTS = 100u;                    // for statistics: work done in this frame: blocks, pages, bricks that were missing, lists that were missing
const uint P_LOOK = 108u;                      // the first look after a jump, 11 words, see plan.comp. Work is counted in pages; a block is as much as 4 of them:
const uint L_GROUPS = 0u, L_ROUND = 3u, L_ROUNDS = 4u, L_SINCE = 5u, L_MOST = 6u, L_DONE = 7u;     // groups for ask.comp (3 words); rounds so far, and how many there will be; work since the last one, and at most; 1: all of it is made
const uint L_GIVEN = 8u, L_ROOM = 9u, L_WIDE = 10u;            // work in this hand-over so far, and at most; groups of rays side by side
const uint P_AGES = 128u;                      // 2 x 64 words: how many bricks and lists were last seen so many frames ago
const uint P_LEVEL = 256u, P_LEVEL_WORDS = 16u;                // per level:
const uint V_BLOCK_LO = 0u, V_RING = 4u, V_PAGES = 7u, V_BLOCK_HI = 8u, V_LOWEST = 12u;
//   the block of the eye, counted in the world, lower halves; where the eye lies on the ring, in pages, 0 to 256; pages per metre;
//   upper halves; the lowest block of the window, counted from the eye's block

const uint P_AT_ONCE_IN = 768u;                // 4 boxes for every level: the pages that have to be there in this very frame: three for edits, and the pages of near.comp.
//   Two words each: the lowest one, counted from the lowest page of the window, 3 x 8 bits, and << 24: 1; the highest one
const uint P_CLEAR = 1024u;                    // 2,048 words: a bit for every recipe that light goes through
const uint P_WINDOWS = 3072u;                  // P_LEVELS x 32 x 32 x 32 words
const uint P_AT_LISTS = 1051648u;              // lists of 512 pages: two words for every page of a block. The second one is the plate of a baked page, or the dust in a free one

// ── What a word of a block or page says ─────────────────────────────────────────────────
const uint P_ASKED = 0x80000000u;              // it waits in a queue
const uint P_STALE = 0x40000000u;              // an edit changed it: good to look at until the new one is there
const uint P_KIND = 0x30000000u;
const uint P_NOTHING = 0u;                     // nobody knows yet
const uint P_FREE = 0x10000000u;               // a block: up to where from its middle nothing can be, in 1/16 block (8 bits); a page: that in cells (5 bits from bit 9 on), and for soft shadows how far it is, in 1/8 cell (8 bits), and which way it gets farther (2 x 7 bits)
const uint P_SOLID = 0x20000000u;              // all matter: its recipe
const uint P_HERE = 0x30000000u;               // a block: its list; a page: its brick (18 bits), how far dust reaches (2 bits), how much finer levels would change it (4 bits), and how many more bricks for clear matter (2 bits)
const uint P_AT_ONCE = 0x08000000u;            // a block that waits in a queue and is not all matter: its pages in the boxes of P_AT_ONCE_IN are made in the same frame as it
const uint P_REST = 0x0fffffffu, P_NUMBER = 0x00ffffffu, P_BRICK = 0x0003ffffu, P_ERROR = 0x00f00000u;

// Dust: edits lie in a block or page that are too small for its level, so what it says is not all. How many levels finer the largest of them
// is there: 1 to 15; 0: no dust. A ray that needs nothing so fine passes, any other one has to look finer. (1.5 cells around a page count as well.)
//   baked: 1, 2 or 4, in 2 bits from bit 26 on; free: 4 bits, and then a bit for each of its 8 parts (x + 2 y + 4 z) in which it lies (1.5 cells
//   beside it do not count there). Of a block from bit 12 on, of a page in its second word. P_DUSTY says that there is some.
const uint P_DUSTY = 0x100u, P_DUSTY_BAKED = 0x0c000000u;
// Of a baked one: how many cells the dust reaches out of the plate, measured like its ends: 0, 1 or 2; 3: farther. 2 bits from bit 18 on.
uint p_little(uint dust) { return dust == 0u ? 0u : dust == 1u ? 0x04000000u : dust < 4u ? 0x08000000u : 0x0c000000u; }
uint p_dust(uint word, uint second, bool page) {
    uint kind = word & P_KIND, n = (word >> 26) & 3u;
    return kind == P_FREE ? (page ? second & 15u : (word >> 12) & 15u) : kind == P_HERE && page && n != 0u ? 1u << (n - 1u) : 0u;
}
uint p_more_dust(uint a, uint b) { return a == 0u ? b : b == 0u ? a : min(a, b); }             // both of them: the larger things count
uint p_more_dust_there(uint a, uint b) { return p_more_dust(a & 15u, b & 15u) | ((a | b) & 0xff0u); }
uint p_parts(vec3 lo, vec3 hi) {               // which of the 8 parts of a cube, 0 to 1, a box touches
    uvec3 low = mix(uvec3(0u), uvec3(0x55u, 0x33u, 0x0fu), lessThan(lo, vec3(0.5))), high = mix(uvec3(0u), uvec3(0xaau, 0xccu, 0xf0u), greaterThan(hi, vec3(0.5)));
    if (any(greaterThan(lo, vec3(1.0))) || any(lessThan(hi, vec3(0.0)))) return 0u;
    low |= high;
    return low.x & low.y & low.z;
}

// A record, 64 words for every brick.
const uint R_RECIPES = 0u, R_OWNER = 4u, R_SEEN = 5u, R_MORE = 6u, R_KINDS = 9u, R_WORDS = 64u;
//   4 recipes; the word that points at it; the frame when it was last seen; bricks of clear matter (recipe << 0 .. in the record of that brick);
//   2 bits for each of 9 x 9 x 9 places: which of the 4 recipes; from word 56 on: kept for heat

float p_f(uint at) { return uintBitsToFloat(p_mem[at]); }
int p_i(uint at) { return int(p_mem[at]); }
bool p_is_clear(uint recipe) { return recipe < 65536u && ((p_mem[P_CLEAR + (recipe >> 5)] >> (recipe & 31u)) & 1u) != 0u; }

uint p_block_word(int level, ivec3 block) {    // block: counted from the eye's block
    uint l = P_LEVEL + uint(level) * P_LEVEL_WORDS;
    uvec3 c = (uvec3(block) + uvec3(p_mem[l], p_mem[l + 1u], p_mem[l + 2u])) & 31u;
    return P_WINDOWS + ((((uint(level) << 5) | c.z) << 5 | c.y) << 5 | c.x);
}
uint p_page_word(uint list, ivec3 page) { return P_AT_LISTS + (list << 10) + (uint(page.x | (page.y << 3) | (page.z << 6)) << 1); }

// Notes that somebody needs this. `word`: what it said.
void p_ask(uint at, uint word, uint queue) {
    uint q = P_QUEUES + queue * 8u;
    if ((word & P_ASKED) != 0u || p_mem[q + Q_TAIL] - p_mem[q + Q_HEAD] > p_mem[q + Q_ROOM]) return;   // it waits already; the queue is full: again in the next frame
    if (atomicCompSwap(p_mem[at], word, word | P_ASKED) != word) return;               // another one was faster
    uint i = atomicAdd(p_mem[q + Q_TAIL], 1u);
    if (i - p_mem[q + Q_HEAD] <= p_mem[q + Q_ROOM]) p_mem[p_mem[q + Q_AT] + (i & p_mem[q + Q_ROOM])] = at;
    else p_mem[at] = word;
}

// For work that still belongs to this frame: the number of groups grows with it.
void p_ask_now(uint at, uint word, uint queue) {
    if ((word & P_ASKED) != 0u || atomicCompSwap(p_mem[at], word, word | P_ASKED) != word) return;
    uint q = P_QUEUES + queue * 8u, i = atomicAdd(p_mem[q + Q_TAIL], 1u), n = i - p_mem[q + Q_HEAD];
    if (n > p_mem[q + Q_ROOM]) { p_mem[at] = word; return; }
    p_mem[p_mem[q + Q_AT] + (i & p_mem[q + Q_ROOM])] = at;
    atomicMax(p_mem[q + Q_GROUPS], min(n + 1u, p_mem[q + Q_MOST]));
}

// A direction in 2 x 7 bits, on the faces of an octahedron.
uint p_pack(vec3 n) {
    n /= abs(n.x) + abs(n.y) + abs(n.z) + 1.0e-9;
    vec2 p = n.z >= 0.0 ? n.xy : (1.0 - abs(n.yx)) * mix(vec2(-1.0), vec2(1.0), greaterThanEqual(n.xy, vec2(0.0)));
    uvec2 q = uvec2(round((p * 0.5 + 0.5) * 126.0));
    return q.x | (q.y << 7);
}
vec3 p_unpack(uint v) {
    vec2 p = vec2(v & 127u, (v >> 7) & 127u) / 63.0 - 1.0;
    vec3 n = vec3(p, 1.0 - abs(p.x) - abs(p.y));
    float t = max(-n.z, 0.0);
    n.xy += mix(vec2(t), vec2(-t), greaterThanEqual(n.xy, vec2(0.0)));
    return normalize(n);
}
uint p_free_page(float far, float sure, vec3 away) { return P_FREE | min(uint(max(far, 0.0) * 8.0), 255u) | (min(uint(max(sure, 0.0)), 31u) << 9) | (p_pack(away) << 14); }
uint p_free_block(float blocks, uint dust) { return P_FREE | min(uint(max(blocks, 0.0) * 16.0), 255u) | (dust == 0u ? 0u : P_DUSTY | (dust << 12)); }           // dust: as in the second word of a page
float p_page_far(uint word) { return float(word & 255u) * 0.125; }     // cells to the next surface from the middle of a free page
float p_page_sure(uint word) { return float((word >> 9) & 31u); }      // so far from its middle nothing can be, at least
vec3 p_page_away(uint word) { return p_unpack(word >> 14); }
// What a baked page leaves out: finer levels would move its surface by not more than this, in cells. A flat wall needs no finer page.
uint p_error_code(float cells) { return uint(clamp(floor(-log2(max(cells, 1.0e-6)) - 1.0), 0.0, 15.0)); }
float p_page_error(uint word) { return exp2(-1.0 - float((word >> 20) & 15u)); }
// The plate of a page: all of its surface, also what only finer levels show, lies between two parallel planes. So a ray knows after one look
// whether it can meet anything in this page, and where. up: out of the matter, its three parts are 1 together; low, high: in the same
// measure from the middle of the page, in cells. high < low: there is no surface in this page, only one close to its border.
uint p_plate(vec3 up, float low, float high) {                         // up: from p_plate_up
    vec2 v = up.z >= 0.0 ? up.xy : (1.0 - abs(up.yx)) * mix(vec2(-1.0), vec2(1.0), greaterThanEqual(up.xy, vec2(0.0)));
    uvec2 q = uvec2(round(v * 127.0) + 127.0);
    return q.x | (q.y << 8) | (uint(clamp(floor(low * 31.0) + 128.0, 0.0, 255.0)) << 16) | (uint(clamp(ceil(high * 31.0) + 128.0, 0.0, 255.0)) << 24);
}
const uint P_NO_PLATE = 0x00ff7f7fu;           // nothing in it
vec3 p_plate_up(uint plate) {
    vec2 v = vec2(plate & 255u, (plate >> 8) & 255u) * (1.0 / 127.0) - 1.0;
    float z = 1.0 - abs(v.x) - abs(v.y), t = max(-z, 0.0);
    return vec3(v.x + (v.x >= 0.0 ? -t : t), v.y + (v.y >= 0.0 ? -t : t), z);
}
vec2 p_plate_ends(uint plate) { return (vec2((plate >> 16) & 255u, plate >> 24) - 128.0) * (1.0 / 31.0); }
float p_free_blocks(uint word) { return float(word & 255u) * 0.0625; }
#endif
