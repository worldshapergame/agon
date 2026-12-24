#version 450
#extension GL_GOOGLE_include_directive : require
// shaders/render/early.frag (WS6): the picture that the processor drew (src/render/early.goose), until the shaders of the real one are made.
#include "../common/bindings.glsl"
layout(location = 0) in vec2 place;
layout(location = 0) out vec4 shown;
layout(binding = AT_PICTURE + 8) uniform sampler2D picture;
layout(push_constant) uniform Push { float dark; };                         // down to this part of the height stands the line that counts the shaders; 0: there is none
void main() {
    float less = dark > 0.0 ? 0.7 * (1.0 - smoothstep(dark, dark * 1.8, place.y)) : 0.0;             // so that it can be read before a bright sky
    shown = vec4(textureLod(picture, place, 0.0).rgb * (1.0 - less), 1.0);
}
