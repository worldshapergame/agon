// native/platform/squeeze.c (WS1): hash and compression for `core`: BLAKE2b from Monocypher, deflate from miniz.
// Squeezed bytes begin and end like zlib (RFC 1950), so damage is noticed. They are the same on every device.
#include "main.h"
#include "../third/miniz.h"
#include "../third/monocypher.h"
#include <stdlib.h>

void core_hash(Bytes bytes, Hash *out) { crypto_blake2b(out->bytes, sizeof out->bytes, bytes.data, (size_t)bytes.len); }

static mz_bool append(const void *data, int bytes, void *out) {
    out_bytes(*(Out *)out, data, bytes);
    return MZ_TRUE;
}

void core_squeeze(Bytes from, Out out) {
    tdefl_compressor *c = malloc(sizeof *c);             // 320 KB, too much for a stack
    if (!c) { host_logf(3, "squeeze: not enough memory"); return; }
    tdefl_init(c, append, &out, (int)tdefl_create_comp_flags_from_zip_params(6, MZ_DEFAULT_WINDOW_BITS, MZ_DEFAULT_STRATEGY));
    tdefl_compress_buffer(c, from.data, (size_t)from.len, TDEFL_FINISH);
    free(c);
}

bool core_unsqueeze(Bytes from, Out out, int64_t most_bytes) {
    enum { WINDOW = TINFL_LZ_DICT_SIZE };
    uint8_t *window = malloc(WINDOW);
    tinfl_decompressor *d = malloc(sizeof *d);
    bool fine = false;
    if (window && d) {
        tinfl_init(d);
        size_t at = 0, place = 0;
        int64_t total = 0;
        for (;;) {
            size_t in = (size_t)from.len - at, made = WINDOW - place;
            tinfl_status s = tinfl_decompress(d, from.data + at, &in, window, window + place, &made,
                                              TINFL_FLAG_PARSE_ZLIB_HEADER | TINFL_FLAG_COMPUTE_ADLER32);
            at += in;
            total += (int64_t)made;
            if (total > most_bytes) break;
            out_bytes(out, window + place, (int64_t)made);
            place = (place + made) & (WINDOW - 1);
            if (s == TINFL_STATUS_DONE) { fine = at == (size_t)from.len; break; }
            if (s != TINFL_STATUS_HAS_MORE_OUTPUT) break;                          // damaged, or it ends too early
        }
    }
    free(window); free(d);
    return fine;
}

void *squeeze_png(const unsigned char *data, int bytes, int *out_bytes) {
    size_t made = 0;
    void *result = tdefl_compress_mem_to_heap(data, (size_t)bytes, &made,
                                              (int)tdefl_create_comp_flags_from_zip_params(6, MZ_DEFAULT_WINDOW_BITS, MZ_FILTERED));
    *out_bytes = (int)made;
    return result;
}

// ── What this build is: native/gen/version.c, made by scripts/program.py ────────────────

extern const char build_version[];
extern const unsigned char build_simulation[32];
void core_version(Out out) { out_text(out, build_version); }
void core_simulation(Hash *out) { memcpy(out->bytes, build_simulation, 32); }
