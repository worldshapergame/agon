// tests/host/shapes_test.c (WS1): fills every struct of native/abi.h with values that differ in each field, and checks
// the same values when they come back from Goose.
#include "../../native/abi.h"

static RawEvent event(int n) {
    RawEvent e = { .kind = (uint8_t)(n + 1), .tool = 2, .flags = 3, .held = 4, .id = -5 - n, .bits = 0x89ABCDEFu, .v = { 1.5f, -2.5f, 3.5f, 4.5f, 5.5f, 6.5f }, .t_ms = 1234567.125 };
    TEXT_SET(e.name, n ? "page_down" : "0123456789abcdefTOO LONG");
    return e;
}
static WindowInfo a_window(void) {
    return (WindowInfo){ 360.5f, 800.25f, 3, 120, { 1, 2, 3, 4 }, 1080, 2400, true };
}
static DeviceInfo a_device(void) {
    DeviceInfo d = { .vendor = 0x5143, .driver = 0xF0000001u, .discrete = true, .memory = 0x123456789ABCull,
                     .free = 0x23456789ABCDull, .largest_buffer = 0x3456789ABCDEull, .largest_piece = 0x456789ABCDEFull, .group = 1024, .shared = 32768, .side_2d = 16384, .side_3d = 2048 };
    TEXT_SET(d.name, "Adreno (TM) 750");
    return d;
}
static PassTime a_time(int n) {
    PassTime t = { .ms = (float)n + 0.25f };
    TEXT_SET(t.name, n ? "matter" : "a name with 24 letters..");
    return t;
}

void shapes_fill(Out events, WindowInfo *window, Int2 *size, Hash *hash, Handle *handle, DeviceInfo *device, Out times) {
    for (int i = 0; i < 3; i++) { RawEvent e = event(i); out_add(events, &e, 1, sizeof e); }
    *window = a_window();
    *size = (Int2){ -7, 8 };
    for (int i = 0; i < 32; i++) hash->bytes[i] = (uint8_t)(200 + i);
    *handle = (Handle){ 11, 0xFFFFFFF0u };
    *device = a_device();
    PassTime both[2] = { a_time(0), a_time(1) };
    out_add(times, both, 2, sizeof both[0]);
}

int32_t shapes_same(const RawEvent *e, const WindowInfo *window, const Handle *handle, const DeviceInfo *device, const PassTime *time, Bytes text) {
    RawEvent want = event(1);
    WindowInfo w = a_window();
    DeviceInfo d = a_device();
    PassTime t = a_time(0);
    int wrong = 0;
    if (memcmp(e, &want, sizeof want)) wrong |= 1;
    if (memcmp(window, &w, sizeof w)) wrong |= 2;
    if (handle->index != 11 || handle->generation != 0xFFFFFFF0u) wrong |= 4;
    if (memcmp(device, &d, sizeof d)) wrong |= 8;
    if (memcmp(time, &t, sizeof t)) wrong |= 16;
    if (text.len != 5 || memcmp(text.data, "Gr\xC3\xBC\xC3", 5)) wrong |= 32;
    return wrong;
}
