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

void gfx_buffer(uint64_t bytes, Handle *out) {
    *out = (Handle){ 0 };
    bytes = bytes < 16 ? 16 : (bytes + 3) & ~3ull;
    if (bytes > vk.about.limits.maxStorageBufferRange) {
        host_complain("gfx::buffer: %llu bytes, but this chip allows %u in one buffer", (unsigned long long)bytes, vk.about.limits.maxStorageBufferRange);
        return;
    }
    VkBuffer buffer;
    Piece piece;
    if (!buffer_make(bytes, VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT,
                     FOR_BUFFERS, &buffer, &piece)) return;
    Thing *t;
    *out = thing_new(BUFFER, &t);
    if (!t) { vkDestroyBuffer(vk.device, buffer, NULL); memory_give(&piece); return; }
    t->buffer = buffer; t->piece = piece; t->bytes = bytes;
    frame_clear_buffer(buffer, bytes);
}

void gfx_texture(uint32_t width, uint32_t height, uint32_t depth, uint32_t format, Handle *out) {
    *out = (Handle){ 0 };
    uint32_t most = depth > 1 ? vk.about.limits.maxImageDimension3D : vk.about.limits.maxImageDimension2D;
    if (format >= 9 || !width || !height || !depth || width > most || height > most || depth > most) {
        host_complain("gfx::texture: %u x %u x %u is not possible; this chip allows up to %u per side", width, height, depth, most);
        return;
    }
    VkImageCreateInfo info = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO, .imageType = depth > 1 ? VK_IMAGE_TYPE_3D : VK_IMAGE_TYPE_2D, .format = formats[format].vk,
        .extent = { width, height, depth }, .mipLevels = 1, .arrayLayers = 1, .samples = VK_SAMPLE_COUNT_1_BIT, .tiling = VK_IMAGE_TILING_OPTIMAL,
        .usage = VK_IMAGE_USAGE_STORAGE_BIT | VK_IMAGE_USAGE_SAMPLED_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT,
    };
    VkImageFormatProperties can;
    VkFormatProperties kinds;
    vkGetPhysicalDeviceFormatProperties(vk.physical, info.format, &kinds);
    if (vkGetPhysicalDeviceImageFormatProperties(vk.physical, info.format, info.imageType, info.tiling, info.usage, 0, &can) < 0 ||
        width > can.maxExtent.width || height > can.maxExtent.height || depth > can.maxExtent.depth ||
        (formats[format].linear && !(kinds.optimalTilingFeatures & VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT))) {
        host_complain("gfx::texture: this chip has no %s texture of %u x %u x %u", formats[format].name, width, height, depth);
        return;
    }
    VkImage image;
    if (!vk_ok(vkCreateImage(vk.device, &info, NULL, &image), "making a texture")) return;
    VkMemoryRequirements needs;
    vkGetImageMemoryRequirements(vk.device, image, &needs);
    Piece piece = { 0 };
    VkImageView view = VK_NULL_HANDLE;
    VkImageViewCreateInfo look = {
        .sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, .image = image, .viewType = depth > 1 ? VK_IMAGE_VIEW_TYPE_3D : VK_IMAGE_VIEW_TYPE_2D,
        .format = info.format, .subresourceRange = { VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1 },
    };
    Thing *t = NULL;
    if (memory_take(needs, FOR_IMAGES, &piece) && vk_ok(vkBindImageMemory(vk.device, image, piece.memory, piece.at), "placing a texture") &&
        vk_ok(vkCreateImageView(vk.device, &look, NULL, &view), "looking at a texture")) *out = thing_new(TEXTURE, &t);
    if (!t) {
        if (view) vkDestroyImageView(vk.device, view, NULL);
        vkDestroyImage(vk.device, image, NULL);
        memory_give(&piece);
        return;
    }
    t->image = image; t->view = view; t->piece = piece;
    t->width = width; t->height = height; t->depth = depth; t->format = format;
    t->linear = formats[format].linear;
    t->bytes = (uint64_t)width * height * depth * formats[format].bytes;
    frame_clear_image(image);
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

bool resources_open(void) {
    things = calloc(MOST_THINGS, sizeof *things);
    if (!things) return false;
    VkSamplerCreateInfo info = {
        .sType = VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO, .magFilter = VK_FILTER_LINEAR, .minFilter = VK_FILTER_LINEAR,
        .addressModeU = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, .addressModeV = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
        .addressModeW = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE,
    };
    if (!vk_ok(vkCreateSampler(vk.device, &info, NULL, &sampler_linear), "making a sampler")) return false;
    info.magFilter = info.minFilter = VK_FILTER_NEAREST;
    return vk_ok(vkCreateSampler(vk.device, &info, NULL, &sampler_nearest), "making a sampler");
}

void resources_close(void) {
    for (uint32_t i = 1; i < things_used; i++) {
        Thing *t = &things[i];
        if (t->buffer) vkDestroyBuffer(vk.device, t->buffer, NULL);
        if (t->view) vkDestroyImageView(vk.device, t->view, NULL);
        if (t->image) vkDestroyImage(vk.device, t->image, NULL);
        if (t->kind == PIPELINE) pipeline_free(t->pipeline);
    }
    if (sampler_linear) vkDestroySampler(vk.device, sampler_linear, NULL);
    if (sampler_nearest) vkDestroySampler(vk.device, sampler_nearest, NULL);
    free(things);
    things = NULL;
    things_used = 1; free_count = 0;
    memset(numbers, 0, sizeof numbers);
}
