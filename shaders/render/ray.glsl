// shaders/render/ray.glsl (WS6): the light that comes along a ray: from the sky, or from the surface it meets, which sends on
// what it remembers of the light that falls on it. Through clear things and off smooth metal the ray goes on.
#ifndef AGON_RENDER_RAY
#define AGON_RENDER_RAY
#include "faces.glsl"
#include "sky.glsl"
#include "memory.glsl"

// `exact`: the sun on what is met by a ray of its own, instead of as remembered: for reflections in which one sees shadows.
// `disc`: the sun's own disc counts too. `far`: how far to what is met.
Bands light_along(vec3 from, vec3 along, float begin, float wide, bool wanted, bool exact, bool disc, uvec3 seed, out float far) {
    Bands took = bands(1.0), light = bands(0.0);
    int inside = NOTHING;
    Met met;
    vec3 p = from, n = vec3(0.0, 1.0, 0.0);
    bool landed = false, open_ = false;
    float end = wanted ? FAR : 0.0;
    far = 0.0;
    Look k = looks[0];
    for (int face = 0; face < 6; ++face) {
        if (!find(from, along, begin, end, wide, inside, met)) { open_ = true; break; }
        p = from + along * met.far;
        far += met.far;
        vec3 out_ = normal_of(met, p);
        k = looks[look_at(met)];
        if (inside != NOTHING) took = times(took, fading(looks[look_at(Met(0.0, inside))].more * met.far));
        if (!is_clear(k) && !is_mirror(k)) { landed = true; n = dot(out_, along) > 0.0 ? -out_ : out_; break; }
        at_face(k, met.what, out_, random3(seed + uvec3(0u, 0u, 101u + uint(face))).x, along, inside, took, n);
        from = p;
        begin = off_face(along, n, far);
    }
    float up = dot(n, frame.sun.xyz);
    bool lit = landed && up > 0.0, turned;
    float seen = open_to(p + n * 2.0e-3, frame.sun.xyz, 1.0e-3, lit && exact ? FAR : 0.0, frame.sun.w, turned);
    if (landed) {
        Remembered r = remembered(p, n, seed);
        if (!exact) seen = r.sun;
        float c = -dot(n, along);
        Bands sun = lit ? frame.sunlight * (seen * up) : bands(0.0);
        Bands matt = matt_of(k, c), gloss = given_back_all(k, c);
        light = times(matt, r.light + sun * (1.0 / PI)) + times(gloss, r.light) + k.glow;
        light += exact ? times(gloss_from(k, n, -along, frame.sun.xyz, frame.sun.w), sun) : times(gloss, sun) * (1.0 / PI);
    } else if (open_ && wanted) {
        light = sky_light(along);
        if (disc) light += sun_disc(along);
        far = FAR;
    }
    return times(light, took);
}
#endif
