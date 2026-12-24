// native/mod/mod.c (WS2): lets the engine and the code of mods take turns. The engine decides everything (src/mods/bridge.goose): which
// handler is next and with what value. This file only carries bytes from one Goose program to the other, because neither may call the other
// while it runs itself (docs/MODDING.md §22).
#include "../abi.h"
#include "unit.h"
#include "../../build/gen/game.h"                                 // mods_…, mx_…: exports of src/mods/
#include <SDL3/SDL.h>

typedef struct { int32_t event, mod, what; uint8_t value[240]; } Call;               // mods::Call, packed the same way
enum { ACTION = 2, INPUT = 10, KEEP = 16, RESTORE, ROWS, NEWS };                    // up to 15 handlers, see loader.goose; from KEEP on memory
enum { AT_INPUT, AT_WORLD, AT_SCREEN, AT_START, AT_STOP };                           // mods::Phase
enum { MOST_MODS = 1024, STACK = 64 << 20 };

static const UnitLibrary *library;
static Unit *unit;
static const UnitHandler nobody[] = { { .event = -1 } };
static const UnitHandler *handlers = nobody;                      // never NULL and never into a unit that is gone: without a unit nobody is called
static bool out_of_order[MOST_MODS];                              // stopped after a mistake, until a unit without it is ready
static struct { SDL_Thread *thread; SDL_AtomicInt done; char *text; Unit *unit; char problem[2000]; } next;

static const UnitSymbol api[] = {
#define API(name) { #name, (const void *)name },
#include "api.inc"
#undef API
    { NULL, NULL },
};

static sl_u8 bytes(const void *data, int64_t len) { sl_u8 b = { (uint8_t *)data, len }; return b; }
static sl_u8 text_bytes(const char *text) { return bytes(text, (int64_t)SDL_strlen(text)); }

// ── calls into the unit, all behind the guard ───────────────────────────────────────────

typedef struct { const UnitHandler *handler; void *value; bool answer; } Turn;
static void run_handler(void *with) { Turn *t = with; t->answer = t->handler->run(t->value); }

typedef const uint8_t *(*Give)(int32_t what, int32_t mod, int64_t *len);              // agon_keep, agon_fresh, agon_news, agon_shape
typedef void (*Take)(int32_t what, int32_t mod, sl_u8 bytes);                        // agon_restore, agon_rows
typedef struct { void *function; const Call *c; bool gives; sl_u8 bytes; } Exchange;
static void run_exchange(void *with) {
    Exchange *x = with;
    int64_t len = 0;
    if (!x->gives) { ((Take)x->function)(x->c->what, x->c->mod, x->bytes); return; }
    const uint8_t *data = ((Give)x->function)(x->c->what, x->c->mod, &len);
    x->bytes = bytes(data, len);
}

static void failed(int32_t mod, int32_t event) {
    if (mod >= 0 && mod < MOST_MODS) out_of_order[mod] = true;
    mods_fault(mod, event, text_bytes(library->fault()));
}
static sl_u8 exchange(const char *name, const Call *c, bool gives, sl_u8 with) {
    Exchange x = { library->symbol(unit, name), c, gives, with };
    mods_turn(c->mod);
    bool fine = library->call(run_exchange, &x);
    mods_turn(-1);
    if (!fine) failed(c->mod, -1);
    return fine && gives ? x.bytes : bytes(NULL, 0);
}
static sl_u8 give(const char *name, const Call *c) { return exchange(name, c, true, bytes(NULL, 0)); }
static void take(const char *name, const Call *c, const uint8_t *data, int64_t len) { if (data && len) exchange(name, c, false, bytes(data, len)); }

// The memory of a mod, and the rows of the folders it opened.
static void run_memory(const Call *c) {
    int64_t len = 0;
    const uint8_t *data;
    sl_u8 b = give(c->event == KEEP ? "agon_keep" : c->event == NEWS ? "agon_news" : c->event == RESTORE ? "agon_fresh" : "agon_shape", c);
    if (!b.len) return;
    if (c->event == RESTORE) {                                    // the engine fits what was saved into the fields that the mod has now
        data = mods_restored(c->what, c->mod, b, &len);
        take("agon_restore", c, data, len);
    } else if (c->event == ROWS) {
        data = mods_rows(c->what, b, &len);
        take("agon_rows", c, data, len);
    } else mods_kept(c->what, c->mod, b);
}

