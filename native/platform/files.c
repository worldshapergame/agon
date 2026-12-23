// native/platform/files.c (WS1): files, zip archives, pictures. docs/ARCHITECTURE.md §8.1 "Storage".
//
// Names. "worlds/dune.agon" lies in Agon's own folder: on Android the app's private folder, on a PC "Agon" in the
// documents. "assets/base/..." is what came with the game, read only: inside the APK, or beside the program.
// Whole paths and content:// addresses (a file that was opened with Agon) may only be read.
#include "main.h"
#include "../third/miniz.h"
#include <SDL3/SDL.h>
#include <stdlib.h>

#define STBI_ONLY_PNG
#define STBI_NO_STDIO
#define STBI_MAX_DIMENSIONS 16384
#define STB_IMAGE_STATIC
#define STB_IMAGE_IMPLEMENTATION
#define STBIW_ZLIB_COMPRESS(data, bytes, out_bytes, quality) ((void)(quality), squeeze_png(data, bytes, out_bytes))
#define STBI_WRITE_NO_STDIO
#define STB_IMAGE_WRITE_STATIC
#define STB_IMAGE_WRITE_IMPLEMENTATION
#if defined(__GNUC__)
#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wunused-function"
#pragma GCC diagnostic ignored "-Wsign-compare"
#endif
#include "../third/stb_image.h"
#include "../third/stb_image_write.h"
#if defined(__GNUC__)
#pragma GCC diagnostic pop
#endif

enum { PATH = 1024 };
static char folder[PATH];

static bool opened;
const char *files_folder(void) { files_open(); return folder; }

static bool find_folder(void) {
    const char *asked = SDL_getenv("AGON_FILES");        // tests, and a copy on a USB stick
    if (asked && *asked) {
        SDL_snprintf(folder, sizeof folder, "%s%s", asked, asked[strlen(asked) - 1] == '/' ? "" : "/");
        return SDL_CreateDirectory(folder);
    }
#ifdef __ANDROID__
    const char *inside = SDL_GetAndroidInternalStoragePath();
    if (!inside) return false;
    SDL_snprintf(folder, sizeof folder, "%s/", inside);
    return true;
#else
    const char *documents = SDL_GetUserFolder(SDL_FOLDER_DOCUMENTS);
    if (documents) {
        SDL_snprintf(folder, sizeof folder, "%sAgon/", documents);
        if (SDL_CreateDirectory(folder)) return true;
    }
    char *settings = SDL_GetPrefPath("", "Agon");
    if (!settings) return false;
    SDL_strlcpy(folder, settings, sizeof folder);
    SDL_free(settings);
    return true;
#endif
}

// A name inside a folder: no way out of it, and nothing that Windows reads differently.
static bool harmless(const char *name, size_t len) {
    static const char *const devices[] = { "con", "prn", "aux", "nul", "com", "lpt" };
    if (len == 0 || len >= PATH / 2) return false;
    for (size_t i = 0; i < len;) {
        size_t end = i, stem = 0;
        while (end < len && name[end] != '/') {
            unsigned char c = (unsigned char)name[end];
            if (c < 32 || strchr("\\:*?\"<>|", c)) return false;
            if (!stem && c == '.') stem = end - i;
            end++;
        }
        if (end == i || name[end - 1] == '.' || name[end - 1] == ' ') return false;       // also "." and ".."
        if (!stem) stem = end - i;
        for (int d = 0; d < 6; d++)
            if (stem == (d < 4 ? 3u : 4u) && SDL_strncasecmp(name + i, devices[d], 3) == 0) return false;
        i = end + 1;
    }
    return true;
}

