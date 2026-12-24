// tests/mods/bridge.c (WS2): the main loop for tests/mods/bridge.goose. The order is that of native/platform/main.c.
#include "../abi.h"
#include "../../build/gen/game.h"
#include <SDL3/SDL.h>
#include <stdio.h>

// What the turns of the mods cost: "time" in a script tells the mean and the longest since the last "time", in milliseconds.
enum { INPUT, TICK, SCREEN, POLL, FRAME, PARTS };
static double sum[PARTS], most[PARTS], since;
static int frames;
static double now(void) { return (double)SDL_GetPerformanceCounter() * 1000.0 / (double)SDL_GetPerformanceFrequency(); }
static void lap(int part) { double t = now(), d = t - since; since = t; sum[part] += d; if (d > most[part]) most[part] = d; }
static void tell(void) {
    static const char *const names[PARTS] = { "input", "tick", "screen", "poll", "frame" };
    for (int i = 0; i < PARTS; i++) {
        printf("time %s %.4f most %.4f\n", names[i], frames ? sum[i] / frames : 0.0, most[i]);
        sum[i] = most[i] = 0;
    }
    frames = 0;
}

int main(int argc, char **argv) {
    goose_init(argc, argv);
    if (!bridge_boot()) return 1;
    mod_attach();
    for (int step; (step = bridge_step()) != 0;) {
        if (step == 2) { mod_detach(); continue; }
        if (step == 3) { fflush(stdout); tell(); fflush(stdout); continue; }
        bridge_begin();
        since = now();
        double began = since;
        mod_input();
        lap(INPUT);
        bridge_input();
        while (bridge_tick_open()) { since = now(); mod_world_tick(); lap(TICK); bridge_tick_run(); }
        bridge_screen();
        since = now();
        mod_screen_frame();
        lap(SCREEN);
        bridge_end();                                             // mods::poll: looks for saved files
        mod_poll();
        lap(POLL);
        double all = now() - began;
        sum[FRAME] += all;
        if (all > most[FRAME]) most[FRAME] = all;
        frames++;
    }
    goose_exit();
    return 0;
}
