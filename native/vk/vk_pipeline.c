// native/vk/vk_pipeline.c (WS1): shaders become pipelines on a few threads in the background, for the engine and for mods
// alike. The first `run` of one waits for it. What a shader needs is read from its SPIR-V (spirv.c).
// What the driver made is stored in cache/pipelines.bin while the game runs (WS6): Android ends an app without telling it.
#include "vk_local.h"
#include <SDL3/SDL.h>
#include <stdlib.h>

enum { SETS_AT_ONCE = 8 };
typedef struct Pool { struct Pool *next; VkDescriptorPool pool; } Pool;
typedef struct { VkDescriptorSet set; uint64_t last_used; bool filled; Handle bound[NUMBERS]; } Set;   // `bound` in the order of `used`

struct Pipeline {
    Pipeline *next;                                     // in the queue of the thread
    char name[96];
    uint32_t *code[2];
    uint64_t words[2];
    ShaderNeeds needs[2];                               // compute: only the first; else vertex, fragment
    bool graphics, deep, soft;                          // deep: what is nearer covers what is farther, and nothing shines through; soft: it shines through, but not through what is deep
    uint8_t used[NUMBERS], use[NUMBERS];                // the numbers this pipeline touches, and as what
    int used_count;
    uint32_t push_bytes;
    VkDescriptorSetLayout set_layout;
    VkPipelineLayout layout;
    VkPipeline pipeline;
    SDL_AtomicInt state;                                // 0 waits, 1 ready, 2 failed
    bool dropped;                                       // destroyed while it was still being made
    bool broken;                                        // the shader itself is wrong: never tried again
    bool wanted;                                        // somebody waits for it: it goes before the others
    Pool *pools;
    Set *sets;
    int set_count;
    uint64_t seen_version;
    int current;
};

enum { MOST_MAKERS = 3 };
static SDL_Thread *makers[MOST_MAKERS];
static SDL_Mutex *mutex;
static SDL_Condition *changed;
static Pipeline *first, *working[MOST_MAKERS];
static bool ending;
static VkPipelineCache cache;
static bool cache_grew, storing;
static uint64_t unsaved;                                // milliseconds of work that are not in the file yet
static uint64_t stored_hash;                            // of what the file holds
static int made_count;                                  // since the queue was empty, and since when
static uint64_t made_since;
static int made_all, in_vain;                           // since the start; so many it were when the driver last said that it hands back none (0: it does, or was not asked yet)

// ── Making ──────────────────────────────────────────────────────────────────────────────

// A device without the promise of equal rounding may not even be asked for it. It then plays alone (§5.1).
static uint64_t without_rounding(uint32_t *code, uint64_t words) {
    uint64_t to = 5;
    for (uint64_t i = 5; i < words;) {
        uint32_t n = code[i] >> 16, op = code[i] & 0xffff;
        bool drop = (op == 17 && code[i + 1] == 4467) || (op == 16 && n == 4 && code[i + 2] == 4462) ||
                    (op == 10 && strncmp((const char *)(code + i + 1), "SPV_KHR_float_controls", (n - 1) * 4) == 0);
        if (!drop) { memmove(code + to, code + i, n * 4ull); to += n; }
        i += n;
    }
    return to;
}

static VkShaderModule module_of(const Pipeline *p, int i) {
    VkShaderModuleCreateInfo info = { .sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .codeSize = p->words[i] * 4, .pCode = p->code[i] };
    VkShaderModule m = VK_NULL_HANDLE;
    vk_ok(vkCreateShaderModule(vk.device, &info, NULL, &m), p->name);
    return m;
}

