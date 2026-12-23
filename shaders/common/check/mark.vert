#version 450
#extension GL_GOOGLE_include_directive : require
// shaders/common/check/mark.vert (WS1): two triangles for every mark.
#include "mark.glsl"
layout(location = 0) out vec2 place;            // points from the upper left corner of the mark
layout(location = 1) flat out uint which;
void main() {
    Mark m = mark[part.first + gl_InstanceIndex];
    int v = gl_VertexIndex > 2 ? 6 - gl_VertexIndex : gl_VertexIndex;           // corners 0 1 2 3 2 1
    place = vec2(v & 1, v >> 1) * m.size;
    which = part.first + uint(gl_InstanceIndex);
    gl_Position = on_screen((m.at + place) / agon_screen.points);
}
