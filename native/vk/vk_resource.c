// native/vk/vk_resource.c (WS1): buffers, textures and handles, and the table that gives shared things their numbers.
#include "vk_local.h"
#include <stdlib.h>

enum { MOST_THINGS = 8192 };
static Thing *things;                                   // number 0 stays empty, so a handle of zeroes is always wrong
static uint32_t things_used = 1, free_list[MOST_THINGS], free_count;
Handle numbers[NUMBERS];
uint64_t numbers_version = 1;
VkSampler sampler_linear, sampler_nearest;

const FormatInfo formats[9] = {                         // in the order of gfx::Format; docs/GPU_FORMATS.md
    { VK_FORMAT_R8G8B8A8_UNORM, 4, 4, true, "rgba8" },
    { VK_FORMAT_A2B10G10R10_UNORM_PACK32, 4, 11, true, "rgb10_a2" },
    { VK_FORMAT_R16G16B16A16_SFLOAT, 8, 2, true, "rgba16f" },
    { VK_FORMAT_B10G11R11_UFLOAT_PACK32, 4, 8, true, "r11f_g11f_b10f" },
    { VK_FORMAT_R16G16_SFLOAT, 4, 7, true, "rg16f" },
    { VK_FORMAT_R16_SFLOAT, 2, 9, true, "r16f" },
    { VK_FORMAT_R32_SFLOAT, 4, 3, false, "r32f" },
    { VK_FORMAT_R32_UINT, 4, 33, false, "r32ui" },
    { VK_FORMAT_R32G32B32A32_UINT, 16, 30, false, "rgba32ui" },
};

// ── Handles ─────────────────────────────────────────────────────────────────────────────

const char *kind_name(Kind kind) {
    static const char *const names[] = { "nothing", "a buffer", "a texture", "a pipeline" };
    return names[kind];
}
Thing *thing_at(const Handle *h) {
    Thing *t = h->index && h->index < things_used ? &things[h->index] : NULL;
    return t && t->kind != NOTHING && t->generation == h->generation ? t : NULL;
}
Thing *thing(const Handle *h, Kind kind, const char *who) {
    Thing *t = thing_at(h);
    if (t && t->kind == kind) return t;
    if (t) host_complain("gfx::%s: needs %s, but got %s", who, kind_name(kind), kind_name(t->kind));
    else if (h->index) host_complain("gfx::%s: needs %s, but this handle was already destroyed", who, kind_name(kind));
    else host_complain("gfx::%s: needs %s, but got an empty handle", who, kind_name(kind));
    return NULL;
}

Handle thing_new(Kind kind, Thing **out) {
    uint32_t i = free_count ? free_list[--free_count] : things_used < MOST_THINGS ? things_used++ : 0;
    if (!i) { host_logf(3, "gfx: more than %d buffers, textures and pipelines", MOST_THINGS); *out = NULL; return (Handle){ 0 }; }
    uint32_t generation = things[i].generation + 1;
    things[i] = (Thing){ .kind = kind, .generation = generation };
    *out = &things[i];
    return (Handle){ i, generation };
}
static void thing_end(Handle h) {                       // nothing of it stays: at the end, all that is still here is destroyed
    free(things[h.index].copy);
    things[h.index] = (Thing){ .kind = NOTHING, .generation = h.generation + 1 };
    free_list[free_count++] = h.index;
}

// ── Making and destroying ───────────────────────────────────────────────────────────────

bool buffer_make(uint64_t bytes, VkBufferUsageFlags usage, Purpose purpose, VkBuffer *buffer, Piece *piece) {
    VkBufferCreateInfo info = { .sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, .size = bytes, .usage = usage };
    if (!vk_ok(vkCreateBuffer(vk.device, &info, NULL, buffer), "making a buffer")) return false;
    VkMemoryRequirements needs;
    vkGetBufferMemoryRequirements(vk.device, *buffer, &needs);
    if (memory_take(needs, purpose, piece)) {
        if (vk_ok(vkBindBufferMemory(vk.device, *buffer, piece->memory, piece->at), "placing a buffer")) return true;
        memory_give(piece);
    }
    vkDestroyBuffer(vk.device, *buffer, NULL);
    *buffer = VK_NULL_HANDLE;
    return false;
}

