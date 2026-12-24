// shaders/matter/layout.glsl (WS4): everything the matter solver keeps on the graphics chip.
// Plan: docs/plans/ws4-exact-solver-and-levels.md. src/matter/solver.goose has the same sizes and places.
//
// The state of the world's matter is the list of particles and nothing else. All other buffers are made new in every
// tick from that list. No result may depend on a slot, on the order of a list or on a thread number.
#ifndef AGON_MATTER_LAYOUT
#define AGON_MATTER_LAYOUT
#include "../common/bindings.glsl"
#include "../common/exact.glsl"

const int MOST = 65536;       // particles
const int POOL = 65536;       // mirror images and shares of one step
const int BRICKS = 2048;      // bricks of 8 x 8 x 8 cells; brick 0 means "none" and stays empty
const int TABLE = 8192;       // places in the table that finds a brick
const int USED = 32768;       // used cells of one step
const int REGIONS = 256;      // regions with awake matter
const int STEPS = 6;          // steps in a tick on the finest levels; src/matter/recipes.goose has the same number
const float STEP_TIME = 0.0027777778;                 // seconds: 1 / (60 x STEPS)
const int LEVELS = 24;        // sizes of cells: level -6 to 17
const int LOWEST = -6;
const int RECIPES = 4096;

const float P8 = 0.00390625, P16 = 0.0000152587890625, P20 = 0.00000095367431640625;
const float P22 = 0.0000002384185791015625, P23 = 0.00000011920928955078125, P24 = 0.000000059604644775390625;

// Rounded to the nearest whole number, halves away from zero. Cutting off would slow everything down (2 % per second).
int near(float x) { return int(x + (x < 0.0 ? -0.5 : 0.5)); }
ivec3 near(vec3 v) { return ivec3(near(v.x), near(v.y), near(v.z)); }
// A whole number as a decimal. One above 2^24 does not fit: it lies between two decimals, and Vulkan lets every chip take the one it likes. A computer takes the nearer one, and
// a chip that cuts off gives other sums after one tick. So every number that may be that large goes through here: both parts fit, and adding them rounds to the nearer one everywhere.
float real_of(int x) { return float(x >> 12) * 4096.0 + float(x & 4095); }
vec3 real_of(ivec3 v) { return vec3(real_of(v.x), real_of(v.y), real_of(v.z)); }

// 0: seven per particle: first MOST particles that this tick calculates, then MOST that sleep (rest.glsl).
//    One particle: place, volume | motion, heat | gradient row, shape xy | row, shape xz | row, shape yz |
//    shape xx yy zz, charge | mass, kind, wear, fibre or links (or, for glass, its motion before a blow)
//    The same value of 16 particles lies side by side: a graphics chip works on that many at once, and fetches 64 bytes at a time
layout(std430, binding = AT_MATTER + 0) buffer States { ivec4 state[]; };
int value_of(int i, int k) { return (i >> 4) * 112 + k * 16 + (i & 15); }              // where value k of particle i lies
// 1: what the grid sees: MOST particles, then three pools of images and shares. Five per entry, decimals as bits:
//    place in the cell, mass | motion, volume | wish row, next entry | row, heat | row, weight of the heat
layout(std430, binding = AT_MATTER + 1) buffer Entries { uvec4 entry[]; };
int entry_of(int j, int k) { return (j >> 4) * 80 + k * 16 + (j & 15); }                // also side by side
// 2: per cell: newest entry; and behind all of these, from CELLS on: number of the used cell. Both carry the number of their step in the upper bits
layout(std430, binding = AT_MATTER + 2) buffer Lists { uint list[]; };
const int CELLS = BRICKS * 512;          // and from 2 x CELLS on, per node where two solids meet: number of the motion of the one with the higher piece, in node[] from ALONE on
// 3: per used cell and node: motion xyz, mass, volume (and heat, its weight in the first step)
layout(std430, binding = AT_MATTER + 3) buffer Sums { ivec4 sum[]; };
// 4: per node: motion, share of the cell that is filled. Behind them four temperatures per value
layout(std430, binding = AT_MATTER + 4) buffer Nodes { vec4 node[]; };
layout(std430, binding = AT_MATTER + 4) buffer NodesOne { float node_one[]; };         // the same, one by one: who writes one value of four must not touch the other three
const int ALONE = BRICKS * 640;
// 5: per brick BRICK values: a head, then its eight tables of neighbours
layout(std430, binding = AT_MATTER + 5) buffer Bricks { uvec4 brick[]; };
// 6: per cell two values: up to three walls and what they are made of
layout(std430, binding = AT_MATTER + 6) buffer Walls { uvec4 wall[]; };
// Behind them, per brick: the ground of the world at the 1331 corners of its cells and of those one cell around it (land.comp): distance in 1/65536 cell << 12 | recipe
const int LAND = BRICKS * 1024, LAND_ROWS = 333;
// 7: counters, sizes of the next passes, lists and tables of whole numbers
layout(std430, binding = AT_MATTER + 7) buffer Work { uint work[]; };
// 8: from the processor: this tick, levels, regions, recipes per level
layout(std430, binding = AT_MATTER + 8) readonly buffer Rules { uvec4 rule[]; };
// 9: per particle, only valid inside a tick: cell on its own grid, cell on the coarser grid, share of that, flags
layout(std430, binding = AT_MATTER + 9) buffer Places { uvec4 at[]; };
// 10: links between particles, and matter on its way in
layout(std430, binding = AT_MATTER + 10) buffer Links { ivec4 link[]; };
// 11: what the processor reads four ticks later
layout(std430, binding = AT_MATTER + 11) buffer Found { uint found[]; };

