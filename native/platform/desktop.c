// native/platform/desktop.c (WS1): what a PC needs around the window: one Agon for each folder, and the file types.
//
// Two programs on one folder would write the same worlds. So the second start hands over what it was opened with (a file, a
// link, or nothing) and ends, and the first one comes to the front. They talk through small files in "Agon/open/": this
// needs no port and no name in the system, two people on one PC do not meet, and a crash leaves nothing locked.
#include "main.h"

#ifdef __ANDROID__                                       // Android itself starts a game only once, and reads the manifest
bool desktop_first(int count, char **opened) { (void)count; (void)opened; return true; }
void desktop_look(void) {}
void desktop_register(void) {}
void desktop_show(const char *path) { (void)path; }
#else

#include <SDL3/SDL.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <shlobj.h>
#else
#include <errno.h>
#include <fcntl.h>
#include <sys/file.h>
#include <unistd.h>
#endif

enum { ROOM = 1200 };

static void inside(char *out, const char *name) { SDL_snprintf(out, ROOM, "%s%s", files_folder(), name); }

// Held until the program ends, however it ends. True as well when that cannot be found out: better twice than never.
static bool lock_folder(void) {
    char path[ROOM];
    inside(path, ".running");
#ifdef _WIN32
    wchar_t *wide = (wchar_t *)SDL_iconv_string("UTF-16LE", "UTF-8", path, SDL_strlen(path) + 1);
    if (!wide) return true;
    HANDLE file = CreateFileW(wide, GENERIC_READ | GENERIC_WRITE, 0, NULL, OPEN_ALWAYS, FILE_ATTRIBUTE_HIDDEN | FILE_FLAG_DELETE_ON_CLOSE, NULL);
    bool taken = file == INVALID_HANDLE_VALUE && GetLastError() == ERROR_SHARING_VIOLATION;
    SDL_free(wide);
    return !taken;
#else
    int file = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0644);
    return file < 0 || flock(file, LOCK_EX | LOCK_NB) == 0 || errno != EWOULDBLOCK;
#endif
}

static bool is_whole(const char *path) {                 // a link, or a path from the top of the disk
    return SDL_strstr(path, "://") || path[0] == '/' || path[0] == '\\' || (path[0] && path[1] == ':');
}

// False: Agon runs already on this folder, and has taken over what this start was asked to open.
bool desktop_first(int count, char **opened) {
    if (lock_folder()) return true;
    char text[8192] = "", path[ROOM];
    char *here = SDL_GetCurrentDirectory();
    for (int i = 0; i < count; i++) {
        if (opened[i][0] == '-') continue;
        if (!is_whole(opened[i]) && here) SDL_strlcat(text, here, sizeof text);
        SDL_strlcat(text, opened[i], sizeof text);
        SDL_strlcat(text, "\n", sizeof text);
    }
    SDL_free(here);
#ifdef _WIN32
    AllowSetForegroundWindow(ASFW_ANY);                  // the click that started this program may bring the other one to the front
    unsigned long own = GetCurrentProcessId();
#else
    unsigned long own = (unsigned long)getpid();
#endif
    char name[64];
    SDL_snprintf(name, sizeof name, "open/%lu.txt", own);
    inside(path, name);
    if (files_save(path, text, SDL_strlen(text)))
        for (int i = 0; i < 200; i++) {                  // ten seconds: it may be loading a world
            if (!SDL_GetPathInfo(path, NULL)) return false;
            SDL_Delay(50);
        }
    SDL_RemovePath(path);
    host_problem("Agon is running already, but it does not answer. Please close it, or restart the computer.");
    host_say_problem(false);
    return false;
}

static SDL_EnumerationResult SDLCALL take(void *nothing, const char *folder, const char *name) {
    (void)nothing;
    char path[ROOM];
    size_t length = SDL_strlen(name);
    if (length < 5 || SDL_strcmp(name + length - 4, ".txt") != 0) return SDL_ENUM_CONTINUE;      // still being written
    SDL_snprintf(path, sizeof path, "%s%s", folder, name);
    char *text = files_load(path, NULL), *rest = text;
    SDL_RemovePath(path);
    for (char *line; text && (line = SDL_strtok_r(rest, "\n", &rest)) != NULL;) window_message(MESSAGE_FILE, 0, line);
    SDL_free(text);
    SDL_Window *window = window_get();
    if (window && SDL_GetWindowFlags(window) & SDL_WINDOW_MINIMIZED) SDL_RestoreWindow(window);
    if (window) SDL_RaiseWindow(window);
    return SDL_ENUM_CONTINUE;
}
void desktop_look(void) {                                // twice a second: did another start leave something?
    static uint64_t looked;
    if (looked && SDL_GetTicks() - looked < 500) return;
    looked = SDL_GetTicks();
    char path[ROOM];
    inside(path, "open/");
    if (SDL_GetPathInfo(path, NULL)) SDL_EnumerateDirectory(path, take, NULL);
}

