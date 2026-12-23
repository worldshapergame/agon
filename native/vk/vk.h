// native/vk/vk.h (WS1): what the Vulkan layer promises. Docs: docs/ARCHITECTURE.md §5.1; Goose side: src/gfx/gfx.goose.
// The functions themselves are declared in native/abi.h (gfx_…); this header holds the numbers everybody relies on.
#pragma once
#include "../abi.h"

// What one shader may use. This is what Android's rules promise for chips since Android 15; scripts/build_shaders.py
// counts it for every shader, and gfx_compute_from_spirv refuses a mod's shader that uses more.
enum { MOST_STORAGE_BUFFERS = 12, MOST_STORAGE_IMAGES = 4, MOST_TEXTURES = 16, MOST_PUSH_BYTES = 128 };

// Numbers of shaders/common/bindings.glsl: 0 to 63 belong to the packages, 64 to the layer itself, 65 to 79 to its tests.
enum { NUMBERS = 80, NUMBER_SCREEN = 64 };

// How resources behave, so that no other package needs to think about it:
//   buffers   one kind for every use; zeroed when made; `robustBufferAccess` keeps every shader inside them
//   textures  one layout forever; sampled with linear filtering where the format allows it, else nearest; clamped at the edge
//   numbers   put() changes what later work sees; work recorded before keeps what it had
//   copies    write_buffer, write_texture and read_later separate themselves from shader work before and after them
//   order     everything runs in the order of recording; between two shaders that touch the same data stands one barrier()
//   destroy   takes effect when no frame under way uses the thing any more
enum { FRAMES_UNDER_WAY = 3 };

void gfx_close(void);                  // waits for the chip and gives everything back; called by the main loop

// Shaders by name, made by scripts/build_shaders.py into native/gen/shaders.c.
typedef struct { const char *name; const uint32_t *code; uint32_t bytes; } EmbeddedShader;
extern const EmbeddedShader embedded_shaders[];
extern const uint32_t embedded_shader_count;
