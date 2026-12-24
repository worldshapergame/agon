// native/mod/mod.h (WS2): the code of mods, as the main loop sees it (native/platform/main.c, docs/ARCHITECTURE.md §13.3).
// Without AGON_MODS the build leaves out native/mod/mod.c, and these functions do nothing.
#pragma once
#ifdef AGON_MODS
void mod_attach(void);        // loads libagonmod if a mod needs it, compiles or takes the cache, loads State
void mod_input(void);         // on_input
void mod_world_tick(void);    // host only: on_action, on_message, on_event, on_part, on_tick
void mod_screen_frame(void);  // on_camera, on_tool, on_frame, on_ui, on_note
void mod_poll(void);          // swaps in a finished build, takes out a faulty mod
void mod_detach(void);        // on_stop, hands State to the session
#else
static inline void mod_attach(void) {}
static inline void mod_input(void) {}
static inline void mod_world_tick(void) {}
static inline void mod_screen_frame(void) {}
static inline void mod_poll(void) {}
static inline void mod_detach(void) {}
#endif
