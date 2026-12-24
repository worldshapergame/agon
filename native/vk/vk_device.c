// native/vk/vk_device.c (WS1): finds Vulkan, chooses the graphics chip, checks what the game requires.
#include "vk_local.h"
#include <SDL3/SDL.h>
#include <SDL3/SDL_vulkan.h>
#include <stdio.h>
#include <stdlib.h>

#define DEFINE(name) PFN_vk##name vk##name;
VK_GLOBAL_FUNCTIONS(DEFINE) VK_INSTANCE_FUNCTIONS(DEFINE) VK_WINDOW_FUNCTIONS(DEFINE) VK_DEVICE_FUNCTIONS(DEFINE) VK_SWAPCHAIN_FUNCTIONS(DEFINE)
Vk vk;

static SDL_SharedObject *library;
static PFN_vkGetInstanceProcAddr get;
static VkDebugUtilsMessengerEXT messenger;

const char *vk_result_name(VkResult r) {
    switch (r) {
    case VK_SUCCESS: return "success";
    case VK_NOT_READY: return "not ready";
    case VK_TIMEOUT: return "timeout";
    case VK_ERROR_OUT_OF_HOST_MEMORY: return "out of memory";
    case VK_ERROR_OUT_OF_DEVICE_MEMORY: return "out of graphics memory";
    case VK_ERROR_INITIALIZATION_FAILED: return "initialization failed";
    case VK_ERROR_DEVICE_LOST: return "device lost";
    case VK_ERROR_LAYER_NOT_PRESENT: return "layer not present";
    case VK_ERROR_EXTENSION_NOT_PRESENT: return "extension not present";
    case VK_ERROR_FEATURE_NOT_PRESENT: return "feature not present";
    case VK_ERROR_INCOMPATIBLE_DRIVER: return "incompatible driver";
    case VK_ERROR_SURFACE_LOST_KHR: return "surface lost";
    case VK_ERROR_OUT_OF_DATE_KHR: return "out of date";
    case VK_SUBOPTIMAL_KHR: return "suboptimal";
    default: return "error";
    }
}
bool vk_ok(VkResult r, const char *what) {
    if (r >= 0) return true;
    if (r == VK_ERROR_DEVICE_LOST && !vk.lost) { vk.lost = true; frames_say_lost(); }
    host_logf(3, "vulkan: %s: %s (%d)", what, vk_result_name(r), (int)r);
    return false;
}

static VKAPI_ATTR VkBool32 VKAPI_CALL on_message(VkDebugUtilsMessageSeverityFlagBitsEXT level, VkDebugUtilsMessageTypeFlagsEXT type,
                                                 const VkDebugUtilsMessengerCallbackDataEXT *data, void *nothing) {
    (void)type; (void)nothing;
    host_logf(level >= VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT ? 3 : 2, "vulkan check: %s", data->pMessage);
    return VK_FALSE;
}

