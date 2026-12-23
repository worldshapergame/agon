// shaders/render/surface.glsl (WS6): the surface a pixel shows, put together from its images.
#ifndef AGON_RENDER_SURFACE
#define AGON_RENDER_SURFACE
#include "optics.glsl"
#include "turned.glsl"
layout(binding = AT_IMAGE + 0) uniform sampler2D far_image;
layout(binding = AT_IMAGE + 1) uniform usampler2D surface_image;
layout(binding = AT_IMAGE + 2) uniform sampler2D tint_image;

struct Surface {
    vec3 p, n, along;    // where it is, out of it, the way the eye's light goes when it gets there
    float far;           // how far the light has come to the eye
    uint look;           // NO_LOOK: only sky is there
    bool turned;         // seen through glass or in a mirror
    float off;           // how far off the surface a ray has to start, for not meeting it at once
};
Surface surface_of(ivec2 pixel) {
    Surface s;
    float far = texelFetch(far_image, pixel, 0).x;
    uint word = texelFetch(surface_image, pixel, 0).x;
    s.turned = far < 0.0;
    s.far = abs(far);
    s.look = surface_look(word);
    s.n = surface_way(word);
    if (s.turned) {
        Turned t = turned_pixels[pixel.y * frame.size.x + pixel.x];
        s.p = vec3(t.x, t.y, t.z);
        s.along = unpack_way(t.way, 16u);
    } else {
        s.along = normalize(way_through(ray_place(pixel)));
        s.p = frame.eye.xyz + s.along * s.far;
    }
    s.off = 1.0e-3 + 0.5 * frame.eye.w * min(s.far, 1.0e4);
    return s;
}
vec3 tint_of(ivec2 pixel) { vec3 t = texelFetch(tint_image, pixel, 0).rgb; return t * t; }
#endif
