// native/platform/android.c (WS1): the few things only Java can do, and the kind of network and device on every system.
// Java side: platform/android/java/AgonActivity.java.
#include "main.h"
#include <SDL3/SDL.h>

#ifdef __ANDROID__
#include <dlfcn.h>
#include <jni.h>
#include <sys/system_properties.h>

// Calls a static function of AgonActivity. `kind`: its Java signature.
static jclass activity(JNIEnv *env) {
    jobject a = SDL_GetAndroidActivity();
    jclass c = (*env)->GetObjectClass(env, a);
    (*env)->DeleteLocalRef(env, a);
    return c;
}
static void calm(JNIEnv *env, const char *what) {
    if (!(*env)->ExceptionCheck(env)) return;
    (*env)->ExceptionDescribe(env);
    (*env)->ExceptionClear(env);
    host_logf(3, "Java: %s failed", what);
}

void android_haptic(float strength) {
    JNIEnv *env = SDL_GetAndroidJNIEnv();
    jclass c = activity(env);
    jmethodID m = (*env)->GetStaticMethodID(env, c, "haptic", "(F)V");
    if (m) (*env)->CallStaticVoidMethod(env, c, m, (jfloat)strength);
    calm(env, "haptic");
    (*env)->DeleteLocalRef(env, c);
}

void android_share(const char *name, const char *mime) {
    JNIEnv *env = SDL_GetAndroidJNIEnv();
    jclass c = activity(env);
    jmethodID m = (*env)->GetStaticMethodID(env, c, "share", "(Ljava/lang/String;Ljava/lang/String;)V");
    jstring p = (*env)->NewStringUTF(env, name), t = (*env)->NewStringUTF(env, mime);
    if (m) (*env)->CallStaticVoidMethod(env, c, m, p, t);
    calm(env, "share");
    (*env)->DeleteLocalRef(env, p); (*env)->DeleteLocalRef(env, t); (*env)->DeleteLocalRef(env, c);
}

bool android_download(const char *path, const char *as, const char *mime) {
    JNIEnv *env = SDL_GetAndroidJNIEnv();
    jclass c = activity(env);
    jmethodID m = (*env)->GetStaticMethodID(env, c, "download", "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)Z");
    jstring p = (*env)->NewStringUTF(env, path), a = (*env)->NewStringUTF(env, as), t = (*env)->NewStringUTF(env, mime);
    bool worked = m && (*env)->CallStaticBooleanMethod(env, c, m, p, a, t);
    if ((*env)->ExceptionCheck(env)) worked = false;
    calm(env, "download");
    (*env)->DeleteLocalRef(env, p); (*env)->DeleteLocalRef(env, a); (*env)->DeleteLocalRef(env, t); (*env)->DeleteLocalRef(env, c);
    return worked;
}

void android_leave(void) {
    JNIEnv *env = SDL_GetAndroidJNIEnv();
    jclass c = activity(env);
    jmethodID m = (*env)->GetStaticMethodID(env, c, "leave", "()V");
    if (m) (*env)->CallStaticVoidMethod(env, c, m);
    calm(env, "leave");
    (*env)->DeleteLocalRef(env, c);
}

void android_finish(void) {
    JNIEnv *env = SDL_GetAndroidJNIEnv();
    jclass c = activity(env);
    jmethodID m = (*env)->GetStaticMethodID(env, c, "finishGame", "()V");
    if (m) (*env)->CallStaticVoidMethod(env, c, m);
    calm(env, "finishGame");
    (*env)->DeleteLocalRef(env, c);
}

void android_program(const char *name, char *out, size_t room) {
    JNIEnv *env = SDL_GetAndroidJNIEnv();
    jclass c = activity(env);
    jmethodID m = (*env)->GetStaticMethodID(env, c, "libraryFolder", "()Ljava/lang/String;");
    jstring s = m ? (*env)->CallStaticObjectMethod(env, c, m) : NULL;
    calm(env, "libraryFolder");
    const char *folder = s ? (*env)->GetStringUTFChars(env, s, NULL) : NULL;
    SDL_snprintf(out, room, "%s/lib%s.so", folder ? folder : "", name);
    if (folder) (*env)->ReleaseStringUTFChars(env, s, folder);
    if (s) (*env)->DeleteLocalRef(env, s);
    (*env)->DeleteLocalRef(env, c);
}

// How many pictures per second the window wants: the system may slow the display down then, which saves the battery. Since Android 11;
// before that there is nobody to tell.
void android_rate(void *window, float hz) {
    static int32_t (*tell)(void *, float, int8_t);
    static bool looked;
    if (!looked) {
        looked = true;
        void *lib = dlopen("libnativewindow.so", RTLD_NOW);
        if (lib) tell = (int32_t (*)(void *, float, int8_t))dlsym(lib, "ANativeWindow_setFrameRate");
    }
    if (!window) return;
    int32_t answer = tell ? tell(window, hz, 0) : -1;                           // 0: a multiple of it is fine too
    host_logf(1, "told the display: %.0f pictures per second%s", hz, answer == 0 ? "" : tell ? " (refused)" : " (this Android cannot be told)");
}

