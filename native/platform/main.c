// native/platform/main.c (WS1): the main loop. docs/ARCHITECTURE.md §5.3 has the same text and the reasons.
// The engine and the code of mods are two Goose programs, and C may call an exported function only while that program is
// at rest. So this loop calls them in turn. agon_…: exports of src/main/game.goose. mod_…: native/mod/ (WS2).
#include "../abi.h"
#include "main.h"
#include "../vk/vk.h"
#ifdef AGON_SANDBOX                    // the matter sandbox: a small program with the same exports, src/main/sandbox.goose
#include "../../build/gen/sandbox.h"
#else
#include "../../build/gen/game.h"      // written by goose --header: goose_init, goose_exit, agon_…
#endif

#if !__has_include("../mod/mod.h")     // no code mods yet: empty functions
static void mod_attach(void) {}
static void mod_input(void) {}
static void mod_world_tick(void) {}
static void mod_screen_frame(void) {}
static void mod_poll(void) {}
static void mod_detach(void) {}
#endif

// Every phase is called through this table, so that an engine patch can take over single phases (docs/MODDING.md §24).
Phases phases = {
    agon_boot, agon_frame_begin, agon_input, agon_tick_open, agon_is_host, agon_tick_run, agon_screen_begin, agon_frame_end, agon_close,
};

int agon_main(int argc, char **argv) {
    goose_init(argc, argv);
    bool started = phases.boot();                    // window, GPU, base data, last world
    if (started) {
        mod_attach();                                // compile or fetch from cache, load State
        // A closed window, or Android ending the app, ends the loop like "Quit" does: agon_close then saves the world.
        while (!window_closing() && phases.frame_begin()) {   // free frame slot, events, open or close a world, network in, gestures
            mod_input();                             // on_input: a mod may use a gesture or key before the engine does
            phases.input();                          // camera, tools, player → commands
            while (phases.tick_open()) {             // results of tick − 4; host: lists the commands, guest: has the next list?
                if (phases.is_host()) mod_world_tick();   // on_action, on_message, on_event, on_part, on_tick
                phases.tick_run();                   // commands → world, circuits, matter step (recorded for the GPU)
            }
            phases.screen_begin();                   // engine pages and panels
            mod_screen_frame();                      // on_camera, on_tool, on_frame, on_ui, on_note
            phases.frame_end();                      // pages, picture, UI, present, network out, autosave
            mod_poll();                              // swap in a freshly built mod unit or patch, only between frames
        }
        mod_detach();                                // on_stop, State into the world file
    }
    phases.close();
    host_say_problem(started);                       // what is missing or went wrong, in words
    goose_exit();
#ifndef AGON_SANDBOX                   // it makes no sound
    audio_close();
#endif
    gfx_close();
    window_quit();
    return started ? 0 : 1;
}
