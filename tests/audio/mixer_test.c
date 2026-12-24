// tests/audio/mixer_test.c (WS1): listens to the mixer without a loudspeaker: over the samples themselves.
#include "../../native/abi.h"
#include <SDL3/SDL.h>
#include <math.h>
#include <stdio.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <time.h>

int32_t audio_make(float *out, int32_t frames);
#define CHECK(what, ...) do { if (!(what)) { printf("mixer_test.c:%d: not true: %s: ", __LINE__, #what); printf(__VA_ARGS__); printf("\n"); exit(1); } } while (0)
enum { RATE = 48000 };
static float out[RATE * 2 * 4];

static bool order(int kind, Voice v) { return audio_order(kind, (Bytes){ (const uint8_t *)&v, sizeof v }); }
static Voice tone(uint32_t id, float pitch, float hold) {
    return (Voice){ .id = id, .pitch = pitch, .attack = 0.005f, .hold = hold, .decay = 0.3f, .low_pass = 20000, .loud = 0.5f };
}
static void quiet(void) { while (audio_make(out, 480)) {} }                  // until everything has ended
static float loudest(const float *from, int frames, int side) { float m = 0; for (int i = 0; i < frames; i++) m = fmaxf(m, fabsf(from[2 * i + side])); return m; }
static int periods(const float *from, int frames) { int n = 0; for (int i = 1; i < frames; i++) n += from[2 * i - 2] < 0 && from[2 * i] >= 0; return n; }
static float jump(const float *from, int frames) { float m = 0; for (int i = 1; i < 2 * frames - 1; i++) if (i > 1) m = fmaxf(m, fabsf(from[i] - from[i - 2])); return m; }

static void pitch_and_time(void) {
    for (int k = 0; k < 4; k++) {
        float want = (float[]){ 55, 440, 1000, 8000 }[k];
        order(0, tone(1, want, -1));
        audio_make(out, RATE);
        int n = periods(out, RATE);
        CHECK(abs(n - (int)want) <= 1, "%g Hz has %d periods in a second", want, n);
        order(2, tone(1, 0, 0));                                             // the end: from now on 0.3 s
        audio_make(out, RATE);
        CHECK(loudest(out + 2 * RATE / 10, RATE / 20, 0) > 0.01f, "it stops at once");
        CHECK(loudest(out + 2 * (int)(RATE * 0.301f), RATE / 2, 0) == 0, "it is not silent after its decay");
        quiet();
    }
    Voice v = tone(2, 200, 0); v.glide = 1;                                  // one octave in a second
    v.hold = 3; order(0, v);
    audio_make(out, RATE * 3);
    int first = periods(out, RATE / 10), later = periods(out + 2 * RATE * 2, RATE / 10);
    CHECK(first >= 19 && first <= 23 && later >= 79 && later <= 85, "gliding: %d, then %d periods", first, later);
    quiet();
}
static void sides(void) {
    Voice v = tone(1, 440, 1); v.side = -1; order(0, v); audio_make(out, RATE / 2);
    CHECK(loudest(out, RATE / 2, 0) > 0.4f && loudest(out, RATE / 2, 1) == 0, "left is not only left");
    v.side = 1; order(1, v); audio_make(out, RATE / 2);
    CHECK(loudest(out + RATE / 2, RATE / 4, 1) > 0.4f && loudest(out + RATE / 2, RATE / 4, 0) < 0.001f, "it does not move to the right");
    CHECK(jump(out, RATE / 2) < 0.05f, "moving clicks: %g", jump(out, RATE / 2));
    quiet();
    v.side = 0; order(0, v); audio_make(out, RATE / 4);
    CHECK(fabsf(loudest(out, RATE / 4, 0) - 0.3536f) < 0.02f && fabsf(loudest(out, RATE / 4, 1) - 0.3536f) < 0.02f, "the middle: %g", loudest(out, RATE / 4, 0));
    quiet();
}
static void waiting(void) {
    Voice v = tone(1, 440, 0.1f); v.wait = 0.5f; order(0, v); audio_make(out, RATE);
    CHECK(loudest(out, RATE * 49 / 100, 0) == 0 && loudest(out + RATE + RATE / 25, RATE / 20, 0) > 0.2f, "it does not begin after half a second");
    quiet();
    order(0, v); audio_make(out, RATE / 10); order(2, v); audio_make(out, RATE);
    CHECK(loudest(out, RATE, 0) == 0, "a sound that was ended before it began is heard");
    order(0, tone(1, 440, -1)); audio_make(out, 480); order(1, (Voice){ .id = 1, .pitch = 440, .low_pass = 20000 }); audio_make(out, RATE / 4);
    CHECK(jump(out, RATE / 4) < 0.04f && loudest(out + RATE / 4, RATE / 8, 0) < 0.001f, "turning it down: jump %g, rest %g", jump(out, RATE / 4), loudest(out + RATE / 4, RATE / 8, 0));
    order(3, v); quiet();
}
static void many(void) {                                                     // more than there is room for, as loud as possible
    float most = 0, sharpest = 0;
    for (int round = 0; round < 40; round++) {
        for (int i = 0; i < 20; i++) { Voice v = tone(0, 60 + 7 * (float)(round * 20 + i), 0.2f); v.loud = 1; v.ring = i % 5; v.noise = i % 3 * 0.5f; v.colour = i % 3; order(0, v); }
        int n = audio_make(out, RATE / 40);
        CHECK(n <= 64 + 16, "%d voices", n);
        most = fmaxf(most, fmaxf(loudest(out, RATE / 40, 0), loudest(out, RATE / 40, 1)));
    }
    CHECK(most > 0.5f && most < 1, "the loudest is %g", most);
    quiet();
    for (int i = 0; i < 70; i++) { order(0, tone(100 + i, 100, 0.5f)); sharpest = fmaxf(sharpest, (audio_make(out, 64), jump(out, 64))); }      // the 65th takes a place
    CHECK(sharpest < 0.2f, "taking a place clicks: %g", sharpest);
    quiet();
    CHECK(loudest(out, 480, 0) == 0 || audio_make(out, 480) == 0, "not silent at the end");
    audio_make(out, 480);
    for (int i = 0; i < 960; i++) CHECK(out[i] == 0, "not exactly 0 at the end");
}
static void damaged(void) {
    uint32_t dice = 1;
    for (int round = 0; round < 3000; round++) {
        Voice v; uint32_t bits[sizeof v / 4];
        for (size_t i = 0; i < sizeof v / 4; i++) { dice = dice * 1664525u + 1013904223u; bits[i] = dice ^ dice >> 15; if (dice % 7 == 0) bits[i] = (uint32_t[]){ 0x7fc00000, 0x7f800000, 0xff800000, 0x80000000, 1 }[dice / 7 % 5]; }
        memcpy(&v, bits, sizeof v);
        order(round % 3, v);
        audio_make(out, 64);
        for (int i = 0; i < 128; i++) CHECK(out[i] > -1 && out[i] < 1, "round %d gives %g", round, out[i]);
    }
    CHECK(!audio_order(0, (Bytes){ (const uint8_t *)"abc", 3 }) && !order(7, tone(1, 1, 1)), "a wrong order is taken");
    order(0, tone(0, 100, -1)); order(3, tone(0, 0, 0)); audio_make(out, 480);                                          // endless ones too
    CHECK(audio_make(out, 480) == 0, "not all have ended");
}
static double worked(void) { struct timespec t; clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t); return (double)t.tv_sec + 1e-9 * (double)t.tv_nsec; }      // seconds of this thread, whatever else runs
static void speed(void) {
    for (int i = 0; i < 64; i++) { Voice v = tone(1 + i, 50 + 40 * (float)i, -1); v.ring = 1 + i % 4; v.noise = 0.3f; v.colour = 1; v.sharp = 0.5f; v.low_pass = 3000; order(0, v); }
    double start = worked();
    int n = audio_make(out, RATE * 2);
    double part = (worked() - start) / 2;
    printf("%d voices with four tones, noise and filter need %.1f %% of one core\n", n, part * 100);
    CHECK(n == 64 && part < 0.25, "too slow");
    for (int i = 0; i < 64; i++) order(2, tone(1 + i, 1, 1));
    quiet();
}

