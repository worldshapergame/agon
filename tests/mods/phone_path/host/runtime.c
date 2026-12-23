/* Goose's in-memory runtime, included as it is, with three changes made from here:
   1. running out of memory or call depth ends the mod's call, not the process
   2. several mods can be live: the runtime's per-program state is swapped around each call
   3. a call can have a time limit, in CPU time of the calling thread */
#include <setjmp.h>
#include <signal.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>
#include "host.h"
static void fault_exit(int code);
/* sigsetjmp: a jump out of a signal handler must also restore the signal mask, or the next fault would kill. */
#define jmp_buf sigjmp_buf
#undef setjmp
#define setjmp(b) sigsetjmp(b, 1)
#undef longjmp
#define longjmp siglongjmp
#define _exit fault_exit
#include "jit_runtime.c"
#undef _exit
#ifndef sigev_notify_thread_id
#define sigev_notify_thread_id _sigev_un._tid
#endif

typedef struct {
    int argc; char **argv; size_t usable, gap, reserve, page; uint64_t budget;
    int64_t mainregions, workerregions, threadcap; gs_region *regions; long count, capacity;
} State;
_Static_assert(sizeof(State) <= sizeof(ModState), "ModState is too small");
static State idle; static int live, inside; static timer_t timer;

static void take(ModState *m) {
    State s = { gs_argc, gs_argv, gs_region_usable, gs_region_gap, gs_region_reserve, gs_region_page, gs_stack_budget,
                gs_mainregions, gs_workerregions, gs_thread_cap, gs_regions, gs_nregions, gs_regions_cap };
    memcpy(m, &s, sizeof s);
}
static void put(const State *s) {
    gs_argc = s->argc; gs_argv = s->argv; gs_region_usable = s->usable; gs_region_gap = s->gap; gs_region_reserve = s->reserve;
    gs_region_page = s->page; gs_stack_budget = s->budget; gs_mainregions = s->mainregions; gs_workerregions = s->workerregions;
    gs_thread_cap = s->threadcap; gs_regions = s->regions; gs_nregions = s->count; gs_regions_cap = s->capacity;
}
static void fault_exit(int code) { if (!inside) _exit(code); gs_jit_status = MOD_TOO_BIG; siglongjmp(gs_jit_jump, 1); }
static void late(int sig) { (void)sig; if (inside) { gs_jit_status = MOD_TOO_SLOW; siglongjmp(gs_jit_jump, 1); } }

int mod_call(ModState *m, void (*fn)(void *), void *arg, int ms) {
    int r = MOD_OK; struct itimerspec on = { { 0, 0 }, { ms / 1000, (ms % 1000) * 1000000L } }, off = { { 0, 0 }, { 0, 0 } };
    put((State *)m); gs_jit_status = 0; inside = 1;
    if (!sigsetjmp(gs_jit_jump, 1)) { if (ms) timer_settime(timer, 0, &on, NULL); fn(arg); }
    else r = gs_jit_status ? gs_jit_status : -1;
    inside = 0; if (ms) timer_settime(timer, 0, &off, NULL);
    take(m); put(&idle);
    return r;
}
static void start(void *init) { char *args[] = { "mod", NULL }; ((void (*)(int, char **))init)(1, args); }
int mod_start(ModState *m, void *code) {
    struct sigaction segv = gs_prev_segv, bus = gs_prev_bus; int had = gs_fault_installed;
    if (!live) {   /* the timer signals this thread, never another one of the game's */
        struct sigaction a; memset(&a, 0, sizeof a); a.sa_handler = late; a.sa_flags = SA_ONSTACK; sigaction(SIGURG, &a, NULL);
        struct sigevent e; memset(&e, 0, sizeof e); e.sigev_notify = SIGEV_THREAD_ID; e.sigev_signo = SIGURG; e.sigev_notify_thread_id = (int)syscall(SYS_gettid);
        if (timer_create(CLOCK_THREAD_CPUTIME_ID, &e, &timer)) return -1;
    }
    memset(m, 0, sizeof *m); int r = mod_call(m, start, mod_symbol(code, "goose_init"), 0);
    if (had) { gs_prev_segv = segv; gs_prev_bus = bus; gs_fault_installed = had; }   /* the handler is shared: keep who had it first */
    live++;
    return r;
}
void mod_stop(ModState *m, void *code) {
    void *alt = gs_sigstack; void (*cleanup)(void) = (void (*)(void))mod_symbol(code, "gs_jit_cleanup");
    if (live > 1) gs_sigstack = NULL;      /* the signal stack is shared too: the last mod frees it */
    put((State *)m); gs_release_regions();
    if (live > 1) gs_sigstack = alt; else { gs_fault_uninstall(); timer_delete(timer); }
    if (cleanup) cleanup();
    live--; put(&idle); mod_free_code(code);
}
