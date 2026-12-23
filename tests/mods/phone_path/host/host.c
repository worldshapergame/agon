/* Runs the stand-in mods on a second thread, as an Android game does. Prints one line per result for run.py. */
#include <malloc.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "host.h"
#define MB (1 << 20)
static const char *stdlib_dir, *tcc_dir, *work, *mods; static int good, timing, failed;

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e3 + t.tv_nsec / 1e6; }
/* The memory of this program itself. The size of the whole process would include the emulator's cache of translated code, which grows with every reload. */
typedef struct { long allocated, mapped; } Memory;
static Memory memory_kb(void) {
    struct mallinfo a = mallinfo(); Memory m = { (a.uordblks + a.hblkhd) >> 10, 0 }; char l[600], access[8]; unsigned long lo, hi; FILE *f = fopen("/proc/self/maps", "r");
    while (f && fgets(l, 600, f)) if (sscanf(l, "%lx-%lx %7s", &lo, &hi, access) == 3 && access[0] != '-') m.mapped += (hi - lo) >> 10;
    if (f) fclose(f);
    return m; }
static long process_kb(void) { FILE *f = fopen("/proc/self/status", "r"); char l[200]; long k = 0; while (f && fgets(l, 200, f)) if (!strncmp(l, "VmRSS:", 6)) k = atol(l + 6); if (f) fclose(f); return k; }
static void result(const char *name, int ok, const char *detail) { printf("%s %s: %s\n", ok ? "ok" : "BAD", name, detail); if (!ok) failed = 1; }

typedef struct { int64_t (*fn)(int); int n; int64_t out; } Call;
static void do_call(void *p) { Call *c = p; c->out = c->fn(c->n); }
static int call(ModState *m, void *code, const char *name, int n, int ms, int64_t *out) {
    Call c = { (int64_t (*)(int))mod_symbol(code, name), n, 0 }; int r = mod_call(m, do_call, &c, ms); *out = c.out; return r; }
static void *load(const char *name, ModState *m, double *ms) {
    static int k; char path[400], tmp[400]; double t; snprintf(path, 400, "%s/%s.goose", mods, name); snprintf(tmp, 400, "%s/mod%d.c", work, k++);
    void *code = mod_compile(stdlib_dir, tcc_dir, path, tmp, 16 * MB, ms ? ms : &t);
    if (!code || mod_start(m, code)) { result(name, 0, "does not compile or start"); exit(1); }
    return code; }

/* What a game offers a mod: text, a struct by value, and a list the game fills. */
typedef struct { const uint8_t *data; int64_t len; } Text;
#pragma pack(push, 1)
typedef struct { int32_t x, y, z; } Cell;
typedef struct { uint8_t *base; int64_t len; } ListHead; typedef struct { ListHead *head; struct { uint8_t *top; } *stack; } List;
#pragma pack(pop)
static int64_t heat; static char said[100];
static void game_say(Text t) { snprintf(said, 100, "%.*s", (int)t.len, t.data); }
static void game_heat(Cell c, int32_t amount) { heat += amount + c.x + c.y + c.z; }
static void game_cells(int32_t n, List out) { for (int i = 0; i < n; i++) { Cell c = { i, i, i }; memcpy(out.stack->top, &c, sizeof c); out.stack->top += sizeof c; out.head->len++; } }

