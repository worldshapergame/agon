#version 450
// shaders/sandbox/grain.vert (sandbox): the whole picture of the matter sandbox: one round blob for every particle, straight from the solver's own buffers.
// A blob is a square that faces the eye; grain.frag makes it round, and gives neighbours one common surface with the help of field.comp. No light, no shadows.
// Two draws. The first one: solids and liquids, what is nearer covers what is farther. The second one (soft): smoke, fire and steam as clouds, and the soft edge of everything else.
// The same shader draws the tray (boxes from the push constants) and the recorded beginning (record.goose).
#extension GL_GOOGLE_include_directive : require
#include "../common/screen.glsl"
#include "places.glsl"
#include "field.glsl"
layout(std430, binding = AT_GRID) readonly buffer Grid { uint grid[]; };
layout(binding = AT_FIELD) uniform sampler3D field;
vec4 field_of(vec3 p) { return unpacked(textureLod(field, field_at(p), 0.0)); }

layout(push_constant) uniform Push {
    mat4 view;                  // from the cells of the tray to the picture; y goes down, z from 0 to 1
    vec4 eye;                   // where the eye is, in cells; w: so many steps of motion are added, so that slow time still runs smoothly
    vec4 a;                     // a box: its lowest corner
    vec4 b;                     // a box: its highest corner;   else: where the corner of the tray lies in the numbers of the particles
    int kind; uint colour;      // which of the four; the colour of a box
    int first;                  // of the recorded particles: where those of this picture begin
    int soft;                   // 1: the second draw; 2 more: this phone is late with its pictures, so the blobs are drawn in a plainer way
};
layout(location = 0) flat out vec4 tint_;           // its colour; w: 0 flat (a box), 2 a cloud, 3 matter, and more for its soft edge: how wide that is
layout(location = 1) flat out vec4 how_;            // how large it is on its own (a cloud: 1 / size^2), how large among others, how much it belongs to them, how hot (a cloud: how thick)
layout(location = 2) flat out vec4 ray_;            // the look; w: the shade of what faces the eye
layout(location = 3) out vec4 off_;                 // from its middle, in cells, as the eye sees it; the shade there; how dark it is between other matter
layout(location = 4) out vec3 at_;                  // where in the picture of field.comp

vec3 glow_of(float k) {         // how hot things shine: dark red, orange, yellow, nearly white
    float t = clamp((k - 780.0) / 1500.0, 0.0, 1.0);
    return vec3(min(1.0, 0.45 + 1.6 * t), min(1.0, 0.05 + 1.25 * t * t + 0.35 * t), min(1.0, 1.2 * t * t * t));
}
void hide() { gl_Position = vec4(2.0, 2.0, 2.0, 1.0); tint_ = vec4(0.0); how_ = vec4(0.0); ray_ = vec4(0.0); off_ = vec4(0.0); at_ = vec3(0.0); }
void show(vec3 p) {
    vec4 q = view * vec4(p, 1.0);
    gl_Position = vec4(q.x * agon_screen.turn.xy + q.y * agon_screen.turn.zw, q.z, q.w);
}
float gas_at(vec3 p) {          // 1: eight particles in a cell
    ivec3 n = clamp(ivec3(p - CORNER + 0.5), ivec3(0), NODES - 1);
    return float(grid[node_of(n)] >> 16) * (1.0 / 4096.0);
}
// The mean of the matter around it of what field.comp counted from here on. With a glow or a crack of its own for every particle, matter would look like a heap of balls
float mean_at(vec3 p, int from) {
    ivec3 n = clamp(ivec3(p - CORNER), ivec3(0), NODES - 2);
    vec3 f = clamp(p - CORNER - vec3(n), 0.0, 1.0);
    float warm = 0.0, much = 0.001;
    for (int k = 0; k < 8; k++) {
        ivec3 d = ivec3(k & 1, k >> 1 & 1, k >> 2);
        vec3 w = mix(1.0 - f, f, vec3(d));
        int at = node_of(n + d);
        warm += w.x * w.y * w.z * float(grid[from + at]); much += w.x * w.y * w.z * float(grid[at] & 0xffffu);
    }
    return warm / much;
}

