// native/vk/vk_local.h (WS1): what the files of native/vk/ share with each other. Overview: docs/ARCHITECTURE.md §5.1.
#pragma once
#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>
#include "vk.h"
#include "spirv.h"
#include "../platform/main.h"

// Vulkan is loaded while running, so a missing driver gives a sentence instead of a program that does not start.
#define VK_GLOBAL_FUNCTIONS(F) F(CreateInstance) F(EnumerateInstanceVersion) F(EnumerateInstanceLayerProperties)
#define VK_INSTANCE_FUNCTIONS(F) F(DestroyInstance) F(EnumeratePhysicalDevices) F(GetPhysicalDeviceProperties) F(GetPhysicalDeviceProperties2) \
    F(GetPhysicalDeviceFeatures) F(GetPhysicalDeviceMemoryProperties) F(GetPhysicalDeviceMemoryProperties2) F(GetPhysicalDeviceQueueFamilyProperties) \
    F(GetPhysicalDeviceFormatProperties) F(GetPhysicalDeviceImageFormatProperties) F(EnumerateDeviceExtensionProperties) F(CreateDevice) F(GetDeviceProcAddr)
#define VK_WINDOW_FUNCTIONS(F) F(DestroySurfaceKHR) F(GetPhysicalDeviceSurfaceSupportKHR) F(GetPhysicalDeviceSurfaceCapabilitiesKHR) \
    F(GetPhysicalDeviceSurfaceFormatsKHR)
#define VK_DEVICE_FUNCTIONS(F) F(DestroyDevice) F(GetDeviceQueue) F(DeviceWaitIdle) F(QueueSubmit) F(QueueWaitIdle) F(AllocateMemory) F(FreeMemory) \
    F(MapMemory) F(BindBufferMemory) F(BindImageMemory) F(GetBufferMemoryRequirements) F(GetImageMemoryRequirements) \
    F(CreateBuffer) F(DestroyBuffer) F(CreateImage) F(DestroyImage) F(CreateImageView) F(DestroyImageView) F(CreateSampler) \
    F(DestroySampler) F(CreateShaderModule) F(DestroyShaderModule) F(CreatePipelineCache) F(DestroyPipelineCache) F(GetPipelineCacheData) \
    F(CreateComputePipelines) F(CreateGraphicsPipelines) F(DestroyPipeline) F(CreatePipelineLayout) F(DestroyPipelineLayout) \
    F(CreateDescriptorSetLayout) F(DestroyDescriptorSetLayout) F(CreateDescriptorPool) F(DestroyDescriptorPool) \
    F(AllocateDescriptorSets) F(UpdateDescriptorSets) F(CreateRenderPass) F(DestroyRenderPass) F(CreateFramebuffer) F(DestroyFramebuffer) \
    F(CreateFence) F(DestroyFence) F(ResetFences) F(GetFenceStatus) F(WaitForFences) F(CreateSemaphore) F(DestroySemaphore) \
    F(CreateQueryPool) F(DestroyQueryPool) F(GetQueryPoolResults) F(CreateCommandPool) F(DestroyCommandPool) F(AllocateCommandBuffers) \
    F(ResetCommandBuffer) F(BeginCommandBuffer) F(EndCommandBuffer) F(CmdPipelineBarrier) F(CmdBindPipeline) F(CmdBindDescriptorSets) \
    F(CmdPushConstants) F(CmdDispatch) F(CmdDispatchIndirect) F(CmdCopyBuffer) F(CmdCopyBufferToImage) F(CmdCopyImageToBuffer) \
    F(CmdFillBuffer) F(CmdClearColorImage) F(CmdBeginRenderPass) F(CmdEndRenderPass) F(CmdSetViewport) F(CmdSetScissor) F(CmdDraw) \
    F(CmdResetQueryPool) F(CmdWriteTimestamp)
#define VK_SWAPCHAIN_FUNCTIONS(F) F(CreateSwapchainKHR) F(DestroySwapchainKHR) F(GetSwapchainImagesKHR) F(AcquireNextImageKHR) F(QueuePresentKHR)
#define DECLARE(name) extern PFN_vk##name vk##name;
VK_GLOBAL_FUNCTIONS(DECLARE) VK_INSTANCE_FUNCTIONS(DECLARE) VK_WINDOW_FUNCTIONS(DECLARE) VK_DEVICE_FUNCTIONS(DECLARE) VK_SWAPCHAIN_FUNCTIONS(DECLARE)
#undef DECLARE

typedef struct {
    VkInstance instance;
    VkPhysicalDevice physical;
    VkDevice device;
    VkQueue queue;                     // the only one
    uint32_t family, stamp_bits;
    VkPhysicalDeviceProperties about;
    VkPhysicalDeviceMemoryProperties memory;
    uint64_t largest_piece;                             // the most that one request for memory may ask for
    struct { int longest_ms; uint64_t memory; } weak;   // tests: a driver that gives up early, see weak_read
    bool headless, exact, lost;        // exact: "round to even" is promised, so this device calculates like every other
    char driver[640];                  // in words, for reports
} Vk;
extern Vk vk;

