// shaders/matter/walls.glsl (WS4): where solid ground is, until WS3's exact distance (shaders/world/edits.glsl) exists.
// A short list of world::Edit shapes, evaluated in list order. Only this file and matter::ground change then.
#ifndef AGON_MATTER_WALLS
#define AGON_MATTER_WALLS
#include "layout.glsl"
#include "law.glsl"

// Four values per shape, behind the recipes: middle in cells of level 0 from the origin of the tick, kind | half sizes,
// rounding | turn | operation, recipe, scale
const int BALL = 0, BLOCK = 1, TUBE = 2;
float high(float a, float b) { return a > b ? a : b; }
float low(float a, float b) { return a < b ? a : b; }
float length_of(vec3 v) { float s = exact_dot(v, v); return s > 1.0e-12 ? s * exact_rsq(s) : 0.0; }
vec3 turned_back(vec3 v, vec4 q) {                      // v seen in the frame of the turn q (inverse rotation)
    vec3 u = vec3(-q.x, -q.y, -q.z);
    vec3 t = 2.0 * vec3(u.y * v.z - u.z * v.y, u.z * v.x - u.x * v.z, u.x * v.y - u.y * v.x);
    return v + q.w * t + vec3(u.y * t.z - u.z * t.y, u.z * t.x - u.x * t.z, u.x * t.y - u.y * t.x);
}
float shape_distance(int s, vec3 p) {                   // cells of level 0
    vec4 a = real(rule[s]), b = real(rule[s + 1]), q = real(rule[s + 2]);
    p = turned_back(p - a.xyz, q);
    int kind = int(a.w);
    if (kind == BALL) return length_of(p) - b.w;
    if (kind == TUBE) { float over = high(abs(p.y) - b.y, 0.0); return length_of(vec3(p.x, over, p.z)) - b.w; }
    vec3 d = vec3(abs(p.x) - (b.x - b.w), abs(p.y) - (b.y - b.w), abs(p.z) - (b.z - b.w));
    return length_of(vec3(high(d.x, 0.0), high(d.y, 0.0), high(d.z, 0.0))) + low(high(d.x, high(d.y, d.z)), 0.0) - b.w;
}
struct Ground { float d; int recipe; };
Ground ground_at(vec3 p, int first, int count) {        // distance to the solid surface, in cells of level 0
    Ground g = Ground(1.0e6, 0);
    for (int i = 0; i < count; i++) {
        int s = first + i * 4;
        float d = shape_distance(s, p);
        uvec4 what = rule[s + 3];
        if (what.x == 0u) { if (d < g.d) g = Ground(d, int(what.y)); }      // Add
        else if (-d > g.d) g.d = -d;                                        // Remove
    }
    return g;
}
#endif