// ── File types: a tap on an .agon file or an agon:// link starts this program ───────────
// Written for this user only, each time Agon starts from another place. Not for a copy with its own folder (AGON_FILES).

#ifdef _WIN32
static bool put(const wchar_t *key, const wchar_t *name, const wchar_t *text) {              // true: it was different
    wchar_t old[1200];
    DWORD bytes = sizeof old;
    if (RegGetValueW(HKEY_CURRENT_USER, key, name, RRF_RT_REG_SZ, NULL, old, &bytes) == ERROR_SUCCESS && wcscmp(old, text) == 0) return false;
    return RegSetKeyValueW(HKEY_CURRENT_USER, key, name, REG_SZ, text, (DWORD)((wcslen(text) + 1) * sizeof *text)) == ERROR_SUCCESS;
}
static int SDLCALL enter(void *nothing) {
    (void)nothing;
    static const struct { const wchar_t *end, *kind, *words; } types[] = {
        { L".agon", L"Agon.World", L"Agon world" }, { L".agonmod", L"Agon.Mod", L"Agon mod" }, { L".agonpack", L"Agon.Pack", L"Agon pack of mods" }, { NULL, L"agon", L"URL:Agon" },
    };
    wchar_t program[1024], command[1100], icon[1100], key[200];
    DWORD length = GetModuleFileNameW(NULL, program, 1024);
    if (!length || length >= 1024) return 0;
    swprintf(command, 1100, L"\"%ls\" \"%%1\"", program);
    swprintf(icon, 1100, L"\"%ls\",0", program);
    bool changed = false;
    for (int i = 0; i < 4; i++) {
        if (types[i].end) { swprintf(key, 200, L"Software\\Classes\\%ls", types[i].end); changed |= put(key, NULL, types[i].kind); }
        swprintf(key, 200, L"Software\\Classes\\%ls", types[i].kind);
        changed |= put(key, NULL, types[i].words);
        if (!types[i].end) changed |= put(key, L"URL Protocol", L"");
        swprintf(key, 200, L"Software\\Classes\\%ls\\DefaultIcon", types[i].kind);
        changed |= put(key, NULL, icon);
        swprintf(key, 200, L"Software\\Classes\\%ls\\shell\\open\\command", types[i].kind);
        changed |= put(key, NULL, command);
    }
    if (changed) { SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, NULL, NULL); host_logf(1, "Windows opens .agon, .agonmod, .agonpack and agon:// with this program from now on"); }
    return 0;
}
#else
static bool put(const char *path, const char *text) {    // true: it was different
    char *old = files_load(path, NULL);
    bool same = old && SDL_strcmp(old, text) == 0;
    SDL_free(old);
    return !same && files_save(path, text, SDL_strlen(text));
}
static void tell(const char *program, const char *folder) {      // makes the lists of the desktop again; it may not be there
    const char *args[] = { program, folder, NULL };
    SDL_PropertiesID how = SDL_CreateProperties();
    SDL_SetPointerProperty(how, SDL_PROP_PROCESS_CREATE_ARGS_POINTER, (void *)args);
    SDL_SetNumberProperty(how, SDL_PROP_PROCESS_CREATE_STDOUT_NUMBER, SDL_PROCESS_STDIO_NULL);
    SDL_SetNumberProperty(how, SDL_PROP_PROCESS_CREATE_STDERR_NUMBER, SDL_PROCESS_STDIO_NULL);
    SDL_Process *process = SDL_CreateProcessWithProperties(how);
    SDL_DestroyProperties(how);
    if (process) SDL_WaitProcess(process, true, NULL);
    SDL_DestroyProcess(process);
}
static int SDLCALL enter(void *nothing) {
    (void)nothing;
    const char *home = SDL_getenv("HOME"), *data = SDL_getenv("XDG_DATA_HOME"), *base = SDL_GetBasePath();
    char folder[ROOM], path[ROOM + 100], text[4096], program[ROOM];
    if ((!data || data[0] != '/') && (!home || home[0] != '/')) return 0;
    if (data && data[0] == '/') SDL_strlcpy(folder, data, sizeof folder); else SDL_snprintf(folder, sizeof folder, "%s/.local/share", home);
    size_t n = 0;
    for (const char *c = base ? base : ""; *c && n < sizeof program - 4; c++) {      // inside quotes the desktop reads some letters in its own way
        if (SDL_strchr("\"`$\\", *c)) { program[n++] = '\\'; if (*c == '\\') program[n++] = '\\'; }
        if (*c == '%') program[n++] = '%';
        program[n++] = *c;
    }
    program[n] = 0;
    SDL_snprintf(text, sizeof text,
                 "[Desktop Entry]\nType=Application\nName=Agon\nComment=Build anything, at any size\nExec=\"%sagon\" %%u\nIcon=%sicon.png\nTerminal=false\n"
                 "Categories=Game;Simulation;\nStartupWMClass=com.brainiac.agon\n"
                 "MimeType=application/x-agon-world;application/x-agon-mod;application/x-agon-pack;x-scheme-handler/agon;\n", program, base ? base : "");
    SDL_snprintf(path, sizeof path, "%s/applications/com.brainiac.agon.desktop", folder);
    bool changed = put(path, text);
    SDL_snprintf(path, sizeof path, "%s/mime/packages/com.brainiac.agon.xml", folder);
    changed |= put(path,
                   "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<mime-info xmlns=\"http://www.freedesktop.org/standards/shared-mime-info\">\n"
                   "  <mime-type type=\"application/x-agon-world\"><comment>Agon world</comment><glob pattern=\"*.agon\"/></mime-type>\n"
                   "  <mime-type type=\"application/x-agon-mod\"><comment>Agon mod</comment><glob pattern=\"*.agonmod\"/></mime-type>\n"
                   "  <mime-type type=\"application/x-agon-pack\"><comment>Agon pack of mods</comment><glob pattern=\"*.agonpack\"/></mime-type>\n</mime-info>\n");
    if (!changed) return 0;
    SDL_snprintf(path, sizeof path, "%s/mime", folder);
    tell("update-mime-database", path);
    SDL_snprintf(path, sizeof path, "%s/applications", folder);
    tell("update-desktop-database", path);
    host_logf(1, "the desktop opens .agon, .agonmod, .agonpack and agon:// with this program from now on");
    return 0;
}
#endif

