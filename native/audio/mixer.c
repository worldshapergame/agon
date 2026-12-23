// native/audio/mixer.c (WS1): makes the samples of all sounds. Plan: docs/plans/ws1-sound.md. Goose side: src/audio/audio.goose.
// SDL calls `feed` from its own thread. The game only writes orders into a ring and never waits; the mixer only reads them. So a
// late picture never crackles. Nothing here asks for memory while it plays.
#include "../abi.h"
#include "../platform/main.h"
#include <SDL3/SDL.h>
#include <math.h>
#include <stdatomic.h>

enum { RATE = 48000, VOICES = 64, DYING = 16, ORDERS = 256, TONES = 4, STEP = 32, BLOCK = 256 };
enum { BEGIN, CHANGE, END, END_ALL };                    // END_ALL: a world was closed; silent within 5 ms

typedef struct { uint8_t kind; Voice voice; } Order;
typedef struct {
    Voice v;                                             // what it aims at
    bool on, leaving;                                    // leaving: silent within 5 ms, its place is needed
    uint32_t dice;
    float phase[TONES], age, ending;                     // seconds; ending: since the decay began, below 0: not yet
    float loud, left, right, pitch, cut;                 // where it is now: all of it moves, nothing jumps
    float fade, one, two, pink[3], brown;                // filter and coloured noise
} Playing;

static Order ring[ORDERS];
static atomic_uint written, taken, lost;
static Playing playing[VOICES + DYING];
static _Atomic float all = 1;                             // loudness of everything
static float all_now = 1;
static atomic_bool away;                               // another app is in front

static float within(float x, float low, float high) { return !(x >= low) ? low : x > high ? high : x; }     // also for what is no number
static float bend(float x) {                             // softly to the limit, never over it
    float a = fabsf(x);
    if (a <= 0.5f) return x;
    float u = (a - 0.5f) * 2;
    return copysignf(0.5f + 0.5f * u / (1 + u), x);
}
static float wave(uint32_t kind, float p) {              // p: 0 to 1
    switch (kind) {
    case 1: return p < 0.5f ? 4 * p - 1 : 3 - 4 * p;
    case 2: return 2 * p - 1;
    case 3: return p < 0.5f ? 0.7f : -0.7f;
    default: {                                           // sine, exact to 0.001
        float x = 2 * p - 1, y = 4 * x * (1 - fabsf(x));
        return -(0.775f * y + 0.225f * y * fabsf(y));
    }
    }
}

// The strongest tones of a struck bar, plate, bell and pot, as multiples of the lowest one.
static const float tones[5][TONES] = { { 1 }, { 1, 2.756f, 5.404f, 8.933f }, { 1, 1.594f, 2.136f, 2.653f }, { 0.5f, 1, 1.183f, 2 }, { 1, 1.78f, 2.41f, 3.17f } };

static void begin(const Voice *voice) {
    Playing *place = NULL, *quietest = NULL;
    int count = 0;
    for (int i = 0; i < VOICES + DYING; i++) {
        Playing *p = &playing[i];
        if (!p->on) { if (!place) place = p; continue; }
        if (p->leaving) continue;
        if (voice->id && p->v.id == voice->id) { p->leaving = true; continue; }      // the same one again: the old one makes room
        count++;
        if (!quietest || p->loud * p->fade < quietest->loud * quietest->fade) quietest = p;
    }
    if (count >= VOICES && quietest) quietest->leaving = true;
    if (!place) return;                                  // 16 voices left within these 5 ms: nobody would hear this one
    Voice v = *voice;
    v.wave = v.wave > 3 ? 0 : v.wave; v.colour = v.colour > 2 ? 0 : v.colour; v.ring = v.ring > 4 ? 0 : v.ring;
    v.noise = within(v.noise, 0, 1); v.pitch = within(v.pitch, 10, 16000); v.glide = within(v.glide, -40, 40);
    v.attack = within(v.attack, 0.002f, 10); v.hold = within(v.hold, -1, 600); v.decay = within(v.decay, 0.005f, 30);
    v.low_pass = within(v.low_pass, 20, 20000); v.sharp = within(v.sharp, 0, 0.95f); v.loud = within(v.loud, 0, 1);
    v.side = within(v.side, -1, 1); v.wait = within(v.wait, 0, 1);
    *place = (Playing){ .v = v, .on = true, .dice = (v.id ^ (uint32_t)(place - playing) * 2654435769u) | 1, .age = -v.wait, .ending = -1, .loud = v.loud,
                        .left = -2, .pitch = v.pitch, .cut = v.low_pass, .fade = 1 };
}

