// shaders/sandbox/places.glsl (sandbox): where the solver's particles are and what they are, for who only looks: grain.vert and field.comp.
// The same places as in shaders/matter/layout.glsl; that file cannot be used here: it brings push constants of its own, and buffers that a vertex shader may not write.
#ifndef SANDBOX_PLACES
#define SANDBOX_PLACES
#include "../common/bindings.glsl"
layout(std430, binding = AT_MATTER + 0) readonly buffer States { ivec4 state[]; };
layout(std430, binding = AT_MATTER + 7) readonly buffer Work { uint work[]; };
layout(std430, binding = AT_MATTER + 8) readonly buffer Rules { uvec4 rule[]; };
layout(std430, binding = AT_PICTURE + 0) readonly buffer Looks { uvec4 looks[]; };     // per recipe: colour, colour when it is frozen, kelvin where it melts (16 bits) and boils (16 bits), kind (0 solid, 1 liquid, 2 gas; 4 more: it shows its cracks)
layout(std430, binding = AT_PICTURE + 1) readonly buffer Record { uvec2 record[]; };   // a recorded picture: place (3 x 16 bits, 1/512 cell), recipe (6 bits) and heat (10 bits, 4 K)
const int MOST = 65536, R_LEVELS = 160, R_REGIONS = 256, W_COUNT = 0;
const int LIVE = 0, ASLEEP = 1, RECORDED = 2, BOX = 3;

struct Bit { vec3 place, speed; float cell, kelvin, broken; int recipe; bool thin; };                     // in cells of level 0, with the origin of the solver; speed in cells per step; how long the side of its own cell is; broken: 0 whole, 1 cracked through; thin: steam of water, ice or oil, which keeps its recipe when it boils (TINY in shaders/matter/law.glsl)

bool recorded(int i, out Bit b) {
    uvec2 r = record[i];
    b.place = vec3(r.x & 0xffffu, r.x >> 16, r.y & 0xffffu) * (1.0 / 512.0);
    b.speed = vec3(0.0); b.cell = 1.0; b.broken = 0.0; b.recipe = int(r.y >> 16 & 63u); b.kelvin = float(r.y >> 22) * 4.0;
    b.thin = b.kelvin > float(looks[b.recipe].z >> 16);                                // a liquid is never hotter than that
    return true;
}
bool a_gas(Bit b) { return b.thin || (looks[b.recipe].w & 3u) == 2u; }
bool is_frozen(Bit b) { return b.kelvin < float(looks[b.recipe].z & 0xffffu); }
bool shows_cracks(Bit b) { uvec4 l = looks[b.recipe]; return (l.w & 4u) != 0u && (l.w != 5u || b.kelvin < float(l.z & 0xffffu)); }      // ice does as long as it is ice
// steps: so many steps of its motion are added. False: this place of the list is empty.
bool living(int i, float steps, out Bit b) {
    int s = (i >> 4) * 112 + (i & 15);
    ivec4 last = state[s + 96];
    if (last.x <= 0) return false;
    int region = last.y >> 16 & 255;
    uvec4 l = rule[R_LEVELS + int(rule[R_REGIONS + region * 12 + 9].x) * 4];
    ivec4 move = state[s + 16];
    b.cell = uintBitsToFloat(l.y) * 16.0;
    b.speed = vec3(move.xyz) * 0.000000059604644775390625;
    b.place = uintBitsToFloat(rule[R_REGIONS + region * 12 + 10]).xyz + b.cell * (vec3(state[s].xyz) * 0.00000095367431640625 + b.speed * (steps / float(l.x)));
    b.recipe = last.y & 0xfff; b.kelvin = float(move.w) * 0.00390625; b.thin = last.x < 256; b.broken = float(last.z & 0xffff) * (1.0 / 65536.0);
    return true;
}
#endif
