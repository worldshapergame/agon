// shaders/render/people.glsl (WS6): the bodies of the other players in the land, as light meets them. STAND-IN until they are loose pieces of WS3's world.
// Each body is a few round limbs: the way between two places, with everything around it that is nearer than its radius. src/render/people.goose fills the list.
struct Limb { vec4 a; vec4 b; };               // from, radius; to, number of its look
layout(std430, binding = AT_STAND_IN) readonly buffer People { ivec4 people; vec4 people_ball[16]; Limb limbs[16 * 8]; };      // how many; a ball around each
const int LIMBS = 8;
int p_limb = -1;                               // of the last thing met: which limb it is

// The people a ray can come near to, a bit for each; the first place where one can begin, the last where one can end. round_: how wide the ray is at its begin
uint people_near(vec3 from, vec3 along, float begin, float end, float round_, float wide, out float first, out float last) {
    uint near = 0u;
    first = end;
    last = begin;
    for (int i = 0; i < people.x; ++i) {
        vec3 v = people_ball[i].xyz - from;
        float t = clamp(dot(v, along), begin, max(begin, end)), reach = people_ball[i].w + round_ + wide * t;
        vec3 off = v - along * t;
        float left = reach * reach - dot(off, off);
        if (left > 0.0 && end > begin) { near |= 1u << i; first = min(first, max(begin, t - reach)); last = max(last, min(end, t + reach)); }
    }
    return near;
}
// The way of a ray to a limb (after Quilez, "capsule"), or `end`
float limb_far(Limb k, vec3 from, vec3 along, float begin, float end) {
    vec3 bar = k.b.xyz - k.a.xyz, o = from - k.a.xyz;
    float bb = dot(bar, bar), bd = dot(bar, along), bo = dot(bar, o), od = dot(o, along), r = k.a.w;
    float a = bb - bd * bd, b = bb * od - bo * bd, c = bb * (dot(o, o) - r * r) - bo * bo, h = b * b - a * c;
    if (h < 0.0) return end;
    float t = (-b - sqrt(h)) / max(a, 1.0e-9), y = bo + t * bd;
    if (y <= 0.0 || y >= bb) {                 // past an end of the bar: the ball there
        vec3 e = y <= 0.0 ? o : from - k.b.xyz;
        b = dot(e, along);
        h = b * b - dot(e, e) + r * r;
        if (h < 0.0) return end;
        t = -b - sqrt(h);
    }
    return t > begin && t < end ? t : end;
}
// Is one of them nearer than `far`? Then `far` is how far
bool people_find(vec3 from, vec3 along, float begin, inout float far, out int what) {
    float first, last, end = far;
    what = -1;
    for (uint left = people_near(from, along, begin, end, 0.0, 0.0, first, last); left != 0u; left &= left - 1u) {
        int at = findLSB(left) * LIMBS;
        for (int i = at; i < at + LIMBS; ++i) {
            float t = limb_far(limbs[i], from, along, begin, far);
            if (t < far) { far = t; p_limb = i; what = int(limbs[i].b.w); }
        }
    }
    return far < end;
}
vec3 people_normal(vec3 p) {
    Limb k = limbs[max(p_limb, 0)];
    vec3 bar = k.b.xyz - k.a.xyz, o = p - k.a.xyz;
    return normalize(o - bar * clamp(dot(bar, o) / max(dot(bar, bar), 1.0e-9), 0.0, 1.0));
}
// Which share of a round light they leave free, as trace_open: by how near the ray to its middle comes to a limb, beside how wide the light's cone is there
float people_open(vec3 from, vec3 along, float begin, float end, float disc) {
    float first, last, lowest = 1.0;
    for (uint left = people_near(from, along, begin, end, 0.0, disc, first, last); left != 0u; left &= left - 1u) {
        int at = findLSB(left) * LIMBS;
        for (int i = at; i < at + LIMBS; ++i) {
            Limb k = limbs[i];
            vec3 bar = k.b.xyz - k.a.xyz, o = from - k.a.xyz;
            float bb = dot(bar, bar), bd = dot(bar, along), bo = dot(bar, o), od = dot(o, along), flat_ = bb - bd * bd;
            float s = clamp((flat_ > 1.0e-6 ? (bo - bd * od) / flat_ : 0.0), 0.0, 1.0), t = clamp(s * bd - od, begin, end);          // the nearest places of the ray and of the bar
            s = clamp((bo + t * bd) / max(bb, 1.0e-9), 0.0, 1.0);
            lowest = min(lowest, (length(o + along * t - bar * s) - k.a.w) / max(t * disc, 1.0e-6));
        }
    }
    float m = clamp(lowest, -1.0, 1.0);
    return 0.5 + (m * sqrt(1.0 - m * m) + asin(m)) / 3.14159265;
}
