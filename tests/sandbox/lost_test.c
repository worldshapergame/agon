// tests/sandbox/lost_test.c (sandbox): what lost_test.goose needs from C.
#include <SDL3/SDL.h>
#include <stdint.h>
void lose_every(int32_t frames) { char text[16]; SDL_snprintf(text, sizeof text, "%d", (int)frames); SDL_setenv_unsafe("AGON_LOSE", text, 1); }
