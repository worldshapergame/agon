// native/exact/exact.h (WS1): the exact pass. docs/ARCHITECTURE.md §11.
// It goes over the SPIR-V of a simulation shader, marks every single decimal operation "round to even, never merge or
// reorder", and refuses everything whose result Vulkan leaves open. After it, every graphics chip calculates the same bits.
// Used by the build (tool.c) and by agonc for the matter hooks of mods. Input: glslc output, best with -g, so that messages
// can name the line. Names and lines are left out of the result.
#pragma once
#include <stddef.h>
#include <stdint.h>

typedef struct {
    uint32_t *code;                // from malloc; the caller frees it. NULL: refused
    uint64_t words;
    uint32_t marked;               // operations that were made exact
    char problem[1024];            // why it was refused, one line per place, at most ten
} Exact;

Exact exact_pass(const uint32_t *code, uint64_t words);
// Only leaves out names and lines, for shaders that draw pictures.
Exact exact_strip(const uint32_t *code, uint64_t words);