static bool open_instance(void) {
#if defined(_WIN32)
    static const char *const names[] = { "vulkan-1.dll" };
#elif defined(__ANDROID__)
    static const char *const names[] = { "libvulkan.so" };
#else
    static const char *const names[] = { "libvulkan.so.1", "libvulkan.so" };
#endif
    for (size_t i = 0; i < SDL_arraysize(names) && !library; i++) library = SDL_LoadObject(names[i]);
    get = library ? (PFN_vkGetInstanceProcAddr)SDL_LoadFunction(library, "vkGetInstanceProcAddr") : NULL;
    if (!get) {
        host_problem("Agon needs Vulkan, and this device has no Vulkan driver. On a PC, installing the newest driver of the graphics card usually helps.");
        return false;
    }
#define LOAD(name) vk##name = (PFN_vk##name)get(NULL, "vk" #name);
    VK_GLOBAL_FUNCTIONS(LOAD)
#undef LOAD
    uint32_t version = VK_API_VERSION_1_0;
    if (vkEnumerateInstanceVersion) vkEnumerateInstanceVersion(&version);
    if (version < VK_API_VERSION_1_1) {
        host_problem("Agon needs Vulkan 1.1, and this device only has Vulkan 1.0. A newer graphics driver or system version may bring it.");
        return false;
    }
    const char *extensions[16], *layer = "VK_LAYER_KHRONOS_validation";
    uint32_t count = 0;
    if (!vk.headless) {
        Uint32 n = 0;
        const char *const *wanted = SDL_Vulkan_GetInstanceExtensions(&n);
        for (Uint32 i = 0; wanted && i < n && count < 14; i++) extensions[count++] = wanted[i];
    }
    bool check = SDL_getenv("AGON_VALIDATE") != NULL;     // tests: Khronos' own checker watches every call
    if (check) extensions[count++] = VK_EXT_DEBUG_UTILS_EXTENSION_NAME;
    VkDebugUtilsMessengerCreateInfoEXT listen = {
        .sType = VK_STRUCTURE_TYPE_DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT,
        .messageSeverity = VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT | VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT,
        .messageType = VK_DEBUG_UTILS_MESSAGE_TYPE_VALIDATION_BIT_EXT,
        .pfnUserCallback = on_message,
    };
    static const VkValidationFeatureEnableEXT order = VK_VALIDATION_FEATURE_ENABLE_SYNCHRONIZATION_VALIDATION_EXT;
    VkValidationFeaturesEXT also = { .sType = VK_STRUCTURE_TYPE_VALIDATION_FEATURES_EXT, .pNext = &listen, .enabledValidationFeatureCount = 1, .pEnabledValidationFeatures = &order };
    VkApplicationInfo app = { .sType = VK_STRUCTURE_TYPE_APPLICATION_INFO, .pApplicationName = "Agon", .pEngineName = "Agon", .apiVersion = VK_API_VERSION_1_1 };
    VkInstanceCreateInfo create = {
        .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pNext = check ? &also : NULL, .pApplicationInfo = &app,
        .enabledExtensionCount = count, .ppEnabledExtensionNames = extensions,
        .enabledLayerCount = check ? 1 : 0, .ppEnabledLayerNames = &layer,
    };
    if (!vk_ok(vkCreateInstance(&create, NULL, &vk.instance), "making the instance")) {
        host_problem("Vulkan does not start on this device. A newer graphics driver may help.");
        return false;
    }
#define LOAD(name) vk##name = (PFN_vk##name)get(vk.instance, "vk" #name);
    VK_INSTANCE_FUNCTIONS(LOAD)
    if (!vk.headless) { VK_WINDOW_FUNCTIONS(LOAD) }
#undef LOAD
    if (check) {
        PFN_vkCreateDebugUtilsMessengerEXT make = (PFN_vkCreateDebugUtilsMessengerEXT)get(vk.instance, "vkCreateDebugUtilsMessengerEXT");
        if (make) make(vk.instance, &listen, NULL, &messenger);
        host_logf(1, "vulkan: the validation layer is on");
    }
    return true;
}

static bool again;                                      // opening it once more: one failure is not the end yet
static void problem(const char *text) { if (again) host_logf(3, "%s", text); else host_problem(text); }

static bool has_extension(VkPhysicalDevice d, const char *name) {
    static VkExtensionProperties list[512];
    uint32_t n = 512;
    vkEnumerateDeviceExtensionProperties(d, NULL, &n, list);
    for (uint32_t i = 0; i < n; i++) if (strcmp(list[i].extensionName, name) == 0) return true;
    return false;
}

static int find_family(VkPhysicalDevice d, uint32_t *stamp_bits) {      // one queue that can do everything
    VkQueueFamilyProperties list[32];
    uint32_t n = 32;
    vkGetPhysicalDeviceQueueFamilyProperties(d, &n, list);
    for (uint32_t i = 0; i < n; i++) {
        if ((list[i].queueFlags & (VK_QUEUE_GRAPHICS_BIT | VK_QUEUE_COMPUTE_BIT)) != (VK_QUEUE_GRAPHICS_BIT | VK_QUEUE_COMPUTE_BIT)) continue;
#ifndef __ANDROID__
        if (!vk.headless && !SDL_Vulkan_GetPresentationSupport(vk.instance, d, i)) continue;
#endif
        *stamp_bits = list[i].timestampValidBits;
        return (int)i;
    }
    return -1;
}