bool vk_ok(VkResult result, const char *what);          // logs what failed; notices a lost device
const char *vk_result_name(VkResult result);
bool device_gone(void);                                 // the driver gave up, or a test pretends it
void device_again(void);                                // opens the chip again; every handle keeps its meaning

// ── vk_memory.c: a few big blocks, cut into pieces ──────────────────────────────────────
typedef struct Block Block;
typedef struct { Block *block; VkDeviceMemory memory; VkDeviceSize at, bytes; uint8_t *mapped; } Piece;
typedef enum { FOR_BUFFERS, FOR_IMAGES, FOR_WRITING, FOR_READING } Purpose;         // the last two are visible to the processor
bool memory_take(VkMemoryRequirements needs, Purpose purpose, Piece *out);
void memory_give(Piece *piece);
void memory_close(void);
uint64_t memory_used(void);

// Offsets inside something of a fixed size.
typedef struct { uint64_t at, bytes; } Range;
typedef struct { Range *free; int count, room; } Ranges;
void ranges_begin(Ranges *r, uint64_t bytes);
bool ranges_take(Ranges *r, uint64_t bytes, uint64_t align, uint64_t *at);
void ranges_give(Ranges *r, uint64_t at, uint64_t bytes);

// ── vk_resource.c: buffers and textures, and the table of numbers ───────────────────────
typedef enum { NOTHING, BUFFER, TEXTURE, PIPELINE } Kind;
typedef struct Pipeline Pipeline;
typedef struct {
    Kind kind;
    uint32_t generation;
    VkBuffer buffer;
    VkImage image;
    VkImageView view;
    Piece piece;
    uint64_t bytes;
    uint32_t width, height, depth, format;
    bool linear;
    bool calculated;                   // a shader may have written here, so there is no copy
    uint8_t *copy;                     // what the processor wrote, for a lost device
    Pipeline *pipeline;
} Thing;
Thing *thing_at(const Handle *h);                               // of any kind; NULL: empty or destroyed
Thing *thing(const Handle *h, Kind kind, const char *who);      // NULL and a line in the log: wrong kind, or destroyed
const char *kind_name(Kind kind);                               // "a buffer"
Handle thing_new(Kind kind, Thing **out);
bool resources_open(void);
void resources_close(void);
void resources_lose(void);                                      // the device goes, the handles stay
bool resources_again(void);
void thing_keep(Thing *t, uint64_t offset, Bytes data);         // notes what the processor writes
void thing_calculated(Thing *t);                                // a shader may write to it from now on
extern Handle numbers[NUMBERS];
extern uint64_t numbers_version;                                // counts every change of the table
extern VkSampler sampler_linear, sampler_nearest;
typedef struct { VkFormat vk; uint8_t bytes, spirv; bool linear; const char *name; } FormatInfo;
extern const FormatInfo formats[9];
bool buffer_make(uint64_t bytes, VkBufferUsageFlags usage, Purpose purpose, VkBuffer *buffer, Piece *piece);

// ── vk_pipeline.c ───────────────────────────────────────────────────────────────────────
bool pipelines_open(void);
void pipelines_rest(void);                              // first of all, before frames_close
void pipelines_close(void);
void pipeline_lose(Pipeline *p);                                // its Vulkan objects go, the shader stays
void pipeline_again(Pipeline *p);
void pipeline_free(Pipeline *p);
// Waits until the pipeline is ready and binds it with its resources. False: it cannot run; the reason is in the log.
bool pipeline_bind(VkCommandBuffer cmd, const Handle *h, Bytes push, bool graphics);

// ── vk_frame.c: recording, submitting, the screen ───────────────────────────────────────
bool frames_open(void);
void frames_close(void);
VkCommandBuffer frame_cmd(void);                                // what is being recorded; opens it when needed
uint64_t frame_serial(void);                                    // number of the submission that is being recorded
uint64_t frame_finished(void);                                  // all submissions up to this number are done
void frames_say_lost(void);                             // for the log: what the chip was busy with when it gave up
void frame_wait(uint64_t serial);
void frame_later(VkBuffer buffer, VkImage image, VkImageView view, Piece piece, Pipeline *pipeline);     // destroys it when nobody uses it
void frame_clear_buffer(VkBuffer buffer, uint64_t bytes);
void frame_clear_image(VkImage image);
extern VkRenderPass screen_pass;
extern bool screen_deep;                                // the screen has a depth buffer too: gfx_deep_screen was called before gfx_init
extern uint32_t headless_width, headless_height, headless_turn;  // set before frames_open
