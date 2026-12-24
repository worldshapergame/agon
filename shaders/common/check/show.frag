#version 450
#extension GL_GOOGLE_include_directive : require
// shaders/common/check/show.frag (WS1): the picture of the scene in its part of the screen, and around it the evening sky.
#include "../bindings.glsl"
layout(push_constant) uniform Push { vec2 from, extent, used, edge; };         // where it lies, 0 to 1 of the screen; how much of the picture is in use; half a pixel of it. layout: gfx.CheckShow
layout(location = 0) in vec2 place;
layout(location = 0) out vec4 colour;
layout(binding = AT_CHECK + 11) uniform sampler2D picture;
void main() {
    vec2 p = (place - from) / extent;
    if (all(greaterThanEqual(p, vec2(0.0))) && all(lessThan(p, vec2(1.0)))) colour = vec4(textureLod(picture, clamp(p * used, edge, used - edge), 0.0).rgb, 1.0);
    else colour = vec4(sqrt(mix(vec3(0.0012, 0.0025, 0.0072), vec3(0.0081, 0.0144, 0.0289), place.y)), 1.0);        // as in view.comp
}
