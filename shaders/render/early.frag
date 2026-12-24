#version 450
#extension GL_GOOGLE_include_directive : require
// shaders/render/early.frag (WS6): the picture that the processor drew (src/render/early.goose), until the shaders of the real one are made.
#include "../common/bindings.glsl"
layout(location = 0) in vec2 place;
layout(location = 0) out vec4 shown;
layout(binding = AT_PICTURE + 8) uniform sampler2D picture;
void main() { shown = vec4(textureLod(picture, place, 0.0).rgb, 1.0); }
