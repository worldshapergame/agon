// tests/mods/unit/main.c (WS2): the main loop of the test engine. The order is that of native/platform/main.c.
#include "../abi.h"
#include "../../build/gen/game.h"
#include <SDL3/SDL.h>

int main(int argc, char **argv) {
    goose_init(argc, argv);
    for (int step; (step = engine_step()) != 0;) {
        if (step == 1) mod_attach();
        if (step == 2) { mod_input(); mod_world_tick(); mod_screen_frame(); mod_poll(); }
        if (step == 3) mod_detach();
        if (step == 4) for (int i = 0; engine_waiting() && i < 10000; i++) { mod_poll(); SDL_Delay(1); }      // at most ten seconds
    }
    goose_exit();
    return 0;
}
