// native/vk/spirv.h (WS1): reads what a compiled shader needs, from its SPIR-V. Used while the game runs (vk_pipeline.c),
// by the build (native/exact/tool.c), and by agonc for the shaders of mods.
#pragma once
#include <stdbool.h>
#include <stdint.h>

enum { STAGE_VERTEX = 0, STAGE_FRAGMENT = 4, STAGE_COMPUTE = 5 };
typedef enum { USE_NOTHING, USE_BUFFER, USE_TEXTURE, USE_IMAGE } Use;      // storage buffer, sampled texture, storage image

typedef struct {
    uint32_t stage;
    uint8_t use[128];              // Use of every number of bindings.glsl; only what the shader really touches
    uint8_t writes[128];           // 1: it may change this buffer or image (it is not `readonly`)
    uint8_t is_3d[128];            // textures and images: three dimensions
    uint8_t format[128];           // storage images: the format written in the shader, as SPIR-V counts them
    uint32_t buffers, textures, images;
    uint32_t push_bytes;           // size of the push block
    uint32_t group[3];             // threads of one group
    char entry[32];
} ShaderNeeds;

// NULL: fine. Otherwise a sentence that says what is wrong with the shader.
const char *spirv_read(const uint32_t *code, uint64_t words, ShaderNeeds *needs);