bool files_path(Bytes name, bool to_write, char *out, size_t room) {
    files_open();
    const char *text = (const char *)name.data;
    size_t len = (size_t)name.len;
    if (len == 0) { SDL_strlcpy(out, folder, room); return !to_write; }            // Agon's folder itself
    if (len >= 7 && memcmp(text, "assets/", 7) == 0) {
        if (to_write || (len > 7 && !harmless(text + 7, len - 7))) return false;
#ifdef __ANDROID__
        SDL_snprintf(out, room, "%.*s", (int)(len - 7), text + 7);                 // SDL looks into the APK for these
#else
        const char *base = SDL_GetBasePath();
        SDL_snprintf(out, room, "%s%.*s", base ? base : "", (int)len, text);
#endif
        return true;
    }
    bool whole = text[0] == '/' || (len > 2 && text[1] == ':') || (len > 10 && memcmp(text, "content://", 10) == 0) ||
                 (len > 2 && text[0] == '\\' && text[1] == '\\');
    if (whole) {
        if (to_write || len >= room || memchr(text, 0, len)) return false;
        SDL_snprintf(out, room, "%.*s", (int)len, text);
        return true;
    }
    if (!harmless(text, len)) return false;
    return SDL_snprintf(out, room, "%s%.*s", folder, (int)len, text) < (int)room;
}

static bool path_to_write(Bytes name, char *out, size_t room) {         // of a file: not of a folder
    if (name.len && name.data[name.len - 1] != '/' && files_path(name, true, out, room)) return true;
    host_logf(2, "this name may not be written: %.*s", (int)(name.len > 200 ? 200 : name.len), name.data);
    return false;
}

void *files_load(const char *path, size_t *bytes) { return SDL_LoadFile(path, bytes); }

static bool make_folder_of(const char *path) {
    char dir[PATH];
    SDL_strlcpy(dir, path, sizeof dir);
    char *slash = strrchr(dir, '/');
    if (!slash) return true;
    *slash = 0;
    return SDL_CreateDirectory(dir);
}

bool files_save(const char *path, const void *data, size_t bytes) {
    char fresh[PATH + 8];
    SDL_snprintf(fresh, sizeof fresh, "%s.part", path);
    make_folder_of(path);
    SDL_IOStream *f = SDL_IOFromFile(fresh, "wb");
    bool fine = f && SDL_WriteIO(f, data, bytes) == bytes && SDL_FlushIO(f);
    if (f) fine = SDL_CloseIO(f) && fine;
    fine = fine && SDL_RenamePath(fresh, path);
    if (!fine) { host_logf(3, "cannot write %s: %s", path, SDL_GetError()); SDL_RemovePath(fresh); }
    return fine;
}

// ── The writer: one thread that saves in the background, in order ───────────────────────

typedef struct Job { struct Job *next; void *data; size_t bytes; char path[PATH]; } Job;
static SDL_Mutex *mutex;
static SDL_Condition *changed;
static SDL_Thread *writer;
static Job *first, *running;
static bool ending;

static int SDLCALL write_jobs(void *nothing) {
    (void)nothing;
    SDL_LockMutex(mutex);
    for (;;) {
        while (!first && !ending) SDL_WaitCondition(changed, mutex);
        if (!first) break;
        running = first; first = first->next;
        SDL_UnlockMutex(mutex);
        files_save(running->path, running->data, running->bytes);
        SDL_LockMutex(mutex);
        SDL_free(running->data); SDL_free(running); running = NULL;
        SDL_BroadcastCondition(changed);
    }
    SDL_UnlockMutex(mutex);
    return 0;
}

// Waits until nothing at or below this path is still to be written, so that reading always sees the newest state.
static void settle(const char *path) {
    if (!mutex) return;
    size_t len = strlen(path);
    SDL_LockMutex(mutex);
    for (;;) {
        bool open = running && strncmp(running->path, path, len) == 0;
        for (Job *j = first; j && !open; j = j->next) open = strncmp(j->path, path, len) == 0;
        if (!open) break;
        SDL_WaitCondition(changed, mutex);
    }
    SDL_UnlockMutex(mutex);
}

void files_open(void) {                                  // with the first use, so that it also works without a window
    if (opened) return;
    opened = true;
    if (!find_folder()) { host_problem("Agon finds no folder where it may save."); return; }
    mutex = SDL_CreateMutex();
    changed = SDL_CreateCondition();
    writer = SDL_CreateThread(write_jobs, "files", NULL);
}

void files_close(void) {
    if (!writer) return;
    SDL_LockMutex(mutex);
    ending = true;
    SDL_BroadcastCondition(changed);
    SDL_UnlockMutex(mutex);
    SDL_WaitThread(writer, NULL);
    writer = NULL;
    ending = false;
}

// ── host ────────────────────────────────────────────────────────────────────────────────

