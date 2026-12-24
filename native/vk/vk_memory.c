// native/vk/vk_memory.c (WS1): graphics memory in a few big blocks. Buffers and images never share a block, so their
// different rules about neighbours never matter.
#include "vk_local.h"
#include <stdlib.h>

enum { BLOCK_BYTES = 64 << 20 };
// A chip with less than 1 GB gets smaller blocks: of 128 MB, three blocks of 64 with hardly anything in them would leave nothing for the picture.
static uint64_t block_bytes(void) {
    uint64_t heap = 0;
    for (uint32_t i = 0; i < vk.memory.memoryHeapCount; i++) if (vk.memory.memoryHeaps[i].size > heap) heap = vk.memory.memoryHeaps[i].size;
    return heap && heap / 16 < BLOCK_BYTES ? (heap / 16 < (4 << 20) ? 4 << 20 : heap / 16) : BLOCK_BYTES;
}
struct Block {
    Block *next;
    VkDeviceMemory memory;
    uint64_t bytes;
    uint32_t type;
    Purpose purpose;
    uint8_t *mapped;
    Ranges ranges;
    int pieces;
};
static Block *blocks;
static uint64_t used;

// ── Ranges: free places, sorted, neighbours joined ──────────────────────────────────────

static bool insert(Ranges *r, int i, Range one) {
    if (r->count == r->room) {
        int room = r->room ? r->room * 2 : 32;
        Range *bigger = realloc(r->free, (size_t)room * sizeof *bigger);
        if (!bigger) return false;
        r->free = bigger; r->room = room;
    }
    memmove(r->free + i + 1, r->free + i, (size_t)(r->count - i) * sizeof *r->free);
    r->free[i] = one;
    r->count++;
    return true;
}
static void drop(Ranges *r, int i) {
    memmove(r->free + i, r->free + i + 1, (size_t)(r->count - i - 1) * sizeof *r->free);
    r->count--;
}
void ranges_begin(Ranges *r, uint64_t bytes) { r->count = 0; insert(r, 0, (Range){ 0, bytes }); }

bool ranges_take(Ranges *r, uint64_t bytes, uint64_t align, uint64_t *at) {
    if (!align) align = 1;
    int best = -1;
    uint64_t best_waste = UINT64_MAX;
    for (int i = 0; i < r->count; i++) {                 // the place that fits best
        uint64_t start = (r->free[i].at + align - 1) / align * align, end = r->free[i].at + r->free[i].bytes;
        if (start + bytes > end) continue;
        uint64_t waste = r->free[i].bytes - bytes;
        if (waste < best_waste) { best_waste = waste; best = i; }
    }
    if (best < 0) return false;
    Range f = r->free[best];
    uint64_t start = (f.at + align - 1) / align * align;
    drop(r, best);
    if (start + bytes < f.at + f.bytes) insert(r, best, (Range){ start + bytes, f.at + f.bytes - start - bytes });
    if (start > f.at) insert(r, best, (Range){ f.at, start - f.at });
    *at = start;
    return true;
}
void ranges_give(Ranges *r, uint64_t at, uint64_t bytes) {
    int i = 0;
    while (i < r->count && r->free[i].at < at) i++;
    bool before = i > 0 && r->free[i - 1].at + r->free[i - 1].bytes == at, after = i < r->count && r->free[i].at == at + bytes;
    if (before && after) { r->free[i - 1].bytes += bytes + r->free[i].bytes; drop(r, i); }
    else if (before) r->free[i - 1].bytes += bytes;
    else if (after) { r->free[i].at = at; r->free[i].bytes += bytes; }
    else insert(r, i, (Range){ at, bytes });
}

// ── Blocks ──────────────────────────────────────────────────────────────────────────────

static int find_type(uint32_t allowed, Purpose purpose) {
    enum { LOCAL = VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, SEEN = VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT, CACHED = VK_MEMORY_PROPERTY_HOST_CACHED_BIT };
    static const VkMemoryPropertyFlags wish[4][3] = { { LOCAL, 0, 0 }, { LOCAL, 0, 0 }, { SEEN, SEEN, SEEN }, { SEEN | CACHED, SEEN, SEEN } };
    for (int k = 0; k < 3; k++)
        for (uint32_t i = 0; i < vk.memory.memoryTypeCount; i++)
            if ((allowed >> i & 1) && (vk.memory.memoryTypes[i].propertyFlags & wish[purpose][k]) == wish[purpose][k]) return (int)i;
    return -1;
}

static bool room_for(uint64_t bytes) {                   // tests: a chip with little memory (weak_read in vk_device.c)
    if (!vk.weak.memory) return true;
    for (const Block *b = blocks; b; b = b->next) bytes += b->bytes;
    return bytes <= vk.weak.memory;
}
bool memory_take(VkMemoryRequirements needs, Purpose purpose, Piece *out) {
    int type = find_type(needs.memoryTypeBits, purpose);
    if (type < 0) { host_logf(3, "vulkan: no memory of the right kind"); return false; }
    for (Block *b = blocks; b; b = b->next) {
        uint64_t at;
        if (b->type != (uint32_t)type || b->purpose != purpose || !ranges_take(&b->ranges, needs.size, needs.alignment, &at)) continue;
        b->pieces++;
        used += needs.size;
        *out = (Piece){ b, b->memory, at, needs.size, b->mapped ? b->mapped + at : NULL };
        return true;
    }
    Block *b = calloc(1, sizeof *b);
    if (!b) return false;
    b->bytes = needs.size > block_bytes() / 2 ? needs.size : block_bytes();
    b->type = (uint32_t)type;
    b->purpose = purpose;
    VkMemoryAllocateInfo info = { .sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, .allocationSize = b->bytes, .memoryTypeIndex = b->type };
    VkResult r = room_for(b->bytes) ? vkAllocateMemory(vk.device, &info, NULL, &b->memory) : VK_ERROR_OUT_OF_DEVICE_MEMORY;
    if (r < 0 && b->bytes > needs.size) {
        b->bytes = info.allocationSize = needs.size;
        r = room_for(b->bytes) ? vkAllocateMemory(vk.device, &info, NULL, &b->memory) : VK_ERROR_OUT_OF_DEVICE_MEMORY;
    }
    if (!vk_ok(r, "taking memory")) { free(b); return false; }
    if (purpose >= FOR_WRITING && !vk_ok(vkMapMemory(vk.device, b->memory, 0, VK_WHOLE_SIZE, 0, (void **)&b->mapped), "opening memory")) {
        vkFreeMemory(vk.device, b->memory, NULL); free(b); return false;
    }
    ranges_begin(&b->ranges, b->bytes);
    b->next = blocks;
    blocks = b;
    return memory_take(needs, purpose, out);
}

void memory_give(Piece *p) {
    if (!p->block) return;
    Block *b = p->block;
    ranges_give(&b->ranges, p->at, p->bytes);
    used -= p->bytes;
    if (--b->pieces == 0 && b->bytes != block_bytes()) {   // big single things give their memory back at once
        Block **at = &blocks;
        while (*at != b) at = &(*at)->next;
        *at = b->next;
        vkFreeMemory(vk.device, b->memory, NULL);
        free(b->ranges.free);
        free(b);
    }
    *p = (Piece){ 0 };
}

uint64_t memory_used(void) { return used; }

void memory_close(void) {
    while (blocks) {
        Block *b = blocks;
        blocks = b->next;
        vkFreeMemory(vk.device, b->memory, NULL);
        free(b->ranges.free);
        free(b);
    }
    used = 0;
}
