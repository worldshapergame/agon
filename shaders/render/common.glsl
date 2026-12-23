// shaders/render/common.glsl (WS6): the picture's own numbers of bindings.glsl, what is true for the whole frame, small helpers.
//
// Light: 1.0 is 1,000 candela per square metre (or 1,000 lux of light that falls on something). What images hold is light
// times `exposure`: the light the finished picture shows as white is 1 there.
// Places are metres from the anchor of core::View; y is up.
#ifndef AGON_RENDER_COMMON
#define AGON_RENDER_COMMON
#include "../common/bindings.glsl"
#include "spectral.glsl"

#define AT_FRAME AT_PICTURE            // 32
#define AT_LOOKS (AT_PICTURE + 1)
#define AT_STAND_IN (AT_PICTURE + 2)
#define AT_MEMORY (AT_PICTURE + 3)
#define AT_TURNED (AT_PICTURE + 4)     // what is seen through glass or in a mirror
#define AT_CELLS (AT_PICTURE + 5)
#define AT_TILES (AT_PICTURE + 6)
#define AT_WORK (AT_PICTURE + 7)       // lists and counts of the pass that runs; or one image more
#define AT_IMAGE (AT_PICTURE + 8)      // 40 to 47: images, put anew before each pass

const float PI = 3.14159265;
const float CUBE_MOST = 8.0;            // the colour cube of tone.comp goes to so many times the light that is white; its axes are fourth roots
const float FAR = 1.0e9;               // metres: nothing was met

layout(std430, binding = AT_FRAME) readonly buffer FrameFacts {
    vec4 eye;                          // where the eye is; w: how wide a pixel of the inner size is at a metre
    vec4 right;                        // from the middle of the picture to its right edge, a metre ahead; w: seconds since the start
    vec4 down;                         // and to its lower edge; w: exposure
    vec4 ahead;                        // w: the exposure of the last frame's picture
    vec4 old_eye, old_right, old_down, old_ahead;      // the same of the last frame, from this frame's anchor; w of eye: how many seconds ago that was; of right and down: 1 / (2 their length squared); of ahead: so many frames count in what is seen through moving water
    vec4 jitter;                       // by how much this frame's rays (xy) and the last frame's (zw) are off the pixels' middles, in inner pixels
    ivec4 size;                        // the inner size, the output size
    ivec4 anchor;                      // the anchor's cell, its lower 32 bits; w: 1 on lavapipe, which crashes on loops of rays that no pixel of a group enters (world.glsl)
    uvec4 count;                       // frames so far; frames since the picture last began anew; hash of the frame; how many looks there are
    vec4 sun;                          // the way to it; w: the radius of its disc, as an angle
    Bands sunlight;                    // on a surface at the ground that faces it
    Bands sun_above, air, haze, ozone; // sunlight above the air; what a kilometre of each at the ground takes
    vec4 air_facts;                    // how far forward haze scatters, how much of what it meets, what the ground gives back, how dense haze counts for light scattered more than once
    vec4 haze_wide;                    // what a metre of air and haze at the ground takes, red, green, blue; w: how high haze goes, km
    vec4 sun_across, sun_along;        // two ways that span a plane facing the sun; w: where the anchor is on it
    vec4 keeps;                        // so many frames count: in a picture that stands still; where it moves; in bounced light; in caustics
    uvec4 work;                        // in each frame: places that look anew at the light around them; looks for clear things and mirrors; paths of sunlight; and so many frames count where caustics change
} frame;

