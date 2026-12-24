#version 450
// shaders/sandbox/grain.vert (sandbox): the whole picture of the matter sandbox: one small cube for every particle, straight from the solver's own buffers.
// No light, no textures: every side of a cube has one shade. Of a cube only the three sides that face the eye are drawn: 18 corners.
// The same shader draws the tray and marks (a box from the push constants), shadows (cubes pressed flat onto the floor) and the recorded beginning (record.goose).
#extension GL_GOOGLE_include_directive : require
#include "../common/bindings.glsl"
#include "../common/screen.glsl"

// The same places as in shaders/matter/layout.glsl; that file cannot be used here: it brings push constants of its own, and buffers that a vertex shader may not write.
layout(std430, binding = AT_MATTER + 0) readonly buffer States { ivec4 state[]; };
layout(std430, binding = AT_MATTER + 7) readonly buffer Work { uint work[]; };
layout(std430, binding = AT_MATTER + 8) readonly buffer Rules { uvec4 rule[]; };
layout(std430, binding = AT_PICTURE + 0) readonly buffer Looks { uvec4 looks[]; };     // per recipe: colour, colour when it is frozen, kelvin where it melts, kind (0 solid, 1 liquid, 2 gas)
layout(std430, binding = AT_PICTURE + 1) readonly buffer Record { uvec2 record[]; };   // a recorded picture: place (3 x 16 bits, 1/512 cell), recipe (6 bits) and heat (10 bits, 4 K)
const int MOST = 65536, R_LEVELS = 160, R_REGIONS = 256, W_COUNT = 0;
int value_of(int i, int k) { return (i >> 4) * 112 + k * 16 + (i & 15); }

const int LIVE = 0, ASLEEP = 1, RECORDED = 2, BOX = 3;
layout(push_constant) uniform Push {
    mat4 view;                  // from the cells of the tray to the picture; y goes down, z from 0 to 1
    vec4 eye;                   // where the eye is, in cells; w: so many steps of motion are added, so that slow time still runs smoothly
    vec4 a;                     // a box: its lowest corner;    else: x the height of the floor, y 1: a shadow
    vec4 b;                     // a box: its highest corner;   else: the origin of the solver in cells
    int kind; uint colour;      // which of the four; the colour of a box or of the shadows
    int first;                  // of the recorded particles: where those of this picture begin
};
layout(location = 0) flat out vec3 colour_;

vec3 glow_of(float k) {         // how hot things shine: dark red, orange, yellow, nearly white
    float t = clamp((k - 780.0) / 1500.0, 0.0, 1.0);
    return vec3(min(1.0, 0.45 + 1.6 * t), min(1.0, 0.05 + 1.25 * t * t + 0.35 * t), min(1.0, 1.2 * t * t * t));
}
void hide() { gl_Position = vec4(2.0, 2.0, 2.0, 1.0); colour_ = vec3(0.0); }

void main() {
    int i = gl_InstanceIndex, face = gl_VertexIndex / 6, corner = gl_VertexIndex % 6;
    vec3 middle, half_, tint;
    bool shadow = kind != BOX && a.y > 0.5;
    if (kind == BOX) { middle = 0.5 * (a.xyz + b.xyz); half_ = 0.5 * (b.xyz - a.xyz); tint = unpackUnorm4x8(colour).rgb; }
    else {
        float size, kelvin; int recipe; vec3 fast = vec3(0.0);
        if (kind == RECORDED) {
            uvec2 r = record[first + i];
            middle = vec3(r.x & 0xffffu, r.x >> 16, r.y & 0xffffu) * (1.0 / 512.0);
            recipe = int(r.y >> 16 & 63u); kelvin = float(r.y >> 22) * 4.0; size = 0.5;
        } else {
            if (kind == LIVE && i >= int(work[W_COUNT])) { hide(); return; }
            int s = value_of(kind == ASLEEP ? MOST + i : i, 0);
            ivec4 last = state[s + 96];
            if (last.x <= 0) { hide(); return; }                    // an empty place
            ivec4 place = state[s], move = state[s + 16];
            int region = last.y >> 16 & 255, level = int(rule[R_REGIONS + region * 12 + 9].x);
            uvec4 l = rule[R_LEVELS + level * 4];
            float cell = uintBitsToFloat(l.y) * 16.0;               // in cells of level 0
            middle = uintBitsToFloat(rule[R_REGIONS + region * 12 + 10]).xyz + cell * (vec3(place.xyz) * 0.00000095367431640625 + vec3(move.xyz) * (0.000000059604644775390625 * eye.w / float(l.x))) + b.xyz;
            recipe = last.y & 0xfff; kelvin = float(move.w) * 0.00390625; size = 0.5 * cell;
            fast = vec3(move.xyz) * 0.000000059604644775390625;
        }
        uvec4 look = looks[recipe];
        tint = unpackUnorm4x8(look.x).rgb;
        if (look.w != 2u && kelvin < float(look.z)) tint = unpackUnorm4x8(look.y).rgb;
        if (look.w == 1u) tint = mix(tint, vec3(0.92, 0.96, 1.0), clamp(dot(fast, fast) * 30.0, 0.0, 0.45));      // quick water is white water
        if (kelvin > 780.0) tint = mix(tint, glow_of(kelvin), clamp((kelvin - 780.0) / 220.0, 0.0, 1.0));
        half_ = vec3(size * (look.w == 2u ? 0.34 : 0.47));
        if (shadow) {                                               // a flat mark on the floor, away from the light
            if (look.w == 2u || middle.y < a.x) { hide(); return; }
            middle = vec3(middle.x + 0.22 * (middle.y - a.x), a.x + 0.02, middle.z + 0.12 * (middle.y - a.x));
            half_.y = 0.0; tint = unpackUnorm4x8(colour).rgb;
        }
    }
    if (shadow && face != 1) { hide(); return; }
    vec2 c = corner == 0 ? vec2(-1.0) : corner == 1 || corner == 4 ? vec2(1.0, -1.0) : corner == 2 || corner == 3 ? vec2(-1.0, 1.0) : vec2(1.0);
    // The direction in which this side looks, and the two along it. No changing index into a vector: some drivers of phones do that badly
    vec3 n = face == 0 ? vec3(1.0, 0.0, 0.0) : face == 1 ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0);
    float side = dot(eye.xyz - middle, n) > 0.0 ? 1.0 : -1.0;
    vec3 p = middle + (n * side + n.zxy * c.x + n.yzx * c.y) * half_;
    float shade = shadow ? 1.0 : face == 1 ? (side > 0.0 ? 1.0 : 0.5) : face == 0 ? (side < 0.0 ? 0.84 : 0.66) : (side < 0.0 ? 0.6 : 0.76);
    colour_ = tint * shade;
    vec4 q = view * vec4(p, 1.0);
    gl_Position = vec4(q.x * agon_screen.turn.xy + q.y * agon_screen.turn.zw, q.z, q.w);
}