static SDL_AtomicInt network;
int android_network(void) { return SDL_GetAtomicInt(&network); }

JNIEXPORT void JNICALL Java_com_brainiac_agon_AgonActivity_nativeNetwork(JNIEnv *env, jclass c, jint kind) {
    (void)env; (void)c;
    SDL_SetAtomicInt(&network, kind);
    window_message(MESSAGE_NETWORK, kind, NULL);
}
JNIEXPORT void JNICALL Java_com_brainiac_agon_AgonActivity_nativeBack(JNIEnv *env, jclass c) {
    (void)env; (void)c;
    window_message(MESSAGE_BACK, 0, NULL);
}
JNIEXPORT void JNICALL Java_com_brainiac_agon_AgonActivity_nativeOpened(JNIEnv *env, jclass c, jstring address) {
    (void)c;
    const char *text = (*env)->GetStringUTFChars(env, address, NULL);
    if (text) { window_message(MESSAGE_FILE, 0, text); (*env)->ReleaseStringUTFChars(env, address, text); }
}

void host_device_name(Out out) {
    char maker[PROP_VALUE_MAX] = "", model[PROP_VALUE_MAX] = "";
    __system_property_get("ro.product.manufacturer", maker);
    __system_property_get("ro.product.model", model);
    if (maker[0] >= 'a' && maker[0] <= 'z') maker[0] = (char)(maker[0] - 32);
    if (SDL_strncasecmp(model, maker, strlen(maker)) != 0) { out_text(out, maker); out_text(out, " "); }
    out_text(out, model);
}

#else

void android_haptic(float strength) { (void)strength; }
void android_share(const char *name, const char *mime) { (void)name; (void)mime; }
bool android_download(const char *path, const char *as, const char *mime) { (void)path; (void)as; (void)mime; return false; }
void android_finish(void) {}
void android_rate(void *window, float hz) { (void)window; (void)hz; }
void android_program(const char *name, char *out, size_t room) { (void)name; if (room) out[0] = 0; }

void host_device_name(Out out) { out_text(out, SDL_GetPlatform()); out_text(out, " PC"); }

enum { OFFLINE, WIFI, MOBILE, CABLE };
#ifdef _WIN32
#include <winsock2.h>
#include <iphlpapi.h>
int android_network(void) {                              // of the adapters that are up and have a way out
    ULONG bytes = 32768;
    IP_ADAPTER_ADDRESSES *all = SDL_malloc(bytes);
    if (all && GetAdaptersAddresses(AF_UNSPEC, GAA_FLAG_INCLUDE_GATEWAYS, NULL, all, &bytes) == ERROR_BUFFER_OVERFLOW) {
        SDL_free(all);
        all = SDL_malloc(bytes);
        if (all && GetAdaptersAddresses(AF_UNSPEC, GAA_FLAG_INCLUDE_GATEWAYS, NULL, all, &bytes) != NO_ERROR) { SDL_free(all); all = NULL; }
    }
    int best = OFFLINE;
    for (IP_ADAPTER_ADDRESSES *a = all; a; a = a->Next) {
        if (a->OperStatus != IfOperStatusUp || !a->FirstGatewayAddress) continue;
        int kind = a->IfType == IF_TYPE_IEEE80211 ? WIFI : a->IfType == IF_TYPE_WWANPP || a->IfType == IF_TYPE_WWANPP2 ? MOBILE : CABLE;
        if (kind == CABLE || best == OFFLINE) best = kind;
    }
    SDL_free(all);
    return best;
}
#else
#include <dirent.h>
#include <stdio.h>
int android_network(void) {
    DIR *d = opendir("/sys/class/net");
    if (!d) return CABLE;
    int best = OFFLINE;
    for (struct dirent *e; (e = readdir(d));) {
        if (e->d_name[0] == '.' || strcmp(e->d_name, "lo") == 0) continue;
        char path[400], state[16] = "";
        snprintf(path, sizeof path, "/sys/class/net/%s/operstate", e->d_name);
        FILE *f = fopen(path, "r");
        if (f) { if (!fgets(state, sizeof state, f)) state[0] = 0; fclose(f); }
        if (strncmp(state, "up", 2) != 0) continue;
        snprintf(path, sizeof path, "/sys/class/net/%s/wireless", e->d_name);
        DIR *w = opendir(path);
        int kind = w ? WIFI : CABLE;
        if (w) closedir(w);
        if (kind == CABLE || best == OFFLINE) best = kind;
    }
    closedir(d);
    return best;
}
#endif
#endif