static bool make(Pipeline *p) {
    VkShaderModule modules[2] = { module_of(p, 0), p->graphics ? module_of(p, 1) : VK_NULL_HANDLE };
    bool fine = modules[0] && (!p->graphics || modules[1]);
    VkResult r = VK_ERROR_INITIALIZATION_FAILED;
    if (fine && !p->graphics) {
        VkComputePipelineCreateInfo info = {
            .sType = VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO, .layout = p->layout,
            .stage = { .sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_COMPUTE_BIT, .module = modules[0], .pName = p->needs[0].entry },
        };
        r = vkCreateComputePipelines(vk.device, cache, 1, &info, NULL, &p->pipeline);
    } else if (fine) {
        VkPipelineShaderStageCreateInfo stages[2] = {
            { .sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_VERTEX_BIT, .module = modules[0], .pName = p->needs[0].entry },
            { .sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_FRAGMENT_BIT, .module = modules[1], .pName = p->needs[1].entry },
        };
        VkPipelineVertexInputStateCreateInfo vertices = { .sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO };
        VkPipelineInputAssemblyStateCreateInfo triangles = { .sType = VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO, .topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST };
        VkPipelineViewportStateCreateInfo viewport = { .sType = VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO, .viewportCount = 1, .scissorCount = 1 };
        VkPipelineRasterizationStateCreateInfo fill = { .sType = VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO, .cullMode = VK_CULL_MODE_NONE, .lineWidth = 1 };
        VkPipelineMultisampleStateCreateInfo samples = { .sType = VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO, .rasterizationSamples = VK_SAMPLE_COUNT_1_BIT };
        VkPipelineColorBlendAttachmentState over = {        // colours come multiplied with their alpha; alpha 1 covers
            .blendEnable = VK_TRUE, .srcColorBlendFactor = VK_BLEND_FACTOR_ONE, .dstColorBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA,
            .srcAlphaBlendFactor = VK_BLEND_FACTOR_ONE, .dstAlphaBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA, .colorWriteMask = 15,
        };
        VkPipelineColorBlendStateCreateInfo blend = { .sType = VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO, .attachmentCount = 1, .pAttachments = &over };
        if (p->deep && !p->soft) over = (VkPipelineColorBlendAttachmentState){ .colorWriteMask = 15 };
        VkPipelineDepthStencilStateCreateInfo depth = { .sType = VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO, .depthTestEnable = p->deep, .depthWriteEnable = p->deep && !p->soft, .depthCompareOp = VK_COMPARE_OP_LESS };
        static const VkDynamicState moving[2] = { VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR };
        VkPipelineDynamicStateCreateInfo dynamic = { .sType = VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO, .dynamicStateCount = 2, .pDynamicStates = moving };
        VkGraphicsPipelineCreateInfo info = {
            .sType = VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO, .stageCount = 2, .pStages = stages, .pVertexInputState = &vertices,
            .pInputAssemblyState = &triangles, .pViewportState = &viewport, .pRasterizationState = &fill, .pMultisampleState = &samples,
            .pDepthStencilState = screen_deep ? &depth : NULL, .pColorBlendState = &blend, .pDynamicState = &dynamic, .layout = p->layout, .renderPass = screen_pass,
        };
        r = vkCreateGraphicsPipelines(vk.device, cache, 1, &info, NULL, &p->pipeline);
    }
    for (int i = 0; i < 2; i++) if (modules[i]) vkDestroyShaderModule(vk.device, modules[i], NULL);
    return fine && vk_ok(r, p->name);
}

void pipeline_lose(Pipeline *p) {                       // the thread is at rest, or has nothing to do with this one
    if (p->pipeline) vkDestroyPipeline(vk.device, p->pipeline, NULL);
    if (p->layout) vkDestroyPipelineLayout(vk.device, p->layout, NULL);
    if (p->set_layout) vkDestroyDescriptorSetLayout(vk.device, p->set_layout, NULL);
    while (p->pools) { Pool *next = p->pools->next; vkDestroyDescriptorPool(vk.device, p->pools->pool, NULL); free(p->pools); p->pools = next; }
    free(p->sets);
    p->pipeline = VK_NULL_HANDLE; p->layout = VK_NULL_HANDLE; p->set_layout = VK_NULL_HANDLE;
    p->sets = NULL; p->set_count = 0; p->current = -1;
}
static void really_free(Pipeline *p) {
    pipeline_lose(p);
    free(p->code[0]); free(p->code[1]); free(p);
}

// ── Storing ─────────────────────────────────────────────────────────────────────────────

// Before the driver's own bytes: whose they are, and whether they are whole. A driver is not asked to read a file that is not from itself.
typedef struct { char magic[8]; uint64_t bytes, hash; uint32_t vendor, device, driver; uint8_t uuid[VK_UUID_SIZE]; uint32_t spare; } StoreHead;

