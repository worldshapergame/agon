#version 450
#extension GL_GOOGLE_include_directive : require
// shaders/common/check/mark.frag (WS1): a letter is a few straight strokes, a box has round corners. Both stay sharp at any size.
#include "mark.glsl"
layout(location = 0) in vec2 place;
layout(location = 1) flat in uint which;
layout(location = 0) out vec4 colour;
layout(std430, binding = AT_CHECK + 13) readonly buffer Font { uint strokes[]; };      // 8 words per letter, two strokes in each
void main() {
    Mark m = mark[which];
    float pixel = length(vec2(dFdx(place.x), dFdy(place.x)));       // before anything is left out
    vec2 at = m.at + place;
    if (any(lessThan(at, part.clip.xy)) || any(greaterThan(at, part.clip.zw))) discard;
    float d = 100.0;
    if (m.glyph == 0u) {
        vec2 q = abs(place - m.size * 0.5) - m.size * 0.5 + m.thick;
        d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - m.thick;
    } else {
        vec2 p = place / m.unit - 1.0;          // one unit of space around the letter
        for (uint i = 0u; i < 16u; i++) {
            uint s = strokes[m.glyph * 8u + i / 2u] >> (i % 2u * 16u) & 0xffffu;
            if (s == 0xffffu) break;
            vec2 a = vec2(s & 15u, s >> 4 & 15u), b = vec2(s >> 8 & 15u, s >> 12) - a, o = p - a;
            d = min(d, length(o - b * clamp(dot(o, b) / max(dot(b, b), 0.0001), 0.0, 1.0)));
        }
        d = (d - m.thick) * m.unit;
    }
    vec4 c = unpackUnorm4x8(m.colour);
    colour = vec4(c.rgb, 1.0) * (c.a * clamp(0.5 - d / pixel, 0.0, 1.0));
}