// What a chip lacks, as a list for the player. Empty: it can run Agon.
static void look_at(VkPhysicalDevice d, char *missing, size_t room, bool *exact) {
    VkPhysicalDeviceFloatControlsPropertiesKHR rounding = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FLOAT_CONTROLS_PROPERTIES_KHR };
    VkPhysicalDeviceProperties2 about = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2 };
    VkPhysicalDeviceProperties simple;
    VkPhysicalDeviceFeatures can;
    missing[0] = 0;
    *exact = false;
    vkGetPhysicalDeviceProperties(d, &simple);
    vkGetPhysicalDeviceFeatures(d, &can);
#define MISSING(text) do { if (missing[0]) SDL_strlcat(missing, ", ", room); SDL_strlcat(missing, text, room); } while (0)
    uint32_t bits;
    if (simple.apiVersion < VK_API_VERSION_1_1) { MISSING("Vulkan 1.1"); return; }
    if (find_family(d, &bits) < 0) MISSING("one queue for calculating and drawing");
    if (!can.shaderStorageImageExtendedFormats) MISSING("shaderStorageImageExtendedFormats");
    if (!can.robustBufferAccess) MISSING("robustBufferAccess");
    if (!vk.headless && !has_extension(d, VK_KHR_SWAPCHAIN_EXTENSION_NAME)) MISSING("a way to the screen");
    if (has_extension(d, VK_KHR_SHADER_FLOAT_CONTROLS_EXTENSION_NAME)) {
        about.pNext = &rounding;
        vkGetPhysicalDeviceProperties2(d, &about);
        *exact = rounding.shaderRoundingModeRTEFloat32;
    }
#undef MISSING
}

static void describe_driver(void) {
    VkPhysicalDeviceDriverPropertiesKHR driver = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_DRIVER_PROPERTIES_KHR };
    VkPhysicalDeviceProperties2 about = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, .pNext = &driver };
    uint32_t v = vk.about.apiVersion;
    if (v >= VK_API_VERSION_1_2 || has_extension(vk.physical, VK_KHR_DRIVER_PROPERTIES_EXTENSION_NAME)) vkGetPhysicalDeviceProperties2(vk.physical, &about);
    SDL_snprintf(vk.driver, sizeof vk.driver, "Vulkan %u.%u.%u, driver %u%s%s%s%s", VK_API_VERSION_MAJOR(v), VK_API_VERSION_MINOR(v), VK_API_VERSION_PATCH(v),
                 vk.about.driverVersion, driver.driverName[0] ? ", " : "", driver.driverName, driver.driverInfo[0] ? ", " : "", driver.driverInfo);
}

// Tests: AGON_WEAK=250,512 makes any driver a weak one. A piece of work that takes longer than 250 ms loses the chip, as the watchdog of a phone's
// driver does it, and there are 512 MB of memory and no more; buffers, workgroups and pictures are as small as Android allows. 0: that one stays as it is.
static void weak_read(void) {
    const char *text = SDL_getenv("AGON_WEAK"), *comma = text ? strchr(text, ',') : NULL;
    if (!text) return;
    vk.weak.longest_ms = SDL_atoi(text);
    vk.weak.memory = comma ? (uint64_t)SDL_atoi(comma + 1) << 20 : 0;
    if (!vk.weak.memory) return;
    VkPhysicalDeviceLimits *l = &vk.about.limits;
    for (uint32_t i = 0; i < vk.memory.memoryHeapCount; i++) vk.memory.memoryHeaps[i].size = SDL_min(vk.memory.memoryHeaps[i].size, vk.weak.memory);
    vk.largest_piece = SDL_min(vk.largest_piece, vk.weak.memory);
    l->maxStorageBufferRange = SDL_min(l->maxStorageBufferRange, 128u << 20);
    l->maxComputeWorkGroupInvocations = SDL_min(l->maxComputeWorkGroupInvocations, 128);
    l->maxComputeSharedMemorySize = SDL_min(l->maxComputeSharedMemorySize, 16384);
    l->maxImageDimension2D = SDL_min(l->maxImageDimension2D, 4096);
    l->maxImageDimension3D = SDL_min(l->maxImageDimension3D, 512);
}

