#version 450
#extension GL_GOOGLE_include_directive : require
// shaders/render/final.frag (WS6): from light to the screen, straight into its image.
#include "common.glsl"
layout(location = 0) in vec2 place;
layout(location = 0) out vec4 shown;
layout(binding = AT_IMAGE + 0) uniform sampler2D picture;
void main() {
    vec3 c = max(WIDE_TO_SCREEN * textureLod(picture, place, 0.0).rgb, 0.0);
    c = 1.0 - exp(-c);
    c = mix(12.92 * c, 1.055 * pow(max(c, 1.0e-6), vec3(1.0 / 2.4)) - 0.055, greaterThan(c, vec3(0.0031308)));
    shown = vec4(c, 1.0);
}