layout(push_constant) uniform Push { int tick_, step_, run_, flag_; };

// ---- work[] ----------------------------------------------------------------------------------------------------------
// Three words per size of a pass: groups, 1, 1.
const int W_COUNT = 0;        // slots in use, with gaps
const int W_ALIVE = 1;        // particles
const int W_FAULT = 2;        // bits: something ran out; see FAULT_
const int W_LIVE = 4;         // bricks of this and of the last tick: two counters
const int W_FREE = 6;         // free bricks
const int W_ROOM = 7;         // 1: enough free slots in this tick for new particles
const int W_WISH = 8;         // particles that want to split in this tick
const int W_BEGAN = 9;        // W_COUNT at the beginning of this tick
const int W_FIRST = 10;       // where the matter that comes in this tick begins
const int W_BORN = 11;        // gas that fires and boiling gave off in this tick; it becomes particles at the end of the tick
const int W_SORTED = 12;      // particles that have their new place already
const int W_ASKED = 13;       // bricks for which the world was asked in this tick
const int W_USED = 16;        // per step: used cells
const int W_POOL = 24;        // per step: images and shares
const int W_BLOCK = 32;       // per step: blocks of nodes
const int W_NODES = 40;       // per step: threads for their nodes, in whole rows of 16
const int W_ARGS = 48;        // sizes: per particle
const int W_ARGS_SPREAD = 51, W_ARGS_READY = 54, W_ARGS_BORN = 57;
const int W_ARGS_EDGE = 60;   // particles near a coarser level: step.comp EDGE=1
const int W_ARGS_CELLS = 64;  // per step
const int W_ARGS_NODES = 84;  // per step
const int W_ARGS_LOAD = 104, W_ARGS_BACK = 107, W_ARGS_AGAIN = 110, W_ARGS_BEDS = 113, W_ARGS_KEYS = 116;      // rest.glsl
const int W_LISTS = 128;
const int W_CELLS = W_LISTS;                          // three pools of used cells
const int W_BLOCKS = W_CELLS + 3 * USED;              // blocks of 4 x 4 x 4 nodes to add up
const int W_STAMP = W_BLOCKS + BRICKS * 8;            // per block: the step it was last listed for
const int W_NEEDED = W_STAMP + BRICKS * 8;            // per block: which of its 64 nodes somebody will read in this step, two words; 0 between the steps
const int W_LIVES = W_NEEDED + BRICKS * 16;           // the bricks of this and of the last tick
const int W_FREES = W_LIVES + 2 * BRICKS;             // free bricks
const int W_TABLE = W_FREES + BRICKS;                 // two tables: key + 1, brick, directions that are needed
const int W_REST = W_TABLE + 2 * TABLE * 3;           // mass that joining left over, per recipe and level
const int RESTS = 1024;
const int W_AIR = W_REST + RESTS * LEVELS;               // mass that became air: burned, boiled away, cooled smoke; per recipe and level
const int W_SEA = W_AIR + RESTS * LEVELS;             // the account of the sea, per level: given (low, high word), taken (low, high word)
const int W_WINDOW = W_SEA + LEVELS * 4;              // per cell of a window: which eighths hold something (8 bits), how much (24 bits, 1/4096 particle)
const int WINDOW_CELLS = 65536;
const int W_FLOW = W_WINDOW + WINDOW_CELLS;           // per window and side: how much too much water its edge holds, and how much belongs there (1/16 particle)
const int FLOWS = 8 * 8;
// Matter at rest: rest.glsl
const int BEDS = 2048;        // sleeping bricks
const int BED_TABLE = 8192;
const int W_STIR = W_FLOW + FLOWS;                    // per place in the table of bricks: motion of its slow particles added up (3), how many. 0 outside of marking
const int W_SLEEP = W_STIR + TABLE * 4;               // 32 words of its own: S_
const int W_SLOTS = W_SLEEP + 32;                     // free places for sleepers
const int W_BED_OF = W_SLOTS + MOST;                  // per sleeper: number of its bed + 1, 0: free place
const int W_BED_FREE = W_BED_OF + MOST;               // free beds
const int W_BEDS = W_BED_FREE + BEDS;                 // per sleeping brick: key + 1, particles, tick in which it was called, its share of F_WANT and of F_LESS
const int BED = 5;
const int W_BED_TABLE = W_BEDS + BEDS * BED;            // finds a bed: key + 1, bed + 1, which of the eight finer bricks inside sleep
const int W_REGION = W_BED_TABLE + BED_TABLE * 3;     // per region: the neighbours that its sleepers need, how many sleepers
const int W_TOOK = W_REGION + REGIONS * 2;            // mass that brushes took away, per recipe and level: low, high word
// Solids that touch (step.comp, PASS 5). Everything from here on is made new in every tick and is not saved.
const int PAIRS = 16384;      // nodes in one step at which two of them have a motion of their own
const int W_PIECE = W_TOOK + RESTS * LEVELS * 2;      // per table of bricks and place in it: the highest piece in there, 4096 - the lowest one; 0: none
const int W_PAIR = W_PIECE + 2 * TABLE * 2;           // per step: such nodes
const int W_ARGS_PAIR = W_PAIR + 6;                   // per step: the size of their pass
const int W_ARGS_BOTH = W_ARGS_PAIR + 18;             // particles near a coarser level or near another solid: step.comp PASS=3 EDGE=1
const int W_PAIRS = W_ARGS_BOTH + 3;                  // node, higher piece
const int HANDS = 32, HAND = 40, W_HAND = W_PAIRS + 2 * PAIRS;            // hands of this tick, and loose pieces: how many, then 40 words for each (hand.comp)
const int W_WORDS = W_HAND + 4 + HANDS * HAND;
// Behind both halves: a row of TIE values for each particle of a cloth or a rope (ties.comp): four it is tied to: number + 1, and from bit 16 on over how many it reaches - 1 |
// how many times its length it may get, the pull at which it tears, recipe, how much of its last pull it begins with | where it is, its slot + 1 (below 0: it rests) | motion, how much it gives way |
// the same for the other round | how hard each thread pulls | four more it is tied to | how hard these pull | where it was when the tick began, how much the air slows it (0: it is no cloth or rope, only tied to one)
const int TIES = MOST * 7, TIE = 9, TIE_WAS = 8;
const int IS_TIED = int(0x80000000u);                   // in the word "fibre or links" of a particle: the rest is its number
bool tied(int extra) { return extra < 0; }
int tie_of(int extra) { return extra & 0x7fffffff; }
const int BORN = 32768;       // half of link[]: from here on it holds what was born; before that what the processor sends
const int L_ACTS = TIES + 16384 * TIE;  // and behind both halves: brushes of this tick (brush.comp),
const int L_SENSES = L_ACTS + 1 + 4096 * 4;           // sensors, their answers, events, what is added up for these per brick, and how every particle was before the steps (feel.comp)
const int L_FELT = L_SENSES + 1 + 2048, L_EVENTS = L_FELT + 2048, EVENTS = 1024, L_BUMPS = L_EVENTS + 1 + EVENTS, L_BEFORE = L_BUMPS + BRICKS * 8;
const int LAMPS = 7, AT_ONCE = 4, WAYS = 96;            // lamps of a light sensor, light sensors that are calculated in one tick, directions of each
const int L_SKY = L_BEFORE + MOST, L_GLOW = L_SKY + 2, L_LOOKS = L_GLOW + AT_ONCE, L_MAP = L_LOOKS + 1024;   // sun and sky, light sensors, how recipes look, what each sensor sees (light.comp),
const int L_TOLD = L_MAP + AT_ONCE * WAYS;               // and a short copy of every particle for the processor (feel.comp, pass 5)
// light.comp again: the lamps of each light sensor,
const int L_LAMPS = L_TOLD + 1 + 2 * MOST, L_SEEN = L_LAMPS + AT_ONCE * LAMPS * 4, L_TABLE = L_SEEN + AT_ONCE * WAYS * 6;    // what they see in each direction, and which of it lies where, seen from each light