// What the driver would still give of a heap; 0: it does not say
static uint64_t heap_free(uint32_t i) {
    VkPhysicalDeviceMemoryBudgetPropertiesEXT budget = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MEMORY_BUDGET_PROPERTIES_EXT };
    VkPhysicalDeviceMemoryProperties2 all = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MEMORY_PROPERTIES_2, .pNext = &budget };
    if (!has_extension(vk.physical, VK_EXT_MEMORY_BUDGET_EXTENSION_NAME)) return 0;
    vkGetPhysicalDeviceMemoryProperties2(vk.physical, &all);
    uint64_t left = budget.heapBudget[i] > budget.heapUsage[i] ? budget.heapBudget[i] - budget.heapUsage[i] : 0;
    return vk.weak.memory ? SDL_min(left, vk.weak.memory) : left;
}

// What this chip can do, for whoever reads the log of a phone that is not here. The same numbers are in gfx::device_info.
static void ask_limits(void) {
    VkPhysicalDeviceMaintenance3Properties third = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MAINTENANCE_3_PROPERTIES };
    VkPhysicalDeviceSubgroupProperties together = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_SUBGROUP_PROPERTIES, .pNext = &third };
    VkPhysicalDeviceProperties2 about = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PROPERTIES_2, .pNext = &together };
    vkGetPhysicalDeviceProperties2(vk.physical, &about);
    vk.largest_piece = third.maxMemoryAllocationSize;
    weak_read();
    const VkPhysicalDeviceLimits *l = &vk.about.limits;
    for (uint32_t i = 0; i < vk.memory.memoryHeapCount; i++) {
        char kinds[200] = "";
        for (uint32_t k = 0; k < vk.memory.memoryTypeCount; k++) {
            VkMemoryPropertyFlags f = vk.memory.memoryTypes[k].propertyFlags;
            if (vk.memory.memoryTypes[k].heapIndex != i) continue;
            SDL_snprintf(kinds + strlen(kinds), sizeof kinds - strlen(kinds), "%s%u:%s%s%s%s", kinds[0] ? " " : "", k, f & VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT ? "chip" : "",
                         f & VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT ? "+seen" : "", f & VK_MEMORY_PROPERTY_HOST_CACHED_BIT ? "+cached" : "",
                         f & ~(VkMemoryPropertyFlags)15 ? "+special" : "");
        }
        host_logf(1, "chip can: memory %u of %u: %u MB, %u MB free, kinds %s", i + 1, vk.memory.memoryHeapCount, (unsigned)(vk.memory.memoryHeaps[i].size >> 20), (unsigned)(heap_free(i) >> 20), kinds);
    }
    host_logf(1, "chip can: a buffer of %u MB, one piece of memory of %u MB, %u pieces; a workgroup of %u calls (%u x %u x %u) with %u bytes together, %u x %u x %u groups at once, subgroups of %u",
              l->maxStorageBufferRange >> 20, (unsigned)SDL_min(vk.largest_piece >> 20, 0xffffffffu), l->maxMemoryAllocationCount, l->maxComputeWorkGroupInvocations, l->maxComputeWorkGroupSize[0],
              l->maxComputeWorkGroupSize[1], l->maxComputeWorkGroupSize[2], l->maxComputeSharedMemorySize, l->maxComputeWorkGroupCount[0], l->maxComputeWorkGroupCount[1], l->maxComputeWorkGroupCount[2],
              together.subgroupSize);
    host_logf(1, "chip can: in one shader %u buffers, %u pictures to write, %u to read; pictures of %u, cubes of %u, %u bytes pushed; a tick of its clock is %.2f ns (%u bits)",
              l->maxPerStageDescriptorStorageBuffers, l->maxPerStageDescriptorStorageImages, l->maxPerStageDescriptorSampledImages, l->maxImageDimension2D, l->maxImageDimension3D, l->maxPushConstantsSize,
              (double)l->timestampPeriod, vk.stamp_bits);
    if (vk.weak.longest_ms || vk.weak.memory) host_logf(2, "test: a weak driver. Work of more than %d ms loses the chip (0: never), memory ends at %u MB (0: as it is)", vk.weak.longest_ms, (unsigned)(vk.weak.memory >> 20));
}

