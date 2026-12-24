// native/mod/agonc.h (WS2): the compiler of mods, as the game sees it. A library that the game loads when the first mod needs it. It works inside
// the game, on a thread of its own: no second program is started, because not every system lets an app do that. docs/MODDING.md §22.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

enum { AGONC_STACK = 64 << 20 };                                  // the stack that the thread needs: the compiler goes as deep as the code is nested
enum { AGONC_FAILED = -1, AGONC_STOPPED = -2, AGONC_BROKEN = -3 };

typedef struct {
    // One job, "code" or "shader", in this folder. `say` gets the messages. 0: it worked. Above 0: it did not, and the messages say why.
    // AGONC_FAILED: a mistake in the compiler itself, the next job may work. AGONC_STOPPED: see stop. AGONC_BROKEN: no more jobs until the game
    // starts again, and do not wait for the end of this thread. One job at a time.
    int32_t (*run)(const char *job, const char *folder, void (*say)(void *to, const char *text, size_t length), void *to);
    void (*stop)(void);                                           // from another thread: the job ends as soon as it safely can
} CompilerLibrary;

const CompilerLibrary *agonc(void);                               // the only name the library shows
