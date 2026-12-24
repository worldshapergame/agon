// tests/render/store_test.c (WS6): a graphics driver as on a phone, for store_test.goose. The driver of the tests makes machine code when a shader is first used, and its
// store holds nothing. This one needs its time for every shader when it is asked to make it, unless the store it was opened with knows it.
#include "../../native/vk/vk_local.h"
#include <SDL3/SDL.h>
#include <stdlib.h>
#include <string.h>

enum { MOST = 256, HEAD = 32, EACH = 64 };             // bytes that its store begins with, as every driver's does, and bytes for one shader
static SDL_Mutex *mutex;
static uint64_t known[MOST], codes[MOST];               // what the store holds; the code of each module
static VkShaderModule modules[MOST];
static int known_count, module_count, slow_count, opened_with, at_once, most_at_once;
static int silent, asked;                               // hands back no shaders, like the driver of the virtual phone; how often it was asked for its store
static int32_t cost;                                    // milliseconds for a shader
static PFN_vkCreateShaderModule real_module;
static PFN_vkCreatePipelineCache real_cache;
static PFN_vkCreateComputePipelines real_compute;

static VKAPI_ATTR VkResult VKAPI_CALL module(VkDevice d, const VkShaderModuleCreateInfo *info, const VkAllocationCallbacks *a, VkShaderModule *out) {
    VkResult r = real_module(d, info, a, out);
    uint64_t h = info->codeSize;
    for (size_t i = 0; i < info->codeSize / 4; i++) h = (h ^ info->pCode[i]) * 1099511628211u;
    SDL_LockMutex(mutex);
    modules[module_count % MOST] = *out;  codes[module_count++ % MOST] = h;
    SDL_UnlockMutex(mutex);
    return r;
}
static VKAPI_ATTR VkResult VKAPI_CALL open_cache(VkDevice d, const VkPipelineCacheCreateInfo *info, const VkAllocationCallbacks *a, VkPipelineCache *out) {
    known_count = opened_with = info->initialDataSize > HEAD ? (int)((info->initialDataSize - HEAD) / EACH) : 0;
    for (int i = 0; i < known_count; i++) memcpy(&known[i], (const uint8_t *)info->pInitialData + HEAD + i * EACH, 8);
    VkPipelineCacheCreateInfo empty = *info;
    empty.initialDataSize = 0;  empty.pInitialData = NULL;
    return real_cache(d, &empty, a, out);
}
static VKAPI_ATTR VkResult VKAPI_CALL cache_data(VkDevice d, VkPipelineCache c, size_t *bytes, void *data) {
    (void)d; (void)c;
    SDL_LockMutex(mutex);
    size_t all = silent ? 20 : HEAD + (size_t)known_count * EACH;
    if (!data) asked++;
    if (data) {
        uint8_t whole[HEAD + MOST * EACH] = { HEAD, 0, 0, 0, 1 };
        for (int i = 0; i < known_count; i++) memcpy(whole + HEAD + i * EACH, &known[i], 8);
        if (*bytes < all) all = *bytes;
        memcpy(data, whole, all);
    }
    *bytes = all;
    SDL_UnlockMutex(mutex);
    return VK_SUCCESS;
}
static VKAPI_ATTR VkResult VKAPI_CALL compute(VkDevice d, VkPipelineCache c, uint32_t n, const VkComputePipelineCreateInfo *info, const VkAllocationCallbacks *a, VkPipeline *out) {
    uint64_t code = 0;
    bool there = false;
    SDL_LockMutex(mutex);
    for (int i = 0; i < SDL_min(module_count, MOST); i++) if (modules[i] == info->stage.module) code = codes[i];
    for (int i = 0; i < known_count; i++) if (known[i] == code) there = true;
    if (!there) { slow_count++;  at_once++;  most_at_once = SDL_max(most_at_once, at_once); }
    SDL_UnlockMutex(mutex);
    if (!there) {
        SDL_Delay((Uint32)cost);
        SDL_LockMutex(mutex);
        at_once--;
        if (known_count < MOST) known[known_count++] = code;
        SDL_UnlockMutex(mutex);
    }
    return real_compute(d, c, n, info, a, out);
}

static void path_of(char *path, size_t room) { SDL_snprintf(path, room, "%scache/pipelines.bin", files_folder()); }

// Agon begins again with such a driver. fresh: without a stored file
void store_begin(int32_t ms, int32_t fresh) {
    if (!mutex) {
        mutex = SDL_CreateMutex();
        real_module = vkCreateShaderModule;  real_cache = vkCreatePipelineCache;  real_compute = vkCreateComputePipelines;
    }
    pipelines_rest();
    pipelines_close();
    char path[1024];
    path_of(path, sizeof path);
    if (fresh) SDL_RemovePath(path);
    vkCreateShaderModule = module;  vkCreatePipelineCache = open_cache;  vkCreateComputePipelines = compute;  vkGetPipelineCacheData = cache_data;
    cost = ms;  slow_count = most_at_once = asked = 0;
    pipelines_open();
}
int32_t store_slow(void) { return slow_count; }         // shaders that this driver had to make since then
int32_t store_opened_with(void) { return opened_with; } // shaders that it was given from the file
int32_t store_at_once(void) { return most_at_once; }
int64_t store_bytes(void) {                             // of the file; 0: there is none
    char path[1024];
    path_of(path, sizeof path);
    SDL_PathInfo info;
    return SDL_GetPathInfo(path, &info) ? (int64_t)info.size : 0;
}
void store_silent(int32_t yes) { SDL_LockMutex(mutex);  silent = yes;  SDL_UnlockMutex(mutex); }
int32_t store_asked(void) { return asked; }
void store_small(void) {                                // the file of 76 bytes that the first form of the store wrote on the virtual phone
    char path[1024];
    path_of(path, sizeof path);
    uint8_t small[76] = "AGONPIP1";
    files_save(path, small, sizeof small);
}
void store_damage(int32_t at, int32_t shorter) {        // one byte is another one; the end is missing
    char path[1024];
    path_of(path, sizeof path);
    size_t bytes = 0;
    uint8_t *data = files_load(path, &bytes);
    if (at >= 0) data[at] ^= 1;
    files_save(path, data, bytes - (size_t)shorter);
    SDL_free(data);
}
