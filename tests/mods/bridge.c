// tests/mods/bridge.c (WS2): the main loop for tests/mods/bridge.goose. The order is that of native/platform/main.c.
#include "../abi.h"
#include "../../build/gen/game.h"

int main(int argc, char **argv) {
    goose_init(argc, argv);
    if (!bridge_boot()) return 1;
    mod_attach();
    for (int step; (step = bridge_step()) != 0;) {
        if (step == 2) { mod_detach(); continue; }
        bridge_begin();
        mod_input();
        bridge_input();
        while (bridge_tick_open()) { mod_world_tick(); bridge_tick_run(); }
        bridge_screen();
        mod_screen_frame();
        bridge_end();
        mod_poll();
    }
    goose_exit();
    return 0;
}