// So few bytes hold no shader. A driver that makes machine code only when a shader is first used hands back nothing but its name: the head that Vulkan prescribes has 32 bytes, the virtual
// phone's driver gives 20 of them, Mesa's driver for Adreno 36 before the first shader is made. One real shader has hundreds.
enum { NO_SHADERS = 64 };

static void cache_path(char *path, size_t room) { SDL_snprintf(path, room, "%scache/pipelines.bin", files_folder()); }
static uint64_t hash_of(const uint8_t *data, size_t bytes) {
    uint64_t h = 14695981039346656037u;
    for (size_t i = 0; i < bytes; i++) h = (h ^ data[i]) * 1099511628211u;
    return h;
}
static StoreHead head_for(const uint8_t *data, size_t bytes) {
    StoreHead h = { .magic = "AGONPIP1", .bytes = bytes, .hash = hash_of(data, bytes), .vendor = vk.about.vendorID, .device = vk.about.deviceID, .driver = vk.about.driverVersion };
    memcpy(h.uuid, vk.about.pipelineCacheUUID, sizeof h.uuid);
    return h;
}
// The driver's bytes in the file, or NULL: there is none, it is damaged, or it belongs to another chip or driver
static const uint8_t *stored(const uint8_t *file, size_t bytes, size_t *inside) {
    if (!file) return NULL;
    if (bytes > sizeof(StoreHead)) {
        StoreHead right = head_for(file + sizeof right, bytes - sizeof right);
        if (memcmp(file, &right, sizeof right) == 0) { *inside = bytes - sizeof right; stored_hash = right.hash; return file + sizeof right; }
    }
    host_logf(1, "the stored shaders are damaged or from another driver: they are made again");
    return NULL;
}
static int64_t cache_store(void) {                      // one thread at a time (`storing`), or none is there any more. The number of bytes, 0: nothing new, -1: the driver hands back no shaders
    size_t bytes = 0;
    if (!cache || !files_folder()[0] || vkGetPipelineCacheData(vk.device, cache, &bytes, NULL) < 0) return 0;
    if (bytes <= NO_SHADERS) return -1;
    uint8_t *file = malloc(sizeof(StoreHead) + bytes);
    if (file && vkGetPipelineCacheData(vk.device, cache, &bytes, file + sizeof(StoreHead)) >= 0) {
        StoreHead head = head_for(file + sizeof head, bytes);
        char path[1024];
        cache_path(path, sizeof path);
        memcpy(file, &head, sizeof head);
        if (head.hash == stored_hash || !files_save(path, file, sizeof head + bytes)) bytes = 0;
        else stored_hash = head.hash;
    } else bytes = 0;
    free(file);
    return (int64_t)bytes;
}
static bool all_made(void) {                            // the mutex is held
    if (first) return false;
    for (int i = 0; i < MOST_MAKERS; i++) if (working[i]) return false;
    return true;
}
// Writes the file when all is made, and before that whenever two seconds of work would be lost: a player who gives up during a long first start loses nothing.
// A driver that handed back none is asked again only when four times as many are made, and at the end: the question waits until the driver has drawn its picture, and in software that is a second.
static void store_if_due(void) {                        // the mutex is held
    while (!storing && !ending && cache_grew && (all_made() || unsaved >= 2000)) {
        bool all = all_made(), ask = !in_vain || made_all >= 4 * in_vain;
        int count = made_count, asked_at = made_all;
        uint64_t from = made_since, now = SDL_GetTicks();
        storing = true; cache_grew = false; unsaved = 0;
        if (all) made_count = 0;
        SDL_UnlockMutex(mutex);
        int64_t bytes = ask ? cache_store() : -1;
        if (all && bytes >= 0) host_logf(1, "%d shaders made in %d ms; %d kB stored in %d ms", count, (int)(now - from), (int)(bytes / 1024), (int)(SDL_GetTicks() - now));
        else if (all) host_logf(1, "%d shaders made in %d ms; the driver hands back none to store%s", count, (int)(now - from), ask ? "" : " (not asked again)");
        SDL_LockMutex(mutex);
        if (ask) in_vain = bytes < 0 ? asked_at : 0;
        storing = false;
    }
}

// ── The threads ─────────────────────────────────────────────────────────────────────────

