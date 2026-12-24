// tests/render/weak_test.c (WS6): what weak_test.goose needs from C: makes the graphics driver a weak one, from now on and when the chip is opened again
// (AGON_WEAK, see weak_read in native/vk/vk_device.c).
#include "../../native/vk/vk_local.h"
#include <SDL3/SDL.h>
void weak_driver(int32_t longest_ms, int32_t memory) {
    char text[32];
    SDL_snprintf(text, sizeof text, "%d,%d", (int)longest_ms, (int)memory);
    SDL_setenv_unsafe("AGON_WEAK", text, 1);
    vk.weak.longest_ms = longest_ms;
}
uint64_t weak_memory(void) { return memory_used(); }
