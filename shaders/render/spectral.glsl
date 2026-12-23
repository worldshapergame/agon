// Ported from Specter (MIT, Copyright (c) 2026 Specter contributors) — crates/specter-core/src/spectral.rs
//
// shaders/render/spectral.glsl (WS6): light at eight wavelengths, as src/render/spectral.goose has it. Each is a share of
// daylight (CIE D65) at the same wavelength, so white light is eight ones.
#ifndef AGON_RENDER_SPECTRAL
#define AGON_RENDER_SPECTRAL

#define Bands mat2x4
#define times matrixCompMult

Bands bands(float v) { return Bands(vec4(v), vec4(v)); }
Bands fading(Bands depth) { return Bands(exp(-depth[0]), exp(-depth[1])); }            // what is left behind so much
float most_of(Bands b) { vec4 m = max(b[0], b[1]); return max(max(m.x, m.y), max(m.z, m.w)); }
float mean_of(Bands b) { return dot(b[0] + b[1], vec4(0.125)); }

// The colour of light in red, green and blue. Pictures are calculated in the wide ones of BT.2020, which hold nearly all
// colours light can have; final.frag brings them to the screen's.
const mat4x3 TO_WIDE_LOW = mat4x3(0.01138, -0.01205, 0.10080,  0.02810, -0.03293, 0.30958,  0.01245, -0.01025, 0.49334,  -0.09057, 0.22740, 0.11774);
const mat4x3 TO_WIDE_HIGH = mat4x3(0.12290, 0.60429, -0.01905,  0.44269, 0.21743, -0.00148,  0.37724, 0.01014, -0.00150,  0.09581, -0.00403, 0.00058);
vec3 color_of(Bands b) { return TO_WIDE_LOW * b[0] + TO_WIDE_HIGH * b[1]; }
const mat3 WIDE_TO_SCREEN = mat3(1.66049, -0.12455, -0.01815,  -0.58764, 1.13290, -0.10058,  -0.07285, -0.00835, 1.11873);      // sRGB, without a curve
float brightness(vec3 wide) { return dot(wide, vec3(0.2627, 0.6780, 0.0593)); }

#endif
