#version 450
#extension GL_GOOGLE_include_directive : require
// shaders/common/check/show.vert (WS1): one triangle that covers the whole upright screen.
#include "../screen.glsl"
layout(location = 0) out vec2 place;            // 0 to 1 from the upper left corner
void main() {
    place = vec2(gl_VertexIndex == 1 ? 2.0 : 0.0, gl_VertexIndex == 2 ? 2.0 : 0.0);
    gl_Position = on_screen(place);
}