static void obey(void) {
    unsigned from = atomic_load_explicit(&taken, memory_order_relaxed), to = atomic_load_explicit(&written, memory_order_acquire);
    for (; from != to; from++) {
        const Order *o = &ring[from % ORDERS];
        if (o->kind == BEGIN) begin(&o->voice);
        else if (o->kind == END_ALL) for (int i = 0; i < VOICES + DYING; i++) playing[i].leaving = true;
        else for (int i = 0; i < VOICES + DYING; i++) {
            Playing *p = &playing[i];
            if (!p->on || p->leaving || !o->voice.id || p->v.id != o->voice.id) continue;
            if (o->kind == END) { if (p->ending < 0) p->ending = 0; continue; }
            p->v.loud = within(o->voice.loud, 0, 1); p->v.side = within(o->voice.side, -1, 1);
            p->v.pitch = within(o->voice.pitch, 10, 16000); p->v.low_pass = within(o->voice.low_pass, 20, 20000);
        }
    }
    atomic_store_explicit(&taken, from, memory_order_release);
}

static void add(Playing *p, float *out, int frames) {    // at most STEP frames
    const Voice *v = &p->v;
    const float second = 1.0f / RATE, near = 0.0042f;    // near: a value reaches its aim within about 5 ms
    float glide = v->glide ? exp2f(within(v->glide * within(p->age, 0, 100), -10, 10)) : 1;
    float g = tanf(3.14159265f * within(p->cut, 20, 20000) * second), k = 2 - 2 * v->sharp, a = 1 / (1 + g * (g + k));
    float angle = (v->side + 1) * 0.785398163f, left = v->side >= 1 ? 0 : cosf(angle), right = v->side <= -1 ? 0 : sinf(angle);
    if (p->left < -1) { p->left = left; p->right = right; }
    float speed[TONES], share[TONES];
    int many = 0;
    for (int t = 0; t < (v->ring ? TONES : 1); t++) {
        float f = p->pitch * glide * tones[v->ring][t];
        if (f > 20000) continue;                         // nobody hears it, and it would come back as a wrong tone
        speed[many] = f * second;
        share[many++] = 1.0f / (1 + t);
    }
    float sum = v->ring ? 0.6f : 1;
    for (int i = 0; i < frames; i++, p->age += second) {
        if (p->age < 0) { if (p->leaving || p->ending >= 0) { p->on = false; return; } continue; }          // ended before it began
        float level = p->age < v->attack ? p->age / v->attack : 1;
        if (v->hold >= 0 && p->ending < 0 && p->age >= v->attack + v->hold) p->ending = 0;
        if (p->ending >= 0) {
            float rest = 1 - p->ending / v->decay;
            if (rest <= 0) { p->on = false; return; }
            level *= rest * rest * rest;
            p->ending += second;
        }
        if (p->leaving) { p->fade -= second * 200; if (p->fade <= 0) { p->on = false; return; } }
        p->loud += (v->loud - p->loud) * near; p->left += (left - p->left) * near; p->right += (right - p->right) * near;
        p->pitch += (v->pitch - p->pitch) * near; p->cut += (v->low_pass - p->cut) * near;
        float tone = 0, damp = 1;
        for (int t = 0; t < many; t++) {
            tone += wave(v->wave, p->phase[t]) * share[t] * damp;
            damp *= level;                               // the higher, the shorter
            p->phase[t] += speed[t];                     // below 1 (f is at most 20,000), so once is enough. Not (float)(int): the virtual Android 11 cannot do what that becomes
            if (p->phase[t] >= 1) p->phase[t] -= 1;
        }
        tone *= sum;
        if (v->noise > 0) {
            p->dice ^= p->dice << 13; p->dice ^= p->dice >> 17; p->dice ^= p->dice << 5;
            float white = (float)(int32_t)p->dice * (1.0f / 2147483648.0f), n = white;
            if (v->colour == 1) {                        // pink
                p->pink[0] = 0.99765f * p->pink[0] + white * 0.0990460f;
                p->pink[1] = 0.96300f * p->pink[1] + white * 0.2965164f;
                p->pink[2] = 0.57000f * p->pink[2] + white * 1.0526913f;
                n = (p->pink[0] + p->pink[1] + p->pink[2] + white * 0.1848f) * 0.25f;
            } else if (v->colour == 2) n = (p->brown = p->brown * 0.996f + white * 0.08f);
            tone += (n - tone) * v->noise;
        }
        float three = tone - p->two, band = a * (p->one + g * three), low = p->two + g * band;       // filter of second order, always stable
        p->one = 2 * band - p->one; p->two = 2 * low - p->two;
        float s = low * level * p->loud * p->fade;
        out[2 * i] += s * p->left; out[2 * i + 1] += s * p->right;
    }
}

