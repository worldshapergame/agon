// native/platform/compile.c (WS1): runs agonc, the compiler of mods, as a program of its own. docs/ARCHITECTURE.md §8.1.
// A crash or an endless loop in it cannot hurt the game. Called as: agonc <job> <folder>. What it prints are the messages;
// exit code 0 means that it worked.
#include "main.h"
#include <SDL3/SDL.h>

// A program that runs beside the game, and the end of the pipe where it is heard. SDL cannot start one on Android, so there and on Linux
// the system is asked itself (Android can do it since version 9); that way the tests on Linux try what a phone does.
#if defined(_WIN32)
typedef struct { SDL_Process *process; SDL_IOStream *output; } Child;

static bool child_start(Child *c, const char *const *args) {
    SDL_PropertiesID p = SDL_CreateProperties();
    SDL_SetPointerProperty(p, SDL_PROP_PROCESS_CREATE_ARGS_POINTER, (void *)args);
    SDL_SetNumberProperty(p, SDL_PROP_PROCESS_CREATE_STDOUT_NUMBER, SDL_PROCESS_STDIO_APP);
    SDL_SetBooleanProperty(p, SDL_PROP_PROCESS_CREATE_STDERR_TO_STDOUT_BOOLEAN, true);
    c->process = SDL_CreateProcessWithProperties(p);
    SDL_DestroyProperties(p);
    if (!c->process) { host_logf(3, "agonc cannot start: %s", SDL_GetError()); return false; }
    c->output = SDL_GetProcessOutput(c->process);
    return true;
}
static size_t child_says(Child *c, char *to, size_t room) { return SDL_ReadIO(c->output, to, room); }
static bool child_ended(Child *c, int *code) { return SDL_WaitProcess(c->process, false, code); }
static void child_free(Child *c, bool running) { if (running) SDL_KillProcess(c->process, true); SDL_DestroyProcess(c->process); }
#else
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>
extern char **environ;
typedef struct { pid_t process; int output; } Child;

static bool child_start(Child *c, const char *const *args) {
    int ends[2];
    if (pipe(ends)) { host_logf(3, "agonc cannot start: %s", strerror(errno)); return false; }
    for (int i = 0; i < 2; i++) fcntl(ends[i], F_SETFD, FD_CLOEXEC);           // no other program inherits them
    fcntl(ends[0], F_SETFL, O_NONBLOCK);
    posix_spawn_file_actions_t to;
    posix_spawn_file_actions_init(&to);
    posix_spawn_file_actions_addopen(&to, 0, "/dev/null", O_RDONLY, 0);
    posix_spawn_file_actions_adddup2(&to, ends[1], 1);
    posix_spawn_file_actions_adddup2(&to, ends[1], 2);
    posix_spawnattr_t how;
    posix_spawnattr_init(&how);
    sigset_t none;
    sigemptyset(&none);
    posix_spawnattr_setsigmask(&how, &none);                                   // the threads of an Android app keep some signals back
    posix_spawnattr_setflags(&how, POSIX_SPAWN_SETSIGMASK);
    int problem = posix_spawn(&c->process, args[0], &to, &how, (char *const *)args, environ);
    posix_spawnattr_destroy(&how);
    posix_spawn_file_actions_destroy(&to);
    close(ends[1]);
    c->output = ends[0];
    if (problem) { close(ends[0]); host_logf(3, "agonc cannot start: %s", strerror(problem)); }
    return !problem;
}
static size_t child_says(Child *c, char *to, size_t room) {
    ssize_t n;
    do n = read(c->output, to, room); while (n < 0 && errno == EINTR);
    return n > 0 ? (size_t)n : 0;
}
static bool child_ended(Child *c, int *code) {
    int how = 0;
    pid_t got = waitpid(c->process, &how, WNOHANG);
    if (got == 0 || (got < 0 && errno == EINTR)) return false;
    *code = got < 0 ? -errno - 1000 : WIFEXITED(how) ? WEXITSTATUS(how) : -WTERMSIG(how);      // below 0: a signal ended it, below -1000: nobody knows how
    return true;
}
static void child_free(Child *c, bool running) {
    if (running) { kill(c->process, SIGKILL); waitpid(c->process, NULL, 0); }
    close(c->output);
}
#endif

enum { JOBS = 8, MOST_MESSAGE = 1 << 20, MOST_SECONDS = 120 };
static struct {
    Child child;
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
    const char *const args[] = { program, what, where, NULL };
    jobs[slot].failed_to_start = !files_path(dir, true, where, sizeof where) || !child_start(&jobs[slot].child, args);
    return jobs[slot].id;
}

bool host_compile_done(int32_t id, Out messages, bool *worked) {
    *worked = false;
    int slot = 0;
    while (slot < JOBS && jobs[slot].id != id) slot++;
    if (slot == JOBS || !id) { out_text(messages, "this job does not exist"); return true; }
    if (jobs[slot].failed_to_start) { out_text(messages, "the compiler is missing in this version of Agon"); jobs[slot].id = 0; return true; }
    int code = 0;
    bool ended = child_ended(&jobs[slot].child, &code);  // first this: then its last words are in the pipe already
    for (;;) {                                           // take what it has said so far; its pipe must never fill up
        char piece[4096];
        size_t n = child_says(&jobs[slot].child, piece, sizeof piece);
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
    bool too_long = !ended && SDL_GetTicks() - jobs[slot].started > MOST_SECONDS * 1000;
    if (!ended && !too_long) return false;
    if (too_long) out_text(messages, "the compiler took longer than two minutes and was stopped\n");
    if (ended && code && !jobs[slot].len) host_logf(3, "agonc ended with code %d and said nothing", code);
    if (code == 127 && !jobs[slot].len) out_text(messages, "the compiler is missing in this version of Agon");          // so says Android
    out_bytes(messages, jobs[slot].text, (int64_t)jobs[slot].len);
    *worked = ended && code == 0;
    child_free(&jobs[slot].child, !ended);
    SDL_free(jobs[slot].text);
    jobs[slot].id = 0;
    return true;
}