// The way of the eye's ray through a place of the inner picture, in pixels; not of length 1 (its part ahead is)
vec3 way_through(vec2 pixel) {
    vec2 p = pixel / vec2(frame.size.xy) * 2.0 - 1.0;
    return frame.ahead.xyz + frame.right.xyz * p.x + frame.down.xyz * p.y;
}
vec2 ray_place(ivec2 pixel) { return vec2(pixel) + 0.5 + frame.jitter.xy; }
vec3 old_way_through(vec2 pixel) {                      // the same in the last frame
    vec2 p = pixel / vec2(frame.size.xy) * 2.0 - 1.0;
    return frame.old_ahead.xyz + frame.old_right.xyz * p.x + frame.old_down.xyz * p.y;
}
// Where the last frame's picture had this place: 0 to 1 from its upper left corner
vec2 old_place(vec3 p) {
    vec3 v = p - frame.old_eye.xyz;
    float z = dot(v, frame.old_ahead.xyz);
    vec2 q = vec2(dot(v, frame.old_right.xyz) * frame.old_right.w, dot(v, frame.old_down.xyz) * frame.old_down.w);
    return z > 0.0 ? q / z + 0.5 : vec2(-1.0);
}

float square(float x) { return x * x; }
vec4 square4(vec4 x) { return x * x; }
// Two ways square to n and to each other (Duff and others, 2017)
mat3 axes(vec3 n) {
    float s = n.z >= 0.0 ? 1.0 : -1.0, a = -1.0 / (s + n.z), b = n.x * n.y * a;
    return mat3(vec3(1.0 + s * n.x * n.x * a, s * b, -s * n.x), vec3(b, s + n.y * n.y * a, -n.y), n);
}

// ── Packing ─────────────────────────────────────────────────────────────────────────────
// A way of length 1 in 2 x `bits` bits: on the faces of an octahedron. (Counted from 0 to an even number, so that ways along the axes, as floors and walls have, stay exact.)
uint pack_way(vec3 n, uint bits) {
    n /= abs(n.x) + abs(n.y) + abs(n.z);
    vec2 p = n.z >= 0.0 ? n.xy : (1.0 - abs(n.yx)) * mix(vec2(-1.0), vec2(1.0), greaterThanEqual(n.xy, vec2(0.0)));
    float most = float((1u << bits) - 2u);
    uvec2 q = uvec2(round((p * 0.5 + 0.5) * most));
    return q.x | (q.y << bits);
}
vec3 unpack_way(uint v, uint bits) {
    float most = float((1u << bits) - 2u);
    vec2 p = vec2(v & ((1u << bits) - 1u), (v >> bits) & ((1u << bits) - 1u)) / most * 2.0 - 1.0;
    vec3 n = vec3(p, 1.0 - abs(p.x) - abs(p.y));
    float t = max(-n.z, 0.0);
    n.xy += mix(vec2(t), vec2(-t), greaterThanEqual(n.xy, vec2(0.0)));
    return normalize(n);
}
// The word a pixel keeps of its surface: its normal in 20 bits and which look it has in 12. All ones: only sky.
const uint NO_LOOK = 4095u;
uint pack_surface(vec3 n, uint look) { return pack_way(n, 10u) | (look << 20); }
vec3 surface_way(uint word) { return unpack_way(word & 0xFFFFFu, 10u); }
uint surface_look(uint word) { return word >> 20; }
// How far something was from here in the last picture, in output pixels; the last bit says that it is seen by way of something that has changed
// since, as moving water: then it looked another way there
vec2 with_waves(vec2 motion, bool waves) {
    uint bits = packHalf2x16(motion) & ~1u;
    if (waves) bits = ((bits & 0x7FFFu) < 0x2000u ? 0x2000u | (bits & 0xFFFF0000u) : bits) | 1u;      // (0.008 at least: smaller ones could get lost)
    return unpackHalf2x16(bits);
}
bool in_waves(vec2 motion) { return (packHalf2x16(motion) & 1u) != 0u; }
// Facts of a pixel's surface in 8 bits, for passes that do without its look: which light it needs (matt; that and what a smooth
// coat over it mirrors; only what rough metal mirrors; none), whether glass is in front of it, and in 5 bits how rough it is
const uint NEEDS_MATT = 0u, NEEDS_BOTH = 1u, NEEDS_GLOSS = 2u, NEEDS_NONE = 3u, BEHIND_GLASS = 4u;
uint needs_of(uint facts) { return facts & 3u; }
float rough_of(uint facts) { return float(facts >> 3) / 31.0; }

#endif
