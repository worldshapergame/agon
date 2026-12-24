// Does a graphics driver hand back the shaders that it has made (VkPipelineCache)? Asks it with the compute shaders of the game, without the game.
//   cache store.bin file.spv …      the first run writes store.bin, the second one gives it to the driver first. The driver: DRIVER=libvulkan_….so, else the one of the system
// cache.sh runs it on the virtual phone, on the driver of this computer, and on Mesa's driver for an Adreno 810 without the chip (as adr.sh does).
#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#ifdef ADRENO                                                               // the driver asks libdrm for its devices; here is the one that the shim plays
#include <xf86drm.h>
static char render_node[] = "/dev/dri/renderD128"; static char *nodes_list[DRM_NODE_MAX] = { render_node, render_node, render_node };
static drmPlatformBusInfo bus_info = { "gpu" }; static drmPlatformDeviceInfo dev_info;
static drmDevice fake = { .nodes = nodes_list, .available_nodes = 1 << DRM_NODE_RENDER, .bustype = DRM_BUS_PLATFORM, .businfo.platform = &bus_info, .deviceinfo.platform = &dev_info };
int drmGetDevices2(uint32_t flags, drmDevicePtr d[], int most) { (void)flags; if (d && most) d[0] = &fake; return 1; }
void drmFreeDevices(drmDevicePtr d[], int n) { (void)d; (void)n; }
#endif
#ifdef __ANDROID__                                                          // our Android tools have no start code for programs, the game is a library
extern void __libc_init(void *, void *, int (*)(int, char **), void *); int main(int, char **); static void *none[6];
__attribute__((used)) static void begin(void *stack) { static void *lists[3] = { &none[0], &none[2], &none[4] }; __libc_init(stack, NULL, main, lists); }
__asm__(".globl _start\n_start:\n mov %rsp, %rdi\n and $-16, %rsp\n call begin\n");
#endif
#define F(name) PFN_##name name = (PFN_##name)get(inst, #name)
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000.0 + t.tv_nsec / 1e6; }
int main(int c, char **v) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    const char *driver = getenv("DRIVER"); void *lib = dlopen(driver ? driver : "libvulkan.so", RTLD_NOW); if (!lib) { puts(dlerror()); return 1; }
    PFN_vkGetInstanceProcAddr get = (PFN_vkGetInstanceProcAddr)dlsym(lib, "vk_icdGetInstanceProcAddr"); if (!get) get = (PFN_vkGetInstanceProcAddr)dlsym(lib, "vkGetInstanceProcAddr");
    VkInstance inst = NULL; F(vkCreateInstance);
    VkApplicationInfo app = { .sType = VK_STRUCTURE_TYPE_APPLICATION_INFO, .apiVersion = VK_API_VERSION_1_1 };
    VkInstanceCreateInfo ii = { .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo = &app };
    if (vkCreateInstance(&ii, NULL, &inst)) { puts("no instance"); return 1; }
    F(vkEnumeratePhysicalDevices); F(vkGetPhysicalDeviceProperties); F(vkGetPhysicalDeviceFeatures); F(vkCreateDevice); F(vkCreateShaderModule); F(vkCreateDescriptorSetLayout); F(vkCreatePipelineLayout);
    F(vkCreateComputePipelines); F(vkCreatePipelineCache); F(vkGetPipelineCacheData);
    uint32_t n = 1; VkPhysicalDevice phys; if (vkEnumeratePhysicalDevices(inst, &n, &phys) < 0 || !n) { puts("no chip"); return 1; }
    VkPhysicalDeviceProperties p; vkGetPhysicalDeviceProperties(phys, &p); VkPhysicalDeviceFeatures fe; vkGetPhysicalDeviceFeatures(phys, &fe);
    float one = 1; VkDeviceQueueCreateInfo q = { .sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, .queueCount = 1, .pQueuePriorities = &one };
    VkDeviceCreateInfo di = { .sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, .queueCreateInfoCount = 1, .pQueueCreateInfos = &q, .pEnabledFeatures = &fe };
    VkDevice dev; if (vkCreateDevice(phys, &di, NULL, &dev)) { puts("no device"); return 1; }
    size_t given = 0; void *old = NULL; FILE *f = fopen(v[1], "rb");
    if (f) { fseek(f, 0, SEEK_END); given = (size_t)ftell(f); rewind(f); old = malloc(given + 1); given = fread(old, 1, given, f); fclose(f); }
    VkPipelineCacheCreateInfo cci = { .sType = VK_STRUCTURE_TYPE_PIPELINE_CACHE_CREATE_INFO, .initialDataSize = given, .pInitialData = old };
    VkPipelineCache cache; if (vkCreatePipelineCache(dev, &cci, NULL, &cache)) { puts("no cache"); return 1; }
    size_t empty = 0, bytes = 0; vkGetPipelineCacheData(dev, cache, &empty, NULL);
    double all = 0, longest = 0; int made = 0; const char *which = "";
    for (int i = 2; i < c; i++) {
        if (!(f = fopen(v[i], "rb"))) { printf("%s: missing\n", v[i]); continue; }
        static uint32_t code[1 << 20]; size_t words = fread(code, 4, 1 << 20, f); fclose(f);
        static uint32_t bind[65536], kind[65536], ptr[65536]; memset(bind, 255, sizeof bind); memset(kind, 0, sizeof kind);        // numbers and kinds of the bindings, straight from the SPIR-V
        VkDescriptorSetLayoutBinding b[80]; int k = 0;
        for (size_t w = 5; w < words; w += code[w] >> 16) { uint32_t op = code[w] & 0xffff, *o = code + w + 1;
            if (op == 71 && o[1] == 33) bind[o[0]] = o[2];
            if (op == 25) kind[o[0]] = o[6] == 2 ? 3 : 2;
            if (op == 27) kind[o[0]] = 1;                                   // sampled image
            if (op == 32) ptr[o[0]] = o[2];
            if (op == 59 && bind[o[1]] != ~0u) { uint32_t t = kind[ptr[o[0]]]; b[k++] = (VkDescriptorSetLayoutBinding){ bind[o[1]], t == 3 ? VK_DESCRIPTOR_TYPE_STORAGE_IMAGE : t == 1 ? VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER : VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1, VK_SHADER_STAGE_COMPUTE_BIT, NULL }; }
        }
        VkShaderModuleCreateInfo mi = { .sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .codeSize = words * 4, .pCode = code }; VkShaderModule m;
        if (vkCreateShaderModule(dev, &mi, NULL, &m)) { printf("%s: refused\n", v[i]); continue; }
        VkDescriptorSetLayoutCreateInfo li = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .bindingCount = (uint32_t)k, .pBindings = b }; VkDescriptorSetLayout set; vkCreateDescriptorSetLayout(dev, &li, NULL, &set);
        VkPushConstantRange r = { VK_SHADER_STAGE_COMPUTE_BIT, 0, 128 };
        VkPipelineLayoutCreateInfo pi = { .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = 1, .pSetLayouts = &set, .pushConstantRangeCount = 1, .pPushConstantRanges = &r }; VkPipelineLayout lay; vkCreatePipelineLayout(dev, &pi, NULL, &lay);
        VkComputePipelineCreateInfo ci = { .sType = VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO, .layout = lay,
            .stage = { .sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_COMPUTE_BIT, .module = m, .pName = "main" } };
        VkPipeline pipe; double from = now(); VkResult made_it = vkCreateComputePipelines(dev, cache, 1, &ci, NULL, &pipe); double took = now() - from;
        if (made_it) { printf("%s: no pipeline (%d)\n", v[i], made_it); continue; }
        made++; all += took; if (took > longest) { longest = took; which = strrchr(v[i], '/') ? strrchr(v[i], '/') + 1 : v[i]; }
    }
    VkResult r = vkGetPipelineCacheData(dev, cache, &bytes, NULL); uint8_t *data = calloc(1, bytes + 1); if (r >= 0) r = vkGetPipelineCacheData(dev, cache, &bytes, data);
    printf("%s, driver %x.%x.%x: given %zu bytes; %d shaders in %.0f ms, the longest %.0f ms (%s); an empty cache has %zu bytes, now it hands back %zu (answer %d)\n",
           p.deviceName, p.vendorID, p.deviceID, p.driverVersion, given, made, all, longest, which, empty, bytes, r);
    if (bytes <= 64) { printf("  all of it:"); for (size_t i = 0; i < bytes; i++) printf(" %02x", data[i]); puts(""); }
    if ((f = fopen(v[1], "wb"))) { fwrite(data, 1, bytes, f); fclose(f); }
    fflush(stdout); _exit(0);                                              // nothing is given back: the program ends here, and lavapipe does not survive an end in order
}