static atomic_int made, stop;
static int SDLCALL play(void *nothing) { (void)nothing; static float mine[128]; while (!atomic_load(&stop)) { audio_make(mine, 64); atomic_fetch_add(&made, 1); } return 0; }
static void two_threads(void) {
    uint32_t before = audio_lost();
    int given = 0, refused = 0;
    SDL_Thread *thread = SDL_CreateThread(play, "mixer", NULL);
    for (int i = 0; i < 100000; i++) { Voice v = tone(1 + i % 50, 100 + (float)(i % 1000), 0.01f); v.decay = 0.01f; if (order(i % 5 == 0 ? 0 : i % 5 == 4 ? 2 : 1, v)) given++; else { refused++; if (i % 16 == 0) SDL_Delay(1); } }
    atomic_store(&stop, 1);
    SDL_WaitThread(thread, NULL);
    printf("%d orders taken, %d refused, while the other thread made %d pieces\n", given, refused, atomic_load(&made));
    CHECK((uint32_t)refused == audio_lost() - before && given > 1000, "%u counted", audio_lost() - before);
    quiet();
}
bool mixer_shape(Bytes voice, int32_t bytes) {                               // from Goose: every field at its place
    Voice v;
    if (voice.len != sizeof v || bytes != sizeof v) return false;
    memcpy(&v, voice.data, sizeof v);
    return v.id == 1 && v.wave == 2 && v.colour == 3 && v.ring == 4 && v.noise == 5 && v.pitch == 6 && v.glide == 7 && v.attack == 8 && v.hold == 9 && v.decay == 10 &&
           v.low_pass == 11 && v.sharp == 12 && v.loud == 13 && v.side == 14 && v.wait == 15 && v.file == 16;
}
void mixer_listen(void) { pitch_and_time(); sides(); waiting(); many(); damaged(); quiet(); speed(); two_threads(); }