static bool make_buffer(Thing *t) {                     // of t->bytes, empty
    if (!buffer_make(t->bytes, VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT,
                     FOR_BUFFERS, &t->buffer, &t->piece)) return false;
    frame_clear_buffer(t->buffer, t->bytes);
    return true;
}
static bool make_texture(Thing *t) {                    // of its size and format, empty
    VkImageCreateInfo info = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO, .imageType = t->depth > 1 ? VK_IMAGE_TYPE_3D : VK_IMAGE_TYPE_2D, .format = formats[t->format].vk,
        .extent = { t->width, t->height, t->depth }, .mipLevels = 1, .arrayLayers = 1, .samples = VK_SAMPLE_COUNT_1_BIT, .tiling = VK_IMAGE_TILING_OPTIMAL,
        .usage = VK_IMAGE_USAGE_STORAGE_BIT | VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT,
    };
    VkImageFormatProperties can;
    VkFormatProperties kinds;
    vkGetPhysicalDeviceFormatProperties(vk.physical, info.format, &kinds);
    if (vkGetPhysicalDeviceImageFormatProperties(vk.physical, info.format, info.imageType, info.tiling, info.usage, 0, &can) < 0 ||
        t->width > can.maxExtent.width || t->height > can.maxExtent.height || t->depth > can.maxExtent.depth ||
        (formats[t->format].linear && !(kinds.optimalTilingFeatures & VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT))) {
        host_complain("gfx::texture: this chip has no %s texture of %u x %u x %u", formats[t->format].name, t->width, t->height, t->depth);
        return false;
    }
    if (!vk_ok(vkCreateImage(vk.device, &info, NULL, &t->image), "making a texture")) return false;
    VkMemoryRequirements needs;
    vkGetImageMemoryRequirements(vk.device, t->image, &needs);
    VkImageViewCreateInfo look = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, .image = t->image, .viewType = t->depth > 1 ? VK_IMAGE_VIEW_TYPE_3D : VK_IMAGE_VIEW_TYPE_2D,
        .format = info.format, .subresourceRange = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 },
    };
    if (memory_take(needs, FOR_IMAGES, &t->piece) && vk_ok(vkBindImageMemory(vk.device, t->image, t->piece.memory, t->piece.at), "placing a texture") &&
        vk_ok(vkCreateImageView(vk.device, &look, NULL, &t->view), "looking at a texture")) {
        frame_clear_image(t->image);
        return true;
    }
    vkDestroyImage(vk.device, t->image, NULL);
    memory_give(&t->piece);
    t->image = VK_NULL_HANDLE;
    return false;
}

void gfx_buffer(uint64_t bytes, Handle *out) {
    *out = (Handle){ 0 };
    bytes = bytes < 16 ? 16 : (bytes + 3) & ~3ull;
    if (bytes > vk.about.limits.maxStorageBufferRange) {
        host_complain("gfx::buffer: %llu bytes, but this chip allows %u in one buffer", (unsigned long long)bytes, vk.about.limits.maxStorageBufferRange);
        return;
    }
    Thing *t;
    Handle h = thing_new(BUFFER, &t);
    if (!t) return;
    t->bytes = bytes;
    if (make_buffer(t)) *out = h; else thing_end(h);
}

void gfx_texture(uint32_t width, uint32_t height, uint32_t depth, uint32_t format, Handle *out) {
    *out = (Handle){ 0 };
    uint32_t most = depth > 1 ? vk.about.limits.maxImageDimension3D : vk.about.limits.maxImageDimension2D;
    if (format >= 9 || !width || !height || !depth || width > most || height > most || depth > most) {
        host_complain("gfx::texture: %u x %u x %u is not possible; this chip allows up to %u per side", width, height, depth, most);
        return;
    }
    Thing *t;
    Handle h = thing_new(TEXTURE, &t);
    if (!t) return;
    t->width = width; t->height = height; t->depth = depth; t->format = format;
    t->linear = formats[format].linear;
    t->bytes = (uint64_t)width * height * depth * formats[format].bytes;
    if (make_texture(t)) *out = h; else thing_end(h);
}

// ── Copies for a lost device ────────────────────────────────────────────────────────────
// What the processor wrote and no shader changes can be written once more. For anything else the owner has to do it.

enum { MOST_COPIED = 16 << 20 };

