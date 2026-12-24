// tests/gfx/lost_test.c (WS1): what lost_test.goose needs from C.
#include <SDL3/SDL.h>
#include <stdint.h>
uint64_t memory_used(void);                             // native/vk/vk_memory.c
void lose_every(int32_t frames) { char text[16]; SDL_snprintf(text, sizeof text, "%d", (int)frames); SDL_setenv_unsafe("AGON_LOSE", text, 1); }
uint64_t chip_memory(void) { return memory_used(); }