// Lets the engine name one call after the other until it has no more for this phase.
static void run(int32_t phase) {
    static Call c;
    if (!unit && phase != AT_WORLD) return;                       // a mod that just left may still have commands for the world
    while (mods_next(phase, (void *)&c)) {
        bool in_order = c.mod < 0 || c.mod >= MOST_MODS || !out_of_order[c.mod];
        if (c.event >= KEEP) { if (unit && in_order) run_memory(&c); continue; }
        bool answer = c.event != INPUT;                           // an action nobody refuses, a gesture nobody uses
        for (const UnitHandler *h = handlers; h->event >= 0; h++) {
            if (h->event != c.event || (c.mod >= 0 && h->mod >= 0 && h->mod != c.mod) || (h->mod >= 0 && out_of_order[h->mod])) continue;
            Turn t = { h, c.value, false };
            mods_turn(h->mod);
            if (!library->call(run_handler, &t)) { failed(h->mod, h->event); continue; }
            if ((c.event == ACTION && !t.answer) || (c.event == INPUT && t.answer)) { answer = t.answer; break; }
        }
        mods_turn(-1);
        mods_answer((void *)&c, answer);
    }
}

// ── one unit after the other ────────────────────────────────────────────────────────────

static void say(const char *text, size_t length) { mx_log(bytes(text, (int64_t)length)); }           // what mods print goes into the mod log

static bool open_library(void) {
    if (library) return true;
#if defined(_WIN32)
    static const char name[] = "agonmod.dll";
#else
    static const char name[] = "libagonmod.so";
#endif
    char beside[1024];
    SDL_snprintf(beside, sizeof beside, "%s%s", SDL_GetBasePath() ? SDL_GetBasePath() : "", name);
    SDL_SharedObject *file = SDL_LoadObject(beside);
    if (!file) file = SDL_LoadObject(name);                       // Android finds it in the app's own library folder
    const UnitLibrary *(*get)(void) = file ? (const UnitLibrary *(*)(void))SDL_LoadFunction(file, "agonmod") : NULL;
    if (get) library = get();
    return library != NULL;
}

static int SDLCALL build(void *nothing) {
    (void)nothing;
    next.unit = library->build(next.text, api, next.problem, sizeof next.problem);
    SDL_SetAtomicInt(&next.done, 1);
    return 0;
}

static void end_unit(void) {
    if (!unit) return;
    run(AT_STOP);                                                 // on_stop for those that leave, then State, Shared and Local of all
    handlers = nobody;
    library->stop(unit);
    library->free(unit);
    unit = NULL;
}
static void change(Unit *new) {
    end_unit();
    SDL_memset(out_of_order, 0, sizeof out_of_order);
    if (new && !library->start(new, say)) {                       // a mistake in the start values of a mod
        mods_fault(library->turn(), -1, text_bytes(library->fault()));
        library->free(new);
        new = NULL;
    }
    unit = new;
    mods_attached(unit != NULL);
    if (!unit) return;
    handlers = library->symbol(unit, "agon_handlers");
    run(AT_START);                                                // State, Shared and Local again, and the rows of opened folders
}

// Machine code is ready, or TinyCC refused the text.
static void take_next(void) {
    if (next.thread) SDL_WaitThread(next.thread, NULL);
    next.thread = NULL;
    SDL_free(next.text);
    next.text = NULL;
    Unit *new = next.unit;
    next.unit = NULL;
    mods_built(text_bytes(new ? library->symbol(new, "agon_about") : ""), text_bytes(new ? "" : next.problem));
    if (new) change(new);
}
static void poll(void) {
    if (next.thread) { if (SDL_GetAtomicInt(&next.done)) take_next(); return; }
    int64_t len = 0;
    const uint8_t *text = mods_unit(&len);                        // C from agonc, "-": no mod has code any more, nothing: all is as it should be
    if (len == 1) { if (unit) { mods_built(text_bytes(""), text_bytes("")); change(NULL); } return; }
    if (!len) return;
    if (!open_library()) { mods_built(text_bytes(""), text_bytes("the library for the code of mods is missing in this version of Agon")); return; }
    next.text = SDL_malloc((size_t)len + 1);
    if (!next.text) return;
    SDL_memcpy(next.text, text, (size_t)len);
    next.text[len] = 0;
    SDL_SetAtomicInt(&next.done, 0);
    SDL_PropertiesID p = SDL_CreateProperties();
    SDL_SetPointerProperty(p, SDL_PROP_THREAD_CREATE_ENTRY_FUNCTION_POINTER, (void *)build);
    SDL_SetStringProperty(p, SDL_PROP_THREAD_CREATE_NAME_STRING, "mods");
    SDL_SetNumberProperty(p, SDL_PROP_THREAD_CREATE_STACKSIZE_NUMBER, STACK);        // TinyCC goes as deep as the code is nested
    next.thread = SDL_CreateThreadWithProperties(p);
    SDL_DestroyProperties(p);
    if (!next.thread) { build(NULL); take_next(); }
}

void mod_attach(void) { poll(); if (next.thread) take_next(); }                      // at the start there is nothing to disturb: wait for it
void mod_input(void) { run(AT_INPUT); }
void mod_world_tick(void) { run(AT_WORLD); }
void mod_screen_frame(void) { run(AT_SCREEN); }
void mod_poll(void) { poll(); }
void mod_detach(void) { if (next.thread) take_next(); end_unit(); mods_closed(); }