static bool open_device(void) {
    VkPhysicalDevice all[16];
    uint32_t count = 16;
    if (!vk_ok(vkEnumeratePhysicalDevices(vk.instance, &count, all), "looking for graphics chips") || count == 0) {
        problem("Vulkan finds no graphics chip on this device.");
        return false;
    }
    const char *asked = SDL_getenv("AGON_GPU");           // part of a name, to choose one by hand
    int best = -1;
    char missing[400] = "", first_missing[700] = "";
    for (uint32_t i = 0; i < count; i++) {
        VkPhysicalDeviceProperties p;
        bool exact;
        vkGetPhysicalDeviceProperties(all[i], &p);
        look_at(all[i], missing, sizeof missing, &exact);
        host_logf(1, "graphics: %s, Vulkan %u.%u.%u, driver %u, %s%s%s", p.deviceName, VK_API_VERSION_MAJOR(p.apiVersion), VK_API_VERSION_MINOR(p.apiVersion),
                  VK_API_VERSION_PATCH(p.apiVersion), p.driverVersion, exact ? "exact" : "not exact", missing[0] ? ", missing: " : "", missing);
        if (missing[0]) { if (!first_missing[0]) SDL_snprintf(first_missing, sizeof first_missing, "%s lacks: %s", p.deviceName, missing); continue; }
        int score = p.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU ? 4 : p.deviceType == VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU ? 3 :
                    p.deviceType == VK_PHYSICAL_DEVICE_TYPE_VIRTUAL_GPU ? 2 : 1;
        if (asked && SDL_strcasestr(p.deviceName, asked)) score += 10;
        if (score > best) { best = score; vk.physical = all[i]; vk.about = p; vk.exact = exact; }
    }
    if (best < 0) {
        char text[900];
        SDL_snprintf(text, sizeof text, "The graphics chip of this device cannot run Agon. %s. A newer graphics driver may bring it.", first_missing);
        problem(text);
        return false;
    }
    describe_driver();
    vk.family = (uint32_t)find_family(vk.physical, &vk.stamp_bits);
    vkGetPhysicalDeviceMemoryProperties(vk.physical, &vk.memory);
    ask_limits();
    float priority = 1;
    VkDeviceQueueCreateInfo queue = { .sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, .queueFamilyIndex = vk.family, .queueCount = 1, .pQueuePriorities = &priority };
    VkPhysicalDeviceFeatures features = { .robustBufferAccess = VK_TRUE, .shaderStorageImageExtendedFormats = VK_TRUE };
    const char *extensions[2];
    uint32_t n = 0;
    if (!vk.headless) extensions[n++] = VK_KHR_SWAPCHAIN_EXTENSION_NAME;
    if (vk.exact) extensions[n++] = VK_KHR_SHADER_FLOAT_CONTROLS_EXTENSION_NAME;
    VkDeviceCreateInfo create = {
        .sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, .queueCreateInfoCount = 1, .pQueueCreateInfos = &queue,
        .enabledExtensionCount = n, .ppEnabledExtensionNames = extensions, .pEnabledFeatures = &features,
    };
    if (!vk_ok(vkCreateDevice(vk.physical, &create, NULL, &vk.device), "opening the graphics chip")) {
        problem("The graphics chip could not be opened. Restarting the device, or a newer driver, may help.");
        return false;
    }
#define LOAD(name) vk##name = (PFN_vk##name)vkGetDeviceProcAddr(vk.device, "vk" #name); if (!vk##name) { problem("The graphics driver is incomplete: vk" #name " is missing."); return false; }
    VK_DEVICE_FUNCTIONS(LOAD)
    if (!vk.headless) { VK_SWAPCHAIN_FUNCTIONS(LOAD) }
#undef LOAD
    vkGetDeviceQueue(vk.device, vk.family, 0, &vk.queue);
    if (!vk.exact) host_logf(2, "this graphics chip does not promise equal rounding: it can only play alone (docs/ARCHITECTURE.md §5.1)");
    return true;
}

bool gfx_init(bool headless, uint32_t width, uint32_t height, uint32_t turn) {
    if (vk.device) return true;
    vk.headless = headless || !window_get();
    headless_width = width; headless_height = height; headless_turn = turn & 3;
    if (!open_instance() || !open_device()) return false;
    if (!resources_open() || !pipelines_open() || !frames_open()) {
        host_problem("The graphics chip has not enough free memory to start Agon.");
        return false;
    }
    return true;
}

// ── A driver that gave up: it hung, it was updated, the card was pulled ─────────────────
// Everything on the chip is gone. The device is made again, and all handles keep their meaning. Buffers and textures are
// empty, except what only the processor wrote. docs/plans/ws1-contracts-boot-and-gpu.md §4.