const uint FAULT_BRICKS = 1u, FAULT_TABLE = 2u, FAULT_USED = 4u, FAULT_POOL = 8u, FAULT_REGION = 16u, FAULT_FULL = 32u,
           FAULT_SUM = 64u;

// ---- found[] ---------------------------------------------------------------------------------------------------------
const int F_HASH = 0;         // two sums over all particles
const int F_WANT = 4;         // work of a tick once every particle has the size that is wanted there, in 1/512 particle steps
const int F_LESS = 5;         // the same if the budget number were 6 % smaller: many would split then, all at once
const int F_LEVELS = 8;       // particles per level
const int F_FAST = 32;        // fastest motion per level
const int F_NEED = 64;        // per region: 27 bits, the neighbours that matter could reach before the processor hears of it
const int F_DOWN = F_NEED + REGIONS;                  // per region: 8 bits, the finer regions that are needed
const int F_AWAKE = F_DOWN + REGIONS;                 // per level: particles that are awake; and those that are held: they stay where they are but carry others
const int F_HELD = F_AWAKE + LEVELS;
const int F_ASLEEP = F_HELD + LEVELS;                 // particles that sleep
const int F_LOOSE = F_ASLEEP + 8;                     // per hand or loose piece: what its bits are together, 24 words (hand.comp PASS=1, loose.goose)
const int F_WORDS = F_LOOSE + 32 * 24;

