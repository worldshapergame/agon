// tests/mods/unit/phone.c (WS2): see phone.h. libagonmod is part of the same program here, because Android's linker is not on a PC.
#include <SDL3/SDL.h>
#include <pthread.h>
#include <unistd.h>

static struct { int (*entry)(void *); size_t stack; } props;
struct SDL_Thread { pthread_t thread; };

int SDL_GetAtomicInt(SDL_AtomicInt *a) { return __atomic_load_n(&a->value, __ATOMIC_SEQ_CST); }
int SDL_SetAtomicInt(SDL_AtomicInt *a, int v) { return __atomic_exchange_n(&a->value, v, __ATOMIC_SEQ_CST); }
SDL_PropertiesID SDL_CreateProperties(void) { return 1; }
bool SDL_SetPointerProperty(SDL_PropertiesID p, const char *name, void *value) { props.entry = (int (*)(void *))value; return true; }
bool SDL_SetStringProperty(SDL_PropertiesID p, const char *name, const char *value) { return true; }
bool SDL_SetNumberProperty(SDL_PropertiesID p, const char *name, int64_t value) { props.stack = (size_t)value; return true; }
void SDL_DestroyProperties(SDL_PropertiesID p) {}
static void *entry(void *with) { props.entry(NULL); return NULL; }
SDL_Thread *SDL_CreateThreadWithProperties(SDL_PropertiesID p) {
    static SDL_Thread one;
    pthread_attr_t how;
    pthread_attr_init(&how);
    pthread_attr_setstacksize(&how, props.stack);
    return pthread_create(&one.thread, &how, entry, NULL) ? NULL : &one;
}
void SDL_WaitThread(SDL_Thread *t, int *status) { pthread_join(t->thread, NULL); }
const char *SDL_GetBasePath(void) { return ""; }
SDL_SharedObject *SDL_LoadObject(const char *file) { return (SDL_SharedObject *)file; }
const void *agonmod(void);
SDL_FunctionPointer SDL_LoadFunction(SDL_SharedObject *o, const char *name) { return (SDL_FunctionPointer)agonmod; }
void SDL_Delay(uint32_t ms) { usleep(ms * 1000); }