// The first thread takes them as they come. The others take the longest, because the last one that is finished decides how long a player waits. Before all goes what somebody waits for.
static Pipeline *take(int maker) {
    Pipeline **best = &first;
    for (Pipeline **at = &first; *at; at = &(*at)->next) if ((*at)->wanted) { best = at; maker = 0; break; }
    if (maker) for (Pipeline **at = &first; *at; at = &(*at)->next) if ((*at)->words[0] + (*at)->words[1] > (*best)->words[0] + (*best)->words[1]) best = at;
    Pipeline *p = *best;
    *best = p->next;
    return p;
}
static int SDLCALL work(void *number) {
    int me = (int)(intptr_t)number;
#ifndef SDL_PLATFORM_ANDROID
    SDL_SetCurrentThreadPriority(SDL_THREAD_PRIORITY_LOW);      // (Android puts threads of low priority on its slowest cores: there a player waits minutes for the first picture)
#endif
    SDL_LockMutex(mutex);
    for (;;) {
        while (!first && !ending) SDL_WaitCondition(changed, mutex);
        if (ending) break;
        Pipeline *p = working[me] = take(me);
        uint64_t from = SDL_GetTicks();
        if (!made_count) made_since = from;
        SDL_UnlockMutex(mutex);
        bool fine = make(p);
        uint64_t took = SDL_GetTicks() - from;
        if (took >= 500) host_logf(1, "shader %s: made in %d ms", p->name, (int)took);
        SDL_LockMutex(mutex);
        cache_grew = true;
        unsaved += took;
        made_count++; if (fine) made_all++;
        working[me] = NULL;
        if (p->dropped) really_free(p);
        else SDL_SetAtomicInt(&p->state, fine ? 1 : 2);
        SDL_BroadcastCondition(changed);
        store_if_due();
    }
    SDL_UnlockMutex(mutex);
    return 0;
}

void pipeline_free(Pipeline *p) {
    if (!p) return;
    SDL_LockMutex(mutex);
    for (int i = 0; i < MOST_MAKERS; i++) if (p == working[i]) { p->dropped = true; SDL_UnlockMutex(mutex); return; }     // the thread frees it
    for (Pipeline **at = &first; *at; at = &(*at)->next) if (*at == p) { *at = p->next; break; }
    SDL_UnlockMutex(mutex);
    really_free(p);
}

// ── From the caller ─────────────────────────────────────────────────────────────────────

static const char *take_code(Pipeline *p, int i, const uint32_t *code, uint64_t bytes, uint32_t stage) {
    if (bytes % 4 || bytes < 24) return "this is not a compiled shader";
    p->code[i] = malloc(bytes);
    if (!p->code[i]) return "not enough memory";
    memcpy(p->code[i], code, bytes);
    p->words[i] = bytes / 4;
    const char *problem = spirv_read(p->code[i], p->words[i], &p->needs[i]);
    if (problem) return problem;
    if (p->needs[i].stage != stage) return "this shader is of another kind (.comp, .vert, .frag)";
    if (!vk.exact) p->words[i] = without_rounding(p->code[i], p->words[i]);
    return NULL;
}

