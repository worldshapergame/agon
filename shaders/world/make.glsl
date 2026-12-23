// shaders/world/make.glsl (WS3): what blocks.comp and bake.comp share: from the word of a block to its place in the exact world, and
// taking bricks and lists that are free.
#ifndef AGON_WORLD_MAKE
#define AGON_WORLD_MAKE
#define WORLD_GROUP
#define WORLD_PICTURE
#include "edits.glsl"
#include "pages.glsl"

struct PBlock { int index; int level; Spot corner; };          // its level here, and in the exact world
PBlock p_block_of(uint word_at) {
    PBlock b;
    uint n = word_at - P_WINDOWS;
    b.index = int(n >> 15);
    b.level = b.index + P_TO_WORLD;
    uint l = P_LEVEL + uint(b.index) * P_LEVEL_WORDS;
    uvec3 ring = uvec3(n, n >> 5, n >> 10) & 31u;
    int e = b.level + 6;                       // a block is 2^e cells of level 0 wide
    for (int k = 0; k < 3; k++) {
        uint lowest = p_mem[l + V_LOWEST + uint(k)];
        int from = int(lowest) + int((ring[k] - p_mem[l + uint(k)] - lowest) & 31u);           // counted from the anchor's block
        uvec2 c = w_plus(uvec2(p_mem[l + uint(k)], p_mem[l + V_BLOCK_HI + uint(k)]), w_long(from)), w = e >= 0 ? w_left(c, e) : w_right(c, -e);
        b.corner.lo[k] = w.x;
        b.corner.hi[k] = int(w.y);
        b.corner.sub[k] = e >= 0 ? 0 : int(c.x & ((1u << -e) - 1u)) << (15 + e);
    }
    return b;
}
const uint P_NONE = 0xffffffffu;
uint p_take(uint kind) {                       // 0: a brick, 1: a list
    uint s = P_SPARE + kind * 8u, k = atomicAdd(p_mem[s + S_NEXT], 1u);
    if (k < min(p_mem[s + S_COUNT], p_mem[s + S_ROOM])) return p_mem[p_mem[s + S_AT] + k];
    atomicAdd(p_mem[P_COUNTS + 4u + kind], 1u);
    return P_NONE;
}
uint p_waiting(uint queue) {                   // what this group has to do: the place of a word
    uint q = P_QUEUES + queue * 8u;
    return p_mem[p_mem[q + Q_AT] + ((p_mem[q + Q_HEAD] + gl_WorkGroupID.x) & p_mem[q + Q_ROOM])];
}
#endif