void thing_keep(Thing *t, uint64_t offset, Bytes data) {
    if (t->calculated || t->bytes > MOST_COPIED) return;
    if (!t->copy) t->copy = calloc(1, t->bytes);
    if (t->copy) memcpy(t->copy + offset, data.data, (size_t)data.len);
}
void thing_calculated(Thing *t) {
    t->calculated = true;
    free(t->copy);
    t->copy = NULL;
}

void gfx_destroy(const Handle *what) {
    if (!what->index) return;
    Thing *t = thing_at(what);
    if (!t) { host_complain("gfx::destroy: this handle was already destroyed"); return; }
    for (int i = 0; i < NUMBERS; i++)
        if (numbers[i].index == what->index && numbers[i].generation == what->generation) { numbers[i] = (Handle){ 0 }; numbers_version++; }
    frame_later(t->buffer, t->image, t->view, t->piece, t->pipeline);
    thing_end(*what);
}

void gfx_put(uint32_t number, const Handle *what) {
    if (number >= NUMBERS || number == NUMBER_SCREEN) { host_complain("gfx::put: the number %u does not exist (shaders/common/bindings.glsl)", number); return; }
    if (what->index) {
        Thing *t = thing_at(what);
        if (!t || t->kind == PIPELINE) { host_complain("gfx::put: number %u needs a buffer or a texture, but got %s", number, t ? "a pipeline" : "a destroyed handle"); return; }
    }
    numbers[number] = *what;
    numbers_version++;
}

static bool open_samplers(void) {
    VkSamplerCreateInfo info = {
        .sType = VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO, .magFilter = VK_FILTER_LINEAR, .minFilter = VK_FILTER_LINEAR,
        .addressModeU = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, .addressModeV = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
        .addressModeW = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
    };
    if (!vk_ok(vkCreateSampler(vk.device, &info, NULL, &sampler_linear), "making a sampler")) return false;
    info.magFilter = info.minFilter = VK_FILTER_NEAREST;
    return vk_ok(vkCreateSampler(vk.device, &info, NULL, &sampler_nearest), "making a sampler");
}
bool resources_open(void) {
    if (!things) things = calloc(MOST_THINGS, sizeof *things);
    return things && open_samplers();
}

void resources_lose(void) {
    for (uint32_t i = 1; i < things_used; i++) {
        Thing *t = &things[i];
        if (t->buffer) vkDestroyBuffer(vk.device, t->buffer, NULL);
        if (t->view) vkDestroyImageView(vk.device, t->view, NULL);
        if (t->image) vkDestroyImage(vk.device, t->image, NULL);
        if (t->kind == PIPELINE) pipeline_lose(t->pipeline);
        t->buffer = VK_NULL_HANDLE; t->view = VK_NULL_HANDLE; t->image = VK_NULL_HANDLE; t->piece = (Piece){ 0 };
    }
    if (sampler_linear) vkDestroySampler(vk.device, sampler_linear, NULL);
    if (sampler_nearest) vkDestroySampler(vk.device, sampler_nearest, NULL);
    sampler_linear = sampler_nearest = VK_NULL_HANDLE;
}

bool resources_again(void) {
    for (uint32_t i = 1; i < things_used; i++) {
        Thing *t = &things[i];
        Handle h = { i, t->generation };
        // One that finds no room any more is gone, like one that was destroyed. Its owner makes a smaller one; the game does not end for it.
        if ((t->kind == BUFFER && !make_buffer(t)) || (t->kind == TEXTURE && !make_texture(t))) { host_logf(3, "graphics: no memory for a thing of %u kB any more", (unsigned)(t->bytes >> 10)); thing_end(h); continue; }
        if (t->kind == PIPELINE) pipeline_again(t->pipeline);
        if (!t->copy) continue;
        Bytes all = { t->copy, (int64_t)t->bytes };
        if (t->kind == BUFFER) gfx_write_buffer(&h, 0, all); else gfx_write_texture(&h, all);
    }
    numbers_version++;                                  // every descriptor set has to be made again
    return true;
}

void resources_close(void) {
    resources_lose();
    for (uint32_t i = 1; i < things_used; i++) {
        if (things[i].kind == PIPELINE) pipeline_free(things[i].pipeline);
        free(things[i].copy);
    }
    free(things);
    things = NULL;
    things_used = 1; free_count = 0;
    memset(numbers, 0, sizeof numbers);
}