static const char *prepare(Pipeline *p) {
    static char text[200];
    uint32_t buffers = 0, textures = 0, images = 0, push = 0;
    p->used_count = 0;
    for (int n = 0; n < (int)sizeof p->needs[0].use; n++) {
        uint8_t a = p->needs[0].use[n], b = p->needs[1].use[n];
        if (!a && !b) continue;
        if (n >= NUMBERS) return "a resource has a number that does not exist (shaders/common/bindings.glsl)";
        if (a && b && a != b) return "the two shaders use one number for two kinds of resources";
        p->used[p->used_count] = (uint8_t)n;
        p->use[p->used_count++] = a ? a : b;
        uint8_t use = a ? a : b;
        buffers += use == USE_BUFFER; textures += use == USE_TEXTURE; images += use == USE_IMAGE;
    }
    for (int i = 0; i < 2; i++) if (p->needs[i].push_bytes > push) push = p->needs[i].push_bytes;
    if (buffers > MOST_STORAGE_BUFFERS || images > MOST_STORAGE_IMAGES || textures > MOST_TEXTURES) {
        SDL_snprintf(text, sizeof text, "uses %u storage buffers, %u storage images and %u textures; allowed are %d, %d and %d", buffers, images, textures,
                     MOST_STORAGE_BUFFERS, MOST_STORAGE_IMAGES, MOST_TEXTURES);
        return text;
    }
    if (p->push_bytes > MOST_PUSH_BYTES || p->push_bytes % 4) return "push data is at most 128 bytes, and a multiple of 4";
    if (push > p->push_bytes) {
        SDL_snprintf(text, sizeof text, "its push block has %u bytes, but %u were announced", push, p->push_bytes);
        return text;
    }
    static const VkDescriptorType types[] = { 0, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, VK_DESCRIPTOR_TYPE_STORAGE_IMAGE };
    VkShaderStageFlags stages = p->graphics ? VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT : VK_SHADER_STAGE_COMPUTE_BIT;
    VkDescriptorSetLayoutBinding list[NUMBERS];
    for (int i = 0; i < p->used_count; i++)
        list[i] = (VkDescriptorSetLayoutBinding){ .binding = p->used[i], .descriptorType = types[p->use[i]], .descriptorCount = 1, .stageFlags = stages };
    VkDescriptorSetLayoutCreateInfo set = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .bindingCount = (uint32_t)p->used_count, .pBindings = list };
    if (!vk_ok(vkCreateDescriptorSetLayout(vk.device, &set, NULL, &p->set_layout), p->name)) return "the driver refused its resources";
    VkPushConstantRange range = { stages, 0, p->push_bytes };
    VkPipelineLayoutCreateInfo layout = {
        .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = 1, .pSetLayouts = &p->set_layout,
        .pushConstantRangeCount = p->push_bytes ? 1 : 0, .pPushConstantRanges = &range,
    };
    if (!vk_ok(vkCreatePipelineLayout(vk.device, &layout, NULL, &p->layout), p->name)) return "the driver refused its resources";
    return NULL;
}

static void queue(Pipeline *p) {                        // for the thread
    SDL_LockMutex(mutex);
    p->next = NULL;
    Pipeline **at = &first;
    while (*at) at = &(*at)->next;
    *at = p;
    SDL_BroadcastCondition(changed);
    SDL_UnlockMutex(mutex);
}
static void begin(Pipeline *p, const char *problem, Handle *out) {
    if (!problem) problem = prepare(p);
    p->current = -1;
    if (problem) {
        host_logf(3, "shader %s: %s", p->name, problem);
        SDL_SetAtomicInt(&p->state, 2);
    }
    Thing *t;
    *out = thing_new(PIPELINE, &t);
    if (!t) { really_free(p); return; }
    t->pipeline = p;
    p->broken = problem;
    if (!problem) queue(p);
}
void pipeline_again(Pipeline *p) {                      // on another device than before
    if (p->broken) return;
    if (!vk.exact) for (int i = 0; i < 2; i++) if (p->code[i]) p->words[i] = without_rounding(p->code[i], p->words[i]);
    const char *problem = prepare(p);
    if (problem) host_logf(3, "shader %s: %s", p->name, problem);
    SDL_SetAtomicInt(&p->state, problem ? 2 : 0);
    if (!problem) queue(p);
}

static const EmbeddedShader *find(Bytes name) {
    for (uint32_t i = 0; i < embedded_shader_count; i++)
        if (strlen(embedded_shaders[i].name) == (size_t)name.len && memcmp(embedded_shaders[i].name, name.data, (size_t)name.len) == 0) return &embedded_shaders[i];
    return NULL;
}
static const char *take_embedded(Pipeline *p, int i, Bytes name, uint32_t stage) {
    const EmbeddedShader *s = find(name);
    return s ? take_code(p, i, s->code, s->bytes, stage) : "there is no shader with this name in shaders/";
}

void gfx_compute(Bytes shader, uint32_t push_bytes, Handle *out) {
    Pipeline *p = calloc(1, sizeof *p);
    if (!p) return;
    SDL_snprintf(p->name, sizeof p->name, "%.*s", (int)shader.len, shader.data);
    p->push_bytes = push_bytes;
    begin(p, take_embedded(p, 0, shader, STAGE_COMPUTE), out);
}