// ── Show the file ───────────────────────────────────────────────────────────────────────

#ifdef _WIN32
static int SDLCALL show(void *path) {                    // its folder opens with the file selected
    wchar_t *wide = (wchar_t *)SDL_iconv_string("UTF-16LE", "UTF-8", path, SDL_strlen(path) + 1);
    for (wchar_t *c = wide; c && *c; c++) if (*c == L'/') *c = L'\\';
    if (wide && SUCCEEDED(CoInitializeEx(NULL, COINIT_APARTMENTTHREADED))) {
        PIDLIST_ABSOLUTE item = ILCreateFromPathW(wide);
        if (!item || FAILED(SHOpenFolderAndSelectItems(item, 0, NULL, 0))) host_logf(2, "Windows does not show %s", (const char *)path);
        if (item) ILFree(item);
        CoUninitialize();
    }
    SDL_free(wide);
    SDL_free(path);
    return 0;
}
void desktop_show(const char *path) { SDL_DetachThread(SDL_CreateThread(show, "show the file", SDL_strdup(path))); }
#else
void desktop_show(const char *path) {                    // the desktops of Linux agree only on opening a folder
    char address[ROOM];
    const char *slash = SDL_strrchr(path, '/');
    SDL_snprintf(address, sizeof address, "file://%.*s", (int)(slash ? slash - path : 0), path);
    if (!SDL_OpenURL(address)) host_logf(2, "the desktop does not show %s: %s", path, SDL_GetError());
}
#endif

void desktop_register(void) {                            // in a thread: the system may take its time
    const char *own = SDL_getenv("AGON_FILES");
    if (!own || !*own) SDL_DetachThread(SDL_CreateThread(enter, "file types", NULL));
}
#endif
