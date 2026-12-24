// native/mod/alone.c (WS2): agonc <job> <folder> [<folder> …], the compiler of mods as a program for the tests and for looking into a mistake. It does not ship.
#include "agonc.h"
#include <stdio.h>
#ifdef _WIN32
#include <windows.h>
#else
#include <pthread.h>
#endif

typedef struct { char *args[2]; int32_t code; } Job;
static void say(void *to, const char *text, size_t length) { (void)to; fwrite(text, 1, length, stdout); }
static void work(Job *j) { j->code = agonc()->run(j->args[0], j->args[1], say, NULL); }
#ifdef _WIN32
static DWORD WINAPI start(void *j) { work(j); return 0; }
#else
static void *start(void *j) { work(j); return NULL; }
#endif

int main(int count, char **args) {
    if (count < 3) { puts("agonc <job> <folder> [<folder> …]: the compiler of Agon's mods. The game has it inside."); return 2; }
    Job j;
    for (int i = 2; i < count; i++) {                             // several: one after the other in the same program, as in the game
        j = (Job){ { args[1], args[i] }, AGONC_FAILED };
#ifdef _WIN32
        HANDLE thread = CreateThread(NULL, AGONC_STACK, start, &j, STACK_SIZE_PARAM_IS_A_RESERVATION, NULL);
        if (thread) WaitForSingleObject(thread, INFINITE);
#else
        pthread_attr_t how;
        pthread_t thread;
        pthread_attr_init(&how);
        pthread_attr_setstacksize(&how, AGONC_STACK);
        if (!pthread_create(&thread, &how, start, &j)) pthread_join(thread, NULL);
#endif
        if (count > 3) { printf("%s: code %d\n", args[i], (int)j.code); fflush(stdout); }
    }
    return j.code < 0 ? 100 - j.code : j.code;
}
