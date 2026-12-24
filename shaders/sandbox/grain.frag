#version 450
// shaders/sandbox/grain.frag (sandbox): one colour for each side of a cube, nothing to calculate.
layout(location = 0) flat in vec3 colour_;
layout(location = 0) out vec4 colour;
void main() { colour = vec4(colour_, 1.0); }
