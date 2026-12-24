// shaders/mod/sky.glsl (WS2): the hook for rays that leave the world. Empty here; with mods, agonc puts their functions in its place
// (native/mod/shaders.cpp, docs/MODDING.md §6). dir: from the eye, y is up. b: light at eight wavelengths, 1 is daylight.
void hook_sky(inout Bands b, vec3 dir) { }
