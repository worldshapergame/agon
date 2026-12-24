#version 450
// shaders/sandbox/grain.frag (sandbox): makes a square into a round blob, and many blobs into one surface.
// There is no light. The only shades: what looks up is a little lighter than what looks sideways or down, and what lies deep between other matter is a little darker.
// It runs some million times for a picture. So whatever changes slowly comes from the corners (grain.vert), and what needs no more than 16 bits is `mediump`: a phone calculates that twice as fast.
#extension GL_GOOGLE_include_directive : require
#include "field.glsl"
precision highp float; precision highp int;
layout(binding = AT_FIELD) uniform mediump sampler3D field;
layout(location = 0) flat in mediump vec4 tint_;
layout(location = 1) flat in mediump vec4 how_;
layout(location = 2) flat in mediump vec4 ray_;
layout(location = 3) in mediump vec4 off_;
layout(location = 4) in vec3 at_;
layout(location = 0) out mediump vec4 colour;

void main() {
    if (tint_.w == 0.0) { colour = vec4(tint_.rgb, 1.0); return; }                     // a box
    mediump float r2 = dot(off_.xy, off_.xy);
    if (tint_.w == 2.0) {                                                              // a cloud: thick in the middle, nothing at the edge
        mediump float t = max(0.0, 1.0 - r2 * how_.x);
        t *= t;
        if (how_.y > 0.0 && t > 0.0) t *= 1.0 - how_.y * smoothstep(0.10, 0.45, textureLod(field, at_, 0.0).w * 2.0);    // near matter: gone before it would be cut off
        colour = vec4(tint_.rgb, 1.0) * (how_.w * t);
        return;
    }
    const mediump float ENDS = 0.29;                                                   // so full is a cell where matter ends
    mediump float r = sqrt(r2), edge = tint_.w - 3.0;                                  // how wide the soft edge is, in cells; 0 in the first draw
    if (r > how_.y + edge) discard;
    mediump vec4 f = unpacked(textureLod(field, at_, 0.0));
    mediump float own = how_.x - r, common_ = (f.w - ENDS) * 1.4;
    if (max(own, common_) < -0.05 - edge) discard;
    // From the blob to the surface that it has together with the others, along the look. All blobs find the same place there, so nobody sees where one ends and the next one begins
    vec3 q = at_ + ray_.xyz * (clamp((ENDS - f.w) / max(dot(f.xyz, ray_.xyz), 0.25), -0.9, 0.3) / vec3(NODES));
    vec2 over = abs(q.xz - MIDDLE.xz) - HALF.xz;                                       // matter that lies against the glass ends there, flat
    over = max(over, 0.0) * vec2(NODES.xz) / max(abs(ray_.xz), 0.1);
    q += ray_.xyz * (min(max(over.x, over.y), 1.0) / vec3(NODES));
    mediump vec4 g = unpacked(textureLod(field, q, 0.0));
    // How far inside, in cells: of the round blob itself, or of the common surface, which ends at the floor and at the walls of the tray
    vec2 walls = (HALF.xz - abs(q.xz - MIDDLE.xz)) * vec2(NODES.xz) + 0.005;
    common_ = min(min(common_, how_.y - r), min(q.y * float(NODES.y) - FLOOR, min(walls.x, walls.y)));
    mediump float d = clamp(0.5 + (common_ - own) * 3.0, 0.0, 1.0);
    mediump float inside = mix(own, common_, d) + d * (1.0 - d) * 0.16, covers = 1.0;
    if (edge == 0.0) { if (inside < 0.0) discard; }
    else { covers = smoothstep(-edge, 0.02, inside); if (covers <= 0.0) discard; }

    mediump float ball = off_.z + sqrt(max(0.0, 1.0 - r2 / (how_.y * how_.y))) * ray_.w;             // the shade of a drop on its own
    mediump float surface = -dot(g.xyz, SHADES) * inversesqrt(dot(g.xyz, g.xyz) + 0.001);
    mediump float shade = (0.80 + mix(0.07 + 0.7 * ball, surface, how_.z)) * off_.w;
    colour = vec4(tint_.rgb * mix(shade, 1.0, how_.w * 0.7), 1.0) * covers;
}
