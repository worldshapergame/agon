// shaders/render/world.glsl (WS6): the door to the world. All light rays reach the world through this file and nothing else.
// Two worlds are behind it:
//   WORLD=1  the game's: WS3's shaders/world/trace.glsl
//   WORLD=0  a few bodies, given as distances: balls, boxes, prisms, cut gems, a pool with waves (src/render/stand_in.goose). For the test scenes that have an
//            exact picture beside them (tests/render/truth/): they have what the landscape has not yet, as moving waves and metal
#ifndef AGON_RENDER_WORLD
#define AGON_RENDER_WORLD
#include "common.glsl"

const int NOTHING = -1;

struct Met { float far; int what; float left; };       // how far along the ray; what is there, or NOTHING; how far that still is from there

#if defined WORLD && WORLD == 1
// With a low sun a ray to it looks at the world up to twice as fine as trace.glsl has it by itself. Else far ridges are too high, by up to a block as wide as
// the sun's disc is there: a strip of sunlight on a hillside was lost. From 30 degrees on nothing far away stands in the sun's way, and this would cost 0.2 ms
#define T_TRY(which, usual) (which == 6 ? clamp(2.0 * frame.sun.y, 0.5, 1.0) : (usual))
#include "../world/trace.glsl"
#include "people.glsl"
float w_wide = 0.0;                            // of the last thing met: how wide the ray was there
uint w_inside = 0u;
bool w_person = false;                         // it is a body of a player
bool w_dull = false;                           // it is not clear: then the way out of it is asked for without water and glass (where stone, water and glass meet, the water has a corner and the stone has none)

// Recipes are numbers from 1 on, and 0 is air. A ray that leaves a clear thing for the air says that it met that thing, as with the bodies below.
bool find(vec3 from, vec3 along, float begin, float end, float wide, int inside, out Met met) {
    met = Met(end, NOTHING, 0.0);
    TraceMet m;
    uint in_ = inside == NOTHING ? 0u : uint(inside);
    bool there = end > begin && trace_find(from, along, begin, end, wide, in_, m);
    if (there) met = Met(m.far, m.recipe == 0u && in_ != 0u ? inside : int(m.recipe), m.left);
    float far = there ? met.far + met.left : end;
    int who;
    w_person = people_find(from, along, begin, far, who);
    if (w_person) { met = Met(far, who, 0.0); return true; }
    if (!there) return false;
    w_wide = wide * m.far;
    w_inside = in_;
    w_dull = m.recipe != 0u && m.clear == 0u;
    return true;
}
// The same for sunlight that comes from `high` metres before `at`, a place near the eye: met.far counts from up there. In pieces, each of which begins four times
// nearer to the eye: how fine the world is for a ray goes by how far from the eye it may get, counted from where it begins. In one piece it saw blocks of half a
// metre at the eye's feet. `wide`: how wide it is there
bool find_down(vec3 at, vec3 along, float high, float end, float wide, out Met met) {
    met = Met(end, NOTHING, 0.0);
    bool there = false;
    float s = high;
    for (int i = 0; i < 4; ++i, s *= 0.25) {
        Met m;
        float last = i == 3 ? end - high + s : 0.75 * s;
        if (find(at - along * s, along, 0.0, there || end <= 0.0 ? 0.0 : last, max(wide / 3.0, frame.eye.w), NOTHING, m)) { there = true; met = Met(high - s + m.far, m.what, m.left); }
    }
    return there;
}
float clear_way(vec3 from, vec3 along, float begin, float end, float wide) {
    float far = trace_clear_way(from, along, begin, end, wide), first, last;
    return people_near(from, along, begin, end, 0.0, wide, first, last) != 0u ? min(far, first) : far;
}
float open_from(vec3 from, float round_, vec3 along, float begin, float end, float disc) {
    float far = end > begin ? trace_open_from(from, round_, along, begin, end, disc) : 0.0, first, last;
    return people_near(from, along, begin, end, round_, disc, first, last) != 0u ? max(far, last) : far;
}
vec3 normal_of(Met met, vec3 p) {
    if (w_person) return people_normal(p);
    vec3 n = t_normal(p - t_eye, w_wide, w_dull ? 0u : w_inside, w_dull);
    return n == vec3(0.0) ? vec3(0.0, 1.0, 0.0) : n;
}
uint look_at(Met met) { return uint(max(met.what, 0)); }
bool looks_clear(int what) { return p_is_clear(uint(max(what, 0))); }
bool moves(Met met) { return false; }
// It looks at nothing finer than a pixel is wide there
float open_to(vec3 from, vec3 along, float begin, float end, float disc, bool through) {
    float seen = end > begin ? trace_open(from, along, max(begin, frame.eye.w * length(from - frame.eye.xyz)), end, disc, through) : 1.0;
    return seen * people_open(from, along, begin, end, disc);
}
#else
struct Body { vec4 ball; ivec4 parts; };       // a ball around it, its radius below 0 if it has no end; first part, how many, its look, and 1: waves on its first part, 2: light goes through
struct Part { vec4 at; vec4 way; };            // 0 half space: way, at.w how far along it; 1 ball: at, radius; 2 round bar: at, radius, way; which of them is in way.w
layout(std430, binding = AT_STAND_IN) readonly buffer StandIn { ivec4 many; Body bodies[32]; Part parts[]; };