static uint32_t renewals;
uint32_t gfx_renewals(void) { return renewals; }

bool device_gone(void) {
    static int pretend = -1, frames;                    // tests: AGON_LOSE=40 loses it with every 40th frame, AGON_LOSE=name each time that this file appears
    static const char *file;
    if (pretend < 0) {
        const char *text = SDL_getenv("AGON_LOSE");
        pretend = text ? SDL_atoi(text) : 0;
        if (text && *text && !pretend) file = text;
    }
    if (pretend > 0 && ++frames % pretend == 0) vk.lost = true;
    if (file && SDL_GetPathInfo(file, NULL) && SDL_RemovePath(file)) vk.lost = true;
    return vk.lost;
}

static bool open_again(void) {
    bool was_exact = vk.exact;
    pipelines_rest();
    vkDeviceWaitIdle(vk.device);
    frames_close();
    pipelines_close();
    resources_lose();
    memory_close();
    vkDestroyDevice(vk.device, NULL);
    vk.device = VK_NULL_HANDLE;
    vk.lost = false;
    again = true;
    for (int i = 0; i < 20 && !open_device(); i++) SDL_Delay(250);      // a driver that is being restarted needs a moment
    again = false;
    if (!vk.device) return false;
    vk.exact = vk.exact && was_exact;                   // the shaders were changed for a chip without the promise
    return resources_open() && pipelines_open() && frames_open() && resources_again() && !vk.lost;
}

void device_again(void) {
    static Uint64 lately[6];                            // when it happened
    Uint64 now = SDL_GetTicks(), sixth = lately[renewals % 6];
    lately[renewals % 6] = now;
    bool often = renewals >= 6 && now - sixth < 60000 && !SDL_getenv("AGON_LOSE");
    host_logf(3, "the graphics driver gave up; opening the chip again (%u)", renewals + 1);
    renewals++;
    if (!often && open_again()) { host_logf(1, "the graphics chip works again after %d ms", (int)(SDL_GetTicks() - now)); return; }
    vk.lost = true;
    host_problem("The graphics chip stopped working and Agon had to end. Your world is saved up to the last few minutes. Please start Agon again; a newer graphics driver may help.");
    host_close_app();
}

bool gfx_is_exact(void) { return vk.exact; }
void gfx_driver(Out out) { out_text(out, vk.driver); }

void gfx_device_info(DeviceInfo *out) {
    memset(out, 0, sizeof *out);
    TEXT_SET(out->name, vk.about.deviceName);
    out->vendor = vk.about.vendorID;
    out->driver = vk.about.driverVersion;
    out->discrete = vk.about.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU;
    for (uint32_t i = 0; i < vk.memory.memoryHeapCount; i++)
        if (vk.memory.memoryHeaps[i].flags & VK_MEMORY_HEAP_DEVICE_LOCAL_BIT) { out->memory += vk.memory.memoryHeaps[i].size; out->free += heap_free(i); }
    const VkPhysicalDeviceLimits *l = &vk.about.limits;
    out->largest_buffer = l->maxStorageBufferRange;
    out->largest_piece = vk.largest_piece;
    out->group = l->maxComputeWorkGroupInvocations;
    out->shared = l->maxComputeSharedMemorySize;
    out->side_2d = l->maxImageDimension2D;
    out->side_3d = l->maxImageDimension3D;
}

void gfx_close(void) {
    if (vk.device) {
        pipelines_rest();
        vkDeviceWaitIdle(vk.device);
        frames_close();
        pipelines_close();
        resources_close();
        memory_close();
        vkDestroyDevice(vk.device, NULL);
    }
    if (messenger) {
        PFN_vkDestroyDebugUtilsMessengerEXT end = (PFN_vkDestroyDebugUtilsMessengerEXT)get(vk.instance, "vkDestroyDebugUtilsMessengerEXT");
        if (end) end(vk.instance, messenger, NULL);
        messenger = VK_NULL_HANDLE;
    }
    if (vk.instance) vkDestroyInstance(vk.instance, NULL);
    if (library) SDL_UnloadObject(library);
    library = NULL;
    memset(&vk, 0, sizeof vk);
}
