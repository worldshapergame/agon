// native/mod/unit.c (WS2): libagonmod. Machine code in memory with TinyCC, a Goose runtime of its own for the mods, and the guard that
// brings the game back when a mod makes a mistake. How and why: docs/MODDING.md §18, §22.
#include "unit.h"
#include <setjmp.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#define _WIN32_WINNT 0x0A00                                       // Windows 10
#include <windows.h>
#include <malloc.h>
#include <io.h>
#include <fcntl.h>
#else
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <unistd.h>
#endif

enum { MOST_ROUNDS = 20 * 1000 * 1000 };                          // of all loops together in one call (docs/MODDING.md §19)

// ── The way back ────────────────────────────────────────────────────────────────────────

#ifdef _WIN32
// Windows' own longjmp walks through tables of every function on the way, and TinyCC's code has none. clang's built-in one keeps a wrong frame on
// Win64 (zig 0.17.1). So this is a plain one: the registers a function has to keep, the stack, and the way back.
static struct { uint64_t whole[10]; uint8_t decimal[160]; } way_back;
__attribute__((naked, noinline, returns_twice)) static int remember(void *b) {        // b is in rcx
    __asm__("movq %rbx, (%rcx); movq %rbp, 8(%rcx); movq %rdi, 16(%rcx); movq %rsi, 24(%rcx)\n"
            "movq %r12, 32(%rcx); movq %r13, 40(%rcx); movq %r14, 48(%rcx); movq %r15, 56(%rcx)\n"
            "leaq 8(%rsp), %rax; movq %rax, 64(%rcx); movq (%rsp), %rax; movq %rax, 72(%rcx)\n"
            "movups %xmm6, 80(%rcx); movups %xmm7, 96(%rcx); movups %xmm8, 112(%rcx); movups %xmm9, 128(%rcx); movups %xmm10, 144(%rcx)\n"
            "movups %xmm11, 160(%rcx); movups %xmm12, 176(%rcx); movups %xmm13, 192(%rcx); movups %xmm14, 208(%rcx); movups %xmm15, 224(%rcx)\n"
            "xorl %eax, %eax; ret\n");
}
__attribute__((naked, noinline, noreturn)) static void go_back(void *b) {
    __asm__("movq (%rcx), %rbx; movq 8(%rcx), %rbp; movq 16(%rcx), %rdi; movq 24(%rcx), %rsi\n"
            "movq 32(%rcx), %r12; movq 40(%rcx), %r13; movq 48(%rcx), %r14; movq 56(%rcx), %r15; movq 64(%rcx), %rsp\n"
            "movups 80(%rcx), %xmm6; movups 96(%rcx), %xmm7; movups 112(%rcx), %xmm8; movups 128(%rcx), %xmm9; movups 144(%rcx), %xmm10\n"
            "movups 160(%rcx), %xmm11; movups 176(%rcx), %xmm12; movups 192(%rcx), %xmm13; movups 208(%rcx), %xmm14; movups 224(%rcx), %xmm15\n"
            "movl $1, %eax; jmp *72(%rcx)\n");
}
#define REMEMBER(b) remember(&(b))
#define GO_BACK(b) go_back(&(b))
#else
static jmp_buf way_back;
#define REMEMBER(b) _setjmp(b)
#define GO_BACK(b) _longjmp((b), 1)
#endif
static volatile bool guarded;                                     // code of a mod is running
static char fault_text[512];
static size_t fault_length;
static int32_t whose_turn = -1;
static void (*say_line)(const char *, size_t);

static void hear(const void *text, size_t length) {               // also called by the fault handler: no stdio, no malloc
    size_t n = sizeof fault_text - 1 - fault_length;
    if (n > length) n = length;
    memcpy(fault_text + fault_length, text, n);
    fault_length += n;
    fault_text[fault_length] = 0;
}
static _Noreturn void leave(void) {
    if (!guarded) { (fwrite)(fault_text, 1, fault_length, stderr); _Exit(1); }      // a fault of the game itself is not ours to hide
    GO_BACK(way_back);
}

// ── Goose's runtime, as it is ───────────────────────────────────────────────────────────