bool host_storage_read(Bytes name, Out out) {
    char path[PATH];
    if (!files_path(name, false, path, sizeof path)) return false;
    settle(path);
    size_t bytes = 0;
    void *data = files_load(path, &bytes);
    if (!data) return false;
    out_bytes(out, data, (int64_t)bytes);
    SDL_free(data);
    return true;
}

bool host_storage_write(Bytes name, Bytes data) {
    char path[PATH];
    if (!path_to_write(name, path, sizeof path)) return false;
    settle(path);
    return files_save(path, data.data, (size_t)data.len);
}

void host_storage_write_later(Bytes name, Bytes data) {
    char path[PATH];
    if (!path_to_write(name, path, sizeof path)) return;
    Job *job = SDL_calloc(1, sizeof *job);
    if (!job || !writer || !(job->data = SDL_malloc((size_t)data.len + 1))) {      // then at once instead of later
        SDL_free(job);
        files_save(path, data.data, (size_t)data.len);
        return;
    }
    SDL_strlcpy(job->path, path, sizeof job->path);
    memcpy(job->data, data.data, (size_t)data.len);
    job->bytes = (size_t)data.len;
    SDL_LockMutex(mutex);
    Job **at = &first;
    while (*at) {                                        // an older state that is still waiting needs no writing any more
        Job *old = *at;
        if (strcmp(old->path, job->path) == 0) { *at = old->next; SDL_free(old->data); SDL_free(old); } else at = &old->next;
    }
    *at = job;
    SDL_BroadcastCondition(changed);
    SDL_UnlockMutex(mutex);
}

typedef struct { char **names; int count, room; const char *root; } Names;

static SDL_EnumerationResult SDLCALL collect(void *to, const char *dir, const char *name) {
    (void)dir;
    Names *n = to;
    size_t len = strlen(name);
    if (len > 5 && strcmp(name + len - 5, ".part") == 0) return SDL_ENUM_CONTINUE;
    if (n->count == n->room) {
        int room = n->room ? n->room * 2 : 64;
        char **bigger = SDL_realloc(n->names, (size_t)room * sizeof *bigger);
        if (!bigger) return SDL_ENUM_FAILURE;
        n->names = bigger; n->room = room;
    }
    char path[PATH];
    SDL_snprintf(path, sizeof path, "%s%s%s", n->root, *n->root && n->root[strlen(n->root) - 1] != '/' ? "/" : "", name);
    SDL_PathInfo info;
    bool is_folder = SDL_GetPathInfo(path, &info) && info.type == SDL_PATHTYPE_DIRECTORY;
    char *copy = SDL_malloc(len + 2);
    if (!copy) return SDL_ENUM_FAILURE;
    SDL_snprintf(copy, len + 2, "%s%s", name, is_folder ? "/" : "");
    n->names[n->count++] = copy;
    return SDL_ENUM_CONTINUE;
}
static int SDLCALL by_name(const void *a, const void *b) { return strcmp(*(char *const *)a, *(char *const *)b); }

static Names list_names(const char *path) {              // sorted, so that every device sees the same order
    Names n = { .root = path };
    SDL_EnumerateDirectory(path, collect, &n);
    if (n.count) SDL_qsort(n.names, (size_t)n.count, sizeof *n.names, by_name);
    return n;
}
static void free_names(Names *n) {
    for (int i = 0; i < n->count; i++) SDL_free(n->names[i]);
    SDL_free(n->names);
}

int32_t host_storage_list(Bytes dir, Out out) {
    char path[PATH];
    if (!files_path(dir, false, path, sizeof path)) return 0;
    settle(path);
    Names n = list_names(path);
    for (int i = 0; i < n.count; i++) { out_text(out, n.names[i]); out_text(out, "\n"); }
    int32_t count = n.count;
    free_names(&n);
    return count;
}

int64_t host_storage_time(Bytes name) {
    char path[PATH];
    SDL_PathInfo info;
    if (!files_path(name, false, path, sizeof path)) return 0;
    settle(path);
    if (!SDL_GetPathInfo(path, &info) || info.type == SDL_PATHTYPE_NONE) return 0;
    return info.modify_time ? info.modify_time : 1;
}

bool host_storage_path(Bytes name, Out out) {                   // the folder it lies in is there afterwards
    char path[PATH];
    if (!path_to_write(name, path, sizeof path) || !make_folder_of(path)) return false;
    settle(path);
    out_text(out, path);
    return true;
}

