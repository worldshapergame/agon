// shaders/matter/sea.glsl (WS4): the endless sea as a formula, and its windows: boxes of cells in which it is real matter.
// docs/plans/ws4-sea-and-rest.md. Everything is counted in cells and steps of the window's level, from the window's corner.
#ifndef AGON_MATTER_SEA
#define AGON_MATTER_SEA
#include "layout.glsl"

// Eight values per window (src/matter/sea.goose writes them):
// 0 region, level, open sides | what happens << 8, first of its cells in W_WINDOW     1 corner in cells of that region, recipe
// 2 size in cells, warmth     3 corner in cells of level 0 from the origin of the tick, 1 / size of its cells in those
// 4 sea line above the corner, height of the swell, its radians per cell, depth of the sea     5 turns per cell in x and z, turns now, turns per step
// 6 motion of the water at the top in x, z and y, 1 / (1 + e)     7 1 / (1 - e), width and strength of the edge that leads over, 4 x weight
const int SIDE_X0 = 1, SIDE_X1 = 2, SIDE_Z0 = 4, SIDE_Z1 = 8, SIDE_BELOW = 16;
const uint WINDOW_OPENS = 1u, WINDOW_CLOSES = 2u;
int windows() { return int(rule[R_HEAD + 4].w); }
int window_at(int k) { return R_SEA + k * 8; }

int sea_floor(float x) { int i = int(x); return float(i) > x ? i - 1 : i; }
// Sine of so many turns, to 0.1 %.
float sea_wave(float turns) {
    float x = turns - float(sea_floor(turns + 0.5)), y = 8.0 * x - 16.0 * (x * abs(x));
    return y + 0.225 * (y * abs(y) - y);
}
float sea_fading(float x) {                             // e^-x for x >= 0
    x = 0.25 * (x < 0.0 ? 0.0 : x);
    float r = exact_rcp(1.0 + x * (1.0 + x * (0.5 + x * (0.16666667 + x * 0.041666668))));
    r = r * r;
    return r * r;
}
// The water of the sea at a place: how high it stands there | how it moves | how hard it pushes (what it asks for in every direction).
struct Swell { float high; vec3 move; float push; };
Swell sea_at(int w, vec3 p, float steps) {
    vec4 a = real(rule[w + 4]), d = real(rule[w + 7]);
    float y = p.y - a.x;
    Swell s = Swell(a.x, vec3(0.0), -y * d.w);
    if (a.y > 0.0) {
        vec4 b = real(rule[w + 5]), c = real(rule[w + 6]);
        float t = b.x * p.x + b.y * p.z + b.z + b.w * steps, up = sea_wave(t), along = sea_wave(t + 0.25), down = y < 0.0 ? -y : 0.0;
        float e = sea_fading(a.z * down), f = sea_fading(a.z * (2.0 * a.w - down)), level = (e + f) * c.w, rise = (e - f) * d.x;
        s.high = a.x + a.y * along;
        s.move = vec3(c.x * (level * along), c.z * (rise * up), c.y * (level * along));
        s.push = d.w * (a.y * (along * level) - y);
    }
    if (s.push < 0.0) s.push = 0.0;
    return s;
}
// A place in a window, in its cells from its corner. at: in cells of level 0 from the origin of the tick
vec3 window_place(int w, vec3 at_) { vec4 c = real(rule[w + 3]); return c.w * (at_ - c.xyz); }
// How far inside the nearest open side; below 0: outside through an open side.
float window_depth(int sides, vec3 size, vec3 p) {
    float d = 1.0e6;
    if ((sides & SIDE_X0) != 0 && p.x < d) d = p.x;
    if ((sides & SIDE_X1) != 0 && size.x - p.x < d) d = size.x - p.x;
    if ((sides & SIDE_Z0) != 0 && p.z < d) d = p.z;
    if ((sides & SIDE_Z1) != 0 && size.z - p.z < d) d = size.z - p.z;
    return d;
}
// The side that is nearest: 0 -x, 1 +x, 2 -z, 3 +z, and the way out through it.
int window_side(int sides, vec3 size, vec3 p, float depth, out vec3 way) {
    way = vec3(-1.0, 0.0, 0.0);
    if ((sides & SIDE_X0) != 0 && p.x <= depth) return 0;
    way.x = 1.0;
    if ((sides & SIDE_X1) != 0 && size.x - p.x <= depth) return 1;
    way = vec3(0.0, 0.0, -1.0);
    if ((sides & SIDE_Z0) != 0 && p.z <= depth) return 2;
    way.z = 1.0;
    return 3;
}
// How fast water runs out through this side (below 0: in), beside the motion of the swell: as fast as a long wave carries away what the
// edge holds too much. So the window keeps the level of the sea, and waves from inside run out through the side as if it were not there.
float sea_runs(int w, int side_) {
    int at_ = W_FLOW + (w - R_SEA) + side_ * 2, belongs = int(work[at_ + 1]);
    if (belongs <= 0) return 0.0;
    vec4 a = real(rule[w + 4]);
    float deep = 0.25 * real(rule[w + 7]).w * a.w, share = real_of(int(work[at_])) * exact_rcp(real_of(belongs));        // weight x depth: the square of its speed
    share = share < -0.5 ? -0.5 : share > 0.5 ? 0.5 : share;
    return share * (deep * exact_rsq(deep));
}
bool window_holds(vec3 size, vec3 p) { return p.x >= 0.0 && p.y >= 0.0 && p.z >= 0.0 && p.x < size.x && p.z < size.z; }     // upward it is open
void sea_account(int at_, uint mass) { uint old = atomicAdd(work[at_], mass); if (old + mass < old) atomicAdd(work[at_ + 1], 1u); }
#endif