static void graphics(Bytes vert, Bytes frag, uint32_t push_bytes, bool deep, bool soft, Handle *out) {
    Pipeline *p = calloc(1, sizeof *p);
    if (!p) return;
    SDL_snprintf(p->name, sizeof p->name, "%.*s + %.*s", (int)vert.len, vert.data, (int)frag.len, frag.data);
    p->push_bytes = push_bytes;
    p->graphics = true;
    p->deep = deep && screen_deep;
    p->soft = soft;
    const char *problem = take_embedded(p, 0, vert, STAGE_VERTEX);
    if (!problem) problem = take_embedded(p, 1, frag, STAGE_FRAGMENT);
    begin(p, problem, out);
}
void gfx_graphics(Bytes vert, Bytes frag, uint32_t push_bytes, Handle *out) { graphics(vert, frag, push_bytes, false, false, out); }
void gfx_graphics_deep(Bytes vert, Bytes frag, uint32_t push_bytes, Handle *out) { graphics(vert, frag, push_bytes, true, false, out); }
void gfx_graphics_soft(Bytes vert, Bytes frag, uint32_t push_bytes, Handle *out) { graphics(vert, frag, push_bytes, true, true, out); }

void gfx_compute_from_spirv(Bytes spirv, uint32_t push_bytes, Handle *out) {
    Pipeline *p = calloc(1, sizeof *p);
    if (!p) return;
    SDL_strlcpy(p->name, "from a mod", sizeof p->name);
    p->push_bytes = push_bytes;
    begin(p, take_code(p, 0, (const uint32_t *)spirv.data, (uint64_t)spirv.len, STAGE_COMPUTE), out);
}

bool gfx_is_ready(const Handle *pipeline, bool *worked) {
    Thing *t = thing(pipeline, PIPELINE, "is_ready");
    int state = t ? SDL_GetAtomicInt(&t->pipeline->state) : 2;
    *worked = state == 1;
    return state != 0;
}

// ── Binding ─────────────────────────────────────────────────────────────────────────────

static bool more_sets(Pipeline *p) {
    static const VkDescriptorType types[] = { VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, VK_DESCRIPTOR_TYPE_STORAGE_IMAGE };
    VkDescriptorPoolSize sizes[3];
    uint32_t n = 0;
    for (int k = 0; k < 3; k++) {
        uint32_t count = 0;
        for (int i = 0; i < p->used_count; i++) count += p->use[i] == k + 1;
        if (count) sizes[n++] = (VkDescriptorPoolSize){ types[k], count * SETS_AT_ONCE };
    }
    if (!n) sizes[n++] = (VkDescriptorPoolSize){ types[0], 1 };                  // a pipeline without any resource
    Pool *pool = calloc(1, sizeof *pool);
    Set *sets = realloc(p->sets, (size_t)(p->set_count + SETS_AT_ONCE) * sizeof *sets);
    if (sets) p->sets = sets;
    if (!pool || !sets) { free(pool); return false; }
    VkDescriptorPoolCreateInfo info = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, .maxSets = SETS_AT_ONCE, .poolSizeCount = n, .pPoolSizes = sizes };
    if (!vk_ok(vkCreateDescriptorPool(vk.device, &info, NULL, &pool->pool), p->name)) { free(pool); return false; }
    pool->next = p->pools;
    p->pools = pool;
    VkDescriptorSetLayout layouts[SETS_AT_ONCE];
    VkDescriptorSet made[SETS_AT_ONCE];
    for (int i = 0; i < SETS_AT_ONCE; i++) layouts[i] = p->set_layout;
    VkDescriptorSetAllocateInfo take = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, .descriptorPool = pool->pool, .descriptorSetCount = SETS_AT_ONCE, .pSetLayouts = layouts };
    if (!vk_ok(vkAllocateDescriptorSets(vk.device, &take, made), p->name)) return false;
    for (int i = 0; i < SETS_AT_ONCE; i++) p->sets[p->set_count + i] = (Set){ .set = made[i] };
    p->set_count += SETS_AT_ONCE;
    return true;
}