static bool remove_all(const char *path, int depth) {
    SDL_PathInfo info;
    if (depth > 32 || !SDL_GetPathInfo(path, &info)) return false;
    if (info.type == SDL_PATHTYPE_DIRECTORY) {
        Names n = list_names(path);
        for (int i = 0; i < n.count; i++) {
            char inner[PATH];
            size_t len = strlen(n.names[i]);
            if (len && n.names[i][len - 1] == '/') n.names[i][len - 1] = 0;
            SDL_snprintf(inner, sizeof inner, "%s/%s", path, n.names[i]);
            remove_all(inner, depth + 1);
        }
        free_names(&n);
    }
    return SDL_RemovePath(path);
}

bool host_storage_remove(Bytes name) {
    char path[PATH];
    if (!files_path(name, true, path, sizeof path)) return false;
    size_t len = strlen(path);
    if (len && path[len - 1] == '/') path[len - 1] = 0;
    settle(path);
    return remove_all(path, 0);
}

bool host_storage_move(Bytes from, Bytes to) {
    char old[PATH], fresh[PATH];
    SDL_PathInfo info;
    if (!files_path(from, true, old, sizeof old) || !files_path(to, true, fresh, sizeof fresh)) return false;
    settle(old);
    settle(fresh);
    if (SDL_GetPathInfo(fresh, &info)) { host_logf(2, "%s is there already, so nothing was moved", fresh); return false; }
    return make_folder_of(fresh) && SDL_RenamePath(old, fresh);
}

// ── Zip ─────────────────────────────────────────────────────────────────────────────────

static size_t zip_read(void *io, mz_uint64 at, void *to, size_t bytes) {
    return SDL_SeekIO(io, (Sint64)at, SDL_IO_SEEK_SET) < 0 ? 0 : SDL_ReadIO(io, to, bytes);
}
static size_t zip_write(void *io, mz_uint64 at, const void *from, size_t bytes) {
    return SDL_SeekIO(io, (Sint64)at, SDL_IO_SEEK_SET) < 0 ? 0 : SDL_WriteIO(io, from, bytes);
}

static bool add_folder(mz_zip_archive *zip, const char *path, const char *inside, int depth) {
    Names n = list_names(path);
    bool fine = depth < 32;
    for (int i = 0; i < n.count && fine; i++) {
        char from[PATH], to[PATH];
        size_t len = strlen(n.names[i]);
        bool is_folder = len && n.names[i][len - 1] == '/';
        SDL_snprintf(from, sizeof from, "%s/%s", path, n.names[i]);
        SDL_snprintf(to, sizeof to, "%s%s", inside, n.names[i]);
        if (is_folder) { from[strlen(from) - 1] = 0; fine = add_folder(zip, from, to, depth + 1); continue; }
        size_t bytes = 0;
        void *data = files_load(from, &bytes);
        // The same time for every file, so that the same folder always gives the same archive.
        MZ_TIME_T then = 315619200;                      // 1980-01-02
        fine = data && mz_zip_writer_add_mem_ex_v2(zip, to, data, bytes, NULL, 0, 6, 0, 0, &then, NULL, 0, NULL, 0);
        SDL_free(data);
    }
    free_names(&n);
    return fine;
}

bool host_zip_make(Bytes dir, Bytes file) {
    char from[PATH], to[PATH], fresh[PATH + 8];
    if (!files_path(dir, false, from, sizeof from) || !path_to_write(file, to, sizeof to)) return false;
    size_t len = strlen(from);
    if (len && from[len - 1] == '/') from[len - 1] = 0;
    settle(from);
    make_folder_of(to);
    SDL_snprintf(fresh, sizeof fresh, "%s.part", to);
    SDL_IOStream *io = SDL_IOFromFile(fresh, "wb");
    if (!io) return false;
    mz_zip_archive zip = { .m_pWrite = zip_write, .m_pIO_opaque = io };
    bool fine = mz_zip_writer_init(&zip, 0) && add_folder(&zip, from, "", 0) && mz_zip_writer_finalize_archive(&zip);
    mz_zip_writer_end(&zip);
    fine = SDL_CloseIO(io) && fine && SDL_RenamePath(fresh, to);
    if (!fine) SDL_RemovePath(fresh);
    return fine;
}