void main() {
    int corner = gl_VertexIndex % 6;
    vec2 c = corner == 0 ? vec2(-1.0) : corner == 1 || corner == 4 ? vec2(1.0, -1.0) : corner == 2 || corner == 3 ? vec2(-1.0, 1.0) : vec2(1.0);
    if (kind == BOX) {          // the three sides that face the eye. No changing index into a vector: some drivers of phones do that badly
        int face = gl_VertexIndex / 6;
        vec3 middle = 0.5 * (a.xyz + b.xyz), n = face == 0 ? vec3(1.0, 0.0, 0.0) : face == 1 ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0);
        float side = dot(eye.xyz - middle, n) > 0.0 ? 1.0 : -1.0;
        float shade = face == 1 ? (side > 0.0 ? 1.0 : 0.5) : face == 0 ? (side < 0.0 ? 0.84 : 0.66) : (side < 0.0 ? 0.6 : 0.76);
        tint_ = vec4(unpackUnorm4x8(colour).rgb * shade, 0.0); how_ = vec4(0.0); ray_ = vec4(0.0); off_ = vec4(0.0); at_ = vec3(0.0);
        show(middle + (n * side + n.zxy * c.x + n.yzx * c.y) * 0.5 * (b.xyz - a.xyz));
        return;
    }
    int i = gl_InstanceIndex;
    Bit m;
    bool there = kind == RECORDED ? recorded(first + i, m) : (kind == ASLEEP || i < int(work[W_COUNT])) && living(kind == ASLEEP ? MOST + i : i, eye.w, m);
    if (!there) { hide(); return; }
    uvec4 look = looks[m.recipe];
    bool gas = a_gas(m), frozen = is_frozen(m);
    if (gas && (soft & 1) == 0) { hide(); return; }

    vec3 p = m.place - b.xyz, to = normalize(eye.xyz - p);
    vec3 tint = unpackUnorm4x8(look.x).rgb;
    if (frozen) tint = unpackUnorm4x8(look.y).rgb;
    if (gas && (look.w & 3u) != 2u) tint = mix(tint, vec3(0.91, 0.93, 0.95), 0.9);                        // steam is white, whatever it comes from
    float hot = clamp((m.kelvin - 780.0) / 220.0, 0.0, 1.0), size;
    vec3 lies = to, quick = vec3(0.0);              // the way its surface looks; how much longer it is drawn along its flight
    float shallow = 0.0;                            // 1: hardly any liquid above the floor. It gets one even shade: with one for every slope a puddle would look like stones
    bool film = false;                              // a thin layer of a liquid on the floor: flat round patches that run together. As balls it would look like spilled beads
    if (gas) {
        float here = gas_at(p), over = gas_at(p + to * 1.5) + gas_at(p + to * 3.0);
        float seen = 1.0 - smoothstep(0.35, 1.1, over * mix(1.0, 0.5, hot));                                  // so much of it lies before it that nobody sees it: and as nothing is sorted, it must not be drawn over what is nearer
        float wet = field_of(p).w;
        seen *= 1.0 - (1.0 - hot) * smoothstep(0.25, 0.6, wet);                        // nor smoke that is still inside of a liquid. Flames lick over the wood
        if (seen <= 0.0) { hide(); return; }
        size = m.cell * 1.15;
        tint *= 1.10 - 0.2 * clamp(gas_at(p + vec3(0.0, 1.5, 0.0)), 0.0, 1.0);          // a cloud is a little darker below
        tint = mix(tint, glow_of(m.kelvin), hot);
        tint_ = vec4(tint, 2.0);
        how_ = vec4(1.0 / (size * size), 0.0, 1.0, mix(0.30, 0.42, hot) * seen);
        p += to * (0.6 + 1.4 * min(wet, 1.0));                                 // before the matter that it touches: else that would cut it with a hard line
        if (wet + field_of(p).w > 0.02) how_.y = 1.0 - 0.7 * hot;                              // and what still reaches into it fades there (grain.frag)
    } else {
        vec4 f = field_of(p);
        // Nobody sees what lies under the outermost layer, or behind a lump. Of 26,000 particles some thousand are left: this is what keeps a full tray fast
        vec3 out_ = -f.xyz / (length(f.xyz) + 0.02);                                   // out of the matter, the short way
        if (field_of(p + normalize(out_ + 0.3 * to) * 0.6).w > max(0.55, 0.64 * f.w)) { hide(); return; }
        if (dot(out_, to) < -0.1 && field_of(p + to).w > 0.5) { hide(); return; }
        float white = (look.w & 3u) == 1u && !frozen ? clamp(dot(m.speed, m.speed) * 30.0, 0.0, 0.45) * (1.0 - smoothstep(0.20, 0.42, f.w)) : 0.0;
        if (m.kelvin > WARM) { m.kelvin = mix(m.kelvin, WARM + 16.0 * mean_at(p, ALL), 0.85); hot = clamp((m.kelvin - 780.0) / 220.0, 0.0, 1.0); }
        if ((look.w & 3u) == 1u && !frozen && p.y < 1.3) shallow = (1.0 - smoothstep(0.12, 0.5, field_of(p + vec3(0.0, 1.0, 0.0)).w)) * (1.0 - smoothstep(0.8, 1.3, p.y));
        film = shallow > 0.0 && p.y < 0.6 && f.w < 0.42;
        tint = mix(tint, vec3(0.92, 0.96, 1.0), film ? 0.0 : white);                                // quick water that comes apart is white water
        tint = mix(tint, glow_of(m.kelvin), hot);
        float others = smoothstep(0.18, 0.38, f.w);
        size = m.cell * mix(0.48, 0.66, others);
        how_ = vec4(m.cell * (0.30 + 0.15 * smoothstep(0.06, 0.20, f.w) - 0.27 * smoothstep(0.25, 0.38, f.w)), size, smoothstep(0.09, 0.20, f.w), hot);
        tint_ = vec4(tint, 3.0);
        lies = mix(to, out_, smoothstep(0.25, 0.45, f.w));
        bool rim = dot(lies, to) < 0.7 || f.w < 0.4;                                   // near the outline, as the eye sees it
        lies = normalize(lies + to * (max(0.0, 0.7 - dot(lies, to)) * 1.6 + 0.001));   // never edge-on, and never from behind
        float speed = length(m.speed);
        if (speed > 0.005) quick = m.speed / speed * sqrt(min(speed * 9.0, 1.2) * (1.0 - others));
        float veil = max(hot, white * 2.0);
        if ((soft & 1) == 1 && veil > 0.03) {                                          // hot matter and white water have a colour of their own in every particle: a thin veil over them mixes it with that of the others
            tint_ = vec4(tint, 2.0); how_ = vec4(1.0 / (m.cell * m.cell), 0.0, 0.0, 0.65 * veil);
            size = m.cell; lies = to; p += to * 0.55 * m.cell;
        } else if (film) {
            float own = mix(0.42, 0.95, smoothstep(0.03, 0.14, f.w));
            size = own + 0.05; how_ = vec4(own, size, 0.0, hot);
            p.y = 0.04; lies = vec3(0.0, 1.0, 0.0); quick = vec3(0.0);
            if (soft == 3) { hide(); return; }
        } else if ((soft & 1) == 1 && (!rim || soft == 3)) { hide(); return; }
        else p += to * ((soft & 1) == 1 ? 0.05 : 0.3);                                       // a little before the floor that it lies on. The soft edge lies behind the blob itself, and shows only where that ends
    }
    // It lies in the common surface, tilted, but looks as large and as round from the eye as if it stood upright: so matter meets the floor in one line, and not in steps
    if (tint_.w == 3.0 && (soft & 1) == 1) { size += 0.12; tint_.w = 3.12; }
    vec3 ahead = vec3(view[0][3], view[1][3], view[2][3]), right = normalize(vec3(view[0][0], view[1][0], view[2][0]));
    vec3 off = (right * c.x + cross(right, ahead) * c.y) * size, wide = off + quick * dot(off, quick);
    film = film && tint_.w >= 3.0;
    if (film) { p += vec3(c.x, 0.0, c.y) * size; p.xz = clamp(p.xz, vec2(-0.1), TRAY.xz + 0.1); }                 // it ends at the glass
    else p += wide - to * (dot(lies, wide) / max(dot(lies, to), 0.6));
    ray_ = vec4(-to, dot(to, SHADES));
    at_ = field_at(p);
    off_ = vec4(c * size, dot(off, SHADES) / size, tint_.w < 3.0 || soft > 1 ? 0.96 : 1.0 - 0.35 * min(field_of(p + lies * 1.5).w, 1.0));
    if (film) shallow = 1.0;
    if (tint_.w >= 3.0) { ray_.w *= 1.0 - shallow; how_.z *= 1.0 - shallow; off_.zw = mix(off_.zw, vec2(0.17, 1.0), shallow); }
    if (shows_cracks(m) && tint_.w >= 3.0) off_.w *= 1.0 - 0.45 * smoothstep(0.2, 0.8, mean_at(p, 2 * ALL));      // a lump that broke often stays in one heap: dark cracks show that it is in pieces
    show(p);
}