// It says what went wrong on stderr and ends the process. Here both come to us: the text is kept, and the call goes back.
static size_t out(const void *text, size_t length, FILE *to) {
    if (to == stderr) hear(text, length);
    else if (to == stdout) { if (say_line) say_line(text, length); }
    else return (fwrite)(text, 1, length, to);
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
#define fwrite(text, size, count, to) out(text, (size) * (count), to)
#define fprintf outf
#define longjmp(buffer, value) leave()
#define AGON_LEAVE                                                // for the setjmp.h of build.py
#ifdef _WIN32
// In Windows' exception handler nobody may jump. It changes the place where the thread goes on instead.
static bool overflowed;                                           // the guard page at the end of the stack is used up
static LONG go_on_in_leave(EXCEPTION_POINTERS *e) {
    if (!guarded) return EXCEPTION_CONTINUE_SEARCH;
    if (e->ExceptionRecord->ExceptionCode == EXCEPTION_STACK_OVERFLOW) overflowed = true;
    e->ContextRecord->Rsp = (e->ContextRecord->Rsp & ~(DWORD64)15) - 8;
    e->ContextRecord->Rip = (DWORD64)(uintptr_t)leave;
    return EXCEPTION_CONTINUE_EXECUTION;
}
#define WriteFile(to, text, length, written, how) (*(written) = (length), hear(text, length), TRUE)
#define ExitProcess(code) return go_on_in_leave(ep)
#else
#define write(to, text, length) (hear(text, length), (ssize_t)(length))
#define _exit(code) leave()
#endif
#include "jit_runtime.c"
#undef write
#undef _exit
#undef WriteFile
#undef ExitProcess
#undef longjmp
#undef fwrite
#undef fprintf

// ── Units ───────────────────────────────────────────────────────────────────────────────

#include "libtcc.h"

struct Unit {
    TCCState *code;
    void (*init)(int, char **), (*exit)(void), (*cleanup)(void), (*mark)(void), (*rest)(void), (*forget)(void);
    int32_t *rounds;
    bool ready;
};
static Unit *running;

static void agon_stop(void) { hear("an endless loop", 15); leave(); }
static int32_t agon_turn(int32_t mod) { whose_turn = mod; return mod; }

typedef struct { char *text; size_t room, length; } Notes;
static void note(void *to, const char *text) {
    Notes *n = to;
    int wrote = snprintf(n->text + n->length, n->room - n->length, "%s\n", text);
    if (wrote > 0) n->length = n->length + (size_t)wrote < n->room ? n->length + (size_t)wrote : n->room - 1;
}

// What TinyCC calls for numbers of 64 bits without a sign on x86-64. Its own archive has these too; here they come with the library.
static double from_u64(uint64_t a) { return (double)a; }
static float from_u64_f(uint64_t a) { return (float)a; }
static uint64_t to_u64(double a) { return (uint64_t)a; }
static uint64_t to_u64_f(float a) { return (uint64_t)a; }
#ifdef _WIN32
void agon_chkstk(void);                                           // TinyCC's win32/lib/chkstk.S under another name: for functions with large local values
#endif
static const UnitSymbol helpers[] = {
#ifdef _WIN32
    { "__chkstk", (const void *)agon_chkstk },
#endif
    { "__floatundidf", (const void *)from_u64 }, { "__floatundisf", (const void *)from_u64_f }, { "__fixunsdfdi", (const void *)to_u64 },
    { "__fixunssfdi", (const void *)to_u64_f }, { NULL, NULL },
};

static void delete(Unit *u) { if (u) { if (u->code) tcc_delete(u->code); free(u); } }

static Unit *build(const char *text, const UnitSymbol *game, char *problem, size_t room) {
    Notes notes = { problem, room, 0 };
    problem[0] = 0;
    Unit *u = calloc(1, sizeof *u);
    if (!u || !(u->code = tcc_new())) { note(&notes, "out of memory"); delete(u); return NULL; }
    tcc_set_error_func(u->code, &notes, note);
    tcc_set_lib_path(u->code, "");
    tcc_set_options(u->code, "-nostdinc -nostdlib -Wl,-nostdlib");
    bool fine = tcc_set_output_type(u->code, TCC_OUTPUT_MEMORY) >= 0;
    // Only these names exist for a unit: arithmetic, memory, the runtime's checks, and what the game gives. No files, threads or programs.
    for (const GooseJitSymbol *s = goose_jit_symbols(); s->name; s++) tcc_add_symbol(u->code, s->name, s->address);
    for (const UnitSymbol *s = helpers; s->name; s++) tcc_add_symbol(u->code, s->name, s->address);
    for (const UnitSymbol *s = game; s->name; s++) tcc_add_symbol(u->code, s->name, s->address);
    tcc_add_symbol(u->code, "agon_stop", (const void *)agon_stop);
    tcc_add_symbol(u->code, "agon_turn", (const void *)agon_turn);
    fine = fine && tcc_compile_string(u->code, text) >= 0 && tcc_relocate(u->code) >= 0;
    if (fine) {
        struct { const char *name; void *to; } parts[] = {
            { "goose_init", &u->init }, { "goose_exit", &u->exit }, { "gs_jit_cleanup", &u->cleanup }, { "agon_mark", &u->mark }, { "agon_rest", &u->rest },
            { "agon_forget", &u->forget }, { "agon_rounds", &u->rounds },
        };
        for (size_t i = 0; i < sizeof parts / sizeof *parts; i++) {
            void *found = tcc_get_symbol(u->code, parts[i].name);
            if (!found) { note(&notes, parts[i].name); fine = false; }
            memcpy(parts[i].to, &found, sizeof found);
        }
    }
    tcc_set_error_func(u->code, NULL, NULL);
    if (!fine) { delete(u); return NULL; }
    return u;
}

static bool guard(void (*what)(void *), void *with) {
    fault_length = 0; fault_text[0] = 0;
    if (running) *running->rounds = MOST_ROUNDS;
    if (!REMEMBER(way_back)) {
        guarded = true;
        what(with);
        guarded = false;
        return true;
    }
    guarded = false;
#ifdef _WIN32
    if (overflowed) _resetstkoflw();                              // only then: at any other time it breaks the stack
    overflowed = false;
#else
    sigset_t faults;                                              // still blocked when the jump came out of the handler
    sigemptyset(&faults); sigaddset(&faults, SIGSEGV); sigaddset(&faults, SIGBUS);
    pthread_sigmask(SIG_UNBLOCK, &faults, NULL);
#endif
    return false;
}

static bool call(void (*what)(void *), void *with) {
    if (!running || !running->ready) return false;
    running->mark();                                              // how full every list is, to put it back after a fault
    if (guard(what, with)) return true;
    running->rest();
    return false;
}

static void begin(void *unit) { static char name[] = "mods", *args[] = { name, NULL }; ((Unit *)unit)->init(1, args); }

static void stop(Unit *u) {
    if (running != u) return;
    if (u->ready) { u->exit(); u->forget(); }
    else { gs_rt_release(); u->cleanup(); }                       // it did not get through its start
    u->ready = false;
    running = NULL;
}
static bool start(Unit *u, void (*say)(const char *, size_t)) {
    if (running) return false;
#ifdef _WIN32
    enum { ROOM = 64 << 10 };                                     // stays free for the way out when functions call each other without end
    ULONG room = ROOM;
    ULONG_PTR low, high;
    DWORD was;
    SetThreadStackGuarantee(&room);
    GetCurrentThreadStackLimits(&low, &high);                     // Wine gives a thread its whole stack at once and has to be told where the end begins;
    VirtualProtect((void *)(low + ROOM), 1, PAGE_READWRITE | PAGE_GUARD, &was);       // on Windows this page is not in use yet, and nothing happens
#endif
    say_line = say;
    running = u;
    whose_turn = -1;
    u->ready = guard(begin, u);
    if (!u->ready) stop(u);
    return u->ready;
}

static const char *fault(void) { return fault_text; }
static int32_t turn(void) { return whose_turn; }
static void *symbol(Unit *u, const char *name) { return tcc_get_symbol(u->code, name); }

#ifdef _WIN32
__declspec(dllexport)
#else
__attribute__((visibility("default")))
#endif
const UnitLibrary *agonmod(void) {
    static const UnitLibrary library = { build, start, call, fault, turn, symbol, stop, delete };
    return &library;
}
