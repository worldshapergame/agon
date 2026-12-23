// native/vk/spirv.c (WS1): see spirv.h. Every number that comes from the file is checked, because mods bring shaders.
#include "spirv.h"
#include <stdlib.h>
#include <string.h>

enum {
    OP_ENTRY_POINT = 15, OP_EXECUTION_MODE = 16, OP_TYPE_INT = 21, OP_TYPE_FLOAT = 22, OP_TYPE_VECTOR = 23, OP_TYPE_MATRIX = 24,
    OP_TYPE_IMAGE = 25, OP_TYPE_SAMPLER = 26, OP_TYPE_SAMPLED_IMAGE = 27, OP_TYPE_ARRAY = 28, OP_TYPE_RUNTIME_ARRAY = 29,
    OP_TYPE_STRUCT = 30, OP_TYPE_POINTER = 32, OP_CONSTANT = 43, OP_FUNCTION = 54, OP_FUNCTION_CALL = 57, OP_VARIABLE = 59,
    OP_IMAGE_TEXEL_POINTER = 60, OP_LOAD = 61, OP_STORE = 62, OP_COPY_MEMORY = 63, OP_ACCESS_CHAIN = 65, OP_IN_BOUNDS_ACCESS_CHAIN = 66,
    OP_ARRAY_LENGTH = 68, OP_DECORATE = 71, OP_MEMBER_DECORATE = 72, OP_COPY_OBJECT = 83, OP_ATOMIC_LOAD = 227, OP_ATOMIC_STORE = 228,
    OP_ATOMIC_XOR = 242,
};
enum { DECO_BUFFER_BLOCK = 3, DECO_ARRAY_STRIDE = 6, DECO_MATRIX_STRIDE = 7, DECO_NON_WRITABLE = 24, DECO_BINDING = 33, DECO_SET = 34, DECO_OFFSET = 35 };
enum { CLASS_UNIFORM_CONSTANT = 0, CLASS_UNIFORM = 2, CLASS_PUSH = 9, CLASS_STORAGE = 12 };

typedef struct {
    uint32_t at;                   // word where the instruction that makes this id begins
    uint32_t binding, set, stride;
    uint32_t function;             // for functions: 1 + number
    uint32_t read_only;            // for variables: 1; for blocks: how many members are `readonly`
    uint8_t is_buffer_block, touched;
} Id;

typedef struct {
    const uint32_t *code;
    uint64_t words;
    uint32_t bound;
    Id *ids;
} Module;

static uint32_t op_of(const Module *m, uint32_t id) { return id < m->bound && m->ids[id].at ? m->code[m->ids[id].at] & 0xffff : 0; }
static const uint32_t *def(const Module *m, uint32_t id) { return m->code + m->ids[id].at; }

// Bytes of a type inside a block. `depth` ends circles in damaged files.
static uint32_t size_of(const Module *m, uint32_t type, int depth) {
    if (depth > 8) return 0;
    const uint32_t *d = def(m, type);
    switch (op_of(m, type)) {
    case OP_TYPE_INT: case OP_TYPE_FLOAT: return d[2] / 8;
    case OP_TYPE_VECTOR: return size_of(m, d[2], depth + 1) * d[3];
    case OP_TYPE_MATRIX: { uint32_t one = size_of(m, d[2], depth + 1); return (one > 12 ? 16 : one > 8 ? 16 : 8) * d[3]; }
    case OP_TYPE_ARRAY: return op_of(m, d[3]) == OP_CONSTANT ? m->ids[type].stride * def(m, d[3])[3] : 0;
    case OP_TYPE_STRUCT: {
        uint32_t most = 0, members = (d[0] >> 16) - 2;
        for (uint64_t i = 5; i < m->words; i += m->code[i] >> 16) {
            const uint32_t *w = m->code + i;
            if ((w[0] & 0xffff) == OP_MEMBER_DECORATE && (w[0] >> 16) == 5 && w[1] == type && w[3] == DECO_OFFSET && w[2] < members) {
                uint32_t end = w[4] + size_of(m, d[2 + w[2]], depth + 1);
                if (end > most) most = end;
            }
        }
        return most;
    }
    default: return 0;
    }
}

