// native/platform/log.c (WS1): one place for every line that is logged, and for the reason why the game cannot start.
#include "main.h"
#include <SDL3/SDL.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef __ANDROID__
#include <android/log.h>
#endif

static FILE *file;
static char problem[512];
#ifndef __ANDROID__
static int details = -1;                                 // lines of level 0: only for whoever asks with AGON_DETAILS=1
#endif

static void line(int level, const char *text, int bytes) {
#ifdef __ANDROID__
    static const int levels[4] = { ANDROID_LOG_DEBUG, ANDROID_LOG_INFO, ANDROID_LOG_WARN, ANDROID_LOG_ERROR };
    char copy[4001];                                     // __android_log_print would cut it at 1024
    int n = bytes < 0 ? 0 : bytes > 4000 ? 4000 : bytes;
    memcpy(copy, text, (size_t)n);
    copy[n] = 0;
    __android_log_write(levels[level & 3], "agon", copy);
    if (file && level > 0) { static const char *const marks[4] = { "", "", "warning: ", "ERROR: " }; fprintf(file, "%s%s\n", marks[level & 3], copy); fflush(file); }
#else
    static const char *const levels[4] = { "", "", "warning: ", "ERROR: " };
    if (details < 0) details = getenv("AGON_DETAILS") != NULL;
    if (level == 0 && !details) return;
    fprintf(stderr, "agon: %s%.*s\n", levels[level & 3], bytes, text);
    if (file) { fprintf(file, "%s%.*s\n", levels[level & 3], bytes, text); fflush(file); }
#endif
}

void host_log(int32_t level, Bytes message) {
    line(level < 0 ? 0 : level > 3 ? 3 : level, (const char *)message.data, message.len > 4000 ? 4000 : (int)message.len);
}

void host_logf(int level, const char *format, ...) {
    char text[1024];
    va_list list;
    va_start(list, format);
    vsnprintf(text, sizeof text, format, list);
    va_end(list);
    line(level, text, (int)strlen(text));
}

// For mistakes that may come back with every frame: each different line at most three times.
void host_complain(const char *format, ...) {
    static struct { uint32_t text, count; } said[256];
    static SDL_SpinLock lock;
    char text[1024];
    va_list list;
    va_start(list, format);
    vsnprintf(text, sizeof text - 40, format, list);
    va_end(list);
    uint32_t sum = SDL_murmur3_32(text, strlen(text), 1) | 1;
    SDL_LockSpinlock(&lock);
    uint32_t i = sum % 256;
    for (int k = 0; k < 255 && said[i].text && said[i].text != sum; k++) i = (i + 1) % 256;
    if (said[i].text != sum) said[i].count = 0;          // new, or the table is full and an old one makes room
    said[i].text = sum;
    uint32_t count = ++said[i].count;
    SDL_UnlockSpinlock(&lock);
    if (count > 3) return;
    if (count == 3) strcat(text, " (not said again)");
    line(3, text, (int)strlen(text));
}

void log_open(const char *folder) {
    char path[1024], old[1024];
    SDL_snprintf(path, sizeof path, "%slog.txt", folder);
    SDL_snprintf(old, sizeof old, "%slog-before.txt", folder);          // of the start before this one: if the game crashed, the reason is in there
    if (SDL_GetPathInfo(path, NULL)) SDL_RenamePath(path, old);
#ifdef _WIN32
    wchar_t *wide = (wchar_t *)SDL_iconv_string("UTF-16LE", "UTF-8", path, SDL_strlen(path) + 1);
    file = wide ? _wfopen(wide, L"w") : NULL;
    SDL_free(wide);
#else
    file = fopen(path, "w");
#endif
}

void host_problem(const char *text) {
    host_logf(3, "%s", text);
    if (!problem[0]) SDL_strlcpy(problem, text, sizeof problem);
}

void host_say_problem(bool started) {
    if (!problem[0] && started) return;                  // a normal end
    if (!problem[0]) SDL_strlcpy(problem, "Agon could not start.", sizeof problem);
    if (SDL_getenv("AGON_QUIET")) return;                // tests
    SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, "Agon", problem, window_get());
}
