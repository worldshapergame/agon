#version 450
#extension GL_GOOGLE_include_directive : require
// shaders/render/final.frag (WS6): from light to the screen, straight into its image. What the screen shows for a light is in the
// colour cube of tone.comp; a grain of less than one step of the screen hides those steps in skies and shades.
#include "common.glsl"
layout(location = 0) in vec2 place;
layout(location = 0) out vec4 shown;
layout(binding = AT_IMAGE + 0) uniform sampler2D picture;
layout(binding = AT_IMAGE + 1) uniform sampler3D cube;
void main() {
    vec3 c = clamp(textureLod(picture, place, 0.0).rgb * (1.0 / CUBE_MOST), 1.0e-12, 1.0);
    // (1 / sqrt of 1 / sqrt is the fourth root too, and a chip takes it in half the steps)
    c = textureLod(cube, inversesqrt(inversesqrt(c)) * (31.0 / 32.0) + 0.5 / 32.0, 0.0).rgb;
    float grain = fract(dot(gl_FragCoord.xy, vec2(0.75487767, 0.56984029)) + float((frame.count.x * 0x9E3779B9u) >> 8) * (1.0 / 16777216.0));         // (as even_luck, without its two long multiplications)
    shown = vec4(c + (abs(grain * 2.0 - 1.0) - 0.5) * (1.0 / 255.0), 1.0);
}
