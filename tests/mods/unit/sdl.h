// tests/mods/unit/sdl.h (WS2): the few parts of SDL3 that native/mod/mod.c uses, for tests as phone code and as Windows code on this PC,
// where no SDL for those systems is at hand. sdl.c has the code.
#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define SDLCALL
#define SDL_strlen strlen
#define SDL_memcpy memcpy
#define SDL_memset memset
#define SDL_malloc malloc
#define SDL_free free
#define SDL_snprintf snprintf
#define SDL_PROP_THREAD_CREATE_ENTRY_FUNCTION_POINTER "entry"
#define SDL_PROP_THREAD_CREATE_NAME_STRING "name"
#define SDL_PROP_THREAD_CREATE_STACKSIZE_NUMBER "stack"
typedef struct SDL_Thread SDL_Thread;
typedef struct SDL_SharedObject SDL_SharedObject;
typedef struct { volatile int value; } SDL_AtomicInt;
typedef uint32_t SDL_PropertiesID;
typedef void (*SDL_FunctionPointer)(void);
int SDL_GetAtomicInt(SDL_AtomicInt *a);
int SDL_SetAtomicInt(SDL_AtomicInt *a, int v);
SDL_PropertiesID SDL_CreateProperties(void);
bool SDL_SetPointerProperty(SDL_PropertiesID p, const char *name, void *value);
bool SDL_SetStringProperty(SDL_PropertiesID p, const char *name, const char *value);
bool SDL_SetNumberProperty(SDL_PropertiesID p, const char *name, int64_t value);
void SDL_DestroyProperties(SDL_PropertiesID p);
SDL_Thread *SDL_CreateThreadWithProperties(SDL_PropertiesID p);
void SDL_WaitThread(SDL_Thread *t, int *status);
const char *SDL_GetBasePath(void);
SDL_SharedObject *SDL_LoadObject(const char *file);
SDL_FunctionPointer SDL_LoadFunction(SDL_SharedObject *o, const char *name);
void SDL_Delay(uint32_t ms);
