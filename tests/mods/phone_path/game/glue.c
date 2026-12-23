/* The three functions game.goose calls. Everything else in the library is hidden from the game's own runtime. */
#include <stdio.h>
#include <stdlib.h>
#include "host.h"
#define API __attribute__((visibility("default")))
typedef struct { const uint8_t *data; int64_t len; } Text;
typedef struct { int64_t (*fn)(int); int n; int64_t out; } Call;
static ModState mod[16]; static void *code[16]; static int why[16], count;
static void do_call(void *p) { Call *c = p; c->out = c->fn(c->n); }
API int32_t mod_open(Text name) {
    char path[400], work[400]; double ms; snprintf(path, 400, "%s/%.*s.goose", getenv("MODS"), (int)name.len, name.data); snprintf(work, 400, "%s/game%d.c", getenv("WORK"), count);
    if (!(code[count] = mod_compile(getenv("GOOSE_STDLIB"), getenv("TCCLIB"), path, work, 16 << 20, &ms))) exit(1);
    why[count] = mod_start(&mod[count], code[count]); return count++; }
API int64_t mod_do(int32_t id, int32_t v) {
    if (why[id]) return -1;
    Call c = { (int64_t (*)(int))mod_symbol(code[id], "mod_tick"), v, 0 }; why[id] = mod_call(&mod[id], do_call, &c, 100); return why[id] ? -1 : c.out; }
API int32_t mod_why(int32_t id) { return why[id]; }
