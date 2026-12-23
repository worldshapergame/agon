// native/exact/tool.c (WS1): the exact pass and the resource count as a program for scripts/build_shaders.py.
//   shadertool exact|picture <in.spv> <out.spv>
// Prints what the shader uses: "buffers 3 images 1 textures 2 push 16 marked 120", or why it is refused (exit code 1).
#include "exact.h"
#include "../vk/spirv.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
    if (argc != 4) { fprintf(stderr, "shadertool exact|picture <in.spv> <out.spv>\n"); return 2; }
    FILE *f = fopen(argv[2], "rb");
    if (!f) { fprintf(stderr, "cannot read %s\n", argv[2]); return 2; }
    fseek(f, 0, SEEK_END);
    long bytes = ftell(f);
    rewind(f);
    uint32_t *code = malloc((size_t)bytes + 4);
    if (!code || fread(code, 1, (size_t)bytes, f) != (size_t)bytes) return 2;
    fclose(f);
    Exact e = strcmp(argv[1], "exact") == 0 ? exact_pass(code, (uint64_t)bytes / 4) : exact_strip(code, (uint64_t)bytes / 4);
    if (!e.code) { fputs(e.problem, stderr); return 1; }
    ShaderNeeds needs;
    const char *problem = spirv_read(e.code, e.words, &needs);
    if (problem) { fprintf(stderr, "%s\n", problem); return 1; }
    f = fopen(argv[3], "wb");
    if (!f || fwrite(e.code, 4, e.words, f) != e.words || fclose(f)) { fprintf(stderr, "cannot write %s\n", argv[3]); return 2; }
    printf("buffers %u images %u textures %u push %u marked %u\n", needs.buffers, needs.images, needs.textures, needs.push_bytes, e.marked);
    free(e.code); free(code);
    return 0;
}
