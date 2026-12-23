// tests/gfx/close_test.c (WS1): what close_test.goose needs from C.
#include <SDL3/SDL.h>
#include <stdint.h>
void close_lose_every(int32_t frames) { char text[16]; SDL_snprintf(text, sizeof text, "%d", (int)frames); SDL_setenv_unsafe("AGON_LOSE", text, 1); }
