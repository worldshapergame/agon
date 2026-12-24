// tests/world/lost_test.c (WS3): the graphics driver gives up when lose_now is called. It is pretended (AGON_LOSE in native/vk/vk_device.c): the driver itself is healthy.
#include <SDL3/SDL.h>
static const char *mark = "lose-now";
void lose_can(void) { SDL_setenv_unsafe("AGON_LOSE", mark, 1); }        // before gfx opens
void lose_now(void) { SDL_SaveFile(mark, "", 0); }                      // the next frame finds the chip gone, and opens it again