// Waves on water: how high, and how steep towards x and z. Six long-crested ones that run as deep water's do.
vec3 waves(vec2 p) {
    const vec4 WAVE[6] = vec4[6](vec4(0.83, 0.56, 1.30, 0.0100), vec4(-0.38, 0.92, 0.86, 0.0066), vec4(0.98, -0.21, 0.57, 0.0044),   // way, length in metres, height
                                 vec4(0.24, 0.97, 0.41, 0.0026), vec4(-0.77, -0.64, 0.29, 0.0015), vec4(0.66, -0.75, 0.21, 0.0009));
    vec3 sum = vec3(0.0);
    for (int i = 0; i < 6; ++i) {
        float k = 6.2831853 / WAVE[i].z, turn = k * dot(WAVE[i].xy, p) - sqrt(9.81 * k) * frame.right.w + float(i) * 1.7;
        sum += vec3(sin(turn), k * cos(turn) * WAVE[i].xy) * WAVE[i].w;
    }
    return sum;
}

float part_distance(int i, vec3 p) {
    vec4 at = parts[i].at, way = parts[i].way;
    if (way.w < 0.5) return dot(way.xyz, p) - at.w;
    vec3 v = p - at.xyz;
    if (way.w > 1.5) v -= way.xyz * dot(way.xyz, v);
    return length(v) - at.w;
}
const float SAFE = 0.94;
// How far to the surface of a body, below 0 inside it; `most`: which of its parts that is
float body_distance(int b, vec3 p, out int most) {
    ivec4 k = bodies[b].parts;
    float d = part_distance(k.x, p);
    most = k.x;
    if ((k.w & 1) != 0 && d < 0.2) d = (d - waves(p.xz).x) * SAFE;          // (as steep as these waves get, the way to them is no shorter)
    for (int i = 1; i < k.y; ++i) {
        float e = part_distance(k.x + i, p);
        if (e > d) { d = e; most = k.x + i; }
    }
    return d;
}

// The share of the true distance that body_distance gives right at a surface. (A ray that is put onto water with less than the
// true distance is still above it, meets it again at once and goes on the wrong way, darker each time.)
float short_of(int b, vec3 p) {
    ivec4 k = bodies[b].parts;
    if ((k.w & 1) == 0) return 1.0;
    vec3 w = waves(p.xz);
    return abs(part_distance(k.x, p) - w.x) < 0.02 ? SAFE * sqrt(1.0 + dot(w.yz, w.yz)) : 1.0;
}

// The bodies a ray can come near to, a bit for each, and how far away the first of them begins. `wide`: how far beside the ray, for each metre
uint near_ray(vec3 from, vec3 along, float begin, float end, float wide, out float first) {
    uint near = 0u;
    first = end;
    for (int i = 0; i < many.x; ++i) {
        vec4 ball = bodies[i].ball;
        if (ball.w < 0.0) continue;
        vec3 v = ball.xyz - from;
        float t = clamp(dot(v, along), begin, end), reach = ball.w + wide * t;
        vec3 off = v - along * t;
        float left = reach * reach - dot(off, off);
        if (left > 0.0) { near |= 1u << i; first = min(first, max(begin, t - sqrt(left))); }
    }
    return end > begin ? near : 0u;
}

// Rays are traced outside of `if`, with an `end` of 0 where none is wanted: lavapipe, the software driver of the tests, crashes
// on such loops in a branch that no pixel of a group takes. Real chips skip an empty ray just as quickly.
//
// How far to the next surface along the ray, between `begin` and `end` metres. `wide`: how wide the ray is at a metre; it
// may stop where the distance is less than that. `inside`: the clear body the ray goes through, or NOTHING.
bool find(vec3 from, vec3 along, float begin, float end, float wide, int inside, out Met met) {
    met = Met(end, NOTHING, 0.0);
    for (int i = 0; i < many.x; ++i) {           // half spaces without an end, as the ground, are met at once
        if (bodies[i].ball.w >= 0.0) continue;
        Part k = parts[bodies[i].parts.x];
        float steep = dot(k.way.xyz, along), t = (k.at.w - dot(k.way.xyz, from)) / steep;
        if (steep < 0.0 && t > begin && t < met.far) met = Met(t, i, 0.0);
    }
    float t;
    uint near = near_ray(from, along, begin, met.far, wide, t);
    for (int step = 0; step < 160 && t < met.far && near != 0u; ++step) {
        vec3 p = from + along * t;
        float d = FAR;
        int what = NOTHING, most;
        for (uint left = near; left != 0u; left &= left - 1u) {
            int b = findLSB(left);
            float e = body_distance(b, p, most);
            if (b == inside) e = -e;
            if (e < d) { d = e; what = b; }
        }
        if (d < max(wide * t * 0.25, 2.0e-6 * (1.0 + t))) { met = Met(t, what, d / short_of(what, p)); return true; }
        t += d;
    }
    return met.what != NOTHING;
}

