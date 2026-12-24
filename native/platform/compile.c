// native/platform/compile.c (WS1, WS2): runs jobs of agonc, the compiler of mods (docs/ARCHITECTURE.md §8.1). It is a library inside the game and works
// on a thread of its own, one job after the other. No second program is started: Android's translator for arm64 crashes when an app does that.
// A mistake in the compiler ends the job and not the game (native/mod/inside.c). What it prints are the messages.
#include "main.h"
#include "../mod/agonc.h"
#include <SDL3/SDL.h>
#include <stdlib.h>

enum { JOBS = 8, MOST_MESSAGE = 1 << 20, MOST_SECONDS = 120, MORE_SECONDS = 10 };
typedef struct {
    int32_t id, code;
    char what[32], where[1024];                                   // the job, and its folder
    char *text;                                                   // what it has said
    size_t len, room;
    uint64_t started;
    bool missing, too_long;
    SDL_AtomicInt done;
} Job;
static Job *jobs[JOBS];                                           // each on the heap: one that never ends keeps its own
static Job *running;
static SDL_Thread *thread;
static const CompilerLibrary *compiler;
static bool stuck;                                                // a job did not even end when it was asked to
static int32_t last_id;

static void say(void *to, const char *text, size_t n) {
    Job *j = to;
    if (j->len + n > MOST_MESSAGE) return;
    if (j->len + n > j->room) {
        size_t room = (j->len + n) * 2;
        char *bigger = SDL_realloc(j->text, room);
        if (!bigger) return;
        j->text = bigger; j->room = room;
    }
    memcpy(j->text + j->len, text, n);
    j->len += n;
}
static int SDLCALL work(void *with) {
    Job *j = with;
    SDL_SetCurrentThreadPriority(SDL_THREAD_PRIORITY_LOW);        // the pictures of the game go first
    j->code = compiler->run(j->what, j->where, say, j);
    SDL_SetAtomicInt(&j->done, 1);
    return 0;
}

// The game ends while a job runs: the job ends first, because the library is about to be taken down.
static void at_end(void) {
    if (!running || stuck) return;
    compiler->stop();
    for (int i = 0; i < 200 && !SDL_GetAtomicInt(&running->done); i++) SDL_Delay(5);
}
static bool open_compiler(void) {
    if (compiler) return true;
#if defined(_WIN32)
    static const char name[] = "agonc.dll";
#else
    static const char name[] = "libagonc.so";
#endif
    char beside[1024];
    SDL_snprintf(beside, sizeof beside, "%s%s", SDL_GetBasePath() ? SDL_GetBasePath() : "", name);
    SDL_SharedObject *file = SDL_LoadObject(beside);
    if (!file) file = SDL_LoadObject(name);                       // Android finds it in the app's own library folder
    const CompilerLibrary *(*get)(void) = file ? (const CompilerLibrary *(*)(void))SDL_LoadFunction(file, "agonc") : NULL;
    if (!get) { host_logf(3, "agonc cannot be loaded: %s", SDL_GetError()); return false; }
    compiler = get();
    atexit(at_end);
    return true;
}

static void begin_next(void) {
    if (running) return;
    Job *next = NULL;
    for (int i = 0; i < JOBS; i++) if (jobs[i] && !SDL_GetAtomicInt(&jobs[i]->done) && (!next || jobs[i]->id < next->id)) next = jobs[i];
    if (!next) return;
    next->started = SDL_GetTicks();
    if (!stuck && open_compiler()) {
        SDL_PropertiesID p = SDL_CreateProperties();
        SDL_SetPointerProperty(p, SDL_PROP_THREAD_CREATE_ENTRY_FUNCTION_POINTER, (void *)work);
        SDL_SetStringProperty(p, SDL_PROP_THREAD_CREATE_NAME_STRING, "agonc");
        SDL_SetPointerProperty(p, SDL_PROP_THREAD_CREATE_USERDATA_POINTER, next);
        SDL_SetNumberProperty(p, SDL_PROP_THREAD_CREATE_STACKSIZE_NUMBER, AGONC_STACK);
        thread = SDL_CreateThreadWithProperties(p);
        SDL_DestroyProperties(p);
        if (thread) { running = next; return; }
        host_logf(3, "agonc cannot start: %s", SDL_GetError());
    }
    if (stuck) next->code = AGONC_BROKEN; else next->missing = true;
    SDL_SetAtomicInt(&next->done, 1);
}

int32_t host_compile(Bytes job, Bytes dir) {
    int slot = 0;
    while (slot < JOBS && jobs[slot]) slot++;
    Job *j = slot < JOBS ? SDL_calloc(1, sizeof *j) : NULL;
    if (!j) { host_logf(2, "agonc: too many jobs at once"); return 0; }
    j->id = ++last_id;
    SDL_snprintf(j->what, sizeof j->what, "%.*s", (int)job.len, job.data);
    if (!files_path(dir, true, j->where, sizeof j->where)) { j->missing = true; SDL_SetAtomicInt(&j->done, 1); }
    jobs[slot] = j;
    begin_next();
    return j->id;
}

bool host_compile_done(int32_t id, Out messages, bool *worked) {
    *worked = false;
    int slot = 0;
    while (slot < JOBS && !(jobs[slot] && jobs[slot]->id == id)) slot++;
    if (slot == JOBS) { out_text(messages, "this job does not exist"); return true; }
    if (running && SDL_GetAtomicInt(&running->done)) {
        if (running->code == AGONC_BROKEN) { SDL_DetachThread(thread); stuck = true; }                   // even the end of its thread may wait for ever
        else SDL_WaitThread(thread, NULL);
        running = NULL;
    }
    begin_next();
    Job *j = jobs[slot];
    if (!SDL_GetAtomicInt(&j->done)) {
        uint64_t passed = SDL_GetTicks() - j->started;
        if (j != running || passed < MOST_SECONDS * 1000) return false;
        if (!j->too_long) { j->too_long = true; compiler->stop(); }
        if (passed < (MOST_SECONDS + MORE_SECONDS) * 1000) return false;
        SDL_DetachThread(thread);                                 // it does not hear: leave it alone, with its memory
        stuck = true; running = NULL; jobs[slot] = NULL;
        out_text(messages, "the compiler of mods does not end any more. Start Agon again");
        return true;
    }
    if (j->missing) out_text(messages, "the compiler is missing in this version of Agon");
    if (j->too_long) out_text(messages, "the compiler took longer than two minutes and was stopped\n");
    if (j->code == AGONC_BROKEN) out_text(messages, "the compiler of mods made a mistake. Start Agon again to use it");
    if (j->code < 0) host_logf(3, "agonc ended with code %d and said: %.*s", j->code, (int)j->len, j->text ? j->text : "nothing");
    else host_logf(1, "agonc: %s took %d ms inside the game, code %d", j->what, (int)(SDL_GetTicks() - j->started), j->code);
    if (j->len) out_bytes(messages, j->text, (int64_t)j->len);
    *worked = !j->missing && j->code == 0;
    SDL_free(j->text);
    SDL_free(j);
    jobs[slot] = NULL;
    return true;
}