int32_t audio_make(float *out, int32_t frames) {         // left, right, left, … ; returns how many voices still play
    int32_t count = 0;
    memset(out, 0, (size_t)frames * 2 * sizeof *out);
    for (int32_t at = 0; at < frames; at += STEP) {
        int part = frames - at < STEP ? frames - at : STEP;
        obey();
        count = 0;
        for (int i = 0; i < VOICES + DYING; i++) if (playing[i].on) { add(&playing[i], out + 2 * at, part); count += playing[i].on; }
        float aim = atomic_load_explicit(&away, memory_order_relaxed) ? 0 : atomic_load_explicit(&all, memory_order_relaxed);
        for (int i = at; i < at + part; i++) {
            all_now = fabsf(aim - all_now) < 1e-5f ? aim : all_now + (aim - all_now) * 0.0042f;     // within about 5 ms, like everything
            out[2 * i] = bend(out[2 * i]) * all_now; out[2 * i + 1] = bend(out[2 * i + 1]) * all_now;
        }
    }
    return count;
}

bool audio_order(int32_t kind, Bytes voice) {            // false: 256 orders are waiting, this one is lost
    unsigned to = atomic_load_explicit(&written, memory_order_relaxed);
    if (voice.len != sizeof(Voice) || kind < BEGIN || kind > END_ALL) return false;
    if (to - atomic_load_explicit(&taken, memory_order_acquire) >= ORDERS) { atomic_fetch_add_explicit(&lost, 1, memory_order_relaxed); return false; }
    ring[to % ORDERS].kind = (uint8_t)kind;
    memcpy(&ring[to % ORDERS].voice, voice.data, sizeof(Voice));
    atomic_store_explicit(&written, to + 1, memory_order_release);
    return true;
}
uint32_t audio_lost(void) { return atomic_load(&lost); }

void audio_volume(float loud) { atomic_store_explicit(&all, within(loud, 0, 1), memory_order_relaxed); }

// ── The loudspeaker ─────────────────────────────────────────────────────────────────────
// Opening and closing can take a tenth of a second, so a thread of its own does it and no picture waits. The game's thread calls everything
// else here. SDL's pause would only play silence, and the hardware would go on using power. So after a quiet minute, and when another app is in
// front, the loudspeaker is closed; the next sound opens it again.

enum { CLOSED, OPENING, OPEN, CLOSING, NONE };           // NONE: this device has no loudspeaker, or not now
enum { REST = 60 * RATE, LEAVE = 300, AGAIN = 10000 };   // samples of silence; milliseconds behind another app; milliseconds until one is looked for again
static SDL_AudioStream *stream;                          // the worker's while `state` says OPENING or CLOSING
static SDL_Thread *worker;
static atomic_int state;
static atomic_uint silent;                               // samples since the last voice ended
static bool prepared, wanted;                            // SDL's audio runs; something is to be heard
static uint64_t asked, seen;                             // when it was opened last, and when Agon was in front last
static char about[160];

