// native/platform/main.h (WS1): the main loop and what the C files of WS1 share with each other.
#pragma once
#include "../abi.h"

#ifdef __ANDROID__
enum { ON_ANDROID = true };
#else
enum { ON_ANDROID = false };
#endif

typedef struct {
    uint8_t (*boot)(void);
    uint8_t (*frame_begin)(void);
    void (*input)(void);
    uint8_t (*tick_open)(void);
    uint8_t (*is_host)(void);
    void (*tick_run)(void);
    void (*screen_begin)(void);
    void (*frame_end)(void);
    void (*close)(void);
} Phases;
extern Phases phases;

int agon_main(int argc, char **argv);

// ── log.c ───────────────────────────────────────────────────────────────────────────────
void host_logf(int level, const char *format, ...)
#if defined(__GNUC__)
    __attribute__((format(printf, 2, 3)))
#endif
    ;
void host_complain(const char *format, ...)       // an error that may come back with every frame: said three times at most
#if defined(__GNUC__)
    __attribute__((format(printf, 1, 2)))
#endif
    ;
void log_open(const char *folder);                 // the same lines also go to log.txt there; those of the start before are in log-before.txt
// The first thing that stopped the game, as a sentence for the player. Later ones are only logged.
void host_problem(const char *text);
void host_say_problem(bool started);               // shows it, if there was one, also when nothing can be drawn

// ── window.c ────────────────────────────────────────────────────────────────────────────
struct SDL_Window;
struct SDL_Window *window_get(void);               // NULL: without a window
bool window_in_front(void);                        // false: nothing may be drawn now (Android in the background, minimised)
uint32_t window_surface_age(void);                 // changes when the system took the surface away: make a new one
void window_tell_rate(void);                       // for each new surface: how many pictures per second it wants (Android)
bool window_closing(void);                         // the player closed the window, or Android ends the app
void window_quit(void);
enum { MESSAGE_BACK = 1, MESSAGE_NETWORK, MESSAGE_FILE };
void window_message(int what, int number, const char *text);     // from any thread; arrives with the next poll

// ── files.c ─────────────────────────────────────────────────────────────────────────────
void files_open(void);                             // finds the folder, starts the writer; happens by itself with the first use
void files_close(void);                            // waits until everything is written
const char *files_folder(void);                    // Agon's own folder, ends with "/"
bool files_path(Bytes name, bool to_write, char *out, size_t room);   // checks a name and makes a path of it
void *files_load(const char *path, size_t *bytes); // from malloc; ends with an extra zero
bool files_save(const char *path, const void *data, size_t bytes);    // new name first, then renamed

// ── desktop.c: a PC around the window; empty functions on Android ───────────────────────
bool desktop_first(int count, char **opened);      // false: Agon runs already on this folder and has taken over what to open
void desktop_look(void);                           // with every poll: what other starts handed over
void desktop_register(void);                       // file types and agon:// links
void desktop_show(const char *path);               // opens the folder of a file

// ── squeeze.c ───────────────────────────────────────────────────────────────────────────
void *squeeze_png(const unsigned char *data, int bytes, int *out_bytes);          // deflate for stb_image_write

// ── android.c, or empty functions elsewhere ─────────────────────────────────────────────
void android_haptic(float strength);
void android_share(const char *name, const char *mime);
void android_finish(void);
void android_leave(void);
void android_program(const char *name, char *out, size_t room);                   // path of a program inside the APK
void android_rate(void *window, float hz);
int android_network(void);
int android_keyboard(void);                                       // pixels that it covers at the lower edge; -1: this Android does not say
