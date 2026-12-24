// tests/matter/chips_test.c (WS4): turns the compiled shaders of the solver into what another chip may make of them.
// Vulkan leaves some things open. This computer has one answer to each of them, a phone may have another one. So here a shader gets the other one.
#include "../../native/abi.h"
#include "../../native/vk/vk.h"
#include <stdlib.h>
#include <string.h>

void gfx_compute_from_spirv(Bytes spirv, uint32_t push_bytes, Handle *out);

typedef struct { uint32_t *w; uint32_t n, room; } Words;
static void put(Words *o, uint32_t x) {
    if (o->n == o->room) { o->room = o->room ? o->room * 2 : 4096; o->w = realloc(o->w, o->room * 4ull); }
    o->w[o->n++] = x;
}
#define OP(o, op, ...) do { uint32_t v_[] = { 0, __VA_ARGS__ }; uint32_t n_ = sizeof v_ / 4; v_[0] = n_ << 16 | (op); for (uint32_t i_ = 0; i_ < n_; i_++) put(o, v_[i_]); } while (0)

static uint32_t bound, t_int, t_uint, t_float, t_bool, c_12, c_4095, c_4096, c_up, c_down, c_none, c_zero;
static uint32_t changed;

// A whole number above 2^24 lies between two decimals. Every chip may take the one it likes: here it is always the one that this computer does not take.
static uint32_t other_neighbour(Words *o, uint32_t x, bool is_signed, uint32_t type_x) {
    uint32_t v = bound; bound += 20;
    OP(o, is_signed ? 111 : 112, t_float, v, x);                               // what this computer says
    OP(o, is_signed ? 195 : 194, type_x, v + 1, x, c_12);                      // the upper bits, 4096 x that, and the lower ones: all three fit
    OP(o, is_signed ? 111 : 112, t_float, v + 2, v + 1);
    OP(o, 133, t_float, v + 3, v + 2, c_4096);
    OP(o, 199, type_x, v + 4, x, c_4095);
    OP(o, is_signed ? 111 : 112, t_float, v + 5, v + 4);
    OP(o, 131, t_float, v + 6, v, v + 3);
    OP(o, 131, t_float, v + 7, v + 6, v + 5);                                  // by how much it is too large
    OP(o, 186, t_bool, v + 8, v + 7, c_zero);
    OP(o, 184, t_bool, v + 9, v + 7, c_zero);
    OP(o, 169, t_int, v + 10, v + 9, c_up, c_none);
    OP(o, 169, t_int, v + 11, v + 8, c_down, v + 10);
    OP(o, 184, t_bool, v + 12, v, c_zero);
    OP(o, 126, t_int, v + 13, v + 11);
    OP(o, 169, t_int, v + 14, v + 12, v + 13, v + 11);                         // below 0 the bits count the other way
    OP(o, 124, t_int, v + 15, v);
    OP(o, 128, t_int, v + 16, v + 15, v + 14);
    OP(o, 124, t_float, v + 17, v + 16);
    return v + 17;
}

void chips_compute(Bytes name, uint32_t push, Handle *out) {
    const EmbeddedShader *s = NULL;
    for (uint32_t i = 0; i < embedded_shader_count; i++) if (strlen(embedded_shaders[i].name) == (size_t)name.len && !memcmp(embedded_shaders[i].name, name.data, name.len)) s = &embedded_shaders[i];
    if (!s) return;
    const uint32_t *c = s->code, words = s->bytes / 4;
    bound = c[3];
    uint32_t most = bound;
    uint32_t *type_of = calloc(most, 4), *count = calloc(most, 4), *inner = calloc(most, 4);
    uint8_t *is_type = calloc(most, 1);
    t_int = t_uint = t_float = t_bool = 0;
    for (uint32_t i = 5; i < words; i += c[i] >> 16) {
        const uint32_t *w = c + i; uint32_t op = w[0] & 0xffff, n = w[0] >> 16;
        if (op == 20) t_bool = w[1];
        if (op == 21 && w[2] == 32) { if (w[3]) t_int = w[1]; else t_uint = w[1]; }
        if (op == 22) t_float = w[1];
        if (op == 23) { count[w[1]] = w[3]; inner[w[1]] = w[2]; }
        if (op >= 19 && op <= 33) { is_type[w[1]] = 1; continue; }
        if (n >= 3 && op != 71 && op != 72 && op != 5 && op != 6 && op != 7 && w[1] < most && w[2] < most && is_type[w[1]]) type_of[w[2]] = w[1];
    }
    Words o = { 0 };
    bool begun = false;
    for (uint32_t i = 0; i < 5; i++) put(&o, c[i]);
    for (uint32_t i = 5; i < words; i += c[i] >> 16) {
        const uint32_t *w = c + i; uint32_t op = w[0] & 0xffff, n = w[0] >> 16;
        if (op == 54 && !begun) {                                              // the first function: what the new instructions need comes before it
            begun = true;
            if (!t_bool) { t_bool = bound++; OP(&o, 20, t_bool); }
            if (!t_int) { t_int = bound++; OP(&o, 21, t_int, 32, 1); }
            if (!t_float) { t_float = bound++; OP(&o, 22, t_float, 32); }
            c_12 = bound++; OP(&o, 43, t_int, c_12, 12);
            c_4095 = bound++; OP(&o, 43, t_int, c_4095, 4095);
            c_up = bound++; OP(&o, 43, t_int, c_up, 1);
            c_down = bound++; OP(&o, 43, t_int, c_down, 0xffffffffu);
            c_none = bound++; OP(&o, 43, t_int, c_none, 0);
            c_4096 = bound++; OP(&o, 43, t_float, c_4096, 0x45800000u);
            c_zero = bound++; OP(&o, 43, t_float, c_zero, 0);
        }
        if (op == 111 || op == 112) {
            uint32_t from = type_of[w[3]], many = count[from], part[4];
            changed++;
            if (!many) { uint32_t r = other_neighbour(&o, w[3], op == 111, from); OP(&o, 124, t_int, bound, r); OP(&o, 124, t_float, w[2], bound); bound++; }
            else {
                for (uint32_t k = 0; k < many; k++) { uint32_t x = bound++; OP(&o, 81, inner[from], x, w[3], k); part[k] = other_neighbour(&o, x, op == 111, inner[from]); }
                put(&o, (3 + many) << 16 | 80); put(&o, w[1]); put(&o, w[2]);
                for (uint32_t k = 0; k < many; k++) put(&o, part[k]);
            }
            continue;
        }
        for (uint32_t k = 0; k < n; k++) put(&o, w[k]);
    }
    o.w[3] = bound;
    Bytes b = { (const uint8_t *)o.w, (int64_t)o.n * 4 };
    gfx_compute_from_spirv(b, push, out);
    free(o.w); free(type_of); free(count); free(inner); free(is_type);
}
uint32_t chips_changed(void) { return changed; }