// ---- rule[] ----------------------------------------------------------------------------------------------------------
const int R_HEAD = 0;         // tick (2), seed (2) | gravity in m/s2, unit of the sums | 1/unit, budget number | recipes, eyes, actions | shapes, first, air, windows
const int R_SOURCES = 16;     // 64 sources of the wanted size, 2 values each
const int R_LEVELS = 160;     // LEVELS x 4
const int R_REGIONS = 256;    // REGIONS x 12
const int R_SEA = R_REGIONS + REGIONS * 12;           // windows of the sea, 8 x 8: sea.glsl
const int R_STIRS = R_SEA + 64;                       // up to eight boxes in which something was changed: everything in there wakes. Lowest corner, highest corner
const int R_ASKS = R_STIRS + 16;                      // up to eight boxes in which the ground of the world changed: land.comp asks it again there. How many: R_HEAD + 2, z
const int R_RECIPES = R_ASKS + 16;                      // LEVELS x recipes x LAW
const int LAW = 9;
float real(uint bits) { return uintBitsToFloat(bits); }
vec4 real(uvec4 bits) { return uintBitsToFloat(bits); }

// ---- regions and levels ------------------------------------------------------------------------------------------------
// A region: 27 neighbours, coarser region, its 8 finer ones, level, which half of the coarser one, own origin.
int region_word(int r, int i) { return int(rule[R_REGIONS + r * 12 + (i >> 2)][i & 3]); }
int region_near(int r, ivec3 d) { return region_word(r, (d.x + 1) * 9 + (d.y + 1) * 3 + d.z + 1); }   // -1: none
int region_up(int r) { return region_word(r, 27); }
int region_down(int r, ivec3 half_) { return region_word(r, 28 + half_.x * 4 + half_.y * 2 + half_.z); }
int region_level(int r) { return region_word(r, 36); }          // counted from 0, not from LOWEST
ivec3 region_half(int r) { int h = region_word(r, 37); return ivec3(h >> 2 & 1, h >> 1 & 1, h & 1); }
vec3 region_origin(int r) { return real(rule[R_REGIONS + r * 12 + 10]).xyz; }   // in cells of level 0 from the origin of the tick
uvec2 region_key(int r, int axis) { uvec4 k = rule[R_REGIONS + r * 12 + 11]; return axis == 0 ? k.xy : axis == 1 ? k.zw : rule[R_REGIONS + r * 12 + 9].zw; }

