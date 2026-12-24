// native/mod/inside.c (WS2): the compiler of mods as a library inside the game (agonc.h). It was a program of its own once; Android's translator for
// arm64 cannot start a second program, and a phone maker may forbid it. What a program of its own gave for nothing is done here: what the compiler
// prints goes to the game, a mistake in it ends the job and not the game, and a job that does not end can be stopped.
// The compiler itself is agonc.goose, as C in agonc.c, and compiler.cpp and shaders.cpp.
#include "agonc.h"
#include "inside.h"
#include "way.h"
#include <errno.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#define _WIN32_WINNT 0x0A00                                       // Windows 10
#include <windows.h>
#include <io.h>
#include <fcntl.h>
#else
#include <pthread.h>
#include <signal.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <unistd.h>
#endif

volatile bool agonc_busy, agonc_held, agonc_stopping;             // inside.h
static volatile bool working, faulted;                            // a job runs, on this thread:
#ifdef _WIN32
static volatile DWORD worker;
static bool here(void) { return working && GetCurrentThreadId() == worker; }
#else
static pthread_t worker;
static bool here(void) { return working && pthread_equal(pthread_self(), worker); }
#endif
static void (*hears)(void *to, const char *text, size_t length);
static void *hears_to;
static int32_t result;

void agonc_leave(void) { GO_BACK(way_back); }

// ── Goose's runtime, as it is ───────────────────────────────────────────────────────────

// It prints, and after a failed check it ends the process. Here the text goes to the game, and the end is the end of the job.
static size_t out(const void *text, size_t length, FILE *to) {
    if (to != stdout && to != stderr) return (fwrite)(text, 1, length, to);
    bool was = agonc_held;
    agonc_held = true;                                            // the game keeps the text: it asks for memory
    if (hears && length) hears(hears_to, text, length);
    agonc_held = was;
    return length;
}
static int outf(FILE *to, const char *how, ...) {
    char text[512];
    va_list args;
    va_start(args, how);
    int n = vsnprintf(text, sizeof text, how, args);
    va_end(args);
    if (n > (int)sizeof text - 1) n = sizeof text - 1;
    if (n > 0) out(text, (size_t)n, to);
    return n;
}
static _Noreturn void ends(void) { result = AGONC_FAILED; agonc_leave(); __builtin_unreachable(); }
// For the start and the end of the program, and for its files: C's own functions take locks in there.
void agonc_hold(uint8_t on) { agonc_held = on; }
static void *memory(void *old, size_t size) { agonc_busy = true; void *p = realloc(old, size); agonc_busy = false; return p; }
static void memory_back(void *p) { agonc_busy = true; (free)(p); agonc_busy = false; }
#define malloc(size) memory(NULL, size)
#define realloc(old, size) memory(old, size)
#define free(p) memory_back(p)
#define fwrite(text, size, count, to) out(text, (size) * (count), to)
#define fprintf outf
#define fputs(text, to) out(text, strlen(text), to)
#define fputc(letter, to) out(&(char){ letter }, 1, to)
#define fflush(to) 0
#define setvbuf(...) 0                                            // how stdout works is a matter of the game
#define _Exit(code) ends()
#ifdef _WIN32
#define AddVectoredExceptionHandler(first, handler) ((void)(handler), (void *)1)      // one handler for all of it, below
#define RemoveVectoredExceptionHandler(handler) ((void)0)
#define Sleep(time) ends()                                        // it waits for ever when a program ends for the second time
#define ExitProcess(code) return EXCEPTION_CONTINUE_SEARCH        // only in gs_fault_filter, and on_fault below goes on from there
#else
#define sigaction(signal, new, old) ((void)(new), 0)
#define pause() ends()
#endif
#include "../../build/mod/agonc.c"
#undef malloc
#undef realloc
#undef free
#undef fwrite
#undef fprintf
#undef fputs
#undef fputc
#undef fflush
#undef setvbuf
#undef _Exit
#undef AddVectoredExceptionHandler
#undef RemoveVectoredExceptionHandler
#undef Sleep
#undef ExitProcess
#undef sigaction
#undef pause

// ── A mistake in the compiler ───────────────────────────────────────────────────────────

