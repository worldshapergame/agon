// Compiles compute shaders for a named Adreno chip with Mesa's compiler and prints what they cost there. No chip needed.
//   adr <file.spv> …      environment: LD_PRELOAD of the shim, FD_CHIP_ID; AS=1: also the machine code
#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <xf86drm.h>
// the driver asks libdrm for its devices; here is the one that the shim plays
static char render_node[] = "/dev/dri/renderD128"; static char *nodes_list[DRM_NODE_MAX] = { render_node, render_node, render_node };
static drmPlatformBusInfo bus_info = { "gpu" }; static drmPlatformDeviceInfo dev_info; static drmDevice fake = { .nodes = nodes_list, .available_nodes = 1 << DRM_NODE_RENDER, .bustype = DRM_BUS_PLATFORM, .businfo.platform = &bus_info, .deviceinfo.platform = &dev_info };
int drmGetDevices2(uint32_t flags, drmDevicePtr d[], int most) { if (d && most) d[0] = &fake; return 1; }
void drmFreeDevices(drmDevicePtr d[], int n) { (void)d; (void)n; }
#define F(name) PFN_##name name = (PFN_##name)get(inst, #name)
int main(int c, char **v) {
    void *lib = dlopen(getenv("ADR"), RTLD_NOW); if (!lib) { puts(dlerror()); return 1; }
    PFN_vkGetInstanceProcAddr get = (PFN_vkGetInstanceProcAddr)dlsym(lib, "vk_icdGetInstanceProcAddr");
    VkInstance inst = NULL; F(vkCreateInstance);
    VkApplicationInfo app = { .sType = VK_STRUCTURE_TYPE_APPLICATION_INFO, .apiVersion = VK_API_VERSION_1_1 };
    VkInstanceCreateInfo ii = { .sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo = &app };
    if (vkCreateInstance(&ii, NULL, &inst)) { puts("no instance"); return 1; }
    F(vkEnumeratePhysicalDevices); F(vkGetPhysicalDeviceProperties); F(vkCreateDevice); F(vkGetDeviceProcAddr); F(vkCreateShaderModule); F(vkCreateDescriptorSetLayout);
    F(vkCreatePipelineLayout); F(vkCreateComputePipelines); F(vkGetPipelineExecutableStatisticsKHR); F(vkGetPipelineExecutableInternalRepresentationsKHR); F(vkGetPipelineExecutablePropertiesKHR);
    uint32_t n = 1; VkPhysicalDevice phys; if (vkEnumeratePhysicalDevices(inst, &n, &phys) < 0 || !n) { puts("no chip"); return 1; }
    VkPhysicalDeviceProperties p; vkGetPhysicalDeviceProperties(phys, &p);
    printf("%s, shared memory %u, invocations %u\n", p.deviceName, p.limits.maxComputeSharedMemorySize, p.limits.maxComputeWorkGroupInvocations);
    float one = 1; VkDeviceQueueCreateInfo q = { .sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, .queueCount = 1, .pQueuePriorities = &one };
    VkPhysicalDevicePipelineExecutablePropertiesFeaturesKHR ex = { .sType = VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_PIPELINE_EXECUTABLE_PROPERTIES_FEATURES_KHR, .pipelineExecutableInfo = 1 };
    VkPhysicalDeviceFeatures fe = { .robustBufferAccess = 1, .shaderStorageImageExtendedFormats = 1 };
    const char *ext[] = { "VK_KHR_pipeline_executable_properties", "VK_KHR_shader_float_controls" };
    VkDeviceCreateInfo di = { .sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, .pNext = &ex, .queueCreateInfoCount = 1, .pQueueCreateInfos = &q, .enabledExtensionCount = 2, .ppEnabledExtensionNames = ext, .pEnabledFeatures = &fe };
    VkDevice dev; if (vkCreateDevice(phys, &di, NULL, &dev)) { puts("no device"); return 1; }
    for (int i = 1; i < c; i++) {
        FILE *f = fopen(v[i], "rb"); if (!f) { printf("%s: missing\n", v[i]); continue; }
        static uint32_t code[1 << 20]; size_t words = fread(code, 4, 1 << 20, f); fclose(f);
        // binding numbers and kinds straight from the SPIR-V
        static uint32_t bind[65536], kind[65536], type[65536], ptr[65536], block[65536]; memset(bind, 255, sizeof bind); memset(kind, 0, sizeof kind); memset(block, 0, sizeof block);
        VkDescriptorSetLayoutBinding b[80]; int k = 0;
        for (size_t w = 5; w < words; w += code[w] >> 16) { uint32_t op = code[w] & 0xffff, *o = code + w + 1;
            if (op == 71 && o[1] == 33) bind[o[0]] = o[2];
            if (op == 25) { kind[o[0]] = o[6] == 2 ? 3 : 2; }
            if (op == 27) kind[o[0]] = 1;                                   // sampled image
            if (op == 32) ptr[o[0]] = o[2];
            if (op == 59 && bind[o[1]] != ~0u) { uint32_t t = kind[ptr[o[0]]]; b[k++] = (VkDescriptorSetLayoutBinding){ bind[o[1]], t == 3 ? VK_DESCRIPTOR_TYPE_STORAGE_IMAGE : t == 1 ? VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER : VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1, VK_SHADER_STAGE_COMPUTE_BIT, NULL }; }
        }
        (void)type;
        VkShaderModuleCreateInfo mi = { .sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, .codeSize = words * 4, .pCode = code }; VkShaderModule m;
        if (vkCreateShaderModule(dev, &mi, NULL, &m)) { printf("%s: refused\n", v[i]); continue; }
        VkDescriptorSetLayoutCreateInfo li = { .sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO, .bindingCount = (uint32_t)k, .pBindings = b }; VkDescriptorSetLayout set; vkCreateDescriptorSetLayout(dev, &li, NULL, &set);
        VkPushConstantRange r = { VK_SHADER_STAGE_COMPUTE_BIT, 0, 128 };
        VkPipelineLayoutCreateInfo pi = { .sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, .setLayoutCount = 1, .pSetLayouts = &set, .pushConstantRangeCount = 1, .pPushConstantRanges = &r }; VkPipelineLayout lay; vkCreatePipelineLayout(dev, &pi, NULL, &lay);
        VkComputePipelineCreateInfo ci = { .sType = VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO, .flags = VK_PIPELINE_CREATE_CAPTURE_STATISTICS_BIT_KHR | (getenv("AS") ? VK_PIPELINE_CREATE_CAPTURE_INTERNAL_REPRESENTATIONS_BIT_KHR : 0),
            .stage = { .sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = VK_SHADER_STAGE_COMPUTE_BIT, .module = m, .pName = "main" }, .layout = lay };
        VkPipeline pipe; if (vkCreateComputePipelines(dev, NULL, 1, &ci, NULL, &pipe)) { printf("%s: no pipeline\n", v[i]); continue; }
        VkPipelineExecutableInfoKHR ei = { .sType = VK_STRUCTURE_TYPE_PIPELINE_EXECUTABLE_INFO_KHR, .pipeline = pipe }; uint32_t count = 0;
        VkPipelineInfoKHR pinfo = { .sType = VK_STRUCTURE_TYPE_PIPELINE_INFO_KHR, .pipeline = pipe }; uint32_t ne = 1; VkPipelineExecutablePropertiesKHR ep = { .sType = VK_STRUCTURE_TYPE_PIPELINE_EXECUTABLE_PROPERTIES_KHR }; vkGetPipelineExecutablePropertiesKHR(dev, &pinfo, &ne, &ep);
        const char *name = strrchr(v[i], '/'); printf("── %s (wave %u)\n", name ? name + 1 : v[i], ep.subgroupSize);
        vkGetPipelineExecutableStatisticsKHR(dev, &ei, &count, NULL); VkPipelineExecutableStatisticKHR s[64]; if (count > 64) count = 64; for (uint32_t j = 0; j < count; j++) s[j] = (VkPipelineExecutableStatisticKHR){ .sType = VK_STRUCTURE_TYPE_PIPELINE_EXECUTABLE_STATISTIC_KHR };
        vkGetPipelineExecutableStatisticsKHR(dev, &ei, &count, s);
        for (uint32_t j = 0; j < count; j++) printf("%s %llu%s", s[j].name, (unsigned long long)s[j].value.u64, j + 1 < count ? ", " : "\n");
        if (getenv("AS")) { uint32_t m2 = 8; VkPipelineExecutableInternalRepresentationKHR ir[8]; for (int j = 0; j < 8; j++) ir[j] = (VkPipelineExecutableInternalRepresentationKHR){ .sType = VK_STRUCTURE_TYPE_PIPELINE_EXECUTABLE_INTERNAL_REPRESENTATION_KHR };
            vkGetPipelineExecutableInternalRepresentationsKHR(dev, &ei, &m2, ir); for (uint32_t j = 0; j < m2; j++) { ir[j].pData = calloc(1, ir[j].dataSize + 1); } vkGetPipelineExecutableInternalRepresentationsKHR(dev, &ei, &m2, ir);
            for (uint32_t j = 0; j < m2; j++) printf("%s\n%s\n", ir[j].name, (char *)ir[j].pData); }
    }
    return 0;
}