struct Level {
    int every;                // acts in every how many-th of the six steps: 1, 2, 6
    float cell, speed;        // metres; metres per second that one cell per step means
    float weight;             // gravity, cells per step squared
    float to_up;              // motion per step here x to_up = motion per step on the next coarser level
    float to_up_grad;         // the same for a gradient
    float stiffer;            // 1 / to_up^2: how much stiffer the coarser level can be
};
Level level_of(int l) {
    uvec4 a = rule[R_LEVELS + l * 4], b = rule[R_LEVELS + l * 4 + 1];
    return Level(int(a.x), real(a.y), real(a.z), real(a.w), real(b.x), real(b.y), real(b.z));
}

// Did the ground of the world change near this brick? What lies within 4 cells of it counts, a thing is never thinner than half a cell, and a little more for rounding.
bool asks_again(int region, ivec3 b) {
    float cell = level_of(region_level(region)).cell * 16.0;
    vec3 lo = region_origin(region) + cell * (vec3(b * 8) - 5.5), hi = lo + 19.0 * cell;
    int boxes = int(rule[R_HEAD + 2].z);
    for (int k = 0; k < boxes; k++) if (all(lessThan(lo, real(rule[R_ASKS + k * 2]).xyz + real(rule[R_ASKS + k * 2 + 1]).xyz)) && all(greaterThan(hi, real(rule[R_ASKS + k * 2]).xyz))) return true;
    return false;
}

// ---- bricks ------------------------------------------------------------------------------------------------------------
// head: key, tick it was last needed, place in the table, walls (0: none near) | what goes on around it (AROUND_), bed + 1 of those who fall asleep, -, is new
// then for each eighth of the brick the eight bricks around that corner, two in a word
const int BRICK = 10;
uint brick_key(int region, ivec3 b) { return uint(region) << 15 | uint(b.x << 10 | b.y << 5 | b.z); }
// The eight bricks around the corner of the eighth that a cell lies in. Good for everything up to 4 cells away.
struct Corner { uvec4 near; ivec3 upper; };
Corner corner_of(int slot, ivec3 cell) {
    ivec3 e = cell >> 2;      // 0: lower half, 1: upper half
    return Corner(brick[slot * BRICK + 2 + e.x * 4 + e.y * 2 + e.z], e);
}
// The cell of the grid at a place counted from the brick's own first cell, or -1.
int cell_at(Corner c, ivec3 p) {
    ivec3 b = (p >> 3) + 1 - c.upper;                   // 0: lower brick of the pair, 1: upper
    if (any(lessThan(b, ivec3(0))) || any(greaterThan(b, ivec3(1)))) return -1;
    int i = b.x * 4 + b.y * 2 + b.z;
    uint two = i < 4 ? (i < 2 ? c.near.x : c.near.y) : i < 6 ? c.near.z : c.near.w, slot = (i & 1) == 0 ? two & 0xffffu : two >> 16;
    ivec3 l = p & 7;
    return slot == 0u ? -1 : int(slot) * 512 + l.x * 64 + l.y * 8 + l.z;
}
ivec3 cell_local(int cell) { return ivec3(cell >> 6 & 7, cell >> 3 & 7, cell & 7); }