// Finds what stands under every number this pipeline uses. False: something is missing or of the wrong kind.
static bool collect(Pipeline *p, Handle *now) {
    for (int i = 0; i < p->used_count; i++) {
        int n = p->used[i];
        now[i] = numbers[n];
        const char *wrong = NULL;
        char detail[160];
        Thing *t = thing_at(&now[i]);
        Kind kind = p->use[i] == USE_BUFFER ? BUFFER : TEXTURE;
        if (!t) wrong = "nothing was put there";
        else if (t->kind != kind) {
            SDL_snprintf(detail, sizeof detail, "it needs %s, but %s was put there", kind_name(kind), kind_name(t->kind));
            wrong = detail;
        } else if (kind == TEXTURE) {
            const ShaderNeeds *needs = p->needs[0].use[n] ? &p->needs[0] : &p->needs[1];
            if (needs->is_3d[n] != (t->depth > 1)) wrong = needs->is_3d[n] ? "the shader wants a 3D texture, this one is 2D" : "the shader wants a 2D texture, this one is 3D";
            else if (p->use[i] == USE_IMAGE && needs->format[n] != formats[t->format].spirv) {
                SDL_snprintf(detail, sizeof detail, "the format in the shader is not that of the texture, which is %s", formats[t->format].name);
                wrong = detail;
            }
        }
        if (wrong) { host_complain("shader %s does not run: number %d: %s", p->name, n, wrong); return false; }
    }
    return true;
}

static void fill(Pipeline *p, Set *s, const Handle *now) {
    VkWriteDescriptorSet writes[NUMBERS];
    VkDescriptorBufferInfo buffers[NUMBERS];
    VkDescriptorImageInfo images[NUMBERS];
    for (int i = 0; i < p->used_count; i++) {
        Thing *t = thing(&now[i], p->use[i] == USE_BUFFER ? BUFFER : TEXTURE, p->name);
        writes[i] = (VkWriteDescriptorSet){ .sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, .dstSet = s->set, .dstBinding = p->used[i], .descriptorCount = 1 };
        if (p->use[i] == USE_BUFFER) {
            buffers[i] = (VkDescriptorBufferInfo){ t->buffer, 0, VK_WHOLE_SIZE };
            writes[i].descriptorType = VK_DESCRIPTOR_TYPE_STORAGE_BUFFER;
            writes[i].pBufferInfo = &buffers[i];
        } else {
            images[i] = (VkDescriptorImageInfo){ t->linear ? sampler_linear : sampler_nearest, t->view, VK_IMAGE_LAYOUT_GENERAL };
            writes[i].descriptorType = p->use[i] == USE_IMAGE ? VK_DESCRIPTOR_TYPE_STORAGE_IMAGE : VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
            writes[i].pImageInfo = &images[i];
        }
        s->bound[i] = now[i];
        if (p->needs[0].writes[p->used[i]]) thing_calculated(t);
    }
    vkUpdateDescriptorSets(vk.device, (uint32_t)p->used_count, writes, 0, NULL);
    s->filled = true;
}

static bool find_set(Pipeline *p) {
    if (p->current >= 0 && p->seen_version == numbers_version) return true;
    Handle now[NUMBERS];
    if (!collect(p, now)) return false;
    size_t size = (size_t)p->used_count * sizeof *now;
    uint64_t finished = frame_finished();
    int free_one = -1;
    p->current = -1;
    for (int i = 0; i < p->set_count; i++) {
        if (p->sets[i].filled && memcmp(p->sets[i].bound, now, size) == 0) { p->current = i; break; }
        if (free_one < 0 && (!p->sets[i].filled || p->sets[i].last_used <= finished)) free_one = i;
    }
    if (p->current < 0) {
        if (free_one < 0) { free_one = p->set_count; if (!more_sets(p)) return false; }
        fill(p, &p->sets[free_one], now);
        p->current = free_one;
    }
    p->seen_version = numbers_version;
    return true;
}