bool find_down(vec3 at, vec3 along, float high, float end, float wide, out Met met) { return find(at - along * high, along, 0.0, end, wide / high, NOTHING, met); }

// How far a whole beam goes before anything can be in it: `begin` or more
float clear_way(vec3 from, vec3 along, float begin, float end, float wide) {
    for (int i = 0; i < many.x; ++i) {
        if (bodies[i].ball.w >= 0.0) continue;
        Part k = parts[bodies[i].parts.x];
        float close = wide - dot(k.way.xyz, along), d = dot(k.way.xyz, from) - k.at.w;
        if (close > 0.0) end = min(end, max(begin, d / close));
    }
    float t;
    uint near = near_ray(from, along, begin, end, wide, t);
    for (int step = 0; step < 48 && t < end && near != 0u; ++step) {
        float d = FAR;
        int most;
        for (uint left = near; left != 0u; left &= left - 1u) d = min(d, body_distance(findLSB(left), from + along * t, most));
        float free = d - wide * t;
        if (free < 0.02 * wide * t + 1.0e-3) return t;
        t += free / (1.0 + wide);
    }
    return min(t, end);
}

// From where on nothing stands between a small part of the picture and a round light: metres from its middle along `along`; `end`:
// somewhere all the way. `round_`: the radius of a ball around all the places that are lit.
float open_from(vec3 from, float round_, vec3 along, float begin, float end, float disc) {
    float last = min(begin, end);
    for (int i = 0; i < many.x; ++i) {
        vec4 ball = bodies[i].ball;
        if (ball.w < 0.0) continue;
        vec3 v = ball.xyz - from;
        float t = dot(v, along), reach = ball.w + round_, wide = reach + (max(t, 0.0) + reach) * disc * 1.1;
        if (dot(v, v) - t * t < wide * wide) last = max(last, t + wide);
    }
    return min(last, end);
}

// Out of the matter, at a place on its surface
vec3 normal_of(Met met, vec3 p) {
    int most;
    body_distance(met.what, p, most);
    vec4 at = parts[most].at, way = parts[most].way;
    if (way.w < 0.5) {
        if ((bodies[met.what].parts.w & 1) != 0 && most == bodies[met.what].parts.x) { vec3 w = waves(p.xz); return normalize(vec3(-w.y, 1.0, -w.z)); }
        return way.xyz;
    }
    vec3 v = p - at.xyz;
    if (way.w > 1.5) v -= way.xyz * dot(way.xyz, v);
    return normalize(v);
}
uint look_at(Met met) { return uint(bodies[met.what].parts.z); }
bool looks_clear(int what) { return (bodies[what].parts.w & 2) != 0; }
bool moves(Met met) { return (bodies[met.what].parts.w & 1) != 0 && frame.old_eye.w > 0.0; }      // its surface is another one than in the last frame

// Which share of a round light is seen from here, whose middle lies along `along` and whose radius is the angle `disc`. One
// ray, without luck: on its way to the middle it keeps how near anything comes, beside how wide the light's cone is there.
// Distances go on inside matter, so the darker half of a soft edge comes out too. `through`: clear things do not stand in the way.
float open_to(vec3 from, vec3 along, float begin, float end, float disc, bool through) {
    float t;
    uint near = near_ray(from, along, begin, end, disc, t);
    if (through) for (int i = 0; i < many.x; ++i) if (looks_clear(i)) near &= ~(1u << i);
    float lowest = 1.0, d_before = -1.0, t_before = t;
    for (int step = 0; step < 96 && t < end && near != 0u; ++step) {
        float d = FAR;
        int most;
        for (uint left = near; left != 0u; left &= left - 1u) d = min(d, body_distance(findLSB(left), from + along * t, most));
        float wide = t * disc, m = d / wide;
        // Between two places that were looked at, an edge can be nearer than from both: where two circles around them meet
        float s = t - t_before;
        if (d > 0.0 && d_before > 0.0 && s > 0.0) {
            float y = 0.5 * (s + (d_before * d_before - d * d) / s), q = d_before * d_before - y * y;
            if (y > 0.0 && y < s && q > 0.0) m = min(m, sqrt(q) / ((t_before + y) * disc));
        }
        lowest = min(lowest, m);
        if (lowest <= -0.98) return 0.0;
        d_before = d;
        t_before = t;
        t += max(d + wide, 0.3 * wide + 1.0e-4);
    }
    float m = clamp(lowest, -1.0, 1.0);
    return 0.5 + (m * sqrt(1.0 - m * m) + asin(m)) / PI;                 // how much of a disc is on this side of a straight edge
}
#endif

#endif
