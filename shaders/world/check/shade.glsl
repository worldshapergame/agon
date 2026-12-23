// shaders/world/check/shade.glsl (WS3): the simple light of the test pictures: sun, sky, haze. look.comp and view.comp share it, so that
// the same place looks the same straight from the exact world and through pages.
layout(std430, binding = AT_WORLD + 12) readonly buffer Camera {
    uint lo[3]; int hi[3]; int sub[3]; int first_row;          // where the eye is
    float right[3], up[3], ahead[3], sun[3];
    float angle; int width, height, finest;                    // of one pixel; finest level that is asked
    float haze; uint colors[64];                               // 1 / cells of clear sight; per recipe, 0xBBGGRR
};
layout(std430, binding = AT_WORLD + 13) writeonly buffer Picture { uint pixel[]; };

vec3 sky(vec3 dir, vec3 to_sun) {
    float h = max(dir.y, 0.0), s = max(dot(dir, to_sun), 0.0);
    vec3 c = mix(vec3(0.62, 0.72, 0.84), vec3(0.17, 0.34, 0.68), pow(h, 0.55));
    return c + vec3(1.0, 0.75, 0.45) * (pow(s, 6.0) * 0.18 + pow(s, 900.0) * 6.0);
}
vec3 unpack(uint c) { return pow(vec3(c & 255u, (c >> 8) & 255u, (c >> 16) & 255u) / 255.0, vec3(2.2)); }


vec3 way_of(ivec2 at) {                        // of the ray through a pixel
    vec2 p = (vec2(at) + 0.5 - vec2(width, height) * 0.5) * angle;
    return normalize(vec3(ahead[0], ahead[1], ahead[2]) + vec3(right[0], right[1], right[2]) * p.x - vec3(up[0], up[1], up[2]) * p.y);
}
// far: cells of level 0, 0: only sky; lit: how much the surface faces the sun, shade: how much of it is seen, open: how much of the sky
uint shaded(vec3 dir, vec3 to_sun, float far, uint stuff, vec3 n, float lit, float shade, float open) {
    vec3 light = sky(dir, to_sun);
    if (far > 0.0) {
        vec3 color = stuff < 64u ? unpack(colors[stuff]) : vec3(1.0, 0.0, 1.0);
        light = color * (vec3(3.1, 2.75, 2.2) * lit * shade + mix(vec3(0.20, 0.17, 0.13), vec3(0.42, 0.55, 0.78), n.y * 0.5 + 0.5) * open);
        light = mix(sky(vec3(dir.x, max(dir.y, 0.02), dir.z), to_sun), light, exp(-far * haze));
    }
    light = light * 0.42;
    light = clamp((light * (2.51 * light + 0.03)) / (light * (2.43 * light + 0.59) + 0.14), 0.0, 1.0);
    uvec3 c = uvec3(pow(light, vec3(1.0 / 2.2)) * 255.0 + 0.5);
    return c.x | (c.y << 8) | (c.z << 16) | 0xff000000u;
}
uint part_of(int part, float lit, float shade, float open, vec3 n) {           // one part of the light alone: 2: how much it faces the sun, 3: shadow, 4: open sky, 5: which way it looks
    uvec3 b = uvec3((part == 2 ? vec3(lit) : part == 3 ? vec3(shade) : part == 4 ? vec3(open) : n * 0.5 + 0.5) * 255.0 + 0.5);
    return b.x | (b.y << 8) | (b.z << 16) | 0xff000000u;
}