static void *body(void *unused) {
    static ModState m[100], x; static void *code[100]; int64_t v; char d[200]; int wrong = 0, round = 0; long before = 0;
    for (int i = 0; i < good; i++) { code[i] = load("quiet", &m[i], NULL); if (!i) before = process_kb(); }
    if (timing) printf("memory per live mod: %ld KB\n", (process_kb() - before) / (good - 1));
    for (; round < 100; round++) for (int i = 0; i < good; i++) wrong += call(&m[i], code[i], "mod_tick", i, 0, &v) || v != (int64_t)i * (round + 1);
    snprintf(d, 200, "%d live at once, %d rounds, %d wrong", good, round, wrong); result("many mods", !wrong, d);

    void *c = load("api", &x, NULL); int r = call(&x, c, "mod_tick", 5, 0, &v);
    snprintf(d, 200, "sum %lld, heat %lld, \"%s\"", (long long)v, (long long)heat, said); result("calls into the game", !r && v == 30 && heat == 5030 && !strcmp(said, "heated 5 cells"), d); mod_stop(&x, c);

    struct { const char *name; int why; } bad[] = { { "bad_index", MOD_FAILED_CHECK }, { "recurse", MOD_TOO_BIG }, { "runaway", MOD_TOO_BIG }, { "forever", MOD_TOO_SLOW } };
    for (int j = 0; j < 4; j++) {
        /* The memory limit is what must stop `runaway`, so only `forever` is on the clock. */
        c = load(bad[j].name, &x, NULL); r = call(&x, c, "mod_tick", 5, bad[j].why == MOD_TOO_SLOW ? 200 : 0, &v); mod_stop(&x, c); wrong = 0;
        for (int i = 0; i < good; i++) wrong += call(&m[i], code[i], "mod_tick", i, 0, &v) || v != (int64_t)i * (round + 1);
        round++; snprintf(d, 200, "stopped with %d, then %d of %d good mods wrong", r, wrong, good); result(bad[j].name, r == bad[j].why && !wrong, d); }

    c = load("numbers", &x, NULL); call(&x, c, "mod_tick", 0, 0, &v); mod_stop(&x, c);   /* prints its own "same" lines */

    Memory early = { 0, 0 }, late; for (int i = 0; i < 50; i++) { c = load("quiet", &x, NULL); r = call(&x, c, "mod_tick", 3, 0, &v); mod_stop(&x, c); if (i == 4) early = memory_kb(); }
    late = memory_kb(); snprintf(d, 200, "50 times, since the fifth %ld KB more allocated, %ld KB more mapped", late.allocated - early.allocated, late.mapped - early.mapped);
    result("reload", late.allocated - early.allocated < 64 && late.mapped - early.mapped < 1024, d);

    if (timing) {
        const char *sizes[] = { "quiet", "numbers" };
        for (int j = 0; j < 2; j++) { double best = 1e9, ms; for (int i = 0; i < 12; i++) { c = load(sizes[j], &x, &ms); mod_stop(&x, c); if (ms < best) best = ms; } printf("time load %s: %.1f ms, best of 12\n", sizes[j], best); }
        Call z = { (int64_t (*)(int))mod_symbol(code[0], "mod_zero"), 0, 0 }; double t = now(); for (int i = 0; i < 50000; i++) mod_call(&m[0], do_call, &z, 0); double a = now(); for (int i = 0; i < 50000; i++) mod_call(&m[0], do_call, &z, 100);
        printf("time one call: %.2f us, with a time limit %.2f us\n", (a - t) / 50, (now() - a) / 50);
        z.fn = (int64_t (*)(int))mod_symbol(code[0], "mod_work"); z.n = 20000000; t = now(); mod_call(&m[0], do_call, &z, 0); printf("time 20 million steps of work: %.0f ms\n", now() - t); }
    for (int i = 0; i < good; i++) mod_stop(&m[i], code[i]);
    return NULL; }

int main(int argc, char **argv) {
    if (argc < 6) return 2;
    setvbuf(stdout, NULL, _IONBF, 0); stdlib_dir = argv[1]; tcc_dir = argv[2]; work = argv[3]; mods = argv[4]; good = atoi(argv[5]); timing = argc > 6;
    mod_function("game_say", game_say); mod_function("game_heat", game_heat); mod_function("game_cells", game_cells);
    pthread_attr_t a; pthread_t t; pthread_attr_init(&a); pthread_attr_setstacksize(&a, 4 * MB);
    pthread_create(&t, &a, body, NULL); pthread_join(t, NULL);
    puts("end"); return failed; }