typedef struct { SDL_IOStream *io; int64_t left; } Unpack;
static size_t unpack_some(void *to, mz_uint64 at, const void *from, size_t bytes) {
    (void)at;
    Unpack *u = to;
    u->left -= (int64_t)bytes;                           // counted here, not taken from the archive: it may lie
    return u->left < 0 ? 0 : SDL_WriteIO(u->io, from, bytes);
}

bool host_zip_open(Bytes file, Bytes dir, int64_t most_bytes, int32_t most_files) {
    char from[PATH], to[PATH];
    if (!files_path(file, false, from, sizeof from) || !files_path(dir, true, to, sizeof to)) return false;
    size_t len = strlen(to);
    if (len && to[len - 1] == '/') to[len - 1] = 0;
    settle(from);
    SDL_PathInfo info;
    bool was_there = SDL_GetPathInfo(to, &info);
    SDL_IOStream *io = SDL_IOFromFile(from, "rb");
    if (!io) return false;
    mz_zip_archive zip = { .m_pRead = zip_read, .m_pIO_opaque = io };
    Sint64 size = SDL_GetIOSize(io);
    bool fine = size > 0 && mz_zip_reader_init(&zip, (mz_uint64)size, 0);
    mz_uint count = fine ? mz_zip_reader_get_num_files(&zip) : 0;
    fine = fine && count <= (mz_uint)most_files && SDL_CreateDirectory(to);
    int64_t left = most_bytes;
    for (mz_uint i = 0; i < count && fine; i++) {
        mz_zip_archive_file_stat entry;
        fine = mz_zip_reader_file_stat(&zip, i, &entry) && entry.m_is_supported && !entry.m_is_encrypted;
        if (!fine) break;
        size_t n = strlen(entry.m_filename);
        bool is_folder = entry.m_is_directory;
        if (is_folder && n && entry.m_filename[n - 1] == '/') n--;
        if ((entry.m_external_attr >> 16 & 0170000) == 0120000) { fine = false; break; }      // a link could point anywhere
        fine = harmless(entry.m_filename, n);
        if (!fine) break;
        char path[PATH];
        SDL_snprintf(path, sizeof path, "%s/%.*s", to, (int)n, entry.m_filename);
        if (is_folder) { fine = SDL_CreateDirectory(path); continue; }
        make_folder_of(path);
        Unpack u = { SDL_IOFromFile(path, "wb"), left };
        fine = u.io && mz_zip_reader_extract_to_callback(&zip, i, unpack_some, &u, 0);
        if (u.io) fine = SDL_CloseIO(u.io) && fine;
        left = u.left;
    }
    mz_zip_reader_end(&zip);
    SDL_CloseIO(io);
    if (!fine) {
        host_logf(2, "cannot unpack %s: damaged, too large, or with names that lead outside", from);
        if (!was_there) remove_all(to, 0);
    }
    return fine;
}

// ── Pictures ────────────────────────────────────────────────────────────────────────────

bool host_png_read(Bytes name, Out out, Int2 *size) {
    char path[PATH];
    if (!files_path(name, false, path, sizeof path)) return false;
    settle(path);
    size_t bytes = 0;
    void *data = files_load(path, &bytes);
    if (!data) return false;
    int parts = 0;
    stbi_uc *pixels = bytes < 1u << 30 ? stbi_load_from_memory(data, (int)bytes, &size->x, &size->y, &parts, 4) : NULL;
    SDL_free(data);
    if (!pixels) return false;
    out_bytes(out, pixels, (int64_t)size->x * size->y * 4);
    stbi_image_free(pixels);
    return true;
}

bool host_png_write(Bytes name, Bytes rgba, int32_t width, int32_t height) {
    char path[PATH];
    if (width <= 0 || height <= 0 || rgba.len < (int64_t)width * height * 4 || !path_to_write(name, path, sizeof path)) return false;
    settle(path);
    int bytes = 0;
    unsigned char *data = stbi_write_png_to_mem(rgba.data, width * 4, width, height, 4, &bytes);
    bool fine = data && files_save(path, data, (size_t)bytes);
    STBIW_FREE(data);
    return fine;
}
