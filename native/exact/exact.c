// native/exact/exact.c (WS1): see exact.h.
#include "exact.h"
#include <stdarg.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { CAPABILITY_ROUND_TO_EVEN = 4467, MODE_ROUND_TO_EVEN = 4462, DECO_RELAXED = 0, DECO_NO_CONTRACTION = 42, MODEL_COMPUTE = 5 };

// The order of parts in a SPIR-V file. New instructions go to the end of the part they belong to.
static int part(uint32_t op) {
    switch (op) {
    case 17: return 0;                                                     // OpCapability
    case 10: return 1;                                                     // OpExtension
    case 11: return 2;                                                     // OpExtInstImport
    case 14: return 3;                                                     // OpMemoryModel
    case 15: return 4;                                                     // OpEntryPoint
    case 16: case 331: return 5;                                           // OpExecutionMode, OpExecutionModeId
    case 2: case 3: case 4: case 5: case 6: case 7: case 330: return 6;    // sources, names, strings
    case 71: case 72: case 73: case 74: case 75: case 332: case 5632: case 5633: return 7;   // decorations
    default: return 8;
    }
}
static bool is_note(uint32_t op) { return part(op) == 6 || op == 8 || op == 317; }           // OpLine, OpNoLine

// Correctly rounded in Vulkan, once merging is forbidden and rounding is fixed.
static bool is_exact(uint32_t op) {
    return op == 127 || op == 129 || op == 131 || op == 133 || op == 142;  // FNegate FAdd FSub FMul VectorTimesScalar
}
// Whole numbers and signs: these functions of GLSL are fixed. FMin and FMax are not: they may pick either zero.
static bool allowed_call(uint32_t f) {
    return f == 4 || f == 5 || f == 7 || f == 38 || f == 39 || f == 41 || f == 42 || f == 44 || f == 45 || (f >= 73 && f <= 75);
}
static const char *const CALLS[] = {
    0, "round", "roundEven", "trunc", "abs", "abs", "sign", "sign", "floor", "ceil", "fract", "radians", "degrees", "sin", "cos", "tan",
    "asin", "acos", "atan", "sinh", "cosh", "tanh", "asinh", "acosh", "atanh", "atan", "pow", "exp", "log", "exp2", "log2", "sqrt",
    "inversesqrt", "determinant", "inverse", "modf", "modf", "min", "min", "min", "max", "max", "max", "clamp", "clamp", "clamp", "mix",
    "mix", "step", "smoothstep", "fma", "frexp", "frexp", "ldexp", "packSnorm4x8", "packUnorm4x8", "packSnorm2x16", "packUnorm2x16",
    "packHalf2x16", "packDouble2x32", "unpackSnorm2x16", "unpackUnorm2x16", "unpackHalf2x16", "unpackSnorm4x8", "unpackUnorm4x8",
    "unpackDouble2x32", "length", "distance", "cross", "normalize", "faceforward", "reflect", "refract",
};
// What Vulkan leaves open, with the way out.
static const char *refused(uint32_t op) {
    switch (op) {
    case 136: return "`/` between decimals: use exact_rcp from shaders/common/exact.glsl";
    case 140: case 141: return "`mod` or `%` between decimals: count in whole numbers";
    case 148: return "`dot`: use exact_dot from shaders/common/exact.glsl";
    case 143: case 144: case 145: case 146: case 147: return "a product with a matrix: write out the sums";
    case 116: return "a conversion to 16-bit decimals";
    case 207: case 208: case 209: case 210: case 211: case 212: case 213: case 214: case 215: return "`dFdx`, `dFdy` or `fwidth`";
    case 6035: case 5614: case 5615: return "adding decimals in several threads: add whole numbers, their order does not matter";
    }
    if (op >= 87 && op <= 94) return "a filtered read of a texture: use texelFetch or imageLoad";   // OpImageSample...
    if (op == 96 || op == 97) return "textureGather: use texelFetch or imageLoad";
    if (op >= 333 && op <= 366) return "subgroups: their size differs from chip to chip";
    return NULL;
}

typedef struct { uint32_t *words; uint64_t len, room; bool failed; } List;
static void put(List *l, const uint32_t *w, uint64_t n) {
    if (n == 0) return;
    if (l->len + n > l->room) {
        uint64_t room = (l->len + n) * 2;
        uint32_t *bigger = realloc(l->words, room * 4);
        if (!bigger) { l->failed = true; return; }
        l->words = bigger; l->room = room;
    }
    memcpy(l->words + l->len, w, n * 4);
    l->len += n;
}

typedef struct { Exact *out; const char *file; uint32_t line; int count; } Report;
static void say(Report *r, const char *format, const char *detail) {
    if (r->count++ >= 10) return;
    size_t at = strlen(r->out->problem), most = sizeof r->out->problem;
    int n = r->line ? snprintf(r->out->problem + at, most - at, "%s:%u: ", r->file ? r->file : "shader", r->line) : 0;
    snprintf(r->out->problem + at + n, most - at - (size_t)n, format, detail);
    at = strlen(r->out->problem);
    if (at + 1 < most) strcpy(r->out->problem + at, "\n");
}

