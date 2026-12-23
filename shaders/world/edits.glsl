// shaders/world/edits.glsl (WS3): how far the next solid surface is, and what it is made of: the exact world for every shader.
// Plan: docs/plans/ws3-exact-edits-terrain-regions.md.
//
//   WorldFrame f = world_frame(cell_lo, cell_hi, sub, level);     // the frame of 8 x 8 x 8 cells of a level that holds a place
//   world_find(f);                                                // once per frame: collects what lies near it
//   float d = world_distance(at, recipe);                         // at: from the corner of the frame, in cells of the level, 0 to 8
//
// The answer is in cells of the level: right up to 4, and 4 when it is farther. Negative inside of matter. If all invocations of
// a group work on the same frame, `#define WORLD_GROUP` before the include: then all of them call world_find together.
#ifndef AGON_WORLD_EDITS
#define AGON_WORLD_EDITS
#include "layout.glsl"
#include "number.glsl"
#include "terrain.glsl"

W_STORE WorldFrame w_frame;
WColumn w_last;                                // places above each other share it
vec2 w_last_at = vec2(-1.0);

WorldFrame world_frame(uvec3 cell_lo, ivec3 cell_hi, ivec3 sub, int level) { return w_frame_of(Spot(cell_lo, cell_hi, sub), level, level); }

void world_find(WorldFrame f) {
#ifdef WORLD_GROUP
    if (gl_LocalInvocationIndex == 0u) {
        w_frame = f;
        w_even_out(f);
    }
    memoryBarrierShared();
    barrier();
#else
    w_frame = f;
    w_even_out(f);
#endif
    w_last_at = vec2(-1.0);
}

float world_distance(vec3 at, out uint recipe) {
    if (at.x != w_last_at.x || at.z != w_last_at.y) { w_last = w_column(w_frame, at.x, at.z); w_last_at = at.xz; }
    float d = w_ground(w_frame, w_last, at, recipe);
    return d > W_REACH ? W_REACH : d < -W_REACH ? -W_REACH : d;
}
#endif
