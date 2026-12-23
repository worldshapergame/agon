// tests/session/crash_test.c (WS8): for crash_test.goose: a second process that can be killed, some memory that both see, a limit for files.
#include <stdint.h>
#ifdef __linux__
#include <signal.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <unistd.h>

static volatile uint64_t *both;

static volatile uint64_t *memory(void) {
    if (!both) both = mmap(0, 1 << 20, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    __sync_synchronize();
    return both;
}
int32_t crash_fork(void) { memory(); return (int32_t)fork(); }
void crash_note(int64_t i, uint64_t v) { memory()[i] = v; }
uint64_t crash_noted(int64_t i) { return memory()[i]; }
int32_t crash_kill(int32_t child, int64_t microseconds) {      // 1: it had ended by itself
    int how = 0;
    usleep((useconds_t)microseconds);
    kill(child, SIGKILL);
    waitpid(child, &how, 0);
    return WIFEXITED(how) || (WIFSIGNALED(how) && WTERMSIG(how) != SIGKILL);
}
void crash_limit(int64_t bytes) {                              // no file may become larger; -1: no limit
    struct rlimit r;
    signal(SIGXFSZ, SIG_IGN);
    getrlimit(RLIMIT_FSIZE, &r);
    r.rlim_cur = bytes < 0 ? r.rlim_max : (rlim_t)bytes;
    setrlimit(RLIMIT_FSIZE, &r);
}
#else
int32_t crash_fork(void) { return -1; }
void crash_note(int64_t i, uint64_t v) { (void)i; (void)v; }
uint64_t crash_noted(int64_t i) { (void)i; return 0; }
int32_t crash_kill(int32_t child, int64_t microseconds) { (void)child; (void)microseconds; return 0; }
void crash_limit(int64_t bytes) { (void)bytes; }
#endif