static void SDLCALL feed(void *nothing, SDL_AudioStream *to, int more, int total) {
    (void)nothing; (void)total;
    float block[2 * BLOCK];
    while (more > 0) {
        int frames = SDL_min((more + 7) / 8, BLOCK);
        if (audio_make(block, frames)) atomic_store(&silent, 0);
        else atomic_fetch_add(&silent, (unsigned)frames);
        SDL_PutAudioStreamData(to, block, frames * 8);
        more -= frames * 8;
    }
}
static int SDLCALL work(void *nothing) {
    (void)nothing;
    if (atomic_load(&state) == CLOSING) {
        SDL_DestroyAudioStream(stream);
        stream = NULL;
        atomic_store(&state, CLOSED);
        return 0;
    }
    SDL_AudioSpec want = { SDL_AUDIO_F32, 2, RATE }, real = { 0 };
    int at_once = 0;
    uint64_t start = SDL_GetTicks();
    stream = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &want, feed, NULL);
    if (stream && !SDL_ResumeAudioStreamDevice(stream)) { SDL_DestroyAudioStream(stream); stream = NULL; }
    if (!stream) {
        host_logf(1, "no loudspeaker: %s", SDL_GetError());
        atomic_store(&state, NONE);
        return 0;
    }
    SDL_GetAudioDeviceFormat(SDL_GetAudioStreamDevice(stream), &real, &at_once);
    SDL_snprintf(about, sizeof about, "%s, %d Hz, %d channels, %d samples at once, open after %d ms", SDL_GetCurrentAudioDriver(), real.freq, real.channels,
                 at_once, (int)(SDL_GetTicks() - start));
    atomic_store(&state, OPEN);
    return 0;
}
static void turn(int to) {
    if (worker) SDL_WaitThread(worker, NULL);            // it has done its work already, else `state` would say so
    worker = NULL;
    atomic_store(&state, audio_start() ? to : NONE);
    if (prepared && !(worker = SDL_CreateThread(work, "loudspeaker", NULL))) atomic_store(&state, to == CLOSING ? OPEN : NONE);
}
bool audio_start(void) {                                 // when Agon starts: a few milliseconds that no picture has to wait for later
    if (!prepared && !(prepared = SDL_InitSubSystem(SDL_INIT_AUDIO))) host_logf(1, "no sound: %s", SDL_GetError());
    return prepared;
}
bool audio_wake(void) {                                  // something will be heard. false: nobody would hear it, so it need not be ordered
    if (!window_in_front() || (atomic_load(&state) == NONE && SDL_GetTicks() - asked < AGAIN)) return false;
    atomic_store(&silent, 0);
    return wanted = true;
}
void audio_frame(void) {                                 // with every picture, after its orders
    uint64_t now = SDL_GetTicks();
    bool front = window_in_front();
    int is = atomic_load(&state);
    if (front) seen = now;
    atomic_store(&away, !front);
    if (is == OPEN && (now - seen > LEAVE || atomic_load(&silent) >= REST)) {
        wanted = !atomic_load(&silent);                  // what still sounds goes on when Agon is in front again
        turn(CLOSING);
    } else if (front && wanted && (is == CLOSED || (is == NONE && now - asked >= AGAIN))) {
        wanted = false;
        asked = now;
        turn(OPENING);
    } else if (is == NONE) atomic_store(&taken, atomic_load(&written));               // nobody else reads the orders now, and headphones that come later shall not play them
}
void audio_about(Out out) {                              // for the report of the page Check this phone
    int is = atomic_load(&state);
    char text[200];
    SDL_snprintf(text, sizeof text, "%s, %u orders lost", is == NONE ? "no loudspeaker" : is == OPENING ? "opening" : about[0] ? about : "not used yet", audio_lost());
    out_text(out, text);
}
void audio_close(void) {
    if (worker) SDL_WaitThread(worker, NULL);
    worker = NULL;
    if (stream) SDL_DestroyAudioStream(stream);
    stream = NULL;
    if (prepared) SDL_QuitSubSystem(SDL_INIT_AUDIO);
    prepared = wanted = false;
    atomic_store(&state, CLOSED);
}