static const char *read(Module *m, ShaderNeeds *needs) {
    const uint32_t *code = m->code;
    uint32_t main_id = 0, functions = 0;
    // First walk: where everything is made, decorations, entry point.
    for (uint64_t i = 5; i < m->words;) {
        const uint32_t *w = code + i;
        uint32_t op = w[0] & 0xffff, n = w[0] >> 16;
        if (n == 0 || i + n > m->words) return "the shader file is damaged";
#define ID(x) if ((x) >= m->bound) return "the shader file is damaged"
        switch (op) {
        case OP_ENTRY_POINT: {
            if (n < 4 || main_id) return "a shader needs exactly one entry point";
            needs->stage = w[1]; main_id = w[2]; ID(main_id);
            const char *name = (const char *)(w + 3);
            uint64_t most = (uint64_t)(n - 3) * 4;
            if (!memchr(name, 0, most) || strlen(name) >= sizeof needs->entry) return "the entry point has no usable name";
            strcpy(needs->entry, name);
            break;
        }
        case OP_EXECUTION_MODE:
            if (n >= 6 && w[2] == 17) memcpy(needs->group, w + 3, 12);              // LocalSize
            break;
        case OP_DECORATE:
            if (n < 3) return "the shader file is damaged";
            ID(w[1]);
            if (w[2] == DECO_BUFFER_BLOCK) m->ids[w[1]].is_buffer_block = 1;
            if (w[2] == DECO_NON_WRITABLE) m->ids[w[1]].read_only = 1;
            if (n >= 4 && w[2] == DECO_BINDING) m->ids[w[1]].binding = w[3] + 1;
            if (n >= 4 && w[2] == DECO_SET) m->ids[w[1]].set = w[3];
            if (n >= 4 && w[2] == DECO_ARRAY_STRIDE) m->ids[w[1]].stride = w[3];
            break;
        case OP_MEMBER_DECORATE:
            if (n < 4) return "the shader file is damaged";
            ID(w[1]);
            if (w[3] == DECO_NON_WRITABLE) m->ids[w[1]].read_only++;
            break;
        case OP_TYPE_INT: case OP_TYPE_VECTOR: case OP_TYPE_MATRIX: case OP_TYPE_ARRAY: case OP_TYPE_POINTER:
            if (n < 4) return "the shader file is damaged";
            ID(w[1]); m->ids[w[1]].at = (uint32_t)i;
            if (op != OP_TYPE_INT && op != OP_TYPE_POINTER) ID(w[2]);
            if (op == OP_TYPE_ARRAY || op == OP_TYPE_POINTER) ID(w[3]);
            break;
        case OP_TYPE_FLOAT: case OP_TYPE_SAMPLED_IMAGE: case OP_TYPE_RUNTIME_ARRAY:
            if (n < 3) return "the shader file is damaged";
            ID(w[1]); if (op != OP_TYPE_FLOAT) ID(w[2]);
            m->ids[w[1]].at = (uint32_t)i;
            break;
        case OP_TYPE_IMAGE:
            if (n < 9) return "the shader file is damaged";
            ID(w[1]); m->ids[w[1]].at = (uint32_t)i;
            break;
        case OP_TYPE_SAMPLER:
            if (n < 2) return "the shader file is damaged";
            ID(w[1]); m->ids[w[1]].at = (uint32_t)i;
            break;
        case OP_TYPE_STRUCT:
            if (n < 2) return "the shader file is damaged";
            ID(w[1]); for (uint32_t k = 2; k < n; k++) ID(w[k]);
            m->ids[w[1]].at = (uint32_t)i;
            break;
        case OP_CONSTANT: case OP_VARIABLE:
            if (n < 4) return "the shader file is damaged";
            ID(w[1]); ID(w[2]); m->ids[w[2]].at = (uint32_t)i;
            break;
        case OP_FUNCTION:
            if (n < 5) return "the shader file is damaged";
            ID(w[2]); m->ids[w[2]].at = (uint32_t)i; m->ids[w[2]].function = ++functions;
            break;
        }
        i += n;
    }
    if (!main_id || !m->ids[main_id].function) return "a shader needs exactly one entry point";
    // Second walk, repeated until nothing new is found: which functions the entry point reaches, and what they touch.
    m->ids[main_id].touched = 1;
    for (bool again = true; again;) {
        again = false;
        bool inside = false;
        for (uint64_t i = 5; i < m->words; i += code[i] >> 16) {
            const uint32_t *w = code + i;
            uint32_t op = w[0] & 0xffff, n = w[0] >> 16;
            if (op == OP_FUNCTION) inside = m->ids[w[2]].touched;
            if (!inside) continue;
#define TOUCH(k) if ((k) < n && w[k] < m->bound && !m->ids[w[k]].touched) { m->ids[w[k]].touched = 1; again = true; }
            switch (op) {
            case OP_LOAD: case OP_ACCESS_CHAIN: case OP_IN_BOUNDS_ACCESS_CHAIN: case OP_ARRAY_LENGTH: case OP_IMAGE_TEXEL_POINTER:
            case OP_COPY_OBJECT: TOUCH(3) break;
            case OP_STORE: case OP_ATOMIC_STORE: TOUCH(1) break;
            case OP_COPY_MEMORY: TOUCH(1) TOUCH(2) break;
            case OP_FUNCTION_CALL: for (uint32_t k = 3; k < n; k++) TOUCH(k) break;
            default: if (op >= OP_ATOMIC_LOAD && op <= OP_ATOMIC_XOR) TOUCH(3) break;
            }
        }
    }
    for (uint32_t id = 1; id < m->bound; id++) {
        if (op_of(m, id) != OP_VARIABLE) continue;
        uint32_t pointer = def(m, id)[1], where = def(m, id)[3];
        if (op_of(m, pointer) != OP_TYPE_POINTER) return "the shader file is damaged";
        uint32_t type = def(m, pointer)[3];
        if (where == CLASS_PUSH) { needs->push_bytes = size_of(m, type, 0); continue; }
        if (where != CLASS_UNIFORM_CONSTANT && where != CLASS_UNIFORM && where != CLASS_STORAGE) continue;
        if (!m->ids[id].touched) continue;
        if (m->ids[id].set != 0) return "resources of a shader must be in set 0; leave `set` out";
        if (!m->ids[id].binding) return "a resource has no number: write layout(binding = ...)";
        uint32_t number = m->ids[id].binding - 1;
        if (number >= sizeof needs->use) return "a resource has a number that does not exist (shaders/common/bindings.glsl)";
        Use use = USE_NOTHING;
        switch (op_of(m, type)) {
        case OP_TYPE_STRUCT:
            if (where == CLASS_STORAGE || m->ids[type].is_buffer_block) use = USE_BUFFER;
            else return "a shader uses a uniform buffer; use `readonly buffer` or the push block instead";
            break;
        case OP_TYPE_SAMPLED_IMAGE: use = USE_TEXTURE; break;
        case OP_TYPE_IMAGE: use = def(m, type)[7] == 2 ? USE_IMAGE : USE_NOTHING; break;
        }
        bool writes = use != USE_TEXTURE && !m->ids[id].read_only && !(use == USE_BUFFER && m->ids[type].read_only >= (def(m, type)[0] >> 16) - 2);
        if (writes && needs->stage != STAGE_COMPUTE)
            return "vertex and fragment shaders only read: write `readonly buffer` (or `readonly image2D`)";
        if (!use) return "a shader uses a kind of resource that Agon does not have; there are storage buffers, sampler2D or 3D, and storage images";
        if (needs->use[number] && needs->use[number] != use) return "one number is used for two kinds of resources in the same shader";
        if (!needs->use[number]) { needs->buffers += use == USE_BUFFER; needs->textures += use == USE_TEXTURE; needs->images += use == USE_IMAGE; }
        needs->use[number] = (uint8_t)use;
        needs->writes[number] |= writes;
        if (use != USE_BUFFER) {
            const uint32_t *image = def(m, use == USE_IMAGE ? type : def(m, type)[2]);
            if ((image[0] & 0xffff) != OP_TYPE_IMAGE) return "the shader file is damaged";
            if (image[3] > 2 || image[3] == 0 || image[5] || image[6]) return "textures and images are 2D or 3D, without layers or samples";
            needs->is_3d[number] = image[3] == 2;
            needs->format[number] = image[8] < 255 ? (uint8_t)image[8] : 255;
        }
    }
    return NULL;
}

const char *spirv_read(const uint32_t *code, uint64_t words, ShaderNeeds *needs) {
    memset(needs, 0, sizeof *needs);
    if (words < 6 || code[0] != 0x07230203 || words > 1u << 24) return "this is not a compiled shader";
    if (code[3] == 0 || code[3] > 1u << 20) return "the shader file is damaged";
    Module m = { code, words, code[3], calloc(code[3], sizeof(Id)) };
    if (!m.ids) return "not enough memory";
    const char *problem = read(&m, needs);
    free(m.ids);
    return problem;
}
