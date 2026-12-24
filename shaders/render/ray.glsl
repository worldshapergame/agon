// shaders/render/ray.glsl (WS6): the light that comes along a ray: from the sky, or from the surface it meets, which sends on
// what it remembers of the light that falls on it. Through clear things and off smooth metal the ray goes on.
#ifndef AGON_RENDER_RAY
#define AGON_RENDER_RAY
#include "faces.glsl"
#include "sky.glsl"
#include "memory.glsl"
#include "caustics.glsl"

// A way for a matt surface to look for light; gives back what the light from there counts. Where haze sends the sun's light is
// looked at more often than matt surfaces need it, and counts less, so that the glow around the sun leaves no bright spots.
// `part`: which of 16 shares of all ways; `luck`: where in it.
float aim(vec3 n, uint part, vec2 luck, out vec3 way) {
    bool glow = dot(n, frame.sun.xyz) > -0.2 && frame.sunlight[1].x > 0.0;
    if (glow && part >= 12u) {
        vec2 u = (vec2(part & 1u, (part >> 1) & 1u) + luck) * 0.5;
        float g = max(frame.air_facts.x, 1.0e-3), s = (1.0 - g * g) / (1.0 - g + 2.0 * g * u.x), c = clamp((1.0 + g * g - s * s) / (2.0 * g), -1.0, 1.0);
        float r = sqrt(1.0 - c * c), a = 2.0 * PI * u.y;
        way = axes(frame.sun.xyz) * vec3(r * cos(a), r * sin(a), c);
    } else {
        vec2 u = glow ? vec2((float(part >> 2) + luck.x) / 3.0, (float(part & 3u) + luck.y) * 0.25) : (vec2(part & 3u, part >> 2) + luck) * 0.25;
        way = axes(n) * matt_way(u);
    }
    way = normalize(way);
    float matt = max(dot(n, way), 0.0) / PI;
    return glow ? matt / (0.75 * matt + 0.25 * haze_phase(dot(way, frame.sun.xyz))) : 1.0;
}

// `exact`: the sun on what is met by a ray of its own, instead of as remembered, and what comes by way of glass or mirrors from its
// cells: for reflections in which one sees shadows.
// `disc`: the sun's own disc counts too. `far`: how far to what is met.
// `asks`: remembered light that this ray reads is kept, and made where there is none. `inside`: the clear thing it starts in, or NOTHING.
// `wide`: how wide it is at a metre; `at_first`: and where it begins, in metres. (Where it is wide, the world has fewer and coarser pages to look
// at. No more than it begins off the surface: with three times that, hollows and steep valleys got up to 43 in 100 too little light from around, because
// such rays met ground that was only near their way.)
Bands light_along(vec3 from, vec3 along, float begin, float wide, float at_first, bool wanted, bool exact, bool disc, bool asks, int inside, uvec3 seed, out float far) {
    Bands took = bands(1.0), light = bands(0.0);
    Met met;
    vec3 p = from, n = vec3(0.0, 1.0, 0.0);
    bool landed = false, open_ = false;
    float end = wanted ? FAR : 0.0, back = at_first / wide;                 // (as if it had begun so much farther back)
    from -= along * back;
    begin += back;
    far = 0.0;
    Look k;
    for (int face = 0; face < 6; ++face) {
        if (!find(from, along, begin, end, wide, inside, met)) { open_ = true; break; }
        p = from + along * met.far;
        far += met.far - back;
        vec3 out_ = normal_of(met, p);
        p -= (dot(out_, along) > 0.0 ? -out_ : out_) * met.left;
        k = look_of(look_at(met));
        if (inside != NOTHING) took = times(took, fading(more_of(look_at(Met(0.0, inside, 0.0))) * (met.far - back)));
        if (!is_clear(k) && !is_mirror(k)) { landed = true; n = dot(out_, along) > 0.0 ? -out_ : out_; break; }
        at_face(k, met.what, out_, random3(seed + uvec3(0u, 0u, 101u + uint(face))).x, along, inside, took, n);
        back = min(met.far, 0.01 / wide);                                   // (as wide as it is by now, but no more than 1 cm: clear things are small)
        from = p - along * back;
        begin = back + off_face(along, n, far, wide * back);
    }
    float up = dot(n, frame.sun.xyz);
    bool lit = landed && up > 0.0, sharp = exact;
    Remembered r = Remembered(bands(0.0), 0.0, true, true, NO_PATCH);
    if (landed) r = remembered(p, n, seed, asks, inside);
    // In water all sunlight has come by way of its surface: another way down, and less red. What is remembered there has it in it
    bool under = inside != NOTHING;
    exact = exact || !(r.sun_known || under);                             // (nothing remembered there yet: the ray looks itself)
    float seen = open_to(p + n * 2.0e-3, frame.sun.xyz, 1.0e-3, lit && exact && !under ? FAR : 0.0, frame.sun.w, !sharp);
    if (landed) {
        if (!exact) seen = r.sun; else if (!sharp && !under) remember_sun(r, lit ? seen : 0.0);
        float c = -dot(n, along);
        Bands sun = lit && !under ? frame.sunlight * (seen * up) : bands(0.0);
        if (sharp) r.light = without_sun(r, inside);
        if (sharp || (under && !r.known)) sun += caustic_bands(caustic_light(p, n, sharp));         // (its lines of light, or what stands in until it is remembered)
        sun = sun * out_of(inside);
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