// Which list of agonc.goose is full, when that was it. No malloc, no stdio.
static void say_which(const uint8_t *hit) {
    for (long i = 0; i < gs_nregions; i++) {
        const gs_region *r = &gs_regions[i];
        char text[GS_OVERFLOW_TEXT];
        if ((uintptr_t)hit - (uintptr_t)r->base < r->size) { out(text, gs_overflow_text(text, r), stderr); return; }
    }
}
#ifdef _WIN32
static LONG CALLBACK on_fault(EXCEPTION_POINTERS *e) {
    DWORD what = e->ExceptionRecord->ExceptionCode;
    if (what == EXCEPTION_ACCESS_VIOLATION && e->ExceptionRecord->NumberParameters > 1 && gs_fault_filter(e) == EXCEPTION_CONTINUE_EXECUTION)
        return EXCEPTION_CONTINUE_EXECUTION;                      // no mistake: on Windows Goose's lists get their memory here, piece by piece
    if (!here() || (what != EXCEPTION_ACCESS_VIOLATION && what != EXCEPTION_STACK_OVERFLOW && what != EXCEPTION_ILLEGAL_INSTRUCTION && what != EXCEPTION_INT_DIVIDE_BY_ZERO
                    && what != EXCEPTION_IN_PAGE_ERROR)) return EXCEPTION_CONTINUE_SEARCH;
    faulted = true;
    if (what == EXCEPTION_ACCESS_VIOLATION && e->ExceptionRecord->NumberParameters > 1) say_which((const uint8_t *)e->ExceptionRecord->ExceptionInformation[1]);
    e->ContextRecord->Rsp = (e->ContextRecord->Rsp & ~(DWORD64)15) - 8;               // nobody may jump in here: the thread goes on in another place instead
    e->ContextRecord->Rip = (DWORD64)(uintptr_t)ends;
    return EXCEPTION_CONTINUE_EXECUTION;
}
static void catch_faults(void) {
    static void *mine;
    ULONG room = 64 << 10;                                        // for the way out when the stack is full
    SetThreadStackGuarantee(&room);
    if (!mine) mine = AddVectoredExceptionHandler(1, on_fault);
}
static void stop(void) { agonc_stopping = true; }
#else
static const int faults[] = { SIGSEGV, SIGBUS, SIGFPE, SIGILL, SIGABRT };
enum { FAULTS = sizeof faults / sizeof *faults };
static struct sigaction before[FAULTS];                           // the game's own, for its own faults

static void on_fault(int signal, siginfo_t *info, void *with) {
    if (here()) {
        if (info->si_code <= 0 && agonc_stopping) {               // stop() sent it; signals of the system itself have a code above 0
            if (agonc_busy || agonc_held) return;                 // heap() in compiler.cpp goes back as soon as it can
        } else {
            faulted = true;
            if (signal == SIGSEGV || signal == SIGBUS) say_which(info->si_addr);
        }
        ends();
    }
    for (int i = 0; i < FAULTS; i++) {
        if (faults[i] != signal) continue;
        struct sigaction *b = &before[i];
        if (b->sa_flags & SA_SIGINFO) b->sa_sigaction(signal, info, with);
        else if (b->sa_handler == SIG_DFL) sigaction(signal, b, NULL);                 // it happens again then, and ends the game as it would have
        else if (b->sa_handler != SIG_IGN) b->sa_handler(signal);
    }
}
static void catch_faults(void) {                                  // at each job: when a unit of mods stops, it puts back the handler that it found
    struct sigaction mine, now;
    memset(&mine, 0, sizeof mine);
    mine.sa_sigaction = on_fault;
    mine.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_NODEFER;         // not blocked: the way out does not go through the end of the handler
    for (int i = 0; i < FAULTS; i++) {
        if (sigaction(faults[i], NULL, &now)) continue;
        if ((now.sa_flags & SA_SIGINFO) && now.sa_sigaction == on_fault) continue;
        before[i] = now;
        sigaction(faults[i], &mine, NULL);
    }
}
static void stop(void) {
    agonc_stopping = true;
    if (working) pthread_kill(worker, SIGSEGV);                   // for a loop that never asks for memory
}
#endif

// ── A job ───────────────────────────────────────────────────────────────────────────────

static int32_t run(const char *job, const char *folder, void (*say)(void *, const char *, size_t), void *to) {
    static bool broken;
    static char name[] = "agonc", what[32], where[1024], *args[] = { name, what, where, NULL };
    if (broken) return AGONC_BROKEN;
    snprintf(what, sizeof what, "%s", job);
    snprintf(where, sizeof where, "%s", folder);
    hears = say; hears_to = to; result = AGONC_FAILED;
    faulted = agonc_busy = agonc_held = agonc_stopping = false;
#ifdef _WIN32
    worker = GetCurrentThreadId();
#else
    worker = pthread_self();
    static uint8_t other_stack[64 << 10];                         // a full stack leaves the handler no room
    stack_t mine = { .ss_sp = other_stack, .ss_size = sizeof other_stack }, old;
    sigaltstack(&mine, &old);
#endif
    catch_faults();
    if (!REMEMBER(way_back)) {
        working = true;
        agonc_hold(true);
        goose_init(3, args);
        agonc_hold(false);
        result = (int32_t)agonc_work();
    }
    working = false;
    if (agonc_stopping) result = AGONC_STOPPED;
    if (faulted && (agonc_busy || agonc_held)) { broken = true; result = AGONC_BROKEN; }              // the heap itself is in disorder: touch nothing any more
    else { gs_program_initialized = 1; gs_entry_state = 1; goose_exit(); }
#ifndef _WIN32
    if (!broken) sigaltstack(&old, NULL);
#endif
    hears = NULL;
    return result;
}

#ifdef _WIN32
__declspec(dllexport)
#else
__attribute__((visibility("default")))
#endif
const CompilerLibrary *agonc(void) {
    static const CompilerLibrary library = { run, stop };
    return &library;
}
