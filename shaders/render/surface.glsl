// shaders/render/surface.glsl (WS6): the surface a pixel shows, put together from its images.
#ifndef AGON_RENDER_SURFACE
#define AGON_RENDER_SURFACE
#include "common.glsl"
#include "turned.glsl"
layout(binding = AT_IMAGE + 0) uniform sampler2D far_image;
layout(binding = AT_IMAGE + 1) uniform usampler2D surface_image;
layout(binding = AT_IMAGE + 2) uniform sampler2D tint_image;       // its colour as square roots; the facts of optics.glsl

struct Surface {
    vec3 p, n, along;    // where it is, out of it, the way the eye's light goes when it gets there
    float far, ahead;    // how far the light has come to the eye; the same along the middle of the view, below 0 where it is turned
    uint look;           // NO_LOOK: only sky is there
    uint facts;
    vec3 tint;
    bool turned;         // seen through glass or in a mirror
    int inside;          // the clear thing in front of it, as water over the floor of a pool, or NOTHING (-1)
    float through;       // how far the eye's light went behind the first clear face
    vec3 mirrored;       // what that face mirrors (after light.comp PASS=2)
    float off;           // how far off the surface a ray has to start, for not meeting it at once
};
float off_of(float far) { return 1.0e-3 + 0.5 * frame.eye.w * min(far, 1.0e4); }        // how far off a surface that is so far from the eye a ray has to start
Surface surface_of(ivec2 pixel) {
    Surface s;
    float far = texelFetch(far_image, pixel, 0).x;
    uint word = texelFetch(surface_image, pixel, 0).x;
    vec4 tint = texelFetch(tint_image, pixel, 0);
    s.tint = tint.rgb * tint.rgb;
    s.facts = uint(tint.a * 255.0 + 0.5);
    vec3 way = way_through(ray_place(pixel));
    float longer = length(way);
    s.turned = far < 0.0;
    s.ahead = far;
    s.far = abs(far) * longer;
    s.look = surface_look(word);
    s.n = surface_way(word);
    if (s.turned) {
        Turned t = turned_pixels[pixel.y * frame.size.x + pixel.x];
        s.p = vec3(t.x, t.y, t.z);
        s.along = unpack_way(t.way, 16u);
        s.inside = int(t.first_look >> 12) - 1;
        s.through = t.first > 0.0 ? s.far - t.first : 0.0;
        s.mirrored = unpack_light(t.first_way);
    } else {
        s.along = way / longer;
        s.inside = -1;
        s.through = 0.0;
        s.mirrored = vec3(0.0);
        s.p = frame.eye.xyz + way * far;
    }
    s.off = off_of(s.far);
    return s;
}
#endif