// ---- lists --------------------------------------------------------------------------------------------------------------
// Upper 14 bits: number of the step, so that lists of old steps count as empty without ever being emptied. Eight numbers
// per tick: 0 to 5 for the steps, one for the lists of what joins, one that is never used and means "emptied".
const uint INDEX = 0x3ffffu;  // 18 bits: MOST + 3 POOL entries
const uint IS_BIG = INDEX + 1u;                         // marks beside the number of the next entry: big() in particle.glsl;
const uint IS_FIRM = INDEX * 4u + 4u;                    // it has a shape: no liquid and no gas
const uint IS_WHOLE = INDEX * 8u + 8u;                   // a solid in one piece: no grains, no liquid, no gas. The ground stops it in the nodes (step.comp, PASS 2)
const uint IS_WET = INDEX * 16u + 16u;                   // a liquid: where it meets a solid in one piece it has a motion of its own, as another solid has (step.comp, PASS 5)
const int GRAINS = 1;                                    // the piece of all sand and gravel that is poured (not of snow: it floats): where water is between the grains, they have a motion of their own (step.comp, PASS 5)
// Water holds back a grain that falls through it by 9.81 / 0.126 of its speed per second: then a grain of 1 mm falls with 0.126 m/s, as it does in nature (Ferguson and Church, 2004:
// w = R g D^2 / (18 v + root(0.75 R g D^3)), R = 1.65).
const float WATER_HOLDS = 77.857;
const float GRAINS_FILL = 0.6;                           // so much of a heap of sand or gravel is stone (2650 kg/m3, the heap 1600): the rest is room for water
const int SLIPS = 25;                                    // from this bit on: 1 + 126 x its friction, only beside IS_WHOLE
const uint IS_IMAGE = INDEX * 2u + 2u;                   // nobody who reads from the grid: an image, or water of the sea outside of a window
const int JOINING = 6, EMPTIED = 7;
uint stamp_of(int run, int which) { return uint((run * 8 + which) & 0x3fff) << 18; }
int side() { return run_ & 1; }                         // which of the two tables of bricks belongs to this tick
int table_at(int which, int h) { return W_TABLE + (which * TABLE + h) * 3; }
int first_place(uint key) { return int((key * 2654435769u) >> 19); }
int find(uint key, int which) {                         // place of a brick in the table, or -1
    int h = first_place(key);
    for (int i = 0; i < 128; i++) {
        uint k = work[table_at(which, h)];
        if (k == key + 1u) return h;
        if (k == 0u) return -1;
        h = (h + 1) & (TABLE - 1);
    }
    return -1;
}
// The cell of a place in a region, when the place of its brick in the table is known.
int cell_in(int h, ivec3 cell) {
    ivec3 l = cell & 7;
    return int(work[table_at(side(), h) + 1]) * 512 + l.x * 64 + l.y * 8 + l.z;
}

// run_: number of the tick, counting only those that were calculated: when nothing is awake there is nothing to do.
// flag_: 1 the ground changed, 4 the hash is wanted, 8 there are windows of the sea, 16 something may wake sleepers from outside, 32 who may, falls
// asleep in this tick, 64 second round for those that were just called back, 128 matter may rest; from 256 on: number of the window that a pass is for
const int HAS_SEA = 8, HAS_STIRS = 16, TO_BED = 32, CALLED = 64, RESTS_ON = 128, HAS_PIECES = 256, HAS_LAND = 512, ASKS_NEAR = 1024;

// ---- particles ----------------------------------------------------------------------------------------------------------
// The kind of a particle: recipe (12 bits), region (8 bits, from 16 on), and between and above them the piece it belongs to (12 bits). Two solids with different numbers
// are two bodies: where they meet, each keeps its own motion. 0: none; it goes along with whatever is beside it.
int recipe_of(int kind) { return kind & 0xfff; }
int region_of(int kind) { return kind >> 16 & 0xff; }
int piece_of(int kind) { return (kind >> 12 & 15) | (kind >> 20 & 0xff0); }
int kind_of(int recipe, int region) { return region << 16 | recipe; }
int moved_kind(int kind, int region) { return (kind & 0xff00ffff) | region << 16; }     // the same thing in another region
int thing_of(int kind) { return kind & 0xff00ffff; }     // recipe and piece
vec3 part(ivec3 pos) { return vec3(float(pos.x & 1048575), float(pos.y & 1048575), float(pos.z & 1048575)) * P20; }

// flags in at[].w; above them, for a held particle, what it counts in F_WANT (15 bits), and whether it counts as split in F_LESS
const int COSTS_AT = 11;
const uint SPLITS_SOON = 1u << 26;
const uint IS_LEVEL = 31u;    // the level, counted from 0
const uint IS_ALIVE = 32u, IS_SHARED = 64u, IS_UP = 128u, IS_DOWN = 256u, IS_STILL = 512u, IS_GONE = 1024u, IS_PAIR = 1u << 27, IS_BESIDE = 1u << 28;      // IS_PAIR: a piece, with another one or a liquid near; IS_BESIDE: a liquid with a piece near

#endif
