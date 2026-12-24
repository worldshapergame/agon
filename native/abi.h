// native/abi.h (WS1): every C function that Goose code declares as `extern fn`, and the shapes that cross.
// Docs: docs/ARCHITECTURE.md §8.1. Goose side: src/{core,host,gfx,audio}. Each package calls only its own folder.
//
// Rules: C keeps no memory of Goose after a call returns, never calls an exported Goose function from inside one of
// these, and only appends to a list. All structs are packed, because Goose packs its structs.
#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#ifdef __cplusplus
extern "C" {
#endif
#pragma pack(push, 1)

// ── Shapes ──────────────────────────────────────────────────────────────────────────────

// `const u8[:]`: read-only bytes, not ended by a zero.
typedef struct { const uint8_t *data; int64_t len; } Bytes;

// `T[>..]&`: a growable list. The elements lie at the top of a data stack of Goose, so appending means writing there and
// moving that top and the length together. The layout is fixed by the pinned Goose (its specification, §7.10).
typedef struct { uint8_t *base; int64_t len; } OutHead;
typedef struct { uint8_t *top; } OutStack;
typedef struct { OutHead *head; OutStack *stack; } Out;

static inline void out_add(Out out, const void *items, int64_t count, int64_t size_of_one) {
    if (count <= 0) return;
    memcpy(out.stack->top, items, (size_t)(count * size_of_one));
    out.stack->top += count * size_of_one;
    out.head->len += count;
}
static inline void out_bytes(Out out, const void *bytes, int64_t count) { out_add(out, bytes, count, 1); }
static inline void out_text(Out out, const char *text) { if (text) out_add(out, text, (int64_t)strlen(text), 1); }

// `u8[..n]`: a short text inside a struct.
typedef struct { uint8_t len; char text[16]; } Text16;
typedef struct { uint8_t len; char text[24]; } Text24;
typedef struct { uint8_t len; char text[64]; } Text64;
#define TEXT_SET(to, from) do { \
        size_t n_ = strlen(from); if (n_ > sizeof (to).text) n_ = sizeof (to).text; \
        memset((to).text, 0, sizeof (to).text); memcpy((to).text, (from), n_); (to).len = (uint8_t)n_; } while (0)

// ── core: native/platform/squeeze.c, over Monocypher and miniz ──────────────────────────

typedef struct { uint8_t bytes[32]; } Hash;
void core_hash(Bytes bytes, Hash *out);
void core_squeeze(Bytes from, Out out);
bool core_unsqueeze(Bytes from, Out out, int64_t most_bytes);
void core_version(Out out);
void core_simulation(Hash *out);

// ── host: native/platform/ ──────────────────────────────────────────────────────────────

enum {
    RAW_POINTER_DOWN = 1, RAW_POINTER_MOVE, RAW_POINTER_UP, RAW_MOUSE, RAW_KEY, RAW_PAD, RAW_GYRO, RAW_BACK, RAW_FOCUS, RAW_RESIZE,
    RAW_REFRESH, RAW_FILE, RAW_LINK, RAW_NETWORK,
};
enum { FLAG_CANCELLED = 1, FLAG_DOWN = 1, FLAG_REPEAT = 2, FLAG_FOCUSED = 1 };
typedef struct {                       // host::RawEvent; host::translate says which field means what
    uint8_t kind, tool, flags, held;
    int32_t id;
    uint32_t bits;
    float v[6];
    double t_ms;
    Text16 name;
} RawEvent;
typedef struct {                       // host::Window
    float width, height, scale, hz, insets[4];
    int32_t pixel_w, pixel_h;
    bool pc;
} WindowInfo;
typedef struct { int32_t x, y; } Int2;

bool host_init(void);
void host_poll(Out events);
void host_event_text(uint32_t id, Out out);
void host_window(WindowInfo *out);
float host_frame_time(void);
void host_wish_hz(float hz);
float host_display_hz(void);
double host_now_ms(void);
int64_t host_clock(void);
void host_date(int64_t time, Out out);
void host_haptic(float strength, float ms);
void host_gyro(bool on);
void host_catch_mouse(bool on);
void host_full_screen(bool on);
void host_keyboard(bool on, Bytes start);
bool host_typed(Out out);
bool host_storage_read(Bytes name, Out out);
bool host_storage_write(Bytes name, Bytes data);
void host_storage_write_later(Bytes name, Bytes data);
int32_t host_storage_list(Bytes dir, Out out);
int64_t host_storage_time(Bytes name);
bool host_storage_remove(Bytes name);
bool host_storage_move(Bytes from, Bytes to);
void host_share_file(Bytes name, Bytes mime);
bool host_download(Bytes name, Bytes as, Bytes mime);
void host_pick_file(void);
bool host_zip_make(Bytes dir, Bytes file);
bool host_zip_open(Bytes file, Bytes dir, int64_t most_bytes, int32_t most_files);
bool host_png_read(Bytes name, Out out, Int2 *size);
bool host_png_write(Bytes name, Bytes rgba, int32_t width, int32_t height);
void host_clipboard_set(Bytes text);
void host_clipboard_get(Out out);
int32_t host_compile(Bytes job, Bytes dir);
bool host_compile_done(int32_t id, Out messages, bool *worked);
void host_device_name(Out out);
void host_log(int32_t level, Bytes message);
void host_close_app(void);
void host_leave(void);

