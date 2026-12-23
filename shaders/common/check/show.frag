#version 450
#extension GL_GOOGLE_include_directive : require
// shaders/common/check/show.frag (WS1): a picture over the whole screen.
#include "../bindings.glsl"
layout(location = 0) in vec2 place;
layout(location = 0) out vec4 colour;
layout(binding = AT_CHECK + 11) uniform sampler2D picture;
void main() { colour = vec4(texture(picture, place).rgb, 1.0); }
