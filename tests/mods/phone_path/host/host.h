/* Compile a mod, start it, call it with limits, stop it. A test version, not the game's interface. */
#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct { char state[128]; } ModState;
enum { MOD_OK = 0, MOD_FAILED_CHECK = 1, MOD_TOO_SLOW = 124, MOD_TOO_BIG = 125 };   /* too big: memory or call depth */
void mod_function(const char *name, const void *address);
void *mod_compile(const char *stdlib, const char *tcclib, const char *mod, const char *work, long long reserve, double *ms);
void *mod_symbol(void *code, const char *name);
void mod_free_code(void *code);
int mod_start(ModState *m, void *code);
int mod_call(ModState *m, void (*fn)(void *), void *arg, int ms);   /* ms 0: no time limit */
void mod_stop(ModState *m, void *code);
#ifdef __cplusplus
}
#endif