bool pipeline_bind(VkCommandBuffer cmd, const Handle *h, Bytes push, bool graphics) {
    Thing *t = thing(h, PIPELINE, graphics ? "draw" : "run");
    if (!t) return false;
    Pipeline *p = t->pipeline;
    if (p->graphics != graphics) { host_complain("shader %s: %s", p->name, graphics ? "`draw` needs a pipeline from `graphics`" : "`run` needs one from `compute`"); return false; }
    if (SDL_GetAtomicInt(&p->state) == 0) {
        uint64_t start = SDL_GetTicks();
        SDL_LockMutex(mutex);
        p->wanted = true;
        while (SDL_GetAtomicInt(&p->state) == 0) SDL_WaitCondition(changed, mutex);
        SDL_UnlockMutex(mutex);
        if (SDL_GetTicks() - start > 20) host_logf(1, "waited %d ms for the shader %s", (int)(SDL_GetTicks() - start), p->name);
    }
    if (SDL_GetAtomicInt(&p->state) != 1) {
        host_complain("shader %s does not run: it could not be made", p->name);
        return false;
    }
    if (push.len != (int64_t)p->push_bytes) {
        host_complain("shader %s does not run: got %d bytes of push data, but %u were announced", p->name, (int)push.len, p->push_bytes);
        return false;
    }
    if (!find_set(p)) return false;
    VkPipelineBindPoint point = graphics ? VK_PIPELINE_BIND_POINT_GRAPHICS : VK_PIPELINE_BIND_POINT_COMPUTE;
    vkCmdBindPipeline(cmd, point, p->pipeline);
    Set *s = &p->sets[p->current];
    s->last_used = frame_serial();
    vkCmdBindDescriptorSets(cmd, point, p->layout, 0, 1, &s->set, 0, NULL);
    if (p->push_bytes)
        vkCmdPushConstants(cmd, p->layout, graphics ? VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT : VK_SHADER_STAGE_COMPUTE_BIT, 0, p->push_bytes, push.data);
    return true;
}

// ── Start and end ───────────────────────────────────────────────────────────────────────

bool pipelines_open(void) {
    size_t bytes = 0, inside = 0;
    void *old = NULL;
    char path[1024];
    if (files_folder()[0]) { cache_path(path, sizeof path); old = files_load(path, &bytes); }
    if (old && bytes <= sizeof(StoreHead) + NO_SHADERS) { SDL_RemovePath(path); SDL_free(old); old = NULL; }     // the first form of this store wrote such files
    stored_hash = 0;
    const uint8_t *data = stored(old, bytes, &inside);
    VkPipelineCacheCreateInfo info = { .sType = VK_STRUCTURE_TYPE_PIPELINE_CACHE_CREATE_INFO, .initialDataSize = inside, .pInitialData = data };
    VkResult r = vkCreatePipelineCache(vk.device, &info, NULL, &cache);       // the driver checks it once more
    if (r < 0) { info.initialDataSize = 0; info.pInitialData = NULL; stored_hash = 0; r = vkCreatePipelineCache(vk.device, &info, NULL, &cache); }
    if (data) host_logf(1, "%d kB of stored shaders are there", (int)(inside / 1024));
    SDL_free(old);
    if (!vk_ok(r, "making the pipeline cache")) return false;
    mutex = SDL_CreateMutex();
    changed = SDL_CreateCondition();
    ending = false; storing = false; cache_grew = false; unsaved = 0; made_count = 0; made_all = 0; in_vain = 0;
    int count = SDL_clamp(SDL_GetNumLogicalCPUCores() / 2, 1, MOST_MAKERS);  // never all cores: the game goes on meanwhile
    for (int i = 0; i < count; i++) makers[i] = SDL_CreateThread(work, "shaders", (void *)(intptr_t)i);
    return makers[0] != NULL;
}

// The threads finish what they are making, and end. Before anything goes that it uses: the device, and the pass of the screen (vk_frame.c).
void pipelines_rest(void) {
    if (makers[0]) {
        SDL_LockMutex(mutex);
        ending = true;
        first = NULL;
        SDL_BroadcastCondition(changed);
        SDL_UnlockMutex(mutex);
        for (int i = 0; i < MOST_MAKERS; i++) { if (makers[i]) SDL_WaitThread(makers[i], NULL); makers[i] = NULL; }
        SDL_DestroyMutex(mutex);
        SDL_DestroyCondition(changed);
        mutex = NULL; changed = NULL;
    }
}

void pipelines_close(void) {
    if (cache_grew || in_vain) cache_store();
    cache_grew = false;
    if (cache) vkDestroyPipelineCache(vk.device, cache, NULL);
    cache = VK_NULL_HANDLE;
}
