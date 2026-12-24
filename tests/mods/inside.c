// tests/mods/inside.c (WS2): the compiler of mods inside a program that goes on: many jobs one after the other, mistakes in the compiler at any
// moment, and jobs that are stopped at any moment. Started by inside_test.py: inside <libagonc.so> <folder of a code job> <folder of a shader job>.
#include "mod/agonc.h"
#include <dlfcn.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static const CompilerLibrary *library;
static struct { const char *what, *folder; int32_t code; size_t said; volatile bool done; } job;
static pthread_t thread;

static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e3 + t.tv_nsec / 1e6; }
static void rest(double ms) { struct timespec t = { (time_t)(ms / 1000), (long)((ms - 1000 * (long)(ms / 1000)) * 1e6) }; nanosleep(&t, NULL); }
static double memory(void) {
    long all = 0, here = 0;
    FILE *f = fopen("/proc/self/statm", "r");
    if (fscanf(f, "%ld %ld", &all, &here) != 2) here = 0;
    fclose(f);
    return here * 4096 / 1e6;
}
static void say(void *to, const char *text, size_t length) { (void)to; (void)text; job.said += length; }
static void *work(void *nothing) { (void)nothing; job.code = library->run(job.what, job.folder, say, NULL); job.done = true; return NULL; }
static void begin(const char *what, const char *folder) {
    job.what = what; job.folder = folder; job.said = 0; job.done = false;
    pthread_attr_t how;
    pthread_attr_init(&how);
    pthread_attr_setstacksize(&how, AGONC_STACK);
    if (pthread_create(&thread, &how, work, NULL)) abort();
}
static int32_t end(void) {                                        // never longer than 5 seconds: a lock that stays closed would show here
    double begun = now();
    while (!job.done) { if (now() - begun > 5000) { printf("the job does not end\n"); _exit(1); } rest(0.2); }
    if (job.code == AGONC_BROKEN) pthread_detach(thread); else pthread_join(thread, NULL);
    return job.code;
}
static uint64_t result(const char *folder, const char *name) {    // a sum over the file it made
    char path[1200];
    snprintf(path, sizeof path, "%s/%s", folder, name);
    FILE *f = fopen(path, "rb");
    if (!f) return 0;
    uint64_t sum = 14695981039346656037u;
    for (int c; (c = fgetc(f)) != EOF;) sum = (sum ^ (uint64_t)c) * 1099511628211u;
    fclose(f);
    return sum;
}
#define MUST(yes) do { if (!(yes)) { printf("NOT %s (line %d): code %d\n", #yes, __LINE__, job.code); fflush(stdout); _exit(1); } } while (0)

int main(int count, char **args) {
    if (count != 4) return 2;
    setvbuf(stdout, NULL, _IONBF, 0);
    void *file = dlopen(args[1], RTLD_NOW | RTLD_LOCAL);
    if (!file) { printf("%s\n", dlerror()); return 1; }
    library = ((const CompilerLibrary *(*)(void))dlsym(file, "agonc"))();
    const char *kinds[2] = { "code", "shader" }, *folders[2] = { args[2], args[3] }, *files[2] = { "unit.c", "shaders.bin" };
    uint64_t right[2];
    double takes[2];
    for (int k = 0; k < 2; k++) {
        begin(kinds[k], folders[k]); MUST(end() == 0);
        right[k] = result(folders[k], files[k]); MUST(right[k]);
        double begun = now(), first = memory();
        enum { TIMES = 30 };
        for (int i = 0; i < TIMES; i++) { begin(kinds[k], folders[k]); MUST(end() == 0 && result(folders[k], files[k]) == right[k]); }
        takes[k] = (now() - begun) / TIMES;
        printf("ok      %s: %d jobs in one program, all alike, %.0f ms each, %.2f MB more after each\n", kinds[k], TIMES, takes[k], (memory() - first) / TIMES);
    }
    for (int k = 0; k < 2; k++) {                                 // stopped at any moment; the next job is as good as new
        double longest = 0, before = memory();
        enum { STOPS = 60 };
        for (int i = 0; i < STOPS; i++) {
            begin(kinds[k], folders[k]);
            rest(takes[k] * i / STOPS);
            double begun = now();
            library->stop();
            int32_t code = end();
            MUST(code == AGONC_STOPPED || code == 0);
            if (now() - begun > longest) longest = now() - begun;
            if (i % 4 == 0) { begin(kinds[k], folders[k]); MUST(end() == 0 && result(folders[k], files[k]) == right[k]); }
        }
        printf("ok      %s: stopped at %d moments, after %.1f ms at most, %.2f MB more after each\n", kinds[k], STOPS, longest, (memory() - before) / STOPS);
    }
    int failed = 0, broken = 0;
    enum { FAULTS = 60 };
    for (int i = 0; i < FAULTS; i++) {                            // a fault inside the compiler, at any moment. Each in a copy of this program
        int k = i % 2;
        pid_t child = fork();
        if (!child) {
            begin(kinds[k], folders[k]);
            rest(takes[k] * i / FAULTS);
            if (!job.done) pthread_kill(thread, i % 3 ? SIGSEGV : SIGBUS);
            int32_t code = end();
            MUST(code == 0 || code == AGONC_FAILED || code == AGONC_BROKEN);
            begin(kinds[k], folders[k]);
            int32_t next = end();
            MUST(code == AGONC_BROKEN ? next == AGONC_BROKEN : next == 0 && result(folders[k], files[k]) == right[k]);
            _exit(code == AGONC_BROKEN ? 3 : code == AGONC_FAILED ? 4 : 0);
        }
        int how = 0;
        waitpid(child, &how, 0);
        if (!WIFEXITED(how) || WEXITSTATUS(how) == 1) { printf("NOT the program lived on after a fault in %s, moment %d of %d: %x\n", kinds[k], i, FAULTS, how); return 1; }
        failed += WEXITSTATUS(how) == 4; broken += WEXITSTATUS(how) == 3;
    }
    MUST(failed > FAULTS / 3);
    printf("ok      %d faults inside the compiler: the program always went on; %d times the next job was right, %d times the compiler said that it needs a new start\n", FAULTS, failed, broken);
    begin("nonsense", folders[0]); MUST(end() == 2 && job.said > 10);
    return 0;
}
