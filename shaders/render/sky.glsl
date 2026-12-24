// shaders/render/sky.glsl (WS6): the light of the sky and of the sun's disc. sky.comp makes the table; who includes this
// puts it at AT_SKY. The way there: docs/plans/ws6-spectral-core-and-first-light.md §3.
#ifndef AGON_RENDER_SKY
#define AGON_RENDER_SKY
#include "common.glsl"

// The table: rows by how high a way goes, close together at the horizon; columns by how far around from the sun, close
// together at it. Four blocks lie under each other: eight wavelengths of the light but for what haze scattered once, and
// eight of that before its direction counts, so that the glow around the sun stays sharp.
const int SKY_ROWS = 48, SKY_COLUMNS = 24;

float haze_phase(float c) {
    float g = frame.air_facts.x, x = max(1.0 + g * g - 2.0 * g * c, 1.0e-4);
    return (1.0 - g * g) / (4.0 * PI * x * sqrt(x));
}

#ifdef AT_SKY
#include "../mod/sky.glsl"
layout(binding = AT_SKY) uniform sampler2D sky_table;
Bands sky_light(vec3 way) {
    vec2 flat_ = normalize(way.xz + vec2(1.0e-6, 0.0)), sun = normalize(frame.sun.xz + vec2(1.0e-6, 0.0));
    float half_turn = sqrt(max(0.5 - 0.5 * dot(flat_, sun), 0.0));                 // the sine of half the turn
    vec2 at = vec2(sqrt(half_turn) * float(SKY_COLUMNS - 1), sqrt(clamp(way.y, 0.0, 1.0)) * float(SKY_ROWS - 1)) + 0.5;
    at /= vec2(SKY_COLUMNS, SKY_ROWS * 4);
    float phase = haze_phase(dot(way, frame.sun.xyz));
    Bands b = Bands(textureLod(sky_table, at, 0.0) + phase * textureLod(sky_table, at + vec2(0.0, 0.5), 0.0),
                 textureLod(sky_table, at + vec2(0.0, 0.25), 0.0) + phase * textureLod(sky_table, at + vec2(0.0, 0.75), 0.0));
    hook_sky(b, way);
    return b;
}
#endif

// The sun's own disc, darker at its edge, for blue more than for red (Hestroffer and Magnan, 1998)
const Bands EDGE = Bands(0.33820, 0.32260, 0.30349, 0.28021, 0.25762, 0.23743, 0.22398, 0.20971);        // (292 / nm - 0.023) / 2
Bands sun_disc(vec3 way) {
    float off = length(cross(way, frame.sun.xyz)) / frame.sun.w;
    if (off >= 1.0 || dot(way, frame.sun.xyz) < 0.0) return bands(0.0);
    float left = log(max(1.0 - off * off, 1.0e-6));
    Bands edge = Bands(exp(left * EDGE[0]) * (EDGE[0] + 1.0), exp(left * EDGE[1]) * (EDGE[1] + 1.0));
    return times(frame.sunlight, edge) * (1.0 / (PI * frame.sun.w * frame.sun.w));
}

// Light that has come this far through the air near the ground: some is lost, and some of the sky's is there instead
vec3 through_air(vec3 light, vec3 horizon, float far) {
    vec3 left = exp(-frame.haze_wide.xyz * far);
    return light * left + horizon * (1.0 - left);
}

#endif