// ── gfx: native/vk/, described in native/vk/vk.h ────────────────────────────────────────

typedef struct { uint32_t index, generation; } Handle;
typedef struct {                       // gfx::DeviceInfo
    Text64 name;
    uint32_t vendor, driver;
    bool discrete;
    uint64_t memory;
    uint64_t free, largest_buffer, largest_piece;       // bytes: what the driver would still give (0: it does not say), what one shader may see of a buffer, what one request may ask for
    uint32_t group, shared, side_2d, side_3d;           // calls in a workgroup, bytes they share, pixels along the side of a picture and of a cube
} DeviceInfo;
typedef struct { Text24 name; float ms; } PassTime;

bool gfx_init(bool headless, uint32_t width, uint32_t height, uint32_t turn);
bool gfx_is_exact(void);
void gfx_device_info(DeviceInfo *out);
void gfx_driver(Out out);
void gfx_surface_size(uint32_t *width, uint32_t *height);
void gfx_buffer(uint64_t bytes, Handle *out);
void gfx_texture(uint32_t width, uint32_t height, uint32_t depth, uint32_t format, Handle *out);
void gfx_compute(Bytes shader, uint32_t push_bytes, Handle *out);
void gfx_graphics(Bytes vert, Bytes frag, uint32_t push_bytes, Handle *out);
void gfx_graphics_deep(Bytes vert, Bytes frag, uint32_t push_bytes, Handle *out);
void gfx_graphics_soft(Bytes vert, Bytes frag, uint32_t push_bytes, Handle *out);
void gfx_deep_screen(float red, float green, float blue);
void gfx_compute_from_spirv(Bytes spirv, uint32_t push_bytes, Handle *out);
bool gfx_is_ready(const Handle *pipeline, bool *worked);
void gfx_destroy(const Handle *what);
void gfx_put(uint32_t number, const Handle *what);
void gfx_write_buffer(const Handle *buffer, uint64_t offset, Bytes data);
void gfx_write_texture(const Handle *texture, Bytes data);
uint32_t gfx_read_later(const Handle *buffer, uint64_t offset, uint64_t bytes);
bool gfx_read(uint32_t ticket, Out out, bool wait);
void gfx_frame_begin(void);
uint32_t gfx_renewals(void);
void gfx_pass(Bytes name);
void gfx_run(const Handle *pipeline, Bytes push, uint32_t x, uint32_t y, uint32_t z);
void gfx_run_indirect(const Handle *pipeline, Bytes push, const Handle *args, uint64_t offset);
void gfx_barrier(void);
void gfx_flush(void);
void gfx_screen_begin(void);
void gfx_draw(const Handle *pipeline, Bytes push, uint32_t vertices, uint32_t instances, uint32_t first);
void gfx_frame_end(void);
void gfx_times(Out out);
uint32_t gfx_screenshot(void);

// ── audio: native/audio/ ────────────────────────────────────────────────────────────────

typedef struct {                       // audio::Voice: one sound. docs/plans/ws1-sound.md §2 says what the fields do
    uint32_t id, wave, colour, ring;
    float noise, pitch, glide, attack, hold, decay, low_pass, sharp, loud, side, wait;
    uint32_t file;
} Voice;
bool audio_start(void);                // when Agon starts; false: no sound here
bool audio_wake(void);                 // before an order that begins a sound; false: nobody would hear it
bool audio_order(int32_t kind, Bytes voice);           // 0: begin, 1: change, 2: end, 3: end all; false: too many are waiting
void audio_volume(float all);          // 0 to 1, of everything
void audio_frame(void);                // with every picture, after the orders: opens the loudspeaker and lets it rest
void audio_about(Out out);             // the loudspeaker in words
uint32_t audio_lost(void);             // orders for which there was no room
void audio_close(void);

#pragma pack(pop)

// The same sizes stand in tests/host/shapes_test.goose for the structs of Goose.
#ifndef __cplusplus
_Static_assert(sizeof(Hash) == 32 && sizeof(RawEvent) == 61 && sizeof(WindowInfo) == 41 && sizeof(Int2) == 8, "shapes of core and host");
_Static_assert(sizeof(Handle) == 8 && sizeof(DeviceInfo) == 122 && sizeof(PassTime) == 29, "shapes of gfx");
#endif
#ifdef __cplusplus
}
#endif

// ── Other owners describe their own symbols in their own folder ─────────────────────────

#if __has_include("net/net.h")
#include "net/net.h"                   // WS8: net_…
#endif
#if __has_include("mod/mod.h")
#include "mod/mod.h"                   // WS2: mod_…
#endif
