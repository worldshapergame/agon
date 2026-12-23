// native/platform/compile.c (WS1): runs agonc, the compiler of mods, as a program of its own. docs/ARCHITECTURE.md §8.1.
// A crash or an endless loop in it cannot hurt the game. Called as: agonc <job> <folder>. What it prints are the messages;
// exit code 0 means that it worked.
#include "main.h"
#include <SDL3/SDL.h>

enum { JOBS = 8, MOST_MESSAGE = 1 << 20, MOST_SECONDS = 120 };
static struct {
    SDL_Process *process;
    SDL_IOStream *output;
    char *text;
    size_t len, room;
    uint64_t started;
    int32_t id;
    bool failed_to_start;
} jobs[JOBS];
static int32_t last_id;

int32_t host_compile(Bytes job, Bytes dir) {
    char program[1024], what[32], where[1024];
    SDL_snprintf(what, sizeof what, "%.*s", (int)job.len, job.data);
    int slot = 0;
    while (slot < JOBS && jobs[slot].id) slot++;
    if (slot == JOBS) { host_logf(2, "agonc: too many jobs at once"); return 0; }
    SDL_zero(jobs[slot]);
    jobs[slot].id = ++last_id;
    jobs[slot].started = SDL_GetTicks();
#if defined(__ANDROID__)
    android_program("agonc", program, sizeof program);
#elif defined(_WIN32)
    SDL_snprintf(program, sizeof program, "%sagonc.exe", SDL_GetBasePath());
#else
    SDL_snprintf(program, sizeof program, "%sagonc", SDL_GetBasePath());
#endif
    if (files_path(dir, true, where, sizeof where)) {
        const char *args[] = { program, what, where, NULL };
        SDL_PropertiesID p = SDL_CreateProperties();
        SDL_SetPointerProperty(p, SDL_PROP_PROCESS_CREATE_ARGS_POINTER, (void *)args);
        SDL_SetNumberProperty(p, SDL_PROP_PROCESS_CREATE_STDOUT_NUMBER, SDL_PROCESS_STDIO_APP);
        SDL_SetBooleanProperty(p, SDL_PROP_PROCESS_CREATE_STDERR_TO_STDOUT_BOOLEAN, true);
        jobs[slot].process = SDL_CreateProcessWithProperties(p);
        SDL_DestroyProperties(p);
    }
    if (jobs[slot].process) jobs[slot].output = SDL_GetProcessOutput(jobs[slot].process);
    else { jobs[slot].failed_to_start = true; host_logf(3, "agonc cannot start: %s", SDL_GetError()); }
    return jobs[slot].id;
}

bool host_compile_done(int32_t id, Out messages, bool *worked) {
    *worked = false;
    int slot = 0;
    while (slot < JOBS && jobs[slot].id != id) slot++;
    if (slot == JOBS || !id) { out_text(messages, "this job does not exist"); return true; }
    if (jobs[slot].failed_to_start) { out_text(messages, "the compiler is missing in this version of Agon"); jobs[slot].id = 0; return true; }
    for (;;) {                                           // take what it has said so far; its pipe must never fill up
        char piece[4096];
        size_t n = SDL_ReadIO(jobs[slot].output, piece, sizeof piece);
        if (!n) break;
        if (jobs[slot].len + n > MOST_MESSAGE) continue;
        if (jobs[slot].len + n > jobs[slot].room) {
            size_t room = (jobs[slot].len + n) * 2;
            char *bigger = SDL_realloc(jobs[slot].text, room);
            if (!bigger) continue;
            jobs[slot].text = bigger; jobs[slot].room = room;
        }
        memcpy(jobs[slot].text + jobs[slot].len, piece, n);
        jobs[slot].len += n;
    }
    int code = 0;
    bool ended = SDL_WaitProcess(jobs[slot].process, false, &code);
    bool too_long = !ended && SDL_GetTicks() - jobs[slot].started > MOST_SECONDS * 1000;
    if (!ended && !too_long) return false;
    if (too_long) { SDL_KillProcess(jobs[slot].process, true); out_text(messages, "the compiler took longer than two minutes and was stopped\n"); }
    out_bytes(messages, jobs[slot].text, (int64_t)jobs[slot].len);
    *worked = ended && code == 0;
    SDL_DestroyProcess(jobs[slot].process);
    SDL_free(jobs[slot].text);
    jobs[slot].id = 0;
    return true;
}
