// shaders/world/layout.glsl (WS3): the one memory of the exact world, as the chip sees it: words of 32 bits, the same as in
// `World.mem` of src/world/. src/world/memory.goose writes it; the numbers below must stay equal to the ones there.
#ifndef AGON_WORLD_LAYOUT
#define AGON_WORLD_LAYOUT
#include "../common/bindings.glsl"

layout(std430, binding = AT_WORLD) readonly buffer WorldMemory { uint w_mem[]; };

// Head: words 0 to 191.
const uint W_VERSION = 0u, W_LAYERS = 1u, W_COLUMNS = 2u, W_COVERS = 3u;               // numbers of records
const uint W_AT_LAYERS = 4u, W_AT_COVERS = 5u, W_AT_TABLES = 6u;                       // where they begin
const uint W_TABLE_FROM = 7u, W_TABLE_BY = 8u, W_RAG = 16u;                            // heights of the tables; a Lattice

// struct Lattice, 16 words, and struct Layer, 52 words (src/world/terrain.goose).
const uint N_A = 0u, N_B = 1u, N_C = 2u, N_FINE = 3u, N_SEED = 4u, N_FROM = 5u, N_FA = 14u, N_FB = 15u;
const uint L_KIND = 0u, L_COARSEST = 1u, L_TABLE = 2u, L_GRID = 3u, L_HEIGHT = 4u, L_RISE = 5u, L_DOWN = 6u, L_BY = 7u, L_SHARP = 8u, L_FROM = 9u,
    L_PART = 10u, L_SHIFT = 11u, L_PATCH_BY = 12u, L_PATCH_SHARP = 13u, L_PATCH_FROM = 14u, L_WIDTH = 15u, L_ABOVE = 16u, L_BELOW = 17u, L_ACROSS = 18u,
    L_RECIPE = 19u, L_MAIN = 20u, L_OTHER = 36u, L_WORDS = 52u;
const int W_SMOOTH = 0, W_RIDGE = 1, W_BILLOW = 2, W_VALLEY = 3, W_TERRACE = 4, W_WARP = 5, W_ROUGH = 6, W_STONES = 7, W_CAVE = 8;
// struct Cover, 12 words.
const uint C_RECIPE = 0u, C_DEPTH = 1u, C_ABOVE = 2u, C_BELOW = 3u, C_FLATTER = 4u, C_STEEPER = 5u, C_BANDS = 6u, C_SHARE = 7u, C_RAGGED = 8u, C_PHASE = 9u, C_WORDS = 12u;

float w_f(uint at) { return uintBitsToFloat(w_mem[at]); }
int w_i(uint at) { return int(w_mem[at]); }

// Values that hold for a whole frame. A shader whose group works on one frame together says so with `#define WORLD_GROUP`
// before its includes; then they lie in the memory of the group and are calculated only once.
#ifdef WORLD_GROUP
#define W_STORE shared
#else
#define W_STORE
#endif
#endif