static bool well_formed(const uint32_t *code, uint64_t words, Exact *out) {
    bool fine = words > 5 && words < 1u << 24 && code[0] == 0x07230203 && code[3] > 0 && code[3] < 1u << 20;
    for (uint64_t i = 5; fine && i < words; i += code[i] >> 16) fine = (code[i] >> 16) != 0 && i + (code[i] >> 16) <= words;
    if (!fine) strcpy(out->problem, "this is not a compiled shader\n");
    return fine;
}

static Exact go(const uint32_t *code, uint64_t words, bool make_exact) {
    Exact out = { 0 };
    if (!well_formed(code, words, &out)) return out;
    Report report = { &out, NULL, 0, 0 };
    List marks = { 0 }, result = { 0 };
    uint32_t main_id = 0, bound = code[3];
    uint8_t *has_mark = calloc(bound, 1);
    const char **text = calloc(bound, sizeof *text);
    if (!has_mark || !text) { strcpy(out.problem, "not enough memory\n"); goto end; }

    if (make_exact) for (uint64_t i = 5; i < words; i += code[i] >> 16) {
        const uint32_t *w = code + i;
        uint32_t op = w[0] & 0xffff, n = w[0] >> 16;
        if (op == 7 && n > 2 && w[1] < bound && memchr(w + 2, 0, (n - 2) * 4ull)) text[w[1]] = (const char *)(w + 2);   // OpString
        if (op == 8 && n == 4) { report.file = w[1] < bound ? text[w[1]] : NULL; report.line = w[2]; }                  // OpLine
        if (op == 317 || op == 56) report.line = 0;                        // OpNoLine, OpFunctionEnd
        if (op == 15 && n > 2) {
            if (w[1] != MODEL_COMPUTE) say(&report, "only compute shaders can be exact%s", "");
            main_id = w[2];
        }
        if (op == 71 && n >= 3 && w[1] < bound) {
            if (w[2] == DECO_NO_CONTRACTION) has_mark[w[1]] = 1;
            if (w[2] == DECO_RELAXED) { say(&report, "`mediump` or `lowp`%s: a chip may then calculate less exactly", ""); }
        }
        if (op == 22 && n >= 3 && w[2] != 32) say(&report, "decimals with %s bits: only 32-bit ones are exact", w[2] == 16 ? "16" : "64");
        if (op == 12 && n >= 5 && !allowed_call(w[4]))                     // OpExtInst
            say(&report, "`%s`: its result differs from chip to chip (shaders/common/exact.glsl has replacements)",
                w[4] < sizeof CALLS / sizeof *CALLS && CALLS[w[4]] ? CALLS[w[4]] : "this function");
        const char *why = refused(op);
        if (why) say(&report, "%s", why);
        if (is_exact(op) && n >= 4 && w[2] < bound) {
            out.marked++;
            if (!has_mark[w[2]]) { uint32_t mark[3] = { 3u << 16 | 71, w[2], DECO_NO_CONTRACTION }; put(&marks, mark, 3); }
        }
    }
    if (report.count > 10) { report.line = 0; report.count = 0; say(&report, "and more%s", ""); }
    if (out.problem[0]) goto end;

    static const uint32_t capability[2] = { 2u << 16 | 17, CAPABILITY_ROUND_TO_EVEN };
    uint32_t extension[7] = { 7u << 16 | 10 };
    memcpy(extension + 1, "SPV_KHR_float_controls\0", 24);
    const uint32_t mode[4] = { 4u << 16 | 16, main_id, MODE_ROUND_TO_EVEN, 32 };
    put(&result, code, 5);
    int done = 0;                                                          // parts that are complete
    for (uint64_t i = 5; i < words; i += code[i] >> 16) {
        uint32_t op = code[i] & 0xffff;
        int now = part(op);
        if (make_exact) {
            if (done <= 0 && now > 0) put(&result, capability, 2);
            if (done <= 1 && now > 1) put(&result, extension, 7);
            if (done <= 5 && now > 5) put(&result, mode, 4);
            if (done <= 7 && now > 7) put(&result, marks.words, marks.len);
        }
        if (now > done) done = now;
        if (!is_note(op)) put(&result, code + i, code[i] >> 16);
    }
    if (marks.failed || result.failed) { strcpy(out.problem, "not enough memory\n"); goto end; }
    out.code = result.words; out.words = result.len; result.words = NULL;
end:
    free(has_mark); free(text); free(marks.words); free(result.words);
    return out;
}

Exact exact_pass(const uint32_t *code, uint64_t words) { return go(code, words, true); }
Exact exact_strip(const uint32_t *code, uint64_t words) { return go(code, words, false); }
