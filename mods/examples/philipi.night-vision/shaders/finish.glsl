// mods/philipi.night-vision/shaders/finish.glsl
// The last step for every pixel.
vec3 mod_finish(vec3 color, vec2 uv) {
    float light = dot(color, vec3(0.2, 0.7, 0.1));
    return vec3(0.15, 1.0, 0.25) * light * 3.0;
}
