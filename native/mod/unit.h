// native/mod/unit.h (WS2): what libagonmod offers to mod.c. The library is opened only when a mod with code is on (docs/MODDING.md §20).
// A unit is the program made of all code mods: agonc writes it as C, this library turns it into machine code in memory and runs it.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct Unit Unit;
typedef struct { const char *name; const void *address; } UnitSymbol;                 // a function of the game that mods may call
typedef struct { int32_t event, mod; bool (*run)(void *value); } UnitHandler;         // the list ends with event -1; written by loader.goose

typedef struct {
    // C text to machine code. NULL: `problem` says why. May run on another thread while an older unit works.
    Unit *(*build)(const char *text, const UnitSymbol *game, char *problem, size_t room);
    // Starts it; only one unit can run at a time. `say` gets what mods print. False: see fault(), and turn() says which mod it was.
    bool (*start)(Unit *unit, void (*say)(const char *text, size_t length));
    // Calls code of a mod so that nothing it does can end the game. False: it was stopped, fault() says why; the unit itself stays usable.
    bool (*call)(void (*what)(void *with), void *with);
    const char *(*fault)(void);
    int32_t (*turn)(void);
    void *(*symbol)(Unit *unit, const char *name);
    void (*stop)(Unit *unit);
    void (*free)(Unit *unit);
} UnitLibrary;

const UnitLibrary *agonmod(void);                                                     // the only name the library shows
